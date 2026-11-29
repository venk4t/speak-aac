import AVFoundation
import Combine
import SwiftUI

struct SeeRoomView: View {
    @EnvironmentObject private var vm: AppViewModel
    @StateObject private var camera = LiveRoomCameraController()

    private var p: SpeakPalette { vm.palette }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        VStack(spacing: 14) {
            // Rounded Frosted-Glass Live Camera Viewfinder (Google DeepMind Gemini Multimodal)
            ZStack(alignment: .bottom) {
                CameraPreviewRepresentable(session: camera.session)
                    .frame(height: 196)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0x26262B), Color(hex: 0x161619)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

                // Subtle bottom vignette + detected cues + Scan button
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: 0x10B981))
                                .frame(width: 7, height: 7)
                            Text(vm.isAnalyzingScene ? "Looking closely…" : "Live View")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())

                        Spacer()

                        TactileGazeCard(
                            targetId: "see-scan-btn",
                            palette: p,
                            cornerRadius: 20,
                            lipHeight: 3,
                            dwellTint: Color(hex: 0x059669),
                            action: { snapAndAnalyze() }
                        ) {
                            HStack(spacing: 6) {
                                if vm.isAnalyzingScene {
                                    ProgressView().tint(p.text).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "viewfinder")
                                        .font(.system(size: 13, weight: .bold))
                                }
                                Text("Scan Scene")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(p.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .fixedSize()
                    }

                    Spacer()

                    if !vm.detectedCues.isEmpty || vm.sceneSummary != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            if let summary = vm.sceneSummary {
                                Text(summary)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .lineLimit(2)
                            }
                            if !vm.detectedCues.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(vm.detectedCues, id: \.self) { cue in
                                            Text(cue)
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(.ultraThinMaterial, in: Capsule())
                                        }
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(12)
            }
            .frame(height: 196)
            .padding(.horizontal, 16)
            .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)

            // 8 Scene-Grounded Tactile Phrase Bubbles
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Array(vm.phrases.prefix(8).enumerated()), id: \.offset) { idx, phrase in
                        PhraseBubbleTile(
                            targetId: "see-phrase-\(idx)",
                            text: phrase,
                            rank: idx + 1,
                            intentColor: Color(hex: 0x059669),
                            palette: p,
                            isSpeakingThis: vm.spokenText == phrase && vm.audio.isSpeaking
                        ) {
                            vm.speak(phrase, rank: idx + 1)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
    }

    private func snapAndAnalyze() {
        camera.captureJPEG { data in
            guard let data else { return }
            Task { await vm.analyzeRoomImage(data) }
        }
    }
}

// MARK: - Rear Camera Capture Controller

final class LiveRoomCameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var isConfigured = false
    private var completionHandler: ((Data?) -> Void)?

    func start() {
        DispatchQueue.global(qos: .userInitiated).async {
            if !self.isConfigured {
                self.configureSession()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        DispatchQueue.global(qos: .userInitiated).async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func captureJPEG(completion: @escaping (Data?) -> Void) {
        self.completionHandler = completion
        guard session.isRunning else {
            completion(nil)
            return
        }
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .medium

        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        session.commitConfiguration()
        isConfigured = true
    }
}

extension LiveRoomCameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard error == nil, let raw = photo.fileDataRepresentation(),
              let image = UIImage(data: raw),
              let compressed = image.jpegData(compressionQuality: 0.72)
        else {
            DispatchQueue.main.async { self.completionHandler?(nil) }
            return
        }
        DispatchQueue.main.async { self.completionHandler?(compressed) }
    }
}

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
