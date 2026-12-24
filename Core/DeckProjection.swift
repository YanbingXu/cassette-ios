import CoreGraphics
import Foundation
import simd

/// S06: Shared CPU/UI camera projection matching `MaterialRenderer.draw()` & `MaterialStudy.metal`.
/// Guarantees 3D hardware key hit targets and dual-reel centers stay pixel-locked across iPhone/iPad/Foldable.
struct DeckProjection: Sendable {
    let viewSize: CGSize
    let aspect: Double
    let halfHeightMM: Double
    let halfWidthMM: Double

    init(viewSize: CGSize) {
        self.viewSize = viewSize
        let w = Double(max(viewSize.width, 1))
        let h = Double(max(viewSize.height, 1))
        self.aspect = w / h
        self.halfHeightMM = max(68.0, 61.0 / self.aspect)
        self.halfWidthMM = self.aspect * self.halfHeightMM
    }

    /// Projects a world-space point (mm, +Y up) at z ≈ 6.5mm onto SwiftUI view coordinates (+Y down).
    func project(mm: SIMD2<Float>) -> CGPoint {
        let u = 0.5 + Double(mm.x) / (2.0 * halfWidthMM)
        let v = 0.5 - Double(mm.y) / (2.0 * halfHeightMM)
        return CGPoint(x: u * Double(viewSize.width), y: v * Double(viewSize.height))
    }

    var leftReelCenter: CGPoint {
        project(mm: SIMD2<Float>(-15.0, 13.0))
    }

    var rightReelCenter: CGPoint {
        project(mm: SIMD2<Float>(15.0, 13.0))
    }

    /// Returns the 6 physical key hit rects (REW, PLAY, PAUSE, STOP, FWD, EJECT),
    /// ensuring minimum 44x52 pt accessibility hit targets even on narrow iPhones (S06 / P1-B).
    func sixKeyGeometry() -> (stepWidth: Double, hitHeight: Double, centerX: Double, centerY: Double) {
        let rawStep = 14.5 / (2.0 * halfWidthMM) * Double(viewSize.width)
        let step = max(44.0, rawStep)
        // Clamp total width so all 6 keys still fit within view width cleanly
        let clampedStep = min(step, Double(viewSize.width) / 6.0)
        let hitHeight = max(52.0, 22.0 / (2.0 * halfHeightMM) * Double(viewSize.height))
        let centerY = (0.5 - (-31.3) / (2.0 * halfHeightMM)) * Double(viewSize.height)
        return (clampedStep, hitHeight, Double(viewSize.width) * 0.5, centerY)
    }
}
