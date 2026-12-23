import Foundation

struct MediaAnchor {
    let offset: Double
    let playerSample: Int64
    let sampleRate: Double

    func position(at sample: Int64) -> Double {
        guard sampleRate.isFinite, sampleRate > 0, sample > playerSample else { return offset }
        return offset + (Double(sample) - Double(playerSample)) / sampleRate
    }
}

struct ReelGeometry {
    let hubRadius: Double
    let fullRadius: Double
    let speed: Double

    func pose(at position: Double, duration: Double) -> Pose {
        guard duration.isFinite, duration > 0, position.isFinite else {
            return Pose(supplyRadius: fullRadius, takeUpRadius: hubRadius, supplyAngle: 0, takeUpAngle: 0)
        }
        let elapsed = min(max(0, position), duration)
        let fraction = elapsed / duration
        let hubSquared = hubRadius * hubRadius
        let fullSquared = fullRadius * fullRadius
        let supply = sqrt((1 - fraction) * fullSquared + fraction * hubSquared)
        let takeUp = sqrt((1 - fraction) * hubSquared + fraction * fullSquared)
        // Rationalized integral of v/r. The limit for equal radii is v*t/r.
        let circumferenceAngle = 2 * Double.pi
        let supplyAngle = (2 * speed * elapsed / (fullRadius + supply)).truncatingRemainder(dividingBy: circumferenceAngle)
        let takeUpAngle = (2 * speed * elapsed / (hubRadius + takeUp)).truncatingRemainder(dividingBy: circumferenceAngle)
        return Pose(supplyRadius: supply, takeUpRadius: takeUp, supplyAngle: supplyAngle, takeUpAngle: takeUpAngle)
    }

    struct Pose {
        let supplyRadius: Double
        let takeUpRadius: Double
        let supplyAngle: Double
        let takeUpAngle: Double
    }
}
