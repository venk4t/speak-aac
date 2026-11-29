import Foundation

struct PhraseAPIResponse: Decodable {
    let phrases: [String]
    let engine: String
    let model: String
    let latency_ms: Int
    let scene_summary: String?
    let fallback_used: Bool?
}

struct VisionAPIResponse: Decodable {
    let phrases: [String]
    let engine: String
    let model: String
    let latency_ms: Int
    let scene_summary: String?
    let detected_cues: [String]
}

struct STTAPIResponse: Decodable {
    let transcript: String
    let engine: String
    let latency_ms: Int
}

struct CaregiverAuthStartAPIResponse: Decodable {
    let request_id: String
    let status: String
    let delivery_channel: String
    let masked_phone: String
}

struct CaregiverAuthVerifyAPIResponse: Decodable {
    let verified: Bool
    let access_token: String
    let token_type: String
    let expires_in: Int
}

struct InsightsSummary: Decodable {
    let total_events: Int
    let emergency_count: Int
    let pain_count: Int?
    let medicine_count: Int?
    let bathroom_count: Int?
    let family_count: Int?
}

struct TopicInsightRow: Decodable, Identifiable {
    var id: String { topic }
    let topic: String
    let turns: Int
}

struct RecentCareEvent: Decodable, Identifiable {
    var id: String { event_id }
    let event_id: String
    let ts: String
    let mode: String
    let topic: String
    let is_emergency: Int
}

struct CaregiverInsightsAPIResponse: Decodable {
    let source: String
    let summary: InsightsSummary
    let by_topic: [TopicInsightRow]
    let recent_events: [RecentCareEvent]?
    let learned_phrases_count: Int?
    let learned_phrases: [String]?
}

struct TypedPhraseAPIResponse: Decodable {
    let phrase: String
    let count: Int
    let promoted_to_training: Bool
    let just_promoted: Bool
    let total_promoted_phrases: Int
}

struct ExploreGeminiAPIResponse: Decodable {
    let title: String
    let summary: String
    let key_points: [String]
    let follow_ups: [String]
    let model: String
    let latency_ms: Int
}

struct YouTubeVideoAPIItem: Decodable, Identifiable, Equatable {
    var id: String { video_id }
    let video_id: String
    let title: String
    let channel: String
    let duration: String
    let thumbnail_url: String
}

struct YouTubeSearchAPIResponse: Decodable {
    let query: String
    let videos: [YouTubeVideoAPIItem]
    let latency_ms: Int
}

enum APIError: LocalizedError {
    case invalidURL
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid backend URL. Update it in Caregiver settings."
        case .serverError(let msg): return msg
        }
    }
}

final class SpeakAPIClient {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: config)
    }

    private func makeURL(base: String, path: String) throws -> URL {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)\(path)") else {
            throw APIError.invalidURL
        }
        return url
    }

    func checkHealth(baseURL: String) async throws -> String {
        let url = try makeURL(base: baseURL, path: "/api/health")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 5
        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return "Connected to Speak backend!"
    }

    func fetchPhrases(
        baseURL: String,
        mode: String,
        partner: String? = nil,
        topic: String? = nil,
        regenerated: Bool = false
    ) async throws -> PhraseAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/phrases")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var payload: [String: Any] = [
            "mode": mode,
            "regenerated": regenerated,
        ]
        if let partner { payload["partner"] = partner }
        if let topic { payload["topic"] = topic }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(PhraseAPIResponse.self, from: data)
    }

    func fetchVisionPhrases(
        baseURL: String,
        jpegData: Data,
        partner: String? = nil
    ) async throws -> VisionAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/vision/phrases")
        let boundary = "SpeakBoundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"image\"; filename=\"scene.jpg\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(jpegData)
        body.append("\r\n".data(using: .utf8)!)

        if let partner, !partner.isEmpty {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"partner\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(partner)\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(VisionAPIResponse.self, from: data)
    }

    func synthesizeTTS(baseURL: String, text: String) async throws -> Data {
        let url = try makeURL(base: baseURL, path: "/api/voice/tts")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return data
    }

    func transcribeSTT(baseURL: String, wavData: Data) async throws -> STTAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/voice/stt")
        let boundary = "SpeakAudio-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"audio\"; filename=\"partner.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wavData)
        body.append("\r\n--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"input_format\"\r\n\r\nwav\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(STTAPIResponse.self, from: data)
    }

    func recordSelection(
        baseURL: String,
        mode: String,
        topic: String,
        engine: String,
        latencyMs: Int,
        rank: Int,
        isEmergency: Bool
    ) async {
        guard let url = try? makeURL(base: baseURL, path: "/api/events/select") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "mode": mode,
            "topic": topic,
            "engine": engine,
            "latency_ms": latencyMs,
            "selected_rank": max(1, min(8, rank)),
            "is_emergency": isEmergency,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await session.data(for: req)
    }

    func recordTypedPhrase(
        baseURL: String,
        phrase: String,
        partnerContext: String? = nil
    ) async throws -> TypedPhraseAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/training/phrase")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = ["phrase": phrase]
        if let partnerContext, !partnerContext.isEmpty {
            payload["partner_context"] = partnerContext
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(TypedPhraseAPIResponse.self, from: data)
    }

    func askExploreGemini(
        baseURL: String,
        query: String,
        priorContext: String? = nil
    ) async throws -> ExploreGeminiAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/explore/gemini")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = ["query": query]
        if let priorContext, !priorContext.isEmpty {
            payload["prior_context"] = priorContext
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(ExploreGeminiAPIResponse.self, from: data)
    }

    func searchYouTube(
        baseURL: String,
        query: String
    ) async throws -> YouTubeSearchAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/explore/youtube")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["query": query])
        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(YouTubeSearchAPIResponse.self, from: data)
    }

    func startCaregiver2FA(baseURL: String, phone: String) async throws -> CaregiverAuthStartAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/caregiver/auth/start")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["phone": phone, "channel": "sms"])

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(CaregiverAuthStartAPIResponse.self, from: data)
    }

    func verifyCaregiver2FA(baseURL: String, requestId: String, code: String) async throws -> CaregiverAuthVerifyAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/caregiver/auth/verify")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["request_id": requestId, "code": code])

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(CaregiverAuthVerifyAPIResponse.self, from: data)
    }

    func fetchInsights(baseURL: String, bearerToken: String) async throws -> CaregiverInsightsAPIResponse {
        let url = try makeURL(base: baseURL, path: "/api/caregiver/insights")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(CaregiverInsightsAPIResponse.self, from: data)
    }

    private func validate(resp: URLResponse, data: Data) throws {
        guard let http = resp as? HTTPURLResponse else {
            throw APIError.serverError("No HTTP response from backend")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = obj["detail"] as? String {
                throw APIError.serverError(detail)
            }
            throw APIError.serverError("Backend returned HTTP \(http.statusCode)")
        }
    }
}
