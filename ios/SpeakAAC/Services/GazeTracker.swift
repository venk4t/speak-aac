import ARKit
import Combine
import SwiftUI

enum GazeTrackingMode: String, CaseIterable, Identifiable {
    case eyeAndHead = "Eye + Head"
    case headPointer = "Head Precision"

    var id: String { rawValue }
}

/// Native ARKit TrueDepth Angular Gaze + 4-Corner Auto-Calibration Engine.
///
/// Hardened anti-Midas-Touch stabilization & strict gaze parking:
/// - Velocity-adaptive smoothing (glued steady during small jitters, brisk on deliberate jumps)
/// - Strict card-bounds hit-testing (whitespace & margins act as safe rest zones)
/// - Hard Park after every selection: enters a 1.25s calm grace period, stays parked while gaze
///   remains near the triggered card, and requires deliberate steady fixation (0.32s) on a NEW
///   card before waking up to begin dwelling.
@MainActor
final class GazeTracker: NSObject, ObservableObject {
    @Published var isEnabled: Bool = false
    @Published var isSupported: Bool = ARFaceTrackingConfiguration.isSupported
    @Published var faceDetected: Bool = false
    @Published var trackingMode: GazeTrackingMode = .eyeAndHead
    @Published var showGazeIndicator: Bool = true
    @Published var isCalibrated: Bool = false

    @Published var focusedTargetId: String? = nil
    @Published var dwellProgress: CGFloat = 0.0
    @Published var triggeredTargetId: String? = nil
    @Published var dwellDuration: TimeInterval = 1.00

    // Gaze parking & speech-pause state
    @Published var isParked: Bool = false
    @Published var isPausedForSpeech: Bool = false
    @Published var parkPoint: CGPoint = CGPoint(x: 195, y: 78)

    // Displayed gaze ring position
    @Published var gazePoint: CGPoint = CGPoint(x: 195, y: 420)
    // Continuous smoothed live screen point
    @Published var liveScreenPoint: CGPoint = CGPoint(x: 195, y: 420)

    // Latest raw angular coordinates (radians) — visible during calibration
    @Published private(set) var rawX: Float = 0
    @Published private(set) var rawY: Float = 0

    // Calibration bounds mapped from the 4 corners placed at [0.14, 0.86] x [0.16, 0.84]
    private var leftX: Float = -0.18
    private var rightX: Float = 0.18
    private var topY: Float = 0.16
    private var bottomY: Float = -0.18

    private var recentRawSamples: [(Float, Float)] = []
    private let session = ARSession()
    private var targets: [GazeTargetItem] = []

    // Velocity-adaptive EMA smoothing state (normalized 0...1)
    private var smoothedX: CGFloat = 0.5
    private var smoothedY: CGFloat = 0.5

    // Strict post-selection parking + intentional wake-up state
    private var latchedTargetId: String? = nil
    private var latchedTriggerPoint: CGPoint? = nil
    private var wakeTargetId: String? = nil
    private var wakeSince: Date? = nil
    private let wakeHoldInterval: TimeInterval = 0.34

    // Normal target switching hysteresis + dwell
    private var candidateId: String? = nil
    private var candidateSince: Date = .distantPast
    private let hysteresisInterval: TimeInterval = 0.28
    private var focusStartedAt: Date? = nil
    private var cooldownUntil: Date = .distantPast

    override init() {
        super.init()
        session.delegate = self
    }

    func toggle() {
        if isEnabled { stop() } else { start() }
    }

    func start() {
        guard ARFaceTrackingConfiguration.isSupported else {
            isSupported = false
            return
        }
        let config = ARFaceTrackingConfiguration()
        config.isLightEstimationEnabled = false
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        isEnabled = true
        parkAfterNavigation()
    }

    func stop() {
        session.pause()
        isEnabled = false
        faceDetected = false
        isParked = false
        latchedTargetId = nil
        latchedTriggerPoint = nil
        resetDwell()
    }

    func updateTargets(_ newTargets: [GazeTargetItem]) {
        self.targets = newTargets
    }

    func acknowledgeTrigger() {
        triggeredTargetId = nil
    }

    /// Park the gaze ring cleanly after screen transitions so newly loaded buttons never misfire.
    func parkAfterNavigation() {
        resetDwell()
        latchedTargetId = nil
        latchedTriggerPoint = nil
        wakeTargetId = nil
        wakeSince = nil
        isParked = true
        gazePoint = parkPoint
        cooldownUntil = Date().addingTimeInterval(1.15)
    }

    func beginSampleWindow() {
        recentRawSamples.removeAll(keepingCapacity: true)
    }

