import Foundation
import simd

/// Pure-Swift XPBD flexible magnetic-tape solver (P05 / H08).
/// - Uses fixed substep (1/120 s) with clamped accumulator to prevent blow-ups on frame drops.
/// - Tracks `slackLength` (excess tape beyond taut path) so convergence cleanly reaches 0.0 mm
///   without collapsing the fixed anchor span between left and right guides.
struct TapePhysics {
    static let particleCount = 28
    static let fixedStep: Double = 1.0 / 120.0
    static let maxSubstepsPerFrame = 4
    static let solverIterations = 6
    static let leftAnchor = SIMD3<Float>(-16.0, 1.5, 7.6)
    static let rightAnchor = SIMD3<Float>(16.0, 1.5, 7.6)
    static let tautSpan: Float = 32.0 // distance between anchors in mm
    static let floorY: Float = -50.0  // simplified lower boundary collision
    static let ribbonHalfWidth: Float = 1.7

    private(set) var positions: [SIMD3<Float>]
    private var prevPositions: [SIMD3<Float>]
    private(set) var slackLength: Float = 0.0 // mm of loose tape beyond tautSpan
    private(set) var isJammed: Bool = false
    private var accumulator: Double = 0.0

    var isSettled: Bool {
        guard isJammed else { return true }
        var maxDelta: Float = 0
        for i in 1..<(positions.count - 1) {
            maxDelta = max(maxDelta, simd_length(positions[i] - prevPositions[i]))
        }
        return maxDelta < 0.015
    }

    init() {
        var pts: [SIMD3<Float>] = []
        for i in 0..<Self.particleCount {
            let t = Float(i) / Float(Self.particleCount - 1)
            pts.append(simd_mix(Self.leftAnchor, Self.rightAnchor, SIMD3<Float>(repeating: t)))
        }
        self.positions = pts
        self.prevPositions = pts
    }

    mutating func triggerJam(initialSlack: Float = 44.0) {
        isJammed = true
        slackLength = max(8.0, min(initialSlack, 80.0))
        accumulator = 0
        // Seed initial loose loop hanging below the cassette bay
        for i in 0..<Self.particleCount {
            let t = Float(i) / Float(Self.particleCount - 1)
            let base = simd_mix(Self.leftAnchor, Self.rightAnchor, SIMD3<Float>(repeating: t))
            let droop = sin(t * .pi) * (slackLength * 0.52)
            let wave = sin(t * .pi * 3.0) * 3.2
            let p = SIMD3<Float>(base.x + wave, max(Self.floorY, base.y - droop), base.z + sin(t * .pi) * 1.4)
            positions[i] = p
            prevPositions[i] = p
        }
    }

    mutating func reset() {
        isJammed = false
        slackLength = 0
        accumulator = 0
        for i in 0..<Self.particleCount {
            let t = Float(i) / Float(Self.particleCount - 1)
            let p = simd_mix(Self.leftAnchor, Self.rightAnchor, SIMD3<Float>(repeating: t))
            positions[i] = p
            prevPositions[i] = p
        }
    }

    mutating func resetAccumulator() {
        accumulator = 0
    }

    /// Winds loose tape back onto the reel. Positive `deltaRadians` retracts slack; negative slightly loosens (clamped).
    /// Returns `true` if slack just converged to 0 (tape taut & ready to resume).
    @discardableResult
    mutating func wind(deltaRadians: Float) -> Bool {
        guard isJammed, deltaRadians.isFinite else { return false }
        let mmPerRad: Float = 6.2
        slackLength = min(max(0, slackLength - deltaRadians * mmPerRad), 80.0)
        if slackLength <= 0.5 {
            reset()
            return true
        }
        return false
    }

    mutating func step(dt rawDt: Double) {
        guard isJammed, rawDt.isFinite, rawDt > 0 else { return }
        accumulator = min(accumulator + min(rawDt, 0.05), Self.fixedStep * Double(Self.maxSubstepsPerFrame))
        var steps = 0
        while accumulator >= Self.fixedStep && steps < Self.maxSubstepsPerFrame {
            stepFixed(dt: Float(Self.fixedStep))
            accumulator -= Self.fixedStep
            steps += 1
        }
    }

    private mutating func stepFixed(dt: Float) {
        let count = Self.particleCount
        let totalLen = Self.tautSpan + slackLength
        let restSeg = totalLen / Float(count - 1)
        let gravity = SIMD3<Float>(0, -280.0, 0) // mm/s^2
        let damping: Float = 0.96

        // 1. Verlet integration
        for i in 1..<(count - 1) {
            let vel = (positions[i] - prevPositions[i]) * damping
            prevPositions[i] = positions[i]
            positions[i] += vel + gravity * (dt * dt)
        }
        positions[0] = Self.leftAnchor
        positions[count - 1] = Self.rightAnchor

        // 2. XPBD distance + mild bending + boundary constraints
        let bendRest = restSeg * 2.0
        for _ in 0..<Self.solverIterations {
            // Distance constraints
            for i in 0..<(count - 1) {
                let p0 = positions[i]
                let p1 = positions[i + 1]
                let diff = p1 - p0
                let dist = max(simd_length(diff), 1e-4)
                let corr = diff * ((dist - restSeg) / dist)
                let w0: Float = (i == 0) ? 0 : 1
                let w1: Float = (i + 1 == count - 1) ? 0 : 1
                let wSum = w0 + w1
                if wSum > 0 {
                    positions[i] += corr * (w0 / wSum)
                    positions[i + 1] -= corr * (w1 / wSum)
                }
            }
            // Soft bending resistance (gives authentic polyester tape curl)
            for i in 0..<(count - 2) {
                let p0 = positions[i]
                let p2 = positions[i + 2]
                let diff = p2 - p0
                let dist = max(simd_length(diff), 1e-4)
                if dist < bendRest * 0.85 {
                    let corr = diff * ((dist - bendRest * 0.85) / dist) * 0.18
                    if i > 0 { positions[i] += corr * 0.5 }
                    if i + 2 < count - 1 { positions[i + 2] -= corr * 0.5 }
                }
            }
            // Boundary & Z-plane containment
            for i in 1..<(count - 1) {
                if positions[i].y < Self.floorY {
                    positions[i].y = Self.floorY
                }
                positions[i].x = min(max(positions[i].x, -44.0), 44.0)
                positions[i].z = min(max(positions[i].z, 7.2), 10.2)
            }
            positions[0] = Self.leftAnchor
            positions[count - 1] = Self.rightAnchor
        }
    }

    /// Generates triangle-list vertices for Metal Ribbon rendering.
    func buildRibbonTriangles() -> [(position: SIMD3<Float>, normal: SIMD3<Float>)] {
        guard isJammed, positions.count >= 2 else { return [] }
        var out: [(SIMD3<Float>, SIMD3<Float>)] = []
        out.reserveCapacity((positions.count - 1) * 6)
        let viewAxis = SIMD3<Float>(0, 0, 1)
        for i in 0..<(positions.count - 1) {
            let p0 = positions[i]
            let p1 = positions[i + 1]
            let tangent = simd_normalize(p1 - p0)
            let side = simd_normalize(simd_cross(tangent, viewAxis))
            let hw = Self.ribbonHalfWidth
            let a = p0 - side * hw
            let b = p0 + side * hw
            let c = p1 - side * hw
            let d = p1 + side * hw
            let n = SIMD3<Float>(side.y * 0.25, -side.x * 0.25, 0.96)
            out.append((a, n)); out.append((b, n)); out.append((c, n))
            out.append((b, n)); out.append((d, n)); out.append((c, n))
        }
        return out
    }
}
