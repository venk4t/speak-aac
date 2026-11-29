import SwiftUI
import WebKit

enum ExploreTab: String, CaseIterable {
    case gemini = "Gemini"
    case youtube = "YouTube"
}

/// Editorial Explore Hub:
/// - Top tactile Gemini | YouTube switcher
/// - Keys-only Eye-Gaze Keyboard integration
/// - Gemini Editorial reading view with hands-free gaze Up/Down scroll controls
/// - YouTube 4-card results + embedded player with working gaze Play/Pause & Next controls
struct ExploreView: View {
    @EnvironmentObject private var vm: AppViewModel

    // Gemini hands-free scroll anchor index (0 = top, 1 = takeaways/actions, 2 = follow-ups)
    @State private var geminiScrollStep: Int = 0

    // YouTube live playback toggle state (drives YouTube IFrame JS API pauseVideo/playVideo)
    @State private var isYouTubePlaying: Bool = true
    @State private var ytCommandCounter: Int = 0

    private var p: SpeakPalette { vm.palette }

    private let geminiStarters: [(title: String, prompt: String, symbol: String, tint: UInt32, bg: UInt32)] = [
        ("Science & Space", "Tell me one fascinating recent discovery in space or science.", "sparkles", 0x4F46E5, 0xEEF2FF),
        ("World Briefing", "Give me a calm, thoughtful 3-point overview of what matters in tech and science today.", "globe.europe.africa.fill", 0x0369A1, 0xE0F2FE),
        ("Short Story", "Tell me a warm, vivid 4-sentence story set in a quiet coastal town.", "book.closed.fill", 0xB45309, 0xFEF3C7),
        ("Explain Simply", "Explain how quantum computers work in a way that feels intuitive.", "lightbulb.fill", 0x047857, 0xD1FAE5),
    ]

    private let youtubeStarters: [(title: String, query: String, symbol: String, tint: UInt32, bg: UInt32)] = [
        ("Relaxing Jazz", "relaxing jazz piano music", "music.note", 0xB45309, 0xFEF3C7),
        ("Nature 4K", "relaxing nature 4k documentary", "leaf.fill", 0x047857, 0xD1FAE5),
        ("Stand-Up Comedy", "clean stand up comedy clips", "face.smiling.fill", 0xE11D48, 0xFFE4E6),
        ("Space & Cosmos", "james webb space telescope documentary", "sparkles", 0x4F46E5, 0xEEF2FF),
    ]

