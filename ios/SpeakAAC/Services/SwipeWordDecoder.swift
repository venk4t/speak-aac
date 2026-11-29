import Foundation
import UIKit

/// GlanceWriter / SHARK2-inspired probabilistic swipe trajectory decoder + Apple UITextChecker autocorrect.
///
/// Combines:
/// 1. Resampled 20-point spatial trajectory matching against QWERTY key geometry
/// 2. High-frequency AAC + everyday English lexicon priors
/// 3. Bigram context prediction (e.g. "I" -> "need" -> "water" -> "please")
/// 4. Native iOS `UITextChecker` spell-check & prefix completion
final class SwipeWordDecoder {
    static let shared = SwipeWordDecoder()

    private let sampleCount = 20
    private let keyCoords: [Character: CGPoint]
    private let templates: [(word: String, rank: Int, start: CGPoint, end: CGPoint, points: [CGPoint])]
    private let checker = UITextChecker()

    private let bigrams: [String: [String]] = [
        "i": ["need", "want", "am", "would", "feel", "love", "have", "can"],
        "i'm": ["feeling", "tired", "hungry", "thirsty", "cold", "hot", "okay", "ready"],
        "need": ["water", "help", "medicine", "rest", "pain", "bathroom", "air", "some"],
        "want": ["water", "some", "to", "help", "food", "tea", "coffee", "rest"],
        "please": ["help", "call", "give", "adjust", "wait", "come", "open", "turn"],
        "can": ["you", "we", "i", "someone"],
        "could": ["you", "i", "we"],
        "you": ["please", "help", "give", "call", "bring", "adjust", "are", "thank"],
        "thank": ["you", "so", "for"],
        "my": ["pillow", "neck", "back", "arm", "leg", "medicine", "head", "water"],
        "good": ["morning", "afternoon", "evening", "night", "thank"],
        "in": ["pain", "a", "here", "the", "bed"],
        "a": ["little", "sip", "minute", "moment", "break", "blanket", "glass"],
        "some": ["water", "rest", "tea", "soup", "pain", "help", "air"],
        "the": ["nurse", "doctor", "pillow", "window", "lights", "bathroom", "tv"],
        "call": ["the", "my", "nurse", "doctor", "sarah", "help"],
        "not": ["right", "hungry", "now", "yet", "sure", "okay"],
        "right": ["now", "here", "away"],
        "love": ["you", "it", "that"],
        "feel": ["better", "cold", "warm", "tired", "dizzy", "okay", "sick"],
        "feeling": ["better", "tired", "cold", "warm", "dizzy", "good", "anxious"],
        "how": ["are", "is", "about"],
        "what": ["is", "are", "time", "about"],
        "where": ["is", "are"],
    ]

    private init() {
        var coords: [Character: CGPoint] = [:]
        let rows: [(String, CGFloat, CGFloat)] = [
            ("qwertyuiop", 0.0, 0.16),
            ("asdfghjkl", 0.05, 0.50),
            ("zxcvbnm", 0.15, 0.84),
        ]
        for (letters, xOffset, yPos) in rows {
            for (idx, ch) in letters.enumerated() {
                let x = xOffset + (CGFloat(idx) + 0.5) / 10.0
                coords[ch] = CGPoint(x: x, y: yPos)
            }
        }
        self.keyCoords = coords

        var built: [(String, Int, CGPoint, CGPoint, [CGPoint])] = []
        for (rank, rawWord) in Self.lexicon.enumerated() {
            let word = rawWord.lowercased()
            let rawPts = word.compactMap { coords[$0] }
            guard let first = rawPts.first, let last = rawPts.last else { continue }
            let sampled = Self.resample(rawPts, count: 20)
            built.append((word, rank, first, last, sampled))
        }
        self.templates = built
    }

    // MARK: - Continuous Swipe Trajectory Decoding (GlanceWriter / SHARK2)

