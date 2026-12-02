import SwiftUI

struct RootView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var gaze: GazeTracker

    private var p: SpeakPalette { vm.palette }

    var body: some View {
        ZStack {
            p.bg.ignoresSafeArea()

            VStack(spacing: 12) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 6)

                if let spoken = vm.spokenText, !hideSpokenStage {
                    spokenStageCard(spoken)
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Full-height footerless content area
                Group {
                    switch vm.route {
                    case .home:
                        HomeView()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    case .listen:
                        ListenView()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    case .topics:
                        TopicsView()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    case .topicDetail(let topic):
                        TopicDetailView(topic: topic)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    case .explore:
                        ExploreView()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    case .type(let purpose):
                        GazeKeyboardView(purpose: purpose)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.bottom, 10)
            .onPreferenceChange(GazeTargetPreferenceKey.self) { items in
                gaze.updateTargets(items)
            }
            .onChange(of: vm.route) { _, _ in
                gaze.parkAfterNavigation()
            }
            .onChange(of: vm.audio.isSpeaking) { _, speaking in
                gaze.isPausedForSpeech = speaking
            }
            .onAppear {
                gaze.parkPoint = CGPoint(x: UIScreen.main.bounds.midX, y: 78)
            }

            if gaze.isEnabled && gaze.showGazeIndicator && gaze.faceDetected && !vm.showCalibrationOverlay && !gaze.isParked {
                ZStack(alignment: .topLeading) {
                    Color.clear
                    Circle()
                        .fill(p.accent.opacity(0.22))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(p.accent.opacity(0.78), lineWidth: 2))
                        .position(gaze.gazePoint)
                        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: gaze.gazePoint)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(40)
            }

            if vm.showCalibrationOverlay {
                GazeCalibrationOverlay(palette: p) {
                    vm.showCalibrationOverlay = false
                }
                .transition(.opacity)
                .zIndex(50)
            }
        }
        .preferredColorScheme(vm.appearance == .light ? .light : .dark)
        .sheet(isPresented: $vm.showCaregiverSheet) {
            CaregiverSheetView()
                .environmentObject(vm)
                .environmentObject(gaze)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var hideSpokenStage: Bool {
        switch vm.route {
        case .type, .explore:
            return true
        default:
            return false
        }
    }

    // MARK: - Quiet Top Header (Help replaces Speak logo on Home)

    private var topBar: some View {
        HStack(spacing: 10) {
            if vm.route == .home {
                helpPillButton(targetId: "home-help-left")
            } else {
                let backTitle: String = {
                    switch vm.route {
                    case .topicDetail:
                        return "Speak"
                    case .type(let purpose):
                        switch purpose {
                        case .speak(let fromListen):
                            return fromListen ? "Listen" : "Speak"
                        case .exploreGemini, .exploreYouTube:
                            return "Explore"
                        }
                    case .explore:
                        return vm.exploreTab == .gemini ? "Home" : "Explore"
                    default:
                        return "Home"
                    }
                }()

                TactileGazeCard(
                    targetId: "nav-back",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 3.5,
                    action: {
                        switch vm.route {
                        case .topicDetail:
                            vm.openTopics()
                        case .type(let purpose):
                            switch purpose {
                            case .speak(let fromListen):
                                if fromListen { vm.openListen() } else { vm.openTopics() }
                            case .exploreGemini, .exploreYouTube:
                                vm.openExplore()
                            }
                        case .explore:
                            vm.activeYouTubeVideo = nil
                            if vm.exploreTab != .gemini {
                                vm.exploreTab = .gemini   // Watch / Socials -> back to Ask
                            } else {
                                vm.navigateHome()
                            }
                        default:
                            vm.navigateHome()
                        }
                    }
                ) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                        Text(backTitle)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(p.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
                .fixedSize()
            }

            Spacer()

            // Subtle Eye-Gaze toggle icon
            Button {
                if gaze.isEnabled {
                    gaze.stop()
                } else {
                    gaze.start()
                }
            } label: {
                Image(systemName: gaze.isEnabled ? "eye.fill" : "eye")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(gaze.isEnabled ? p.accent : p.muted)
                    .frame(width: 38, height: 38)
                    .background(gaze.isEnabled ? p.accentSoft : p.surface)
                    .clipShape(Circle())
                    .overlay(
                        Circle().strokeBorder(gaze.isEnabled ? p.accent : p.border, lineWidth: 1.2)
                    )
            }
            .accessibilityLabel("Toggle Eye Tracking")

            if vm.route != .home {
                helpPillButton(targetId: "top-help")
            }

            // Quiet Caregiver Lock Icon
            Button {
                vm.showCaregiverSheet = true
            } label: {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.muted)
                    .frame(width: 38, height: 38)
                    .background(p.surface)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(p.border, lineWidth: 1.2))
            }
            .accessibilityLabel("Caregiver Portal")
        }
    }

    private func helpPillButton(targetId: String) -> some View {
        TactileGazeCard(
            targetId: targetId,
            palette: p,
            cornerRadius: 20,
            lipHeight: 3.5,
            isActive: false,
            isUrgent: true,
            dwellTint: p.accent,
            action: { vm.openEmergencyHelp() }
        ) {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                Text("Help")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(p.accent)
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(p.accentSoft)
        }
        .fixedSize()
    }

    // MARK: - Live Spoken Stage Card

    private func spokenStageCard(_ text: String) -> some View {
        let speaking = vm.audio.isSpeaking
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    if speaking {
                        AcousticEqualizerView(color: .white)
                        Text("Speaking")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    } else {
                        Text(gaze.isEnabled && gaze.isParked ? "Last spoken · Look at next option" : "Last spoken")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(gaze.isEnabled && gaze.isParked ? Color(hex: 0x059669) : p.muted)
                    }
                }
                Text(text)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(speaking ? .white : p.text)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                vm.speak(text, rank: 1)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(speaking ? .white : p.text)
                    .frame(width: 38, height: 38)
                    .background(speaking ? Color.white.opacity(0.2) : p.surfaceSoft)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(speaking ? p.accent : p.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(speaking ? p.accent : p.border, lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(vm.appearance == .light ? 0.05 : 0.25), radius: 12, y: 4)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: speaking)
    }
}