    private let twoColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        VStack(spacing: 14) {
            // 1. Sleek Top Tactile Toggle: Gemini | YouTube
            topModeToggle
                .padding(.horizontal, 16)

            // 2. Floating Airbnb-Style Query / Search Pill -> Opens Keys-Only Keyboard
            if vm.activeYouTubeVideo == nil {
                floatingSearchBar
                    .padding(.horizontal, 16)
            }

            // 3. Active Tab Content
            if vm.exploreTab == .gemini {
                geminiContent
            } else {
                youtubeContent
            }
        }
        .onChange(of: vm.activeYouTubeVideo?.video_id) { _, _ in
            isYouTubePlaying = true
            ytCommandCounter += 1
        }
        .onChange(of: vm.exploreGeminiAnswer?.title) { _, _ in
            geminiScrollStep = 0
        }
    }

    // MARK: - Top Gemini | YouTube Switcher

    private var topModeToggle: some View {
        HStack(spacing: 10) {
            segmentPill(
                tab: .gemini,
                title: "Gemini",
                symbol: "sparkles",
                tint: Color(hex: 0x4F46E5)
            )
            segmentPill(
                tab: .youtube,
                title: "YouTube",
                symbol: "play.rectangle.fill",
                tint: Color(hex: 0xE11D48)
            )
        }
    }

    private func segmentPill(tab: ExploreTab, title: String, symbol: String, tint: Color) -> some View {
        let selected = vm.exploreTab == tab
        return TactileGazeCard(
            targetId: "explore-tab-\(tab.rawValue)",
            palette: p,
            cornerRadius: 20,
            lipHeight: 4,
            isActive: selected,
            dwellTint: tint,
            action: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    vm.exploreTab = tab
                    if tab == .gemini {
                        vm.activeYouTubeVideo = nil
                    }
                }
            }
        ) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(selected ? tint : p.muted)
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? p.text : p.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
        }
    }

    // MARK: - Airbnb Floating Search / Question Trigger Bar

    private var floatingSearchBar: some View {
        let isGemini = vm.exploreTab == .gemini
        let tint = isGemini ? Color(hex: 0x4F46E5) : Color(hex: 0xE11D48)
        let currentQuery = isGemini ? vm.exploreGeminiQuery : vm.exploreYouTubeQuery
        let placeholder = isGemini ? "Ask Gemini anything…" : "Search YouTube videos…"

        return TactileGazeCard(
            targetId: "explore-open-keyboard",
            palette: p,
            cornerRadius: 22,
            lipHeight: 4,
            dwellTint: tint,
            action: {
                vm.openKeyboard(purpose: isGemini ? .exploreGemini : .exploreYouTube)
            }
        ) {
            HStack(spacing: 12) {
                Image(systemName: isGemini ? "sparkles" : "magnifyingglass")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(currentQuery.isEmpty ? placeholder : currentQuery)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(currentQuery.isEmpty ? p.muted : p.text)
                        .lineLimit(1)
                    Text("Look or tap to open keyboard")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(p.muted.opacity(0.8))
                }

                Spacer(minLength: 4)

                Image(systemName: "keyboard.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(p.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Gemini Editorial Experience + Hands-Free Gaze Up/Down Scroll Controls

    private var geminiContent: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 10) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        if vm.isLoadingExplore {
                            VStack(spacing: 14) {
                                ProgressView()
                                    .tint(Color(hex: 0x4F46E5))
                                    .scaleEffect(1.1)
                                Text("Thinking with Gemini…")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(p.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                            .background(p.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
                        } else if let answer = vm.exploreGeminiAnswer {
                            editorialAnswerCard(answer)
                                .id("gem-anchor-0")
                            followUpSection(answer.follow_ups)
                                .id("gem-anchor-2")
                        } else {
                            Text("Or start with a topic")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(p.muted)
                                .padding(.horizontal, 4)

                            LazyVGrid(columns: twoColumns, spacing: 14) {
                                ForEach(Array(geminiStarters.enumerated()), id: \.offset) { idx, item in
                                    TactileGazeCard(
                                        targetId: "gem-starter-\(idx)",
                                        palette: p,
                                        cornerRadius: 24,
                                        lipHeight: 4.5,
                                        dwellTint: Color(hex: item.tint),
                                        action: { vm.submitExploreGemini(item.prompt) }
                                    ) {
                                        VStack(alignment: .leading, spacing: 14) {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .fill(vm.appearance == .light ? Color(hex: item.bg) : Color(hex: item.tint).opacity(0.2))
                                                    .frame(width: 46, height: 46)
                                                Image(systemName: item.symbol)
                                                    .font(.system(size: 20, weight: .semibold))
                                                    .foregroundStyle(Color(hex: item.tint))
                                            }
                                            Text(item.title)
                                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                                .foregroundStyle(p.text)
                                                .lineLimit(2)
                                        }
                                        .padding(16)
                                        .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
                                    }
                                }
                            }
                        }

                        if let err = vm.exploreError {
                            Text(err)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(p.accent)
                                .padding(.horizontal, 6)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }

                // Pinned Gaze-Friendly Scroll Up / Down Bar when reading a Gemini answer
                if vm.exploreGeminiAnswer != nil && !vm.isLoadingExplore {
                    HStack(spacing: 12) {
                        TactileGazeCard(
                            targetId: "explore-scroll-up",
                            palette: p,
                            cornerRadius: 18,
                            lipHeight: 3.5,
                            dwellTint: Color(hex: 0x4F46E5),
                            action: {
                                geminiScrollStep = max(0, geminiScrollStep - 1)
                                scrollToAnchor(proxy: proxy, step: geminiScrollStep)
                            }
                        ) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 14, weight: .bold))
                                Text("Scroll Up")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(geminiScrollStep == 0 ? p.muted.opacity(0.5) : p.text)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }

                        TactileGazeCard(
                            targetId: "explore-scroll-down",
                            palette: p,
                            cornerRadius: 18,
                            lipHeight: 3.5,
                            dwellTint: Color(hex: 0x4F46E5),
                            action: {
                                geminiScrollStep = min(2, geminiScrollStep + 1)
                                scrollToAnchor(proxy: proxy, step: geminiScrollStep)
                            }
                        ) {
                            HStack(spacing: 6) {
                                Text("Scroll Down")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 14, weight: .bold))
                            }
                            .foregroundStyle(geminiScrollStep == 2 ? p.muted.opacity(0.5) : p.text)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                }
            }
        }
    }

    private func scrollToAnchor(proxy: ScrollViewProxy, step: Int) {
        let targetId: String
        let anchor: UnitPoint
        switch step {
        case 0:
            targetId = "gem-anchor-0"
            anchor = .top
        case 1:
            targetId = "gem-anchor-1"
            anchor = .center
        default:
            targetId = "gem-anchor-2"
            anchor = .bottom
        }
        withAnimation(.easeInOut(duration: 0.42)) {
            proxy.scrollTo(targetId, anchor: anchor)
        }
    }

    private func editorialAnswerCard(_ answer: ExploreGeminiAPIResponse) -> some View {
        let indigo = Color(hex: 0x4F46E5)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("GEMINI")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.3)
                }
                .foregroundStyle(indigo)
                Spacer()
            }

            Text(answer.title)
                .font(.system(size: 24, weight: .bold, design: .serif))
                .foregroundStyle(p.text)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(answer.summary)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(p.text.opacity(0.92))
                .lineSpacing(6.5)
                .fixedSize(horizontal: false, vertical: true)

            if !answer.key_points.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(answer.key_points, id: \.self) { point in
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(indigo.opacity(0.55))
                                .frame(width: 3, height: 18)
                                .padding(.top, 2)
                            Text(point)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(p.muted)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 2)
                .id("gem-anchor-1")
            }

            Divider().overlay(p.border)

            HStack(spacing: 10) {
                TactileGazeCard(
                    targetId: "explore-read-aloud",
                    palette: p,
                    cornerRadius: 18,
                    lipHeight: 3.5,
                    isActive: vm.audio.isSpeaking,
                    dwellTint: indigo,
                    action: {
                        if vm.audio.isSpeaking {
                            vm.audio.stopSpeaking()
                        } else {
                            vm.readAloudText("\(answer.title). \(answer.summary)")
                        }
                    }
                ) {
                    HStack(spacing: 8) {
                        if vm.audio.isSpeaking {
                            AcousticEqualizerView(color: indigo)
                            Text("Stop")
                        } else {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 14, weight: .bold))
                            Text("Read Aloud")
                        }
                    }
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(indigo)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(indigo.opacity(0.10))
                }
                .fixedSize()

                Spacer()

                TactileGazeCard(
                    targetId: "explore-new-q",
                    palette: p,
                    cornerRadius: 18,
                    lipHeight: 3.5,
                    action: {
                        vm.openKeyboard(purpose: .exploreGemini)
                    }
                ) {
                    Text("Ask new")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                }
                .fixedSize()
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.surface)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(p.border, lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(vm.appearance == .light ? 0.05 : 0.28), radius: 16, y: 6)
    }

    private func followUpSection(_ followUps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keep exploring")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(p.muted)
                .padding(.horizontal, 4)

            ForEach(Array(followUps.prefix(3).enumerated()), id: \.offset) { idx, q in
                TactileGazeCard(
                    targetId: "explore-followup-\(idx)",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 3.5,
                    dwellTint: Color(hex: 0x4F46E5),
                    action: {
                        vm.submitExploreGemini(q, priorContext: vm.exploreGeminiAnswer?.summary)
                    }
                ) {
                    HStack {
                        Text(q)
                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.text)
                            .lineLimit(2)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(hex: 0x4F46E5))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - YouTube 4-Card Results & Embedded Hands-Free Player (with Gaze Play/Pause!)

    private var youtubeContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let playing = vm.activeYouTubeVideo {
                    embeddedYouTubePlayer(playing)
                } else if vm.isLoadingExplore {
                    VStack(spacing: 14) {
                        ProgressView()
                            .tint(Color(hex: 0xE11D48))
                            .scaleEffect(1.1)
                        Text("Searching YouTube…")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(p.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
                } else if !vm.youtubeResults.isEmpty {
                    ForEach(Array(vm.youtubeResults.prefix(4).enumerated()), id: \.element.video_id) { idx, video in
                        youtubeVideoCard(video, index: idx)
                    }
                } else {
                    Text("Quick picks")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(p.muted)
                        .padding(.horizontal, 4)

                    LazyVGrid(columns: twoColumns, spacing: 14) {
                        ForEach(Array(youtubeStarters.enumerated()), id: \.offset) { idx, item in
                            TactileGazeCard(
                                targetId: "yt-starter-\(idx)",
                                palette: p,
                                cornerRadius: 24,
                                lipHeight: 4.5,
                                dwellTint: Color(hex: item.tint),
                                action: { vm.submitExploreYouTube(item.query) }
                            ) {
                                VStack(alignment: .leading, spacing: 14) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(vm.appearance == .light ? Color(hex: item.bg) : Color(hex: item.tint).opacity(0.2))
                                            .frame(width: 46, height: 46)
                                        Image(systemName: item.symbol)
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(Color(hex: item.tint))
                                    }
                                    Text(item.title)
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .foregroundStyle(p.text)
                                        .lineLimit(2)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 22)
        }
    }

    private func youtubeVideoCard(_ video: YouTubeVideoAPIItem, index: Int) -> some View {
        TactileGazeCard(
            targetId: "yt-card-\(index)",
            palette: p,
            cornerRadius: 22,
            lipHeight: 4.5,
            dwellTint: Color(hex: 0xE11D48),
            action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isYouTubePlaying = true
                    vm.activeYouTubeVideo = video
                }
            }
        ) {
            HStack(spacing: 13) {
                AsyncImage(url: URL(string: video.thumbnail_url)) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Color(hex: 0x26262B)
                            .overlay(
                                Image(systemName: "play.fill")
                                    .foregroundStyle(.white.opacity(0.7))
                            )
                    }
                }
                .frame(width: 118, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Text(video.duration)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                        .padding(5)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(video.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(p.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(video.channel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(p.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        }
    }

    private func embeddedYouTubePlayer(_ video: YouTubeVideoAPIItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            YouTubeEmbedWebView(
                videoId: video.video_id,
                isPlaying: isYouTubePlaying,
                commandNonce: ytCommandCounter
            )
            .frame(height: 224)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(p.border, lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(p.text)
                    .lineLimit(2)
                Text(video.channel)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.muted)
            }
            .padding(.horizontal, 4)

            // Row 1: Giant Gaze-Friendly Pause/Play + Next Video
            HStack(spacing: 12) {
                TactileGazeCard(
                    targetId: "yt-play-pause",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 4.5,
                    isActive: !isYouTubePlaying,
                    dwellTint: isYouTubePlaying ? Color(hex: 0xE11D48) : Color(hex: 0x059669),
                    action: {
                        isYouTubePlaying.toggle()
                        ytCommandCounter += 1
                    }
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: isYouTubePlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text(isYouTubePlaying ? "Pause" : "Play")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(isYouTubePlaying ? Color(hex: 0xE11D48) : Color(hex: 0x059669))
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background((isYouTubePlaying ? Color(hex: 0xE11D48) : Color(hex: 0x059669)).opacity(0.10))
                }

                TactileGazeCard(
                    targetId: "yt-next-video",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 4.5,
                    dwellTint: Color(hex: 0xE11D48),
                    action: {
                        isYouTubePlaying = true
                        vm.playNextYouTubeVideo()
                    }
                ) {
                    HStack(spacing: 6) {
                        Text("Next")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(p.text)
                    .frame(maxWidth: .infinity, minHeight: 62)
                }
            }

            // Row 2: Giant Gaze-Friendly Results + New Search
            HStack(spacing: 12) {
                TactileGazeCard(
                    targetId: "yt-back-results",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 4,
                    action: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            vm.activeYouTubeVideo = nil
                        }
                    }
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                        Text("Results")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(p.text)
                    .frame(maxWidth: .infinity, minHeight: 54)
                }

                TactileGazeCard(
                    targetId: "yt-new-search",
                    palette: p,
                    cornerRadius: 20,
                    lipHeight: 4,
                    action: {
                        vm.activeYouTubeVideo = nil
                        vm.openKeyboard(purpose: .exploreYouTube)
                    }
                ) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                        Text("Search")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity, minHeight: 54)
                }
            }
        }
    }
}

