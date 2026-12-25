import CoreGraphics
import Foundation
import simd

/// S06 / P2-12: Shared CPU/GPU 3D perspective camera projection matching `MaterialStudy.metal`'s `projectPoint(...)`.
/// Guarantees 3D hardware key hit targets and dual-reel centers stay locked even during 3D yaw/pitch inspection orbit!
struct DeckProjection: Sendable {
    let viewSize: CGSize
    let aspect: Double
    let halfHeightMM: Double
    let halfWidthMM: Double
    let yawRad: Double
    let pitchRad: Double

    init(viewSize: CGSize, yawDegrees: Float = 0, pitchDegrees: Float = 0) {
        self.viewSize = viewSize
        let w = Double(max(viewSize.width, 1))
        let h = Double(max(viewSize.height, 1))
        self.aspect = w / h
        self.halfHeightMM = max(68.0, 61.0 / self.aspect)
        self.halfWidthMM = self.aspect * self.halfHeightMM
        self.yawRad = Double(yawDegrees) * .pi / 180.0
        self.pitchRad = Double(pitchDegrees) * .pi / 180.0
    }

    /// Projects a 3D world-space point (mm, +Y up, +Z toward viewer) using the exact GPU perspective formula.
    func project3D(mm: SIMD3<Float>) -> CGPoint {
        let sinY = sin(yawRad), cosY = cos(yawRad)
        let sinP = sin(pitchRad), cosP = cos(pitchRad)
        let sx = Double(mm.x)
        let sy = Double(mm.y)
        let sz = Double(mm.z) - 3.0

        let rx = cosY * sx - sinY * sz
        let rz1 = sinY * sx + cosY * sz
        let ry = cosP * sy - sinP * rz1
        let depth = sinP * sy + cosP * rz1

        let persp = 1.0 / max(0.55, 1.0 - depth / 480.0)
        let ndcX = (rx / halfWidthMM) * persp
        let ndcY = (ry / halfHeightMM) * persp
        let u = 0.5 + 0.5 * ndcX
        let v = 0.5 - 0.5 * ndcY
        return CGPoint(x: u * Double(viewSize.width), y: v * Double(viewSize.height))
    }

    /// Convenience 2D projection at front key/reel depth plane (`z = 6.5 mm`).
    func project(mm: SIMD2<Float>) -> CGPoint {
        project3D(mm: SIMD3<Float>(mm.x, mm.y, 6.5))
    }

    var leftReelCenter: CGPoint {
        project3D(mm: SIMD3<Float>(-15.0, 13.0, 6.45))
    }

    var rightReelCenter: CGPoint {
        project3D(mm: SIMD3<Float>(15.0, 13.0, 6.45))
    }

    /// Returns the 6 physical key hit rects (REW, PLAY, PAUSE, STOP, FWD, EJECT),
    /// ensuring minimum 44x52 pt accessibility hit targets even on narrow iPhones (S06 / P1-B / P2-12).
    func sixKeyGeometry() -> (stepWidth: Double, hitHeight: Double, centerX: Double, centerY: Double) {
        let leftEdge = project3D(mm: SIMD3<Float>(-36.25, -31.3, 8.2))
        let rightEdge = project3D(mm: SIMD3<Float>(36.25, -31.3, 8.2))
        let centerPt = project3D(mm: SIMD3<Float>(0.0, -31.3, 8.2))
        let rawStep = abs(rightEdge.x - leftEdge.x) / 5.0
        let step = max(44.0, rawStep)
        let clampedStep = min(step, Double(viewSize.width) / 6.0)
        let hitHeight = max(52.0, 22.0 / (2.0 * halfHeightMM) * Double(viewSize.height))
        return (clampedStep, hitHeight, centerPt.x, centerPt.y)
    }
}
