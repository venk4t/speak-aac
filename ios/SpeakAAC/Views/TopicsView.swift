import SwiftUI

struct TopicsView: View {
    @EnvironmentObject private var vm: AppViewModel
    private var p: SpeakPalette { vm.palette }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Speak")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .tracking(-0.5)
                .foregroundStyle(p.text)
                .padding(.horizontal, 20)

            // 4 Spacious Everyday Need Cards (Pain, Bathroom, Medicine, Family)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(TopicCategory.speakTopics) { topic in
                    TactileGazeCard(
                        targetId: "topic-\(topic.id)",
                        palette: p,
                        cornerRadius: 24,
                        lipHeight: 4.5,
                        dwellTint: Color(hex: topic.tintHex),
                        action: { vm.openTopic(topic) }
                    ) {
                        VStack(alignment: .leading, spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        vm.appearance == .light
                                            ? Color(hex: topic.bgHex)
                                            : Color(hex: topic.tintHex).opacity(0.22)
                                    )
                                    .frame(width: 50, height: 50)
                                Image(systemName: topic.sfSymbol)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(Color(hex: topic.tintHex))
                            }

                            Text(topic.title)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(p.text)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                    }
                }
            }
            .padding(.horizontal, 16)

            // Prominent Full-Width "Type" Card below the 4 topics -> Keys-Only Eye-Gaze Keyboard
            TactileGazeCard(
                targetId: "speak-type",
                palette: p,
                cornerRadius: 26,
                lipHeight: 5,
                dwellTint: p.accent,
                action: { vm.openKeyboard(purpose: .speak(fromListen: false)) }
            ) {
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(vm.appearance == .light ? Color(hex: 0xFFF0F2) : p.accentSoft)
                            .frame(width: 60, height: 60)
                        Image(systemName: "keyboard.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(p.accent)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Type")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .tracking(-0.3)
                            .foregroundStyle(p.text)
                        Text("Eye-gaze keyboard with autocorrect")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(p.muted)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(p.muted)
                        .frame(width: 34, height: 34)
                        .background(p.surfaceSoft)
                        .clipShape(Circle())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 0)
        }
    }
}

struct TopicDetailView: View {
    let topic: TopicCategory
    @EnvironmentObject private var vm: AppViewModel
    private var p: SpeakPalette { vm.palette }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            vm.appearance == .light
                                ? Color(hex: topic.bgHex)
                                : Color(hex: topic.tintHex).opacity(0.22)
                        )
                        .frame(width: 34, height: 34)
                    Image(systemName: topic.sfSymbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(hex: topic.tintHex))
                }
                Text(topic.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(p.text)

                Spacer()

                if vm.isLoadingPhrases {
                    ProgressView().scaleEffect(0.85)
                }
            }
            .padding(.horizontal, 20)

            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Array(vm.phrases.prefix(8).enumerated()), id: \.offset) { idx, phrase in
                        PhraseBubbleTile(
                            targetId: "topic-phrase-\(idx)",
                            text: phrase,
                            rank: idx + 1,
                            intentColor: topic.isUrgent ? p.accent : nil,
                            palette: p,
                            isSpeakingThis: vm.spokenText == phrase && vm.audio.isSpeaking
                        ) {
                            vm.speak(phrase, rank: idx + 1)
                        }
                    }
                }
                .padding(.horizontal, 16)

                TactileGazeCard(
                    targetId: "topic-refresh",
                    palette: p,
                    cornerRadius: 22,
                    lipHeight: 3.5,
                    action: {
                        Task { await vm.loadTopicPhrases(topic, regenerated: true) }
                    }
                ) {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .bold))
                        Text("More phrases")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(p.muted)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                }
                .fixedSize()
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
        }
    }
}