    func decodeSwipe(normalizedPoints: [CGPoint], previousWord: String?) -> [String] {
        guard normalizedPoints.count >= 2,
              let first = normalizedPoints.first,
              let last = normalizedPoints.last
        else { return [] }

        let sampledPath = Self.resample(normalizedPoints, count: sampleCount)
        let prev = previousWord?.lowercased().trimmingCharacters(in: .punctuationCharacters) ?? ""
        let contextList = bigrams[prev] ?? []

        // Check total path length — very short drags might be a single-letter word ("i", "a")
        let pathLen = Self.polylineLength(normalizedPoints)
        if pathLen < 0.06 {
            let nearest = nearestLetter(to: first)
            if nearest == "i" { return ["I", "in", "it"] }
            if nearest == "a" { return ["a", "am", "and"] }
        }

        var scored: [(word: String, score: CGFloat)] = []
        scored.reserveCapacity(120)

        for entry in templates {
            // Generous eye-gaze neighborhood filter on start and end points
            let startDist = hypot(first.x - entry.start.x, first.y - entry.start.y)
            let endDist = hypot(last.x - entry.end.x, last.y - entry.end.y)
            if startDist > 0.28 || endDist > 0.28 { continue }

            // Mean trajectory shape distance across 20 resampled points
            var sumDist: CGFloat = 0
            for i in 0..<sampleCount {
                let p1 = sampledPath[i]
                let p2 = entry.points[i]
                sumDist += hypot(p1.x - p2.x, p1.y - p2.y)
            }
            let shapeDist = sumDist / CGFloat(sampleCount)

            // Word frequency prior (common words slightly favored when geometry is close)
            let freqPenalty = CGFloat(entry.rank) * 0.00022
            // Context bigram boost
            let ctxBoost: CGFloat = contextList.contains(entry.word) ? -0.045 : 0.0
            // Slight penalty if user swiped long path for a 1-letter word
            let lengthMismatch: CGFloat = (entry.word.count == 1 && pathLen > 0.14) ? 0.20 : 0.0

            let totalScore = shapeDist + 0.55 * startDist + 0.55 * endDist + freqPenalty + ctxBoost + lengthMismatch
            scored.append((entry.word, totalScore))
        }

        scored.sort { $0.score < $1.score }
        var results: [String] = []
        for item in scored.prefix(5) {
            let formatted = item.word == "i" ? "I" : item.word
            if !results.contains(formatted) {
                results.append(formatted)
            }
            if results.count == 3 { break }
        }
        return results
    }

    // MARK: - iPhone-Style Autocorrect & Prefix Completion

    func suggestionsForTyped(_ rawPrefix: String, previousWord: String?) -> [String] {
        let prefix = rawPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if prefix.isEmpty {
            return predictNextWords(after: previousWord)
        }

        let lower = prefix.lowercased()
        var out: [String] = []

        // 1. Exact lexicon prefix matches (fast & AAC-aware)
        let prefixMatches = templates
            .filter { $0.word.hasPrefix(lower) }
            .prefix(4)
            .map { $0.word == "i" ? "I" : $0.word }
        for w in prefixMatches where !out.contains(w) {
            out.append(w)
        }

        // 2. Native iOS UITextChecker spellcheck autocorrect & completions
        let nsRange = NSRange(location: 0, length: prefix.utf16.count)
        let misspelled = checker.rangeOfMisspelledWord(
            in: prefix,
            range: nsRange,
            startingAt: 0,
            wrap: false,
            language: "en_US"
        )
        if misspelled.location != NSNotFound {
            let guesses = checker.guesses(forWordRange: misspelled, in: prefix, language: "en_US") ?? []
            for g in guesses.prefix(3) {
                if !out.contains(g) {
                    out.insert(g, at: min(out.count, 1))
                }
            }
        }
        let completions = checker.completions(forPartialWordRange: nsRange, in: prefix, language: "en_US") ?? []
        for c in completions.prefix(3) where !out.contains(c) {
            out.append(c)
        }

        // Ensure top suggestion is best autocorrect, keep raw typed option as fallback
        if out.isEmpty {
            out.append(prefix)
        }
        return Array(out.prefix(3))
    }

    func autocorrectWord(_ word: String) -> String {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            return trimmed.lowercased() == "i" ? "I" : trimmed
        }
        if trimmed.lowercased() == "im" { return "I'm" }
        if trimmed.lowercased() == "dont" { return "don't" }
        if trimmed.lowercased() == "cant" { return "can't" }

