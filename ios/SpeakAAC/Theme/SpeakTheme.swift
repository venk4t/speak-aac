import SwiftUI

enum SpeakAppearance: String, CaseIterable {
    case light
    case dark
}

struct SpeakPalette {
    let bg: Color
    let surface: Color
    let surfaceSoft: Color
    let border: Color
    let lip: Color
    let text: Color
    let muted: Color
    let accent: Color
    let accentSoft: Color
    let accentLip: Color
    let activeBg: Color
    let activeBorder: Color
    let activeLip: Color

    static let light = SpeakPalette(
        bg: Color(hex: 0xFAF9F6),
        surface: Color(hex: 0xFFFFFF),
        surfaceSoft: Color(hex: 0xF3F1EC),
        border: Color(hex: 0xE6E2D8),
        lip: Color(hex: 0xD7D2C6),
        text: Color(hex: 0x222222),
        muted: Color(hex: 0x6E6B65),
        accent: Color(hex: 0xE84C64),
        accentSoft: Color(hex: 0xFFF0F2),
        accentLip: Color(hex: 0xC7334B),
        activeBg: Color(hex: 0xFFF4F6),
        activeBorder: Color(hex: 0xE84C64),
        activeLip: Color(hex: 0xD23A52)
    )

    static let dark = SpeakPalette(
        bg: Color(hex: 0x111113),
        surface: Color(hex: 0x1C1C1F),
        surfaceSoft: Color(hex: 0x252529),
        border: Color(hex: 0x2E2E34),
        lip: Color(hex: 0x09090B),
        text: Color(hex: 0xF5F5F7),
        muted: Color(hex: 0x9A9AA2),
        accent: Color(hex: 0xF05A71),
        accentSoft: Color(hex: 0xF05A71).opacity(0.16),
        accentLip: Color(hex: 0xB83449),
        activeBg: Color(hex: 0x2A1B1F),
        activeBorder: Color(hex: 0xF05A71),
        activeLip: Color(hex: 0xB83449)
    )

    static func forMode(_ mode: SpeakAppearance) -> SpeakPalette {
        mode == .light ? .light : .dark
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Gaze Target Preference Key

struct GazeTargetItem: Equatable {
    let id: String
    let rect: CGRect
}

struct GazeTargetPreferenceKey: PreferenceKey {
    static var defaultValue: [GazeTargetItem] = []

    static func reduce(value: inout [GazeTargetItem], nextValue: () -> [GazeTargetItem]) {
        value.append(contentsOf: nextValue())
    }
}

// MARK: - Tactile Duolingo x Airbnb Card Component

struct TactileGazeCard<Content: View>: View {
    let targetId: String
    let palette: SpeakPalette
    var cornerRadius: CGFloat = 24
    var lipHeight: CGFloat = 4
    var isActive: Bool = false
    var isUrgent: Bool = false
    var dwellTint: Color? = nil
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @EnvironmentObject private var gazeTracker: GazeTracker
    @State private var isPressed: Bool = false

    private var isGazeFocused: Bool {
        gazeTracker.isEnabled && gazeTracker.focusedTargetId == targetId
    }

    private var dwellProgress: CGFloat {
        isGazeFocused ? gazeTracker.dwellProgress : 0
    }

    private var fillColor: Color {
        if isActive { return palette.activeBg }
        return palette.surface
    }

    private var strokeColor: Color {
        if isActive || isGazeFocused { return dwellTint ?? palette.activeBorder }
        if isUrgent { return palette.accent }
        return palette.border
    }

    private var lipColor: Color {
        if isActive || isGazeFocused { return dwellTint ?? palette.activeLip }
        if isUrgent { return palette.accentLip }
        return palette.lip
    }

    var body: some View {
        let depressed = isPressed || dwellProgress > 0.92
        content()
            .background(fillColor)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle()
                        .fill((dwellTint ?? palette.accent).opacity(0.14))
                        .frame(width: geo.size.width * dwellProgress)
                        .animation(.linear(duration: 0.05), value: dwellProgress)
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: isGazeFocused ? 2.2 : 1.5)
            )
            .offset(y: depressed ? lipHeight - 1 : 0)
            .background(
                // Physical 3D bottom lip constrained strictly to the card's own bounds!
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(lipColor)
                    .offset(y: depressed ? 1 : lipHeight)
            )
            .scaleEffect(isGazeFocused && !depressed ? 1.012 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isGazeFocused)
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: depressed)
            .padding(.bottom, lipHeight)
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: GazeTargetPreferenceKey.self,
                    value: [GazeTargetItem(id: targetId, rect: geo.frame(in: .global))]
                )
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            triggerWithHaptic()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .onChange(of: gazeTracker.triggeredTargetId) { _, firedId in
            if firedId == targetId {
                triggerWithHaptic()
                gazeTracker.acknowledgeTrigger()
            }
        }
    }

    private func triggerWithHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        action()
    }
}

// MARK: - Live Acoustic Equalizer Bars

struct AcousticEqualizerView: View {
    let color: Color
    @State private var animate = false

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<4, id: \.self) { idx in
                Capsule()
                    .fill(color)
                    .frame(width: 3, height: animate ? [14, 9, 16, 11][idx] : [5, 13, 6, 14][idx])
                    .animation(
                        .easeInOut(duration: 0.42 + Double(idx) * 0.08)
                            .repeatForever(autoreverses: true),
                        value: animate
                    )
            }
        }
        .frame(height: 16)
        .onAppear { animate = true }
    }
}
