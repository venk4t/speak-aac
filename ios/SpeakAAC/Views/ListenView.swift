import SwiftUI

struct ListenView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var gaze: GazeTracker

    private var p: SpeakPalette { vm.palette }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        VStack(spacing: 14) {
            // Sleek Airbnb Floating Listening Pill — auto-stops at natural end of sentence!
            floatingListenPill
                .padding(.horizontal, 16)

            if let status = vm.listenStatus {
                Text(status)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(p.accent)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Clean State Machine:
            // 1. Listening live (no bubbles yet — focus on incoming speech)
            // 2. Generating replies (same elegant loading card as ExploreView!)
            // 3. Ready (8 fresh tailored bubbles + Different replies + Keyboard)
            // 4. Idle before first transcription (calm empty state + Keyboard)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    if vm.isLoadingPhrases {
                        loadingCard
                            .padding(.horizontal, 16)
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    } else if vm.audio.isRecording {
                        listeningWaitingCard
                            .padding(.horizontal, 16)
                            .transition(.opacity)
                    } else if !vm.phrases.isEmpty {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(Array(vm.phrases.prefix(8).enumerated()), id: \.offset) { idx, phrase in
                                PhraseBubbleTile(
                                    targetId: "listen-phrase-\(idx)",
                                    text: phrase,
                                    rank: idx + 1,
                                    intentColor: intentDotColor(for: idx),
                                    palette: p,
                                    isSpeakingThis: vm.spokenText == phrase && vm.audio.isSpeaking
                                ) {
                                    vm.speak(phrase, rank: idx + 1)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))

                        VStack(spacing: 10) {
                            TactileGazeCard(
                                targetId: "listen-refresh",
                                palette: p,
                                cornerRadius: 22,
                                lipHeight: 3.5,
                                action: {
                                    Task { await vm.refreshRespondPhrases(regenerated: true) }
                                }
                            ) {
                                HStack(spacing: 7) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 13, weight: .bold))
                                    Text("Different replies")
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                }
                                .foregroundStyle(p.muted)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                            }
                            .fixedSize()

                            keyboardPillButton
                        }
                        .padding(.top, 8)
                        .padding(.bottom, 18)
                    } else {
                        idlePromptCard
                            .padding(.horizontal, 16)

                        keyboardPillButton
                            .padding(.top, 6)
                            .padding(.bottom, 18)
                    }
                }
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: vm.isLoadingPhrases)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: vm.phrases.count)
            }
        }
    }

    // MARK: - Elegant Loading & Calm Listening States (Matches ExploreView)

    private var loadingCard: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(p.accent)
                .scaleEffect(1.1)
            Text("Preparing replies…")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(p.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
    }

    private var listeningWaitingCard: some View {
        VStack(spacing: 14) {
            AcousticEqualizerView(color: p.accent)
            Text("Listening to your partner…")
                .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                .foregroundStyle(p.text)
            Text("Replies will appear automatically once they finish speaking.")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
    }

    private var idlePromptCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(p.accent.opacity(0.85))
            Text("Ready to listen")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(p.text)
            Text("Look at or tap the bar above when someone speaks — replies appear automatically when they pause.")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
    }

    private var keyboardPillButton: some View {
        TactileGazeCard(
            targetId: "listen-keyboard",
            palette: p,
            cornerRadius: 22,
            lipHeight: 3.5,
            dwellTint: p.accent,
            action: {
                vm.openKeyboard(purpose: .speak(fromListen: true))
            }
        ) {
            HStack(spacing: 8) {
                Image(systemName: "keyboard.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.accent)
                Text("Keyboard")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.text)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 12)
        }
        .fixedSize()
    }

    // MARK: - Sleek Full-Pill Clickable/Gazeable Listening Bar

    private var statusHeaderText: String {
        if vm.audio.isRecording {
            return "Listening…"
        }
        if gaze.isEnabled && gaze.isParked {
            return vm.audio.isSpeaking ? "Speaking…" : "Look at next option"
        }
        return vm.partnerText.isEmpty ? "Tap or look to listen" : "Partner just said"
    }

    private var statusHeaderColor: Color {
        if vm.audio.isRecording { return p.accent }
        if gaze.isEnabled && gaze.isParked && !vm.audio.isSpeaking { return Color(hex: 0x059669) }
        return p.muted
    }

    private var floatingListenPill: some View {
        let listening = vm.audio.isRecording
        let displayQuote: String = {
            let trimmed = vm.partnerText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return listening ? "Speak now…" : "Listen to someone speaking"
            }
            return "“\(trimmed)”"
        }()

        return TactileGazeCard(
            targetId: "listen-mic-pill",
            palette: p,
            cornerRadius: 24,
            lipHeight: 4,
            isActive: listening,
            isUrgent: listening,
            dwellTint: p.accent,
            action: {
                vm.togglePartnerRecording()
            }
        ) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusHeaderText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(statusHeaderColor)

                    Text(displayQuote)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(vm.partnerText.isEmpty ? p.muted : p.text)
                        .lineLimit(3)
                        .animation(.easeOut(duration: 0.12), value: vm.partnerText)
                }

                Spacer(minLength: 4)

                ZStack {
                    if listening {
                        AcousticEqualizerView(color: .white)
                    } else if vm.isLoadingPhrases {
                        ProgressView().tint(p.accent).scaleEffect(0.85)
                    } else {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(p.text)
                    }
                }
                .frame(width: 48, height: 48)
                .background(listening ? p.accent : p.surfaceSoft)
                .clipShape(Circle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func intentDotColor(for index: Int) -> Color {
        let palette: [Color] = [
            Color(hex: 0x6366F1),
            Color(hex: 0x6366F1),
            Color(hex: 0xE84C64),
            Color(hex: 0xF59E0B),
            Color(hex: 0x0EA5E9),
            Color(hex: 0x6366F1),
            Color(hex: 0x10B981),
            Color(hex: 0x10B981),
        ]
        return palette[index % palette.count]
    }
}

// MARK: - Reusable 8-Phrase Tactile Tile

struct PhraseBubbleTile: View {
    let targetId: String
    let text: String
    let rank: Int
    var intentColor: Color? = nil
    let palette: SpeakPalette
    let isSpeakingThis: Bool
    let onTap: () -> Void

    var body: some View {
        TactileGazeCard(
            targetId: targetId,
            palette: palette,
            cornerRadius: 24,
            lipHeight: 4.5,
            isActive: isSpeakingThis,
            action: onTap
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(text)
                    .font(.system(size: 16.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.text)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                if let dotColor = intentColor {
                    HStack {
                        Spacer()
                        Circle()
                            .fill(dotColor.opacity(0.85))
                            .frame(width: 7, height: 7)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        }
    }
}
