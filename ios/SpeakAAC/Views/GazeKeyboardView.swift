import SwiftUI

enum KeyboardPurpose: Equatable {
    case speak(fromListen: Bool)
    case exploreGemini
    case exploreYouTube
}

/// Clean Keys-Only Eye-Gaze Keyboard with iPhone-style UITextChecker Autocorrect & Next-Word Prediction.
///
/// Reused across Speak -> Type, Listen -> Keyboard, Explore -> Ask Gemini, and Explore -> YouTube.
struct GazeKeyboardView: View {
    let purpose: KeyboardPurpose

    @EnvironmentObject private var vm: AppViewModel

    @State private var composedText: String = ""
    @State private var activePrefix: String = ""
    @State private var suggestions: [String] = ["I", "Please", "Could"]
    @State private var showSymbols: Bool = false
    @State private var trainingFeedback: String? = nil

    private var p: SpeakPalette { vm.palette }
    private let decoder = SwipeWordDecoder.shared

    private let letterRows: [[String]] = [
        ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
        ["A", "S", "D", "F", "G", "H", "J", "K", "L"],
        ["Z", "X", "C", "V", "B", "N", "M"],
    ]

    private let symbolRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        [".", ",", "?", "!", "'", "-", ":", ";", "/"],
        ["@", "#", "&", "(", ")", "+", "="],
    ]

    private var fullDisplayText: String {
        composedText + activePrefix
    }

    private var previousWord: String? {
        composedText
            .split(whereSeparator: { $0.isWhitespace })
            .last
            .map(String.init)
    }

    private var headerLabel: String {
        switch purpose {
        case .speak:
            return fullDisplayText.trimmingCharacters(in: .whitespaces).isEmpty ? "Type a message" : "Ready to speak"
        case .exploreGemini:
            return "Ask Gemini"
        case .exploreYouTube:
            return "Search YouTube"
        }
    }

    private var placeholderText: String {
        switch purpose {
        case .speak: return "Tap or look at keys to type…"
        case .exploreGemini: return "What would you like to know?"
        case .exploreYouTube: return "What would you like to watch?"
        }
    }

    private var primaryTint: Color {
        switch purpose {
        case .speak: return p.accent
        case .exploreGemini: return Color(hex: 0x4F46E5)
        case .exploreYouTube: return Color(hex: 0xE11D48)
        }
    }

    private var primarySymbol: String {
        switch purpose {
        case .speak: return "play.fill"
        case .exploreGemini: return "sparkles"
        case .exploreYouTube: return "magnifyingglass"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            // 1. Composed Sentence / Query Card + Action Button (Play / Ask / Search)
            composerBar
                .padding(.horizontal, 16)

            if let fb = trainingFeedback {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .bold))
                    Text(fb)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Color(hex: 0x059669))
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }

            // 2. iPhone-Style 3-Slot QuickType Autocorrect & Next-Word Strip
            suggestionStrip
                .padding(.horizontal, 16)

            Spacer(minLength: 4)

            // 3. Clean A-Z Tactile Keys-Only Keyboard (Generous Gaze Targets)
            keyboardGrid
                .padding(.horizontal, 8)

            // 4. Minimal Utility Row: [123] [Space] [⌫] [Clear]
            bottomActionRow
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .onAppear {
            seedInitialSuggestions()
        }
    }

    // MARK: - 1. Composer Card + Primary Action

    private var composerBar: some View {
        let speaking = vm.audio.isSpeaking && {
            if case .speak = purpose { return true }
            return false
        }()
        let hasText = !fullDisplayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(headerLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primaryTint)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        if fullDisplayText.isEmpty {
                            Text(placeholderText)
                                .font(.system(size: 19, weight: .medium, design: .rounded))
                                .foregroundStyle(p.muted.opacity(0.6))
                        } else {
                            Text(composedText)
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(p.text)
                            Text(activePrefix)
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(primaryTint)
                                .underline(!activePrefix.isEmpty)
                        }
                    }
                }
            }
            .padding(.leading, 4)

            Spacer(minLength: 4)

            TactileGazeCard(
                targetId: "kb-submit",
                palette: p,
                cornerRadius: 20,
                lipHeight: 4.5,
                isActive: speaking,
                isUrgent: true,
                dwellTint: primaryTint,
                action: { handlePrimaryAction() }
            ) {
                ZStack {
                    if speaking {
                        AcousticEqualizerView(color: .white)
                    } else {
                        Image(systemName: primarySymbol)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: primarySymbol == "play.fill" ? 1.5 : 0)
                    }
                }
                .frame(width: 60, height: 60)
                .background(hasText ? primaryTint : p.muted.opacity(0.4))
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(p.surface)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(p.border, lineWidth: 1.3)
        )
        .shadow(color: Color.black.opacity(vm.appearance == .light ? 0.05 : 0.25), radius: 12, y: 4)
    }

    // MARK: - 2. 3-Slot QuickType Autocorrect Strip

    private var suggestionStrip: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { idx in
                let word = idx < suggestions.count ? suggestions[idx] : ""
                let isPrimary = idx == 0 && !word.isEmpty && !activePrefix.isEmpty

                TactileGazeCard(
                    targetId: "kb-sug-\(idx)",
                    palette: p,
                    cornerRadius: 16,
                    lipHeight: 3.5,
                    isActive: isPrimary,
                    dwellTint: primaryTint,
                    action: {
                        if !word.isEmpty {
                            commitWord(word)
                        }
                    }
                ) {
                    Text(word.isEmpty ? "—" : word)
                        .font(.system(size: 16, weight: isPrimary ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(isPrimary ? primaryTint : p.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
            }
        }
    }

    // MARK: - 3. Clean Keys-Only Tactile Grid

    private var keyboardGrid: some View {
        let rows = showSymbols ? symbolRows : letterRows

        return VStack(spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                HStack(spacing: 5) {
                    if rowIdx == 1 { Spacer(minLength: 10) }
                    if rowIdx == 2 { Spacer(minLength: 22) }

                    ForEach(row, id: \.self) { key in
                        TactileGazeCard(
                            targetId: "kb-key-\(key)",
                            palette: p,
                            cornerRadius: 14,
                            lipHeight: 3.5,
                            dwellTint: primaryTint,
                            action: { insertCharacter(key) }
                        ) {
                            Text(key)
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(p.text)
                                .frame(maxWidth: .infinity, minHeight: 58)
                        }
                    }

                    if rowIdx == 1 { Spacer(minLength: 10) }
                    if rowIdx == 2 { Spacer(minLength: 22) }
                }
            }
        }
    }

    // MARK: - 4. Minimal Bottom Utility Row

    private var bottomActionRow: some View {
        HStack(spacing: 8) {
            TactileGazeCard(
                targetId: "kb-sym",
                palette: p,
                cornerRadius: 16,
                lipHeight: 3.5,
                action: { showSymbols.toggle() }
            ) {
                Text(showSymbols ? "ABC" : "123")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(p.muted)
                    .frame(width: 58, height: 52)
            }
            .fixedSize()

            TactileGazeCard(
                targetId: "kb-space",
                palette: p,
                cornerRadius: 16,
                lipHeight: 3.5,
                action: { commitSpaceWithAutocorrect() }
            ) {
                Text("space")
                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.text)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }

            TactileGazeCard(
                targetId: "kb-delete",
                palette: p,
                cornerRadius: 16,
                lipHeight: 3.5,
                action: { handleBackspace() }
            ) {
                Image(systemName: "delete.left.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(p.text)
                    .frame(width: 62, height: 52)
            }
            .fixedSize()

            TactileGazeCard(
                targetId: "kb-clear",
                palette: p,
                cornerRadius: 16,
                lipHeight: 3.5,
                action: {
                    composedText = ""
                    activePrefix = ""
                    trainingFeedback = nil
                    seedInitialSuggestions()
                }
            ) {
                Text("Clear")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(p.muted)
                    .frame(width: 58, height: 52)
            }
            .fixedSize()
        }
    }

    // MARK: - Input & Autocorrect Logic

    private func seedInitialSuggestions() {
        switch purpose {
        case .speak:
            suggestions = ["I", "Please", "Could"]
        case .exploreGemini:
            suggestions = ["Explain", "What", "Why"]
        case .exploreYouTube:
            suggestions = ["Relaxing", "Comedy", "Nature"]
        }
    }

    private func insertCharacter(_ key: String) {
        trainingFeedback = nil
        let isSentenceStart = composedText.trimmingCharacters(in: .whitespaces).isEmpty && activePrefix.isEmpty
        if showSymbols {
            if !activePrefix.isEmpty {
                commitWord(decoder.autocorrectWord(activePrefix), addTrailingSpace: false)
            }
            composedText += key
            if [".", "!", "?", ","].contains(key) {
                composedText += " "
            }
            refreshSuggestions()
            return
        }

        let char = isSentenceStart ? key.uppercased() : key.lowercased()
        activePrefix += char
        refreshSuggestions()
    }

    private func commitWord(_ word: String, addTrailingSpace: Bool = true) {
        trainingFeedback = nil
        let isStart = composedText.trimmingCharacters(in: .whitespaces).isEmpty
        var formatted = word
        if isStart, let first = formatted.first {
            formatted = first.uppercased() + formatted.dropFirst()
        }
        if !composedText.isEmpty && !composedText.hasSuffix(" ") {
            composedText += " "
        }
        composedText += formatted + (addTrailingSpace ? " " : "")
        activePrefix = ""
        refreshSuggestions()
    }

    private func commitSpaceWithAutocorrect() {
        if !activePrefix.isEmpty {
            let corrected = decoder.autocorrectWord(activePrefix)
            commitWord(corrected)
            return
        }
        if !composedText.isEmpty && !composedText.hasSuffix(" ") {
            composedText += " "
        }
        refreshSuggestions()
    }

    private func handleBackspace() {
        if !activePrefix.isEmpty {
            activePrefix.removeLast()
        } else if !composedText.isEmpty {
            while composedText.hasSuffix(" ") {
                composedText.removeLast()
            }
            if let lastSpace = composedText.lastIndex(of: " ") {
                composedText = String(composedText[...lastSpace])
            } else {
                composedText = ""
            }
        }
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        if !activePrefix.isEmpty {
            suggestions = decoder.suggestionsForTyped(activePrefix, previousWord: previousWord)
        } else if composedText.trimmingCharacters(in: .whitespaces).isEmpty {
            seedInitialSuggestions()
        } else {
            suggestions = decoder.predictNextWords(after: previousWord)
        }
    }

    private func handlePrimaryAction() {
        if !activePrefix.isEmpty {
            let corrected = decoder.autocorrectWord(activePrefix)
            commitWord(corrected, addTrailingSpace: false)
        }
        let query = composedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        switch purpose {
        case .speak:
            vm.speakTypedPhrase(query) { count, promoted in
                if promoted {
                    trainingFeedback = "Added to Venkat's training set (used \(count)×)"
                } else {
                    trainingFeedback = "Saved · joins training set after 2 uses (\(count)/2)"
                }
            }
        case .exploreGemini:
            vm.submitExploreGemini(query)
        case .exploreYouTube:
            vm.submitExploreYouTube(query)
        }
    }
}