// MARK: - In-App Inline YouTube WKWebView Player with JS API Play/Pause Control

struct YouTubeEmbedWebView: UIViewRepresentable {
    let videoId: String
    let isPlaying: Bool
    let commandNonce: Int

    final class Coordinator {
        var loadedVideoId: String = ""
        var lastNonce: Int = -1
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedVideoId != videoId {
            context.coordinator.loadedVideoId = videoId
            context.coordinator.lastNonce = commandNonce
            let safeId = videoId.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
            let html = """
            <!DOCTYPE html>
            <html>
            <head>
              <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
              <style>
                html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
                iframe { width: 100%; height: 100%; border: 0; }
              </style>
            </head>
            <body>
              <iframe id="ytplayer"
                src="https://www.youtube-nocookie.com/embed/\(safeId)?enablejsapi=1&playsinline=1&autoplay=1&rel=0&origin=https://www.youtube-nocookie.com"
                allow="autoplay; encrypted-media; picture-in-picture"
                allowfullscreen>
              </iframe>
              <script>
                function sendYT(func) {
                  var f = document.getElementById('ytplayer');
                  if (f && f.contentWindow) {
                    f.contentWindow.postMessage(JSON.stringify({ event: 'command', func: func, args: '' }), '*');
                  }
                }
              </script>
            </body>
            </html>
            """
            webView.loadHTMLString(html, baseURL: URL(string: "https://www.youtube-nocookie.com"))
            return
        }

        if context.coordinator.lastNonce != commandNonce {
            context.coordinator.lastNonce = commandNonce
            let js = isPlaying ? "sendYT('playVideo');" : "sendYT('pauseVideo');"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