// MARK: - Hands-Free 4-Corner Auto-Calibration Overlay

struct GazeCalibrationOverlay: View {
    let palette: SpeakPalette
    let onDismiss: () -> Void

    @EnvironmentObject private var gaze: GazeTracker

    // 4 normalized screen positions: TL, TR, BR, BL
    private let points: [(label: String, nx: CGFloat, ny: CGFloat)] = [
        ("Top-Left", 0.14, 0.16),
        ("Top-Right", 0.86, 0.16),
        ("Bottom-Right", 0.86, 0.84),
        ("Bottom-Left", 0.14, 0.84),
    ]

    @State private var isRunning: Bool = false
    @State private var stepIndex: Int = 0
    @State private var ringProgress: CGFloat = 0
    @State private var captured: [(Float, Float)] = []

    var body: some View {
        GeometryReader { geo in
            ZStack {
                palette.bg.opacity(0.97).ignoresSafeArea()

                // Active pulsing calibration target dot (hands-free auto capture!)
                if isRunning && stepIndex < points.count {
                    let pt = points[stepIndex]
                    ZStack {
                        Circle()
                            .stroke(palette.border, lineWidth: 5)
                            .frame(width: 58, height: 58)
                        Circle()
                            .trim(from: 0, to: ringProgress)
                            .stroke(palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .frame(width: 58, height: 58)
                            .rotationEffect(.degrees(-90))
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 24, height: 24)
                    }
                    .position(x: geo.size.width * pt.nx, y: geo.size.height * pt.ny)
                    .animation(.spring(response: 0.45, dampingFraction: 0.78), value: stepIndex)
                }

                // Center instructions & live sensor feedback
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(gaze.faceDetected ? Color(hex: 0x10B981) : palette.accent)
                            .frame(width: 8, height: 8)
                        Text(gaze.faceDetected ? "Face Tracked" : "Position face in front of phone")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.muted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(palette.surfaceSoft, in: Capsule())

                    if !isRunning {
                        Text("Hands-Free Calibration")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.text)

                        Text("Prop the phone steady, pick your mode, tap Start, then simply follow the coral dot with your eyes — no tapping needed.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        Picker("Mode", selection: $gaze.trackingMode) {
                            ForEach(GazeTrackingMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 42)
                        .padding(.top, 4)

                        Text(gaze.trackingMode == .headPointer
                             ? "Head Precision works 100% smoothly even with glasses."
                             : "Eye + Head combines eye gaze and gentle head movement.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)

                        HStack(spacing: 12) {
                            Button("Cancel") { onDismiss() }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.muted)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 13)
                                .background(palette.surfaceSoft)
                                .clipShape(Capsule())

                            Button("Start (7 sec)") {
                                startAutoCalibration()
                            }
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 13)
                            .background(gaze.faceDetected ? palette.accent : palette.muted)
                            .clipShape(Capsule())
                            .disabled(!gaze.faceDetected)
                        }
                        .padding(.top, 6)
                    } else if stepIndex < points.count {
                        Text("Look at \(points[stepIndex].label)")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.text)
                        Text("Point \(stepIndex + 1) of 4 · Keep eyes on the coral dot")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.muted)
                        Text(String(format: "Sensor: x %.2f · y %.2f", gaze.rawX, gaze.rawY))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.muted.opacity(0.75))
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if !gaze.isEnabled { gaze.start() }
        }
    }

    private func startAutoCalibration() {
        captured = []
        stepIndex = 0
        ringProgress = 0
        isRunning = true

        Task { @MainActor in
            for idx in 0..<points.count {
                stepIndex = idx
                ringProgress = 0
                // Wait 0.45s for eyes to move to the new corner before sampling
                try? await Task.sleep(nanoseconds: 450_000_000)
                gaze.beginSampleWindow()

                // Smoothly fill progress ring while collecting ~30 clean frames over 1.2s
                let ticks = 24
                for t in 1...ticks {
                    ringProgress = CGFloat(t) / CGFloat(ticks)
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }

                let mean = gaze.captureTrimmedMean()
                captured.append(mean)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }

            if captured.count == 4 {
                gaze.applyFourCornerCalibration(
                    topLeft: captured[0],
                    topRight: captured[1],
                    bottomRight: captured[2],
                    bottomLeft: captured[3]
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            isRunning = false
            onDismiss()
        }
    }
}
