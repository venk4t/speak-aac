import SwiftUI

struct CaregiverSheetView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var gaze: GazeTracker
    @Environment(\.dismiss) private var dismiss

    @State private var otpCode: String = ""
    @State private var showCaregiverInsights: Bool = false
    @State private var showInputSettings: Bool = false
    private var p: SpeakPalette { vm.palette }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Header
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Caregiver Portal")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(p.text)
                        Text("Offline & online mode, care insights & input settings")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(p.muted)
                    }

                    // 1. First Option: Offline Mode / Online Mode Toggle Card
                    connectionModeCard

                    // 2. Caregiver Insights Dropdown (Vonage 2FA -> ClickHouse Care Summary)
                    dropdownCard(
                        title: "Caregiver Insights",
                        subtitle: vm.isOnlineMode
                            ? (vm.caregiverToken == nil ? "SMS 2FA required to view care summary" : "Unlocked · Live care summary")
                            : "Enable Online Mode to view insights",
                        symbol: "heart.text.square.fill",
                        tint: p.accent,
                        badge: vm.caregiverToken != nil ? "Unlocked" : (vm.isOnlineMode ? "2FA" : "Offline"),
                        badgeTint: vm.caregiverToken != nil ? Color(hex: 0x10B981) : p.muted,
                        isExpanded: $showCaregiverInsights
                    ) {
                        if !vm.isOnlineMode {
                            offlineInsightsNotice
                        } else if vm.caregiverToken == nil {
                            vonageAuthContent
                        } else {
                            clickhouseInsightsContent
                        }
                    }

                    // 3. Input Settings Dropdown (renamed from Device & Eye Tracking)
                    dropdownCard(
                        title: "Input Settings",
                        subtitle: "Appearance, gaze tracking, calibration & model",
                        symbol: "eye.circle.fill",
                        tint: Color(hex: 0x4F46E5),
                        badge: gaze.trackingMode.rawValue,
                        badgeTint: Color(hex: 0x4F46E5),
                        isExpanded: $showInputSettings
                    ) {
                        inputSettingsContent
                    }
                }
                .padding(20)
            }
            .background(p.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(p.accent)
                }
            }
        }
    }

    // MARK: - 1. Offline Mode / Online Mode Toggle

    private var connectionModeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill((vm.isOnlineMode ? Color(hex: 0x10B981) : Color(hex: 0x4F46E5)).opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: vm.isOnlineMode ? "wifi" : "iphone.gen3")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(vm.isOnlineMode ? Color(hex: 0x10B981) : Color(hex: 0x4F46E5))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.isOnlineMode ? "Online Mode" : "Offline Mode")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundStyle(p.text)
                    Text(vm.isOnlineMode ? "Cloud features active" : "100% on-device · Zero internet")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(vm.isOnlineMode ? Color(hex: 0x10B981) : Color(hex: 0x4F46E5))
                }

                Spacer()

                Toggle(
                    "",
                    isOn: Binding(
                        get: { vm.isOnlineMode },
                        set: { newValue in
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                vm.setOnlineMode(newValue)
                            }
                        }
                    )
                )
                .labelsHidden()
                .tint(Color(hex: 0x10B981))
            }

            Text(
                vm.isOnlineMode
                    ? "Enables Gradium live voice, Explore (Ask Nemotron, Watch & Socials), Vonage 2FA, and ClickHouse Caregiver Insights."
                    : "Core Listen & Speak run completely offline using on-device LFM2.5 and Apple speech. Turn on to unlock Explore, Gradium voice & Caregiver Insights."
            )
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(p.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(p.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    (vm.isOnlineMode ? Color(hex: 0x10B981) : Color(hex: 0x4F46E5)).opacity(0.28),
                    lineWidth: 1.2
                )
        )
    }

    // MARK: - Collapsible Dropdown Container

    private func dropdownCard<Content: View>(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        badge: String,
        badgeTint: Color,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(tint.opacity(0.14))
                            .frame(width: 40, height: 40)
                        Image(systemName: symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(tint)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(title)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(p.text)
                            Text(badge)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(badgeTint)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(badgeTint.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        Text(subtitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(p.muted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(p.muted)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 180 : 0))
                        .frame(width: 28, height: 28)
                        .background(p.surface)
                        .clipShape(Circle())
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                Divider()
                    .background(p.border)
                    .padding(.horizontal, 16)

                content()
                    .padding(16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(p.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var offlineInsightsNotice: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Caregiver Insights uses Vonage SMS 2FA and ClickHouse Cloud, which require Online Mode.")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(p.muted)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    vm.setOnlineMode(true)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wifi")
                    Text("Switch to Online Mode")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color(hex: 0x10B981))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Partner 3: Vonage Verify v2 (4-Step 2FA)

    private var vonageAuthContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(p.accent)
                Text("Two-Factor Verification · Vonage")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(p.accent)
            }

            if vm.caregiverRequestId == nil {
                Text("Patient speech stays instant with zero login. Verify your caregiver number via SMS OTP to unlock ClickHouse care insights.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(p.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("+49 170 555 0199", text: $vm.caregiverPhone)
                    .keyboardType(.phonePad)
                    .font(.system(size: 16, weight: .medium))
                    .padding(14)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))

                Button {
                    Task { await vm.startCaregiver2FA() }
                } label: {
                    HStack {
                        if vm.isAuthBusy { ProgressView().tint(.white) }
                        Text("Send Verification Code")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(p.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(vm.isAuthBusy || vm.caregiverPhone.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                Text("Enter the SMS code sent to \(vm.caregiverMaskedPhone)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.text)

                TextField("6-digit code", text: $otpCode)
                    .keyboardType(.numberPad)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .padding(14)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))

                Button {
                    Task { await vm.verifyCaregiverOTP(otpCode) }
                } label: {
                    HStack {
                        if vm.isAuthBusy { ProgressView().tint(.white) }
                        Text("Verify & Unlock")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color(hex: 0x10B981))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(vm.isAuthBusy || otpCode.count < 4)

                Button("Use a different number") {
                    vm.caregiverRequestId = nil
                    otpCode = ""
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(p.muted)
                .frame(maxWidth: .infinity)
            }

            if let err = vm.caregiverError {
                Text(err)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(p.accent)
            }
        }
    }

    // MARK: - Partner 4: ClickHouse Caregiver Well-Being & Theme Insights (Zero Tech Jargon)

    private var clickhouseInsightsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: 0x10B981)).frame(width: 8, height: 8)
                    Text("Venkat’s Care Summary")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(p.text)
                }
                Spacer()
                Button("Lock") { vm.lockCaregiverPortal() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.muted)
            }

            if let insights = vm.caregiverInsights {
                let s = insights.summary
                let topTheme = humanThemeName(insights.by_topic.first?.topic ?? "None yet")
                let painCount = s.pain_count ?? countFor(topics: ["Comfort & Pain", "Pain"], in: insights.by_topic)
                let medCount = s.medicine_count ?? countFor(topics: ["Medicine & Care", "Medicine"], in: insights.by_topic)

                // 2x2 Calm Caregiver KPI Cards (Zero ms / latency / technical specs!)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    careMetricTile(
                        value: "\(s.emergency_count)",
                        label: "Urgent Help Alerts",
                        symbol: "cross.circle.fill",
                        tint: s.emergency_count > 0 ? p.accent : Color(hex: 0x059669)
                    )
                    careMetricTile(
                        value: "\(painCount)",
                        label: "Pain Check-ins",
                        symbol: "moon.stars.fill",
                        tint: Color(hex: 0x6D28D9)
                    )
                    careMetricTile(
                        value: "\(medCount)",
                        label: "Medicine Requests",
                        symbol: "pills.fill",
                        tint: Color(hex: 0x15803D)
                    )
                    careMetricTile(
                        value: topTheme,
                        label: "Top Theme Today",
                        symbol: "heart.text.square.fill",
                        tint: Color(hex: 0x0369A1),
                        isTextValue: true
                    )
                }

                // Conversation & Care Themes (Clean Visual Proportion Bars)
                let themeTotal = max(1, insights.by_topic.reduce(0) { $0 + $1.turns })
                if !insights.by_topic.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Conversation & Care Themes")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundStyle(p.text)

                        ForEach(insights.by_topic.prefix(5)) { row in
                            let pct = Int(round(Double(row.turns) / Double(themeTotal) * 100.0))
                            let name = humanThemeName(row.topic)
                            let barColor = themeColor(for: row.topic)

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(name)
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundStyle(p.text)
                                    Spacer()
                                    Text("\(pct)%")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundStyle(p.muted)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(p.surfaceSoft)
                                        Capsule()
                                            .fill(barColor)
                                            .frame(width: max(8, geo.size.width * CGFloat(pct) / 100.0))
                                    }
                                }
                                .frame(height: 8)
                            }
                        }
                    }
                    .padding(16)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                // Personal Vocabulary Learned from Venkat's Keyboard
                if let learned = insights.learned_phrases, !learned.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Frequently Typed Phrases")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundStyle(p.text)
                        ForEach(learned, id: \.self) { phrase in
                            HStack(spacing: 8) {
                                Image(systemName: "quote.opening")
                                    .font(.system(size: 11))
                                    .foregroundStyle(p.accent)
                                Text(phrase)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(p.text)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                // Recent Care Moments Timeline
                if let recent = insights.recent_events, !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recent Care Activity")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundStyle(p.text)

                        ForEach(recent.prefix(5)) { ev in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(ev.is_emergency == 1 ? p.accent : themeColor(for: ev.topic))
                                    .frame(width: 9, height: 9)
                                Text(ev.is_emergency == 1 ? "Urgent Help Alert" : humanThemeName(ev.topic))
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(ev.is_emergency == 1 ? p.accent : p.text)
                                Spacer()
                                Text(shortTimestamp(ev.ts))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(p.muted)
                            }
                        }
                    }
                    .padding(16)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            } else {
                ProgressView("Loading care summary…")
                    .frame(maxWidth: .infinity)
                    .padding()
            }
        }
        .task { await vm.loadCaregiverInsights() }
    }

    private func careMetricTile(
        value: String,
        label: String,
        symbol: String,
        tint: Color,
        isTextValue: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: isTextValue ? 18 : 24, weight: .bold, design: .rounded))
                .foregroundStyle(tint == p.accent ? p.accent : p.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.muted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func countFor(topics: [String], in rows: [TopicInsightRow]) -> Int {
        rows.filter { topics.contains($0.topic) }.reduce(0) { $0 + $1.turns }
    }

    private func humanThemeName(_ raw: String) -> String {
        switch raw {
        case "Comfort & Pain": return "Pain & Comfort"
        case "Medicine & Care": return "Medicine"
        case "Love & Family": return "Family"
        case "Emergency": return "Urgent Help"
        case "Explore Gemini": return "Curiosity & Reading"
        case "Explore YouTube": return "Watching Videos"
        case "See the Room": return "Room Context"
        case "Learned Phrase", "Type": return "Custom Typed"
        default: return raw
        }
    }

    private func themeColor(for raw: String) -> Color {
        switch raw {
        case "Emergency": return p.accent
        case "Comfort & Pain", "Pain": return Color(hex: 0x6D28D9)
        case "Medicine & Care", "Medicine": return Color(hex: 0x15803D)
        case "Bathroom": return Color(hex: 0x0369A1)
        case "Love & Family", "Family": return Color(hex: 0xBE123C)
        case "Explore Gemini": return Color(hex: 0x4F46E5)
        case "Explore YouTube": return Color(hex: 0xE11D48)
        default: return Color(hex: 0xD97706)
        }
    }

    private func shortTimestamp(_ iso: String) -> String {
        // ClickHouse formats UTC timestamps like "2026-11-29 10:15:22.123" -> show clean "10:15"
        let parts = iso.split(separator: " ")
        if parts.count >= 2 {
            let timeParts = parts[1].split(separator: ":")
            if timeParts.count >= 2 {
                return "\(timeParts[0]):\(timeParts[1])"
            }
        }
        return "Today"
    }

    // MARK: - Input Settings (Appearance, Gaze Calibration, Model & Backend Connection)

    private var inputSettingsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Appearance", selection: Binding(
                get: { vm.appearance },
                set: { vm.appearance = $0 }
            )) {
                Text("Warm Daylight").tag(SpeakAppearance.light)
                Text("Quiet Charcoal").tag(SpeakAppearance.dark)
            }
            .pickerStyle(.segmented)

            Picker("Tracking Mode", selection: $gaze.trackingMode) {
                ForEach(GazeTrackingMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle(isOn: $gaze.showGazeIndicator) {
                Text("Show Subtle Gaze Ring")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(p.text)
            }
            .tint(p.accent)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Gaze Dwell Speed")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(p.text)
                    Spacer()
                    Text("\(Int(gaze.dwellDuration * 1000)) ms")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.muted)
                }
                Slider(value: $gaze.dwellDuration, in: 0.5...1.4, step: 0.05)
                    .tint(p.accent)
            }

            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    vm.showCalibrationOverlay = true
                }
            } label: {
                HStack {
                    Image(systemName: "scope")
                    Text("3-Second Gaze Calibration")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(p.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(p.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.border, lineWidth: 1.2))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Voice")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.text)
                Text("Speak can talk in your own voice with Apple Personal Voice. Create it once in iPhone Settings → Accessibility → Personal Voice (about 15 minutes of reading), then allow Speak to use it.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(p.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await vm.audio.requestPersonalVoice() }
                } label: {
                    HStack {
                        Image(systemName: "person.wave.2.fill")
                        Text(vm.audio.isPersonalVoiceReady ? "Personal Voice connected" : "Use my Personal Voice")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(p.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(p.surfaceSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Text(vm.audio.personalVoiceStatus)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(vm.audio.isPersonalVoiceReady ? Color(hex: 0x10B981) : p.muted)
                Button {
                    vm.audio.speakOfflineFallback("Hi, this is my voice.")
                } label: {
                    Label("Test voice", systemImage: "speaker.wave.2.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(p.accent)
                }
                Toggle(isOn: $vm.useGradiumVoice) {
                    Text("Use Gradium cloud voice instead (needs API key)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(p.muted)
                }
                .tint(p.accent)
            }
            .padding(12)
            .background(p.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 10) {
                Text("Explore → Watch")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.text)
                Picker("Video platform", selection: $vm.watchPlatformRaw) {
                    ForEach(VideoPlatform.allCases) { platform in
                        Text(platform.title).tag(platform.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(p.accent)

                Text("Explore → Socials (up to 4)")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.text)
                ForEach(0..<4, id: \.self) { idx in
                    Picker("App \(idx + 1)", selection: vm.socialSlotBinding(idx)) {
                        Text("Not connected").tag("")
                        ForEach(SocialApp.allCases) { app in
                            Text(app.title).tag(app.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(p.accent)
                }
            }
            .padding(12)
            .background(p.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $vm.useOnDeviceLLM) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Run LFM2.5 On-Device (Offline)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(p.text)
                        Text(vm.onDeviceModelStatus)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(vm.isOnDeviceReady ? Color(hex: 0x10B981) : p.muted)
                    }
                }
                .tint(p.accent)
                .onChange(of: vm.useOnDeviceLLM) { _, enabled in
                    if enabled {
                        Task { await vm.preloadOnDeviceModel() }
                    }
                }
            }
            .padding(12)
            .background(p.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 6) {
                Text("Backend Server URL")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.muted)
                TextField("http://10.21.29.145:8000", text: $vm.backendURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14, design: .monospaced))
                    .padding(12)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(p.border, lineWidth: 1))

                HStack {
                    Button("Test Connection") {
                        Task { await vm.testBackendConnection() }
                    }
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(p.accent)

                    Spacer()

                    if let status = vm.connectionCheckStatus {
                        Text(status)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(status.hasPrefix("Connected") ? Color(hex: 0x10B981) : p.accent)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}
