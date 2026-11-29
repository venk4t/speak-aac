import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var vm: AppViewModel

    private var p: SpeakPalette { vm.palette }

    private var timeBasedGreeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12:
            return "Good morning, Venkat"
        case 12..<17:
            return "Good afternoon, Venkat"
        default:
            return "Good evening, Venkat"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(timeBasedGreeting)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .tracking(-0.6)
                .foregroundStyle(p.text)
                .padding(.horizontal, 20)
                .padding(.top, 4)

            VStack(spacing: 14) {
                heroCard(
                    id: "home-listen",
                    title: "Listen",
                    subtitle: "Reply to someone speaking right now",
                    symbol: "mic.fill",
                    tint: Color(hex: 0xE84C64),
                    iconBg: vm.appearance == .light ? Color(hex: 0xFFF0F2) : Color(hex: 0xF05A71).opacity(0.18),
                    action: { vm.openListen() }
                )

                heroCard(
                    id: "home-speak",
                    title: "Speak",
                    subtitle: "Everyday needs or type with your eyes",
                    symbol: "bubble.left.and.text.bubble.right.fill",
                    tint: Color(hex: 0x4F46E5),
                    iconBg: vm.appearance == .light ? Color(hex: 0xEEF2FF) : Color(hex: 0x6366F1).opacity(0.2),
                    action: { vm.openTopics() }
                )

                if vm.isOnlineMode {
                    heroCard(
                        id: "home-explore",
                        title: "Explore",
                        subtitle: "Ask Gemini or watch YouTube hands-free",
                        symbol: "safari.fill",
                        tint: Color(hex: 0x059669),
                        iconBg: vm.appearance == .light ? Color(hex: 0xECFDF5) : Color(hex: 0x10B981).opacity(0.18),
                        action: { vm.openExplore() }
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
    }

    private func heroCard(
        id: String,
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        iconBg: Color,
        action: @escaping () -> Void
    ) -> some View {
        TactileGazeCard(
            targetId: id,
            palette: p,
            cornerRadius: 28,
            lipHeight: 5,
            dwellTint: tint,
            action: action
        ) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(iconBg)
                        .frame(width: 66, height: 66)
                    Image(systemName: symbol)
                        .font(.system(size: 27, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .tracking(-0.4)
                        .foregroundStyle(p.text)
                    Text(subtitle)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(p.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(p.muted)
                    .frame(width: 34, height: 34)
                    .background(p.surfaceSoft)
                    .clipShape(Circle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }
}
