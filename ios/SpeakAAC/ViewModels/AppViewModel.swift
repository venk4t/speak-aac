import Combine
import SwiftUI

enum SpeakRoute: Equatable {
    case home
    case listen
    case topics
    case topicDetail(TopicCategory)
    case explore
    case type(KeyboardPurpose)
}

struct TopicCategory: Identifiable, Equatable {
    let id: String
    let title: String
    let sfSymbol: String
    let tintHex: UInt32
    let bgHex: UInt32
    let isUrgent: Bool
    let defaultPhrases: [String]

    static let all: [TopicCategory] = [
        TopicCategory(
            id: "Emergency", title: "Emergency", sfSymbol: "plus",
            tintHex: 0xDC2626, bgHex: 0xFEE2E2, isUrgent: true,
            defaultPhrases: [
                "I need help right away please.", "Please call the nurse now.",
                "I'm having trouble breathing.", "Please clear my airway.",
                "I'm in severe pain right now.", "Call my emergency contact.",
                "Please stay right here with me.", "Check my equipment please."
            ]
        ),
        TopicCategory(
            id: "Comfort & Pain", title: "Pain", sfSymbol: "moon.stars.fill",
            tintHex: 0x6D28D9, bgHex: 0xEDE9FE, isUrgent: false,
            defaultPhrases: [
                "Please adjust my pillow slightly.", "My shoulder is aching right now.",
                "I'm feeling a little cold.", "It feels warm in here.",
                "Could you move my legs slightly?", "Please dim the lights a bit.",
                "I'd like to rest my eyes.", "That feels so much better."
            ]
        ),
        TopicCategory(
            id: "Food & Drink", title: "Food & Drink", sfSymbol: "cup.and.saucer.fill",
            tintHex: 0xB45309, bgHex: 0xFEF3C7, isUrgent: false,
            defaultPhrases: [
                "Could I have some cold water?", "I'm ready to eat something.",
                "Warm tea would be lovely.", "Just a small sip please.",
                "I'm full, thank you.", "Not hungry right now.",
                "Could we use the straw?", "What are we having tonight?"
            ]
        ),
        TopicCategory(
            id: "Bathroom", title: "Bathroom", sfSymbol: "figure.stand",
            tintHex: 0x0369A1, bgHex: 0xE0F2FE, isUrgent: false,
            defaultPhrases: [
                "I need to use the bathroom.", "Could you help me soon?",
                "It's getting a bit urgent.", "Give me five minutes first.",
                "Could I have some privacy?", "Please wash my hands after.",
                "All finished, thank you.", "I'm fine for now."
            ]
        ),
        TopicCategory(
            id: "Medicine & Care", title: "Medicine", sfSymbol: "pills.fill",
            tintHex: 0x15803D, bgHex: 0xDCFCE7, isUrgent: false,
            defaultPhrases: [
                "Is it time for my medicine?", "I need pain relief please.",
                "Did I take my evening dose?", "Please check the dosage first.",
                "Can we call the doctor?", "I feel a little lightheaded.",
                "Please suction gently.", "Everything feels steady today."
            ]
        ),
        TopicCategory(
            id: "Love & Family", title: "Family", sfSymbol: "heart.fill",
            tintHex: 0xBE123C, bgHex: 0xFFE4E6, isUrgent: false,
            defaultPhrases: [
                "I love you so much.", "I'm so glad you're here.",
                "Tell me about your day.", "Can we call the kids later?",
                "Thank you for being here.", "Hold my hand for a moment.",
                "I'm really proud of you.", "Let's just sit quietly together."
            ]
        ),
        TopicCategory(
            id: "Feelings", title: "Feelings", sfSymbol: "face.smiling.fill",
            tintHex: 0xC2410C, bgHex: 0xFFEDD5, isUrgent: false,
            defaultPhrases: [
                "I'm feeling good today.", "I'm a bit frustrated right now.",
                "I just need a quiet moment.", "I'm feeling tired today.",
                "That really made me laugh.", "I'm feeling a little anxious.",
                "Thanks for being so patient.", "I appreciate you listening."
            ]
        ),
        TopicCategory(
            id: "Outside", title: "Outside", sfSymbol: "sun.max.fill",
            tintHex: 0x047857, bgHex: 0xD1FAE5, isUrgent: false,
            defaultPhrases: [
                "Can we go out for fresh air?", "Let's sit near the window.",
                "How's the weather outside?", "Let's go for a short stroll.",
                "The sunlight feels wonderful.", "It's chilly, let's head back.",
                "Can we visit the park later?", "I'd rather stay in today."
            ]
        ),
        TopicCategory(
            id: "Entertainment", title: "Media", sfSymbol: "play.fill",
            tintHex: 0x4338CA, bgHex: 0xE0E7FF, isUrgent: false,
            defaultPhrases: [
                "Can we put some music on?", "Let's watch the next episode.",
                "Turn the volume up a bit.", "Could you lower the volume?",
                "Pause for a second please.", "Let's pick something light.",
                "Read me today's headlines.", "Let's turn the TV off now."
            ]
        ),
        TopicCategory(
            id: "Small Talk", title: "Small Talk", sfSymbol: "bubble.left.and.bubble.right.fill",
            tintHex: 0x7E22CE, bgHex: 0xF3E8FF, isUrgent: false,
            defaultPhrases: [
                "How has your week been?", "So good to see you!",
                "Tell me something good.", "Wait, I want to add something.",
                "Haha, that's hilarious.", "What are your plans later?",
                "Let's catch up properly soon.", "Thanks for stopping by!"
            ]
        ),
    ]

