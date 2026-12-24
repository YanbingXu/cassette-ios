import CoreGraphics
import Foundation

/// S06 / P1-C: Pure-Swift circular reel winding state machine.
/// - Binds to the nearest reel center (left or right) at gesture start.
/// - Clears `lastAngle` whenever the finger enters the center deadzone (prevents angle jump on exit!).
/// - Resets cleanly on gesture end, cancellation, or tape load change.
struct WindingGestureState: Equatable, Sendable {
    let deadzoneRadius: Double
    let maxStartRadius: Double

    private(set) var activeReelIsLeft: Bool?
    private(set) var lastAngle: Double?

    init(deadzoneRadius: Double = 14.0, maxStartRadius: Double = 140.0) {
        self.deadzoneRadius = deadzoneRadius
        self.maxStartRadius = maxStartRadius
    }

    mutating func reset() {
        activeReelIsLeft = nil
        lastAngle = nil
    }

    /// Processes a drag sample and returns signed angular delta in radians (clockwise positive in UI coords),
    /// or `nil` if inside deadzone / out of start range / first sample.
    mutating func update(
        location: CGPoint,
        startLocation: CGPoint,
        leftCenter: CGPoint,
        rightCenter: CGPoint
    ) -> Float? {
        if activeReelIsLeft == nil {
            let dL = hypot(Double(startLocation.x - leftCenter.x), Double(startLocation.y - leftCenter.y))
            let dR = hypot(Double(startLocation.x - rightCenter.x), Double(startLocation.y - rightCenter.y))
            guard min(dL, dR) <= maxStartRadius else { return nil }
            activeReelIsLeft = (dL <= dR)
        }

        let center = (activeReelIsLeft == true) ? leftCenter : rightCenter
        let dx = Double(location.x - center.x)
        let dy = Double(location.y - center.y)
        let r = hypot(dx, dy)

        // P1-C fix: Clear `lastAngle` inside deadzone so leaving the deadzone never causes a spike!
        guard r > deadzoneRadius else {
            lastAngle = nil
            return nil
        }

        let angle = atan2(dy, dx)
        defer { lastAngle = angle }
        guard let prev = lastAngle else { return nil }

        var delta = angle - prev
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        return Float(delta)
    }
}