    func captureTrimmedMean() -> (Float, Float) {
        guard !recentRawSamples.isEmpty else { return (rawX, rawY) }
        let xs = recentRawSamples.map(\.0).sorted()
        let ys = recentRawSamples.map(\.1).sorted()
        let trim = xs.count >= 10 ? xs.count / 5 : 0
        let midX = xs[trim..<(xs.count - trim)]
        let midY = ys[trim..<(ys.count - trim)]
        let avgX = midX.reduce(0, +) / Float(max(1, midX.count))
        let avgY = midY.reduce(0, +) / Float(max(1, midY.count))
        return (avgX, avgY)
    }

    func applyFourCornerCalibration(
        topLeft: (Float, Float),
        topRight: (Float, Float),
        bottomRight: (Float, Float),
        bottomLeft: (Float, Float)
    ) {
        let avgLeftX = (topLeft.0 + bottomLeft.0) * 0.5
        let avgRightX = (topRight.0 + bottomRight.0) * 0.5
        let avgTopY = (topLeft.1 + topRight.1) * 0.5
        let avgBottomY = (bottomLeft.1 + bottomRight.1) * 0.5

        let spanX = avgRightX - avgLeftX
        let spanY = avgBottomY - avgTopY

        if abs(spanX) > 0.015 {
            let fullSpanX = spanX / 0.72
            leftX = avgLeftX - fullSpanX * 0.14
            rightX = leftX + fullSpanX
        }
        if abs(spanY) > 0.015 {
            let fullSpanY = spanY / 0.68
            topY = avgTopY - fullSpanY * 0.16
            bottomY = topY + fullSpanY
        }
        isCalibrated = true
        parkAfterNavigation()
    }

    func resetCalibration() {
        leftX = -0.18
        rightX = 0.18
        topY = 0.16
        bottomY = -0.18
        isCalibrated = false
    }

    private func resetDwell() {
        focusedTargetId = nil
        candidateId = nil
        dwellProgress = 0
        focusStartedAt = nil
    }

    private func processRawAngles(x: Float, y: Float) {
        rawX = x
        rawY = y
        recentRawSamples.append((x, y))
        if recentRawSamples.count > 45 {
            recentRawSamples.removeFirst()
        }

        guard isEnabled else { return }
        let now = Date()

        let denomX = rightX - leftX
        let denomY = bottomY - topY
        let normX = abs(denomX) > 0.008 ? CGFloat((x - leftX) / denomX) : 0.5
        let normY = abs(denomY) > 0.008 ? CGFloat((y - topY) / denomY) : 0.5

        let clampedX = min(max(normX, 0.0), 1.0)
        let clampedY = min(max(normY, 0.0), 1.0)

        // Velocity-adaptive smoothing: heavily damp tiny eye jitters, respond briskly to intentional jumps
        let delta = hypot(clampedX - smoothedX, clampedY - smoothedY)
        let adaptiveAlpha: CGFloat
        if delta < 0.025 {
            adaptiveAlpha = 0.07   // micro-jitter suppression (rock steady!)
        } else if delta < 0.08 {
            adaptiveAlpha = 0.15
        } else {
            adaptiveAlpha = 0.24   // deliberate look to another card
        }

        smoothedX = smoothedX + adaptiveAlpha * (clampedX - smoothedX)
        smoothedY = smoothedY + adaptiveAlpha * (clampedY - smoothedY)

        let screenBounds = UIScreen.main.bounds
        let livePoint = CGPoint(
            x: smoothedX * screenBounds.width,
            y: smoothedY * screenBounds.height
        )
        liveScreenPoint = livePoint

        // 1. Hard Park during post-selection / post-navigation grace period or active TTS speech
        if now < cooldownUntil || isPausedForSpeech {
            isParked = true
            gazePoint = parkPoint
            resetDwell()
            wakeTargetId = nil
            wakeSince = nil
            return
        }

        let matchedId = findStrictTarget(for: livePoint)

        // 2. Strict Parked State: require deliberate, sustained gaze on a DIFFERENT card (or clear leave)
        //    before unparking — prevents wandering eyes from selecting unwanted neighbors!
        if isParked {
            // Still near the card that just fired -> stay strictly parked!
            let stillOnLatchedCard = (latchedTargetId != nil && matchedId == latchedTargetId)
            let stillNearTriggerSpot: Bool = {
                guard let prevPt = latchedTriggerPoint else { return false }
                return hypot(livePoint.x - prevPt.x, livePoint.y - prevPt.y) < 52
            }()

            if stillOnLatchedCard || stillNearTriggerSpot {
                wakeTargetId = nil
                wakeSince = nil
                gazePoint = parkPoint
                resetDwell()
                return
            }

            // If user looked into safe whitespace -> release latch, stay calmly parked until they aim at a card
            guard let candidateNewId = matchedId else {
                latchedTargetId = nil
                latchedTriggerPoint = nil
                wakeTargetId = nil
                wakeSince = nil
                gazePoint = parkPoint
                resetDwell()
                return
            }

            // User moved onto a new target -> require steady 0.34s intentional fixation to unpark
            if wakeTargetId != candidateNewId {
                wakeTargetId = candidateNewId
                wakeSince = now
                gazePoint = parkPoint
                return
            }
            if now.timeIntervalSince(wakeSince ?? now) < wakeHoldInterval {
                gazePoint = parkPoint
                return
            }

            // Intentional wake confirmed! Unpark smoothly onto the newly chosen card.
            isParked = false
            latchedTargetId = nil
            latchedTriggerPoint = nil
            wakeTargetId = nil
            wakeSince = nil
            focusedTargetId = candidateNewId
            candidateId = candidateNewId
            focusStartedAt = now
            dwellProgress = 0
        }

        // 3. Active Tracking: snap visual cursor smoothly to live point & run hysteresis dwell
        gazePoint = livePoint
        updateHysteresisAndDwell(matchedId: matchedId, triggerPoint: livePoint, now: now)
    }