    /// The 4 focused daily topics shown in the "Speak" hub above "Type".
    static let speakTopics: [TopicCategory] = {
        let keepIds = ["Comfort & Pain", "Bathroom", "Medicine & Care", "Love & Family"]
        return keepIds.compactMap { targetId in all.first(where: { $0.id == targetId }) }
    }()
}

@MainActor
final class AppViewModel: ObservableObject {
    @AppStorage("speak_backend_url") var backendURL: String = "https://proceeding-garlic-describing-repository.trycloudflare.com"
    @AppStorage("speak_appearance") var appearanceRaw: String = SpeakAppearance.light.rawValue
    @AppStorage("speak_use_on_device_llm_v2") var useOnDeviceLLM: Bool = false  // on-device LFM archived; Nemotron (Nebius) is primary
    @AppStorage("speak_online_mode_v2") var isOnlineMode: Bool = true  // Nemotron via Nebius needs the network
    /// Voice: Apple on-device + Personal Voice is the default. Gradium cloud voice is kept but off.
    @AppStorage("speak_use_gradium_voice") var useGradiumVoice: Bool = false
    private var useCloudVoice: Bool { isOnlineMode && useGradiumVoice }

    @Published var route: SpeakRoute = .home
    @Published var partnerText: String = ""
    @Published var phrases: [String] = []
    private var cachedListenPhrases: [String] = []
    @Published var hasTranscribedInListen: Bool = false
    @Published var lastEngine: String = "on-device-lfm2.5-1.2b"
    @Published var lastLatencyMs: Int = 0
    @Published var onDeviceModelStatus: String = "Loading on-device model…"
    @Published var isOnDeviceReady: Bool = false
    @Published var spokenText: String? = nil
    @Published var isLoadingPhrases: Bool = false
    @Published var listenStatus: String? = nil
    @Published var connectionCheckStatus: String? = nil

    // Vision state (Gemini Multimodal)
    @Published var sceneSummary: String? = nil
    @Published var detectedCues: [String] = []
    @Published var isAnalyzingScene: Bool = false

    // Explore state (Gemini Editorial Q&A + Hands-Free YouTube)
    @Published var exploreTab: ExploreTab = .gemini
    @AppStorage("speak_watch_platform") var watchPlatformRaw: String = VideoPlatform.youtube.rawValue
    @AppStorage("speak_social_apps") var socialAppsRaw: String = "instagram,x,whatsapp,facebook"
    @Published var exploreGeminiQuery: String = ""
    @Published var exploreGeminiAnswer: ExploreGeminiAPIResponse? = nil
    @Published var exploreYouTubeQuery: String = ""
    @Published var youtubeResults: [YouTubeVideoAPIItem] = []
    @Published var activeYouTubeVideo: YouTubeVideoAPIItem? = nil
    @Published var isLoadingExplore: Bool = false
    @Published var exploreError: String? = nil

