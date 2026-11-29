import AVFoundation
import Combine
import Foundation

/// Handles native iPhone real-time 24kHz PCM microphone streaming (over WebSocket to Gradium STT)
/// and low-latency speech playback (Gradium WAV via AVAudioPlayer with offline AVSpeechSynthesizer fallback).
@MainActor
final class AudioManager: NSObject, ObservableObject {
    @Published var isRecording: Bool = false
    @Published var isSpeaking: Bool = false

    private var audioEngine: AVAudioEngine?
    private var webSocketTask: URLSessionWebSocketTask?
    private var wsReceiveTask: Task<Void, Never>?
    private var audioPlayer: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    private let wsSession = URLSession(configuration: .default)

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playAndRecord,
            mode: .spokenAudio,
            options: [.defaultToSpeaker]
        )
        try? session.setActive(true)
    }

    func requestMicPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    /// Starts real-time 24kHz mono Int16 PCM microphone streaming over WebSocket (`/ws/stt`).
    /// Words stream back live into `onTranscript` while the partner is speaking.
    func startLiveStreaming(
        backendURL: String,
        onTranscript: @escaping @MainActor (String) -> Void,
        onFinished: @escaping @MainActor (String) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) -> Bool {
        configureAudioSession()
        stopSpeaking()
        teardownStream()

        guard let wsURL = makeWebSocketURL(base: backendURL, path: "/ws/stt") else {
            onError("Invalid server URL")
            return false
        }

        let task = wsSession.webSocketTask(with: wsURL)
        self.webSocketTask = task
        task.resume()

        // Listen for live word-by-word transcripts from Gradium STT
        wsReceiveTask = Task { [weak self] in
            var latestText = ""
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    if case .string(let raw) = message,
                       let data = raw.data(using: .utf8),
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let msgType = json["type"] as? String {
                        if msgType == "partial", let text = json["text"] as? String {
                            latestText = text
                            await MainActor.run { onTranscript(text) }
                        } else if msgType == "final", let text = json["text"] as? String {
                            latestText = text
                            await MainActor.run {
                                self?.stopCaptureOnly()
                                onFinished(text)
                            }
                            break
                        } else if msgType == "error", let detail = json["detail"] as? String {
                            await MainActor.run {
                                self?.stopCaptureOnly()
                                onError(detail)
                            }
                            break
                        }
                    }
                } catch {
                    if !latestText.isEmpty {
                        await MainActor.run { onFinished(latestText) }
                    }
                    break
                }
            }
            await MainActor.run {
                self?.webSocketTask = nil
            }
        }

        // Capture live mic via AVAudioEngine and convert to 24,000 Hz Int16 mono PCM
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0,
              let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: 24000,
                channels: 1,
                interleaved: true
              ),
              let converter = AVAudioConverter(from: hwFormat, to: targetFormat)
        else {
            teardownStream()
            onError("Could not initialize microphone audio converter")
            return false
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak task] buffer, _ in
            guard let task else { return }
            let ratio = targetFormat.sampleRate / hwFormat.sampleRate
            let outCapacity = max(512, AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return }

            var consumed = false
            var convError: NSError?
            let status = converter.convert(to: outBuffer, error: &convError) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            if status == .haveData || status == .inputRanDry,
               outBuffer.frameLength > 0,
               let int16Ptr = outBuffer.int16ChannelData?[0] {
                let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
                let pcmData = Data(bytes: int16Ptr, count: byteCount)
                task.send(.data(pcmData)) { _ in }
            }
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isRecording = true
            return true
        } catch {
            teardownStream()
            onError("Could not start microphone")
            return false
        }
    }

    /// Stops capturing mic audio cleanly without canceling pending final callbacks.
    private func stopCaptureOnly() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        isRecording = false
    }

    /// Stops capturing mic audio manually and signals Gradium to flush the final word.
    func stopLiveStreaming() {
        stopCaptureOnly()

        if let task = webSocketTask {
            task.send(.string("{\"type\":\"stop\"}")) { _ in }
            Task {
                try? await Task.sleep(nanoseconds: 700_000_000)
                task.cancel(with: .normalClosure, reason: nil)
            }
        }
    }

    private func teardownStream() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        wsReceiveTask?.cancel()
        wsReceiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        isRecording = false
    }

    private func makeWebSocketURL(base: String, path: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.hasPrefix("https://") {
            trimmed = "wss://" + trimmed.dropFirst("https://".count)
        } else if trimmed.hasPrefix("http://") {
            trimmed = "ws://" + trimmed.dropFirst("http://".count)
        }
        return URL(string: "\(trimmed)\(path)")
    }

    func playWAV(_ data: Data) -> Bool {
        configureAudioSession()
        stopSpeaking()
        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.prepareToPlay()
            player.play()
            self.audioPlayer = player
            self.isSpeaking = true
            return true
        } catch {
            return false
        }
    }

    func speakOfflineFallback(_ text: String) {
        configureAudioSession()
        stopSpeaking()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }
}

extension AudioManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}

extension AudioManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}