        let range = NSRange(location: 0, length: trimmed.utf16.count)
        let misspelled = checker.rangeOfMisspelledWord(
            in: trimmed,
            range: range,
            startingAt: 0,
            wrap: false,
            language: "en_US"
        )
        if misspelled.location != NSNotFound,
           let firstGuess = checker.guesses(forWordRange: misspelled, in: trimmed, language: "en_US")?.first {
            return firstGuess
        }
        return trimmed
    }

    func predictNextWords(after previousWord: String?) -> [String] {
        guard let prev = previousWord?.lowercased().trimmingCharacters(in: .punctuationCharacters),
              !prev.isEmpty
        else {
            return ["I", "Please", "Could"]
        }
        if let list = bigrams[prev], !list.isEmpty {
            return Array(list.prefix(3))
        }
        return ["please", "thanks", "now"]
    }

    func nearestLetter(to normalizedPoint: CGPoint) -> String {
        var best: Character = "e"
        var bestDist: CGFloat = .greatestFiniteMagnitude
        for (ch, pt) in keyCoords {
            let d = hypot(normalizedPoint.x - pt.x, normalizedPoint.y - pt.y)
            if d < bestDist {
                bestDist = d
                best = ch
            }
        }
        return String(best)
    }

    // MARK: - Geometry Helpers

    private static func polylineLength(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count >= 2 else { return 0 }
        var total: CGFloat = 0
        for i in 1..<pts.count {
            total += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        return total
    }

    private static func resample(_ pts: [CGPoint], count: Int) -> [CGPoint] {
        guard let first = pts.first else { return [] }
        if pts.count == 1 { return Array(repeating: first, count: count) }
        let totalLen = polylineLength(pts)
        if totalLen < 0.0001 { return Array(repeating: first, count: count) }

        let step = totalLen / CGFloat(max(1, count - 1))
        var result: [CGPoint] = [first]
        var working = pts
        var accum: CGFloat = 0
        var i = 1

        while i < working.count && result.count < count {
            let d = hypot(working[i].x - working[i - 1].x, working[i].y - working[i - 1].y)
            if accum + d >= step && d > 0.00001 {
                let ratio = (step - accum) / d
                let nx = working[i - 1].x + ratio * (working[i].x - working[i - 1].x)
                let ny = working[i - 1].y + ratio * (working[i].y - working[i - 1].y)
                let np = CGPoint(x: nx, y: ny)
                result.append(np)
                working.insert(np, at: i)
                accum = 0
                i += 1
            } else {
                accum += d
                i += 1
            }
        }
        while result.count < count {
            result.append(pts.last ?? first)
        }
        return result
    }

    // MARK: - Core AAC + High-Frequency Conversational English Lexicon (~380 prioritized words)

    private static let lexicon: [String] = [
        "i", "you", "please", "thank", "thanks", "yes", "no", "help", "water", "pain",
        "need", "want", "good", "morning", "afternoon", "evening", "night", "hello", "hi", "bye",
        "love", "family", "home", "medicine", "bathroom", "doctor", "nurse", "pillow", "blanket", "cold",
        "warm", "hot", "tired", "hungry", "thirsty", "comfortable", "uncomfortable", "adjust", "move", "turn",
        "light", "lights", "dim", "bright", "open", "close", "window", "door", "air", "fresh",
        "breath", "breathe", "breathing", "suction", "clear", "airway", "emergency", "call", "now", "soon",
        "later", "wait", "moment", "minute", "minutes", "sorry", "okay", "ok", "fine", "great",
        "better", "worse", "much", "very", "little", "bit", "more", "less", "stop", "start",
        "go", "come", "stay", "here", "there", "up", "down", "left", "right", "back",
        "neck", "head", "shoulder", "arm", "hand", "leg", "legs", "foot", "feet", "eyes",
        "eye", "glasses", "phone", "chair", "bed", "wheelchair", "straw", "cup", "glass", "sip",
        "drink", "eat", "food", "soup", "pasta", "tea", "coffee", "juice", "milk", "breakfast",
        "lunch", "dinner", "snack", "full", "done", "finished", "ready", "not", "never", "always",
        "can", "could", "would", "should", "will", "might", "may", "do", "does", "did",
        "have", "has", "had", "am", "is", "are", "was", "were", "be", "been",
        "the", "a", "an", "and", "or", "but", "if", "so", "because", "that",
        "this", "these", "those", "it", "he", "she", "we", "they", "me", "my",
        "your", "our", "their", "him", "her", "us", "them", "who", "what", "where",
        "when", "why", "how", "which", "with", "without", "for", "from", "to", "in",
        "on", "at", "by", "of", "about", "into", "over", "under", "again", "still",
        "just", "only", "also", "too", "really", "actually", "maybe", "perhaps", "sure", "certain",
        "feel", "feeling", "think", "thinking", "know", "understand", "hear", "see", "look", "watch",
        "listen", "talk", "speak", "say", "tell", "ask", "repeat", "read", "write", "type",
        "give", "bring", "take", "get", "make", "put", "hold", "check", "wash", "clean",
        "sit", "lie", "rest", "sleep", "wake", "outside", "inside", "park", "sun", "weather",
        "music", "tv", "movie", "show", "volume", "loud", "quiet", "pause", "play", "next",
        "today", "tonight", "tomorrow", "yesterday", "week", "day", "time", "hour", "half", "five",
        "ten", "one", "two", "three", "four", "some", "any", "all", "both", "either",
        "neither", "nothing", "something", "everything", "someone", "everyone", "happy", "glad", "sad", "anxious",
        "scared", "frustrated", "calm", "relaxed", "dizzy", "sick", "nauseous", "itchy", "stiff", "sore",
        "ache", "aching", "hurt", "hurts", "severe", "mild", "dose", "pill", "pills", "tablet",
        "relief", "equipment", "machine", "battery", "charger", "privacy", "alone", "together", "friend", "friends",
        "wife", "husband", "mom", "dad", "kids", "son", "daughter", "sister", "brother", "venkat",
        "nice", "lovely", "wonderful", "funny", "hilarious", "interesting", "cool", "awesome", "sweet", "kind",
        "patient", "appreciate", "grateful", "proud", "miss", "missed", "glad", "welcome", "excuse", "pardon",
        "menu", "order", "salad", "bread", "toast", "latte", "fruit", "ice", "sugar", "salt",
        "berlin", "hotel", "room", "table", "book", "news", "game", "work", "demo", "app",
    ]
}