    // Modals
    @Published var showCaregiverSheet: Bool = false
    @Published var showCalibrationOverlay: Bool = false

    // Caregiver 2FA & Insights state
    @Published var caregiverPhone: String = ""
    @Published var caregiverRequestId: String? = nil
    @Published var caregiverMaskedPhone: String = ""
    @Published var caregiverToken: String? = nil
    @Published var caregiverError: String? = nil
    @Published var caregiverInsights: CaregiverInsightsAPIResponse? = nil
    @Published var isAuthBusy: Bool = false

    let api = SpeakAPIClient()
    let audio = AudioManager()
    private var audioCancellable: AnyCancellable?

    init() {
        // Forward nested AudioManager updates so SwiftUI immediately redraws mic & speaking animations
        audioCancellable = audio.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        // Auto-upgrade old local IP / localhost defaults to the live HTTPS tunnel
        if backendURL == "http://127.0.0.1:8000" || backendURL == "http://10.21.29.145:8000"
            || backendURL == "https://unix-online-explains-participation.trycloudflare.com" {
            backendURL = "https://proceeding-garlic-describing-repository.trycloudflare.com"
        }
    }
    let onDeviceLLM = OnDeviceLLMService()

    func preloadOnDeviceModel() async {
        guard useOnDeviceLLM else {
            onDeviceModelStatus = "Using backend server"
            return
        }
        onDeviceModelStatus = "Loading LFM2.5-1.2B into Metal…"
        do {
            let modelName = try await onDeviceLLM.preload()
            isOnDeviceReady = true
            onDeviceModelStatus = "Ready offline (\(modelName))"
        } catch {
            isOnDeviceReady = false
            onDeviceModelStatus = "Backend fallback (\(error.localizedDescription))"
        }
    }

    var appearance: SpeakAppearance {
        get { SpeakAppearance(rawValue: appearanceRaw) ?? .light }
        set { appearanceRaw = newValue.rawValue; objectWillChange.send() }
    }

    var palette: SpeakPalette {
        SpeakPalette.forMode(appearance)
    }

