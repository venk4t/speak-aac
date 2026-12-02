import AVFoundation
import Combine
import Foundation
import Speech

/// Handles native iPhone real-time 24kHz PCM microphone streaming over WebSocket to Gradium STT
/// (with Semantic VAD auto-stop), automatic 100%-offline fallback to Apple's on-device
/// `SFSpeechRecognizer` when offline, and speech playback (Gradium WAV + offline `AVSpeechSynthesizer`).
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

    // Offline Apple Speech Recognition fallback state
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var offlineSilenceTask: Task<Void, Never>?
    private var offlineLatestText: String = ""
    private var isUsingOfflineSTT: Bool = false
    private var activeOnFinished: (@MainActor (String) -> Void)?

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

    private func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// Starts real-time 24kHz mono Int16 PCM microphone streaming over WebSocket (`/ws/stt`).
    /// When `preferOfflineOnly` is true (Offline Mode), skips network completely and launches
    /// Apple's on-device `SFSpeechRecognizer` immediately.
    /// When online, if Gradium WebSocket cannot connect (e.g., Airplane Mode / no internet),
    /// automatically switches seamlessly to Apple's on-device `SFSpeechRecognizer`.
    func startLiveStreaming(
        backendURL: String,
        preferOfflineOnly: Bool = false,
        onTranscript: @escaping @MainActor (String) -> Void,
        onFinished: @escaping @MainActor (String) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) -> Bool {
        configureAudioSession()
        stopSpeaking()
        teardownAllSTT()

        self.activeOnFinished = onFinished

        if preferOfflineOnly {
            Task { [weak self] in
                await self?.startOfflineAppleSTT(
                    onTranscript: onTranscript,
                    onFinished: onFinished,
                    onError: onError
                )
            }
            return true
        }

        guard let wsURL = makeWebSocketURL(base: backendURL, path: "/ws/stt") else {
            // Invalid URL -> go straight to offline on-device speech recognition
            Task { [weak self] in
                await self?.startOfflineAppleSTT(
                    onTranscript: onTranscript,
                    onFinished: onFinished,
                    onError: onError
                )
            }
            return true
        }

        let task = wsSession.webSocketTask(with: wsURL)
        self.webSocketTask = task
        task.resume()

        // Listen for live word-by-word transcripts from Gradium STT
        wsReceiveTask = Task { [weak self] in
            var latestText = ""
            var receivedAnyGradiumMessage = false

            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    receivedAnyGradiumMessage = true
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
                        } else if msgType == "error" {
                            // Server/Gradium error before any words -> fall back to offline STT
                            if latestText.isEmpty {
                                await self?.fallbackToOfflineSTT(
                                    onTranscript: onTranscript,
                                    onFinished: onFinished,
                                    onError: onError
                                )
                            } else {
                                await MainActor.run {
                                    self?.stopCaptureOnly()
                                    onFinished(latestText)
                                }
                            }
                            break
                        }
                    }
                } catch {
                    if Task.isCancelled { break }
                    if !receivedAnyGradiumMessage && latestText.isEmpty {
                        // Offline / Airplane Mode / Tunnel unreachable -> seamlessly fall back to Apple on-device STT!
                        await self?.fallbackToOfflineSTT(
                            onTranscript: onTranscript,
                            onFinished: onFinished,
                            onError: onError
                        )
                    } else if !latestText.isEmpty {
                        await MainActor.run {
                            self?.stopCaptureOnly()
                            onFinished(latestText)
                        }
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
            teardownAllSTT()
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
            self.isUsingOfflineSTT = false
            return true
        } catch {
            teardownAllSTT()
            onError("Could not start microphone")
            return false
        }
    }

    // MARK: - Automatic Offline Fallback: Apple On-Device SFSpeechRecognizer

    private func fallbackToOfflineSTT(
        onTranscript: @escaping @MainActor (String) -> Void,
        onFinished: @escaping @MainActor (String) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) async {
        stopCaptureOnly()
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        await startOfflineAppleSTT(
            onTranscript: onTranscript,
            onFinished: onFinished,
            onError: onError
        )
    }

    private func startOfflineAppleSTT(
        onTranscript: @escaping @MainActor (String) -> Void,
        onFinished: @escaping @MainActor (String) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) async {
        let granted = await requestSpeechPermission()
        guard granted else {
            onError("Offline speech recognition permission denied in Settings.")
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable
        else {
            onError("Offline speech recognizer unavailable on this device.")
            return
        }

        configureAudioSession()
        self.speechRecognizer = recognizer
        self.offlineLatestText = ""
        self.isUsingOfflineSTT = true

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.recognitionRequest = request

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0 else {
            onError("Microphone unavailable for offline speech.")
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { buffer, _ in
            request.append(buffer)
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isRecording = true
        } catch {
            self.isUsingOfflineSTT = false
            onError("Could not start offline microphone.")
            return
        }

        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                let isFinal = result.isFinal
                Task { @MainActor in
                    if !text.isEmpty {
                        self.offlineLatestText = text
                        onTranscript(text)
                        self.resetOfflineSilenceTimer(onFinished: onFinished)
                    }
                    if isFinal {
                        self.finishOfflineSTT(onFinished: onFinished)
                    }
                }
            } else if error != nil {
                Task { @MainActor in
                    if !self.offlineLatestText.isEmpty {
                        self.finishOfflineSTT(onFinished: onFinished)
                    } else {
                        self.teardownOfflineSTT()
                    }
                }
            }
        }
    }

    private func resetOfflineSilenceTimer(onFinished: @escaping @MainActor (String) -> Void) {
        offlineSilenceTask?.cancel()
        offlineSilenceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.finishOfflineSTT(onFinished: onFinished)
            }
        }
    }

    private func finishOfflineSTT(onFinished: @escaping @MainActor (String) -> Void) {
        guard isUsingOfflineSTT else { return }
        let finalText = offlineLatestText.trimmingCharacters(in: .whitespacesAndNewlines)
        teardownOfflineSTT()
        if !finalText.isEmpty {
            onFinished(finalText)
        }
    }

    private func teardownOfflineSTT() {
        offlineSilenceTask?.cancel()
        offlineSilenceTask = nil
        stopCaptureOnly()
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isUsingOfflineSTT = false
    }

    /// Stops capturing mic audio cleanly without canceling pending final callbacks.
    private func stopCaptureOnly() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        isRecording = false
    }

    /// Stops capturing mic audio manually (works for both Gradium live stream and offline Apple STT).
    func stopLiveStreaming() {
        if isUsingOfflineSTT {
            if let cb = activeOnFinished {
                finishOfflineSTT(onFinished: cb)
            } else {
                teardownOfflineSTT()
            }
            return
        }

        stopCaptureOnly()

        if let task = webSocketTask {
            task.send(.string("{\"type\":\"stop\"}")) { _ in }
            Task {
                try? await Task.sleep(nanoseconds: 700_000_000)
                task.cancel(with: .normalClosure, reason: nil)
            }
        }
    }

    private func teardownAllSTT() {
        teardownOfflineSTT()
        wsReceiveTask?.cancel()
        wsReceiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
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

    // MARK: - Apple Personal Voice (the patient's own banked voice, 100% on-device)

    @Published var personalVoiceStatus: String = "Not set up"
    @Published var isPersonalVoiceReady: Bool = false
    private var personalVoice: AVSpeechSynthesisVoice?

    /// Checks Personal Voice without prompting (safe to call at launch).
    func refreshPersonalVoice() {
        if AVSpeechSynthesizer.personalVoiceAuthorizationStatus == .authorized {
            loadPersonalVoice()
        } else {
            updatePersonalVoiceStatus(AVSpeechSynthesizer.personalVoiceAuthorizationStatus)
        }
    }

    /// Asks the user to let Speak use their Personal Voice (iOS shows the system prompt).
    func requestPersonalVoice() async {
        let status = await withCheckedContinuation { (cont: CheckedContinuation<AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus, Never>) in
            AVSpeechSynthesizer.requestPersonalVoiceAuthorization { cont.resume(returning: $0) }
        }
        if status == .authorized {
            loadPersonalVoice()
        } else {
            updatePersonalVoiceStatus(status)
        }
    }

    private func loadPersonalVoice() {
        personalVoice = AVSpeechSynthesisVoice.speechVoices().first { $0.voiceTraits.contains(.isPersonalVoice) }
        isPersonalVoiceReady = personalVoice != nil
        personalVoiceStatus = personalVoice.map { "Speaking in your voice (\($0.name))" }
            ?? "Allowed, but no Personal Voice yet. Create one in Settings → Accessibility → Personal Voice."
    }

    private func updatePersonalVoiceStatus(_ status: AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus) {
        isPersonalVoiceReady = false
        personalVoice = nil
        switch status {
        case .denied: personalVoiceStatus = "Access denied. Allow it in iPhone Settings → Speak."
        case .unsupported: personalVoiceStatus = "Personal Voice isn't supported on this device."
        case .notDetermined: personalVoiceStatus = "Not set up"
        default: personalVoiceStatus = "Not available"
        }
    }

    /// Personal Voice if available, otherwise the best-quality installed English voice.
    private func preferredVoice() -> AVSpeechSynthesisVoice? {
        if let personalVoice { return personalVoice }
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        return english.first { $0.quality == .premium }
            ?? english.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    func speakOfflineFallback(_ text: String) {
        configureAudioSession()
        stopSpeaking()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = preferredVoice()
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