    /// Strict hit-testing with only 8pt tolerance (whitespace stays a safe rest zone!).
    private func findStrictTarget(for point: CGPoint) -> String? {
        guard !targets.isEmpty else { return nil }
        for item in targets {
            if item.rect.insetBy(dx: -8, dy: -8).contains(point) {
                return item.id
            }
        }
        return nil
    }

    private func updateHysteresisAndDwell(matchedId: String?, triggerPoint: CGPoint, now: Date) {
        if matchedId == focusedTargetId {
            candidateId = matchedId
            guard let id = focusedTargetId else {
                dwellProgress = 0
                return
            }
            if focusStartedAt == nil {
                focusStartedAt = now
            }
            let elapsed = now.timeIntervalSince(focusStartedAt ?? now)
            let progress = min(max(CGFloat(elapsed / dwellDuration), 0), 1)
            dwellProgress = progress

            if progress >= 1.0 {
                triggeredTargetId = id
                // Immediately HARD PARK and latch both card ID and screen region
                latchedTargetId = id
                latchedTriggerPoint = triggerPoint
                wakeTargetId = nil
                wakeSince = nil
                isParked = true
                gazePoint = parkPoint
                resetDwell()
                cooldownUntil = now.addingTimeInterval(1.25)
            }
            return
        }

        if matchedId != candidateId {
            candidateId = matchedId
            candidateSince = now
        } else if now.timeIntervalSince(candidateSince) >= hysteresisInterval {
            focusedTargetId = matchedId
            focusStartedAt = matchedId != nil ? now : nil
            dwellProgress = 0
        }
    }
}

extension GazeTracker: ARSessionDelegate {
    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard let faceAnchor = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first else {
            Task { @MainActor in self.faceDetected = false }
            return
        }

        let viewMatrix = frame.camera.viewMatrix(for: .portrait)
        let faceToCam = simd_mul(viewMatrix, faceAnchor.transform)

        let leftEyePos = simd_float3(
            faceAnchor.leftEyeTransform.columns.3.x,
            faceAnchor.leftEyeTransform.columns.3.y,
            faceAnchor.leftEyeTransform.columns.3.z
        )
        let rightEyePos = simd_float3(
            faceAnchor.rightEyeTransform.columns.3.x,
            faceAnchor.rightEyeTransform.columns.3.y,
            faceAnchor.rightEyeTransform.columns.3.z
        )
        let eyeMidFace = (leftEyePos + rightEyePos) * 0.5

        let origin4 = simd_mul(faceToCam, simd_float4(eyeMidFace.x, eyeMidFace.y, eyeMidFace.z, 1.0))
        let origin = simd_float3(origin4.x, origin4.y, origin4.z)

        let lookFace = faceAnchor.lookAtPoint
        let look4 = simd_mul(faceToCam, simd_float4(lookFace.x, lookFace.y, lookFace.z, 1.0))
        let eyeDir = simd_float3(look4.x, look4.y, look4.z) - origin

        let headTargetFace = eyeMidFace + simd_float3(0, 0, 0.5)
        let head4 = simd_mul(faceToCam, simd_float4(headTargetFace.x, headTargetFace.y, headTargetFace.z, 1.0))
        let headDir = simd_float3(head4.x, head4.y, head4.z) - origin

        let eyeDepth = max(0.05, abs(eyeDir.z))
        let eyeYaw = atan2(eyeDir.x, eyeDepth)
        let eyePitch = atan2(eyeDir.y, eyeDepth)

        let headDepth = max(0.05, abs(headDir.z))
        let headYaw = atan2(headDir.x, headDepth)
        let headPitch = atan2(headDir.y, headDepth)

        let tracked = faceAnchor.isTracked

        Task { @MainActor in
            self.faceDetected = tracked
            guard tracked else { return }

            let x: Float
            let y: Float
            switch self.trackingMode {
            case .eyeAndHead:
                x = 0.50 * eyeYaw + 0.50 * headYaw
                y = 0.50 * eyePitch + 0.50 * headPitch
            case .headPointer:
                x = headYaw
                y = headPitch
            }
            self.processRawAngles(x: x, y: y)
        }
    }
}