    func navigateHome() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .home
        }
    }

    func openListen() {
        phrases = cachedListenPhrases
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .listen
        }
    }

    func openTopics() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .topics
        }
    }

    func openTopic(_ topic: TopicCategory) {
        phrases = topic.defaultPhrases
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .topicDetail(topic)
        }
        Task { await loadTopicPhrases(topic, regenerated: false) }
    }

    func openEmergencyHelp() {
        if let emergency = TopicCategory.all.first(where: { $0.isUrgent }) {
            openTopic(emergency)
        }
    }

    func openExplore() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .explore
        }
    }

    func openKeyboard(purpose: KeyboardPurpose) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .type(purpose)
        }
    }

    // MARK: - Explore: Watch platform & connected Socials (configured in Settings)

    var watchPlatform: VideoPlatform {
        VideoPlatform(rawValue: watchPlatformRaw) ?? .youtube
    }

    /// Up to 4 connected social apps, in the order chosen in Settings.
    var connectedSocialApps: [SocialApp] {
        var seen = Set<SocialApp>()
        return socialAppsRaw
            .split(separator: ",")
            .compactMap { SocialApp(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
            .prefix(4)
            .map { $0 }
    }

    /// Settings binding for social slot 0...3 ("" = not connected).
    func socialSlotBinding(_ idx: Int) -> Binding<String> {
        Binding(
            get: {
                let parts = self.socialAppsRaw.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                return idx < parts.count ? parts[idx] : ""
            },
            set: { newValue in
                var parts = self.socialAppsRaw.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                while parts.count < 4 { parts.append("") }
                parts[idx] = newValue
                self.socialAppsRaw = parts.prefix(4).joined(separator: ",")
                self.objectWillChange.send()
            }
        )
    }

    /// Opens an installed app, or its website when the app isn't installed.
    func openExternal(app: URL?, web: URL?) {
        guard let app else {
            if let web { UIApplication.shared.open(web) }
            return
        }
        UIApplication.shared.open(app, options: [:]) { ok in
            if !ok, let web { UIApplication.shared.open(web) }
        }
    }

    func submitExploreGemini(_ query: String, priorContext: String? = nil) {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        exploreTab = .gemini
        exploreGeminiQuery = cleaned
        exploreError = nil
        activeYouTubeVideo = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .explore
        }
        Task {
            isLoadingExplore = true
            defer { isLoadingExplore = false }
            do {
                exploreGeminiAnswer = try await api.askExploreGemini(
                    baseURL: backendURL,
                    query: cleaned,
                    priorContext: priorContext
                )
            } catch {
                exploreError = error.localizedDescription
            }
        }
    }

    func submitExploreYouTube(_ query: String) {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        exploreTab = .youtube
        exploreYouTubeQuery = cleaned
        exploreError = nil
        activeYouTubeVideo = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            route = .explore
        }
        Task {
            isLoadingExplore = true
            defer { isLoadingExplore = false }
            do {
                let res = try await api.searchYouTube(baseURL: backendURL, query: cleaned)
                youtubeResults = res.videos
            } catch {
                exploreError = error.localizedDescription
            }
        }
    }

    func playNextYouTubeVideo() {
        guard let current = activeYouTubeVideo,
              let idx = youtubeResults.firstIndex(of: current),
              !youtubeResults.isEmpty
        else { return }
        let nextIdx = (idx + 1) % youtubeResults.count
        activeYouTubeVideo = youtubeResults[nextIdx]
    }

    func readAloudText(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if !useCloudVoice {
            audio.speakOfflineFallback(cleaned)
            return
        }
        Task {
            do {
                let wav = try await api.synthesizeTTS(baseURL: backendURL, text: cleaned)
                if !audio.playWAV(wav) {
                    audio.speakOfflineFallback(cleaned)
                }
            } catch {
                audio.speakOfflineFallback(cleaned)
            }
        }
    }

    func setOnlineMode(_ enabled: Bool) {
        isOnlineMode = enabled
        objectWillChange.send()
        if !enabled {
            if case .explore = route {
                navigateHome()
            }
            if !useOnDeviceLLM {
                useOnDeviceLLM = true
                Task { await preloadOnDeviceModel() }
            }
        }
    }

    func togglePartnerRecording() {
        listenStatus = nil
        if audio.isRecording {
            // Manual early stop if user wants to cut off before Semantic VAD finishes
            audio.stopLiveStreaming()
        } else {
            Task { [weak self] in
                guard let self else { return }
                let granted = await self.audio.requestMicPermission()
                guard granted else {
                    self.listenStatus = "Microphone access denied in iOS Settings."
                    return
                }
                // Clear old suggestions cleanly while listening to a new sentence
                self.partnerText = ""
                self.phrases = []
                self.cachedListenPhrases = []
                self.hasTranscribedInListen = false

                let started = self.audio.startLiveStreaming(
                    backendURL: self.backendURL,
                    preferOfflineOnly: !self.useCloudVoice,
                    onTranscript: { [weak self] liveText in
                        guard let self else { return }
                        if !liveText.isEmpty {
                            self.partnerText = liveText
                        }
                    },
                    onFinished: { [weak self] finalText in
                        guard let self else { return }
                        let cleaned = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleaned.isEmpty else { return }
                        self.partnerText = cleaned
                        self.hasTranscribedInListen = true
                        Task { await self.refreshRespondPhrases(regenerated: false) }
                    },
                    onError: { [weak self] err in
                        self?.listenStatus = err
                    }
                )
                if !started {
                    self.listenStatus = "Could not start live microphone."
                }
            }
        }
    }

    func refreshRespondPhrases(regenerated: Bool) async {
        isLoadingPhrases = true
        defer { isLoadingPhrases = false }

        // Primary: NVIDIA Nemotron via backend when online; on-device LFM2.5 stays as the offline fallback.
        if isOnlineMode {
            if let res = try? await api.fetchPhrases(
                baseURL: backendURL,
                mode: "respond",
                partner: partnerText,
                regenerated: regenerated
            ), res.engine.hasPrefix("nemotron") {
                phrases = res.phrases
                cachedListenPhrases = res.phrases
                lastEngine = res.engine
                lastLatencyMs = res.latency_ms
                return
            }
        }

        if useOnDeviceLLM || !isOnlineMode {
            do {
                let res = try await onDeviceLLM.generatePhrases(
                    mode: "respond",
                    partner: partnerText,
                    regenerated: regenerated
                )
                phrases = res.phrases
                cachedListenPhrases = res.phrases
                lastEngine = "on-device-\(res.modelName)"
                lastLatencyMs = res.latencyMs
                isOnDeviceReady = true
                onDeviceModelStatus = "Ready offline (\(res.modelName) · \(res.latencyMs) ms)"
                return
            } catch {
                if !isOnlineMode { return }
                // Fall back seamlessly to FastAPI backend if online mode is active
            }
        }

        guard isOnlineMode else { return }

        do {
            let res = try await api.fetchPhrases(
                baseURL: backendURL,
                mode: "respond",
                partner: partnerText,
                regenerated: regenerated
            )
            phrases = res.phrases
            cachedListenPhrases = res.phrases
            lastEngine = res.engine
            lastLatencyMs = res.latency_ms
        } catch {
            // Keep existing phrases cleanly if both on-device and backend are unavailable
        }
    }

    func loadTopicPhrases(_ topic: TopicCategory, regenerated: Bool) async {
        isLoadingPhrases = true
        defer { isLoadingPhrases = false }

        // Primary: NVIDIA Nemotron via backend when online; on-device LFM2.5 stays as the offline fallback.
        if isOnlineMode {
            if let res = try? await api.fetchPhrases(
                baseURL: backendURL,
                mode: "initiate",
                topic: topic.id,
                regenerated: regenerated
            ), res.engine.hasPrefix("nemotron") {
                phrases = res.phrases
                lastEngine = res.engine
                lastLatencyMs = res.latency_ms
                return
            }
        }

        if useOnDeviceLLM || !isOnlineMode {
            do {
                let res = try await onDeviceLLM.generatePhrases(
                    mode: "initiate",
                    topic: topic.id,
                    regenerated: regenerated
                )
                phrases = res.phrases
                lastEngine = "on-device-\(res.modelName)"
                lastLatencyMs = res.latencyMs
                isOnDeviceReady = true
                onDeviceModelStatus = "Ready offline (\(res.modelName) · \(res.latencyMs) ms)"
                return
            } catch {
                if !isOnlineMode {
                    phrases = topic.defaultPhrases
                    return
                }
                // Fall back seamlessly to FastAPI backend if online mode is active
            }
        }

        guard isOnlineMode else {
            phrases = topic.defaultPhrases
            return
        }

        do {
            let res = try await api.fetchPhrases(
                baseURL: backendURL,
                mode: "initiate",
                topic: topic.id,
                regenerated: regenerated
            )
            phrases = res.phrases
            lastEngine = res.engine
            lastLatencyMs = res.latency_ms
        } catch {
            phrases = topic.defaultPhrases
        }
    }

    func analyzeRoomImage(_ jpegData: Data) async {
        isAnalyzingScene = true
        defer { isAnalyzingScene = false }
        do {
            let res = try await api.fetchVisionPhrases(
                baseURL: backendURL,
                jpegData: jpegData,
                partner: nil
            )
            phrases = res.phrases
            sceneSummary = res.scene_summary
            detectedCues = res.detected_cues
            lastEngine = res.engine
            lastLatencyMs = res.latency_ms
        } catch {
            sceneSummary = "Could not reach room vision backend — check backend URL in Caregiver settings."
        }
    }

    func speak(_ text: String, rank: Int) {
        spokenText = text
        let mode: String
        let topicName: String
        var isEmergency = false
        switch route {
        case .listen:
            mode = "respond"
            topicName = "Conversation"
        case .topicDetail(let t):
            mode = "initiate"
            topicName = t.id
            isEmergency = t.isUrgent
        case .explore:
            mode = "explore"
            topicName = "Explore"
        default:
            mode = "initiate"
            topicName = "General"
        }

        if isOnlineMode {
            Task {
                // Log anonymized telemetry to ClickHouse in background
                await api.recordSelection(
                    baseURL: backendURL,
                    mode: mode,
                    topic: topicName,
                    engine: lastEngine,
                    latencyMs: lastLatencyMs,
                    rank: rank,
                    isEmergency: isEmergency
                )
            }

            if !useCloudVoice {
                // Apple on-device voice (Personal Voice when set up)
                audio.speakOfflineFallback(text)
            } else
            {
            Task {
                do {
                    let wav = try await api.synthesizeTTS(baseURL: backendURL, text: text)
                    if !audio.playWAV(wav) {
                        audio.speakOfflineFallback(text)
                    }
                } catch {
                    // Seamless offline Apple voice fallback if Gradium or Wi-Fi is unreachable
                    audio.speakOfflineFallback(text)
                }
            }
            }
        } else {
            // 100% offline mode: zero network calls, instant on-device Apple speech
            audio.speakOfflineFallback(text)
        }
    }

    /// Speaks a typed keyboard sentence via on-device voice (offline) or Gradium Garrett (online)
    /// AND logs it to the frequent-phrase training pipeline.
    func speakTypedPhrase(_ sentence: String, onLogged: @escaping (Int, Bool) -> Void) {
        let cleaned = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        spokenText = cleaned
        let context: String? = {
            if case .type(let purpose) = route, case .speak(let fromListen) = purpose, fromListen {
                return partnerText
            }
            return nil
        }()

        // Persist frequency count locally
        let key = "speak_typed_count_\(cleaned.lowercased())"
        let localCount = UserDefaults.standard.integer(forKey: key) + 1
        UserDefaults.standard.set(localCount, forKey: key)

        if !isOnlineMode {
            audio.speakOfflineFallback(cleaned)
            onLogged(localCount, localCount >= 2)
            return
        }

        if !useCloudVoice {
            // Apple on-device voice (Personal Voice when set up)
            audio.speakOfflineFallback(cleaned)
        } else
        // Play audio immediately via Gradium Garrett (with offline fallback)
        {
            Task {
            do {
                let wav = try await api.synthesizeTTS(baseURL: backendURL, text: cleaned)
                if !audio.playWAV(wav) {
                    audio.speakOfflineFallback(cleaned)
                }
            } catch {
                audio.speakOfflineFallback(cleaned)
            }
        }
        }

        Task {
            do {
                let res = try await api.recordTypedPhrase(
                    baseURL: backendURL,
                    phrase: cleaned,
                    partnerContext: context
                )
                onLogged(res.count, res.promoted_to_training)
            } catch {
                onLogged(localCount, localCount >= 2)
            }
        }
    }

    // MARK: - Vonage 2FA & ClickHouse Caregiver Portal

    func startCaregiver2FA() async {
        caregiverError = nil
        isAuthBusy = true
        defer { isAuthBusy = false }
        do {
            let res = try await api.startCaregiver2FA(baseURL: backendURL, phone: caregiverPhone)
            caregiverRequestId = res.request_id
            caregiverMaskedPhone = res.masked_phone
        } catch {
            caregiverError = error.localizedDescription
        }
    }

    func verifyCaregiverOTP(_ code: String) async {
        guard let reqId = caregiverRequestId else { return }
        caregiverError = nil
        isAuthBusy = true
        defer { isAuthBusy = false }
        do {
            let res = try await api.verifyCaregiver2FA(baseURL: backendURL, requestId: reqId, code: code)
            caregiverToken = res.access_token
            await loadCaregiverInsights()
        } catch {
            caregiverError = error.localizedDescription
        }
    }

    func loadCaregiverInsights() async {
        guard let token = caregiverToken else { return }
        do {
            caregiverInsights = try await api.fetchInsights(baseURL: backendURL, bearerToken: token)
        } catch {
            caregiverError = error.localizedDescription
        }
    }

    func testBackendConnection() async {
        connectionCheckStatus = "Checking…"
        do {
            connectionCheckStatus = try await api.checkHealth(baseURL: backendURL)
        } catch {
            connectionCheckStatus = "Failed: \(error.localizedDescription)"
        }
    }

    func lockCaregiverPortal() {
        caregiverToken = nil
        caregiverRequestId = nil
        caregiverInsights = nil
        caregiverError = nil
    }
}
