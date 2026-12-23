import Foundation
import simd
#if os(iOS)
import CoreMotion
import UIKit
#endif

@MainActor
final class MotionController: ObservableObject {
    @Published private(set) var pitchRadians: Float = 0
    @Published private(set) var rollRadians: Float = 0
    @Published private(set) var sensorAvailable: Bool = false

    var isEnabled: Bool = true {
        didSet { updateSensorState() }
    }
    var reduceMotionOverride: Bool = false {
        didSet { updateSensorState() }
    }

    private let maxTiltRadians: Float = 22 * .pi / 180
    private let smoothing: Float = 0.14
    private var referencePitch: Double?
    private var referenceRoll: Double?
    private var manualPitch: Float = 0
    private var manualRoll: Float = 0

    #if os(iOS)
    private let manager = CMMotionManager()
    #endif

    init() {
        #if os(iOS)
        sensorAvailable = manager.isDeviceMotionAvailable
        #else
        sensorAvailable = false
        #endif
    }

    var effectiveDynamicMotionEnabled: Bool {
        guard isEnabled, !reduceMotionOverride else { return false }
        #if os(iOS)
        return !UIAccessibility.isReduceMotionEnabled
        #else
        return true
        #endif
    }

    func setManualTilt(pitchDegrees: Float, rollDegrees: Float) {
        manualPitch = clampTilt(pitchDegrees * .pi / 180)
        manualRoll = clampTilt(rollDegrees * .pi / 180)
        if !sensorAvailable {
            pitchRadians = effectiveDynamicMotionEnabled ? manualPitch : 0
            rollRadians = effectiveDynamicMotionEnabled ? manualRoll : 0
        }
    }

    func recenter() {
        referencePitch = nil
        referenceRoll = nil
        if !sensorAvailable {
            manualPitch = 0
            manualRoll = 0
            pitchRadians = 0
            rollRadians = 0
        }
    }

    func start() {
        updateSensorState()
    }

    func stop() {
        #if os(iOS)
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
        #endif
    }

    var environmentRotation: simd_float4x4 {
        guard effectiveDynamicMotionEnabled else { return matrix_identity_float4x4 }
        return Self.rotationMatrix(pitch: pitchRadians, roll: rollRadians)
    }

    static func rotationMatrix(pitch: Float, roll: Float) -> simd_float4x4 {
        // Inverse device tilt rotates the studio environment around X (pitch) and Y (roll).
        let cp = cos(-pitch), sp = sin(-pitch)
        let cr = cos(-roll), sr = sin(-roll)
        let rotX = simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, cp, sp, 0),
            SIMD4<Float>(0, -sp, cp, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
        let rotY = simd_float4x4(columns: (
            SIMD4<Float>(cr, 0, -sr, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(sr, 0, cr, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
        return rotY * rotX
    }

    private func updateSensorState() {
        guard effectiveDynamicMotionEnabled else {
            stop()
            pitchRadians = 0
            rollRadians = 0
            return
        }
        #if os(iOS)
        guard manager.isDeviceMotionAvailable else {
            pitchRadians = manualPitch
            rollRadians = manualRoll
            return
        }
        guard !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let p = motion.attitude.pitch
            let r = motion.attitude.roll
            if self.referencePitch == nil {
                self.referencePitch = p
                self.referenceRoll = r
            }
            let targetPitch = self.clampTilt(Float(p - (self.referencePitch ?? p)))
            let targetRoll = self.clampTilt(Float(r - (self.referenceRoll ?? r)))
            self.pitchRadians += (targetPitch - self.pitchRadians) * self.smoothing
            self.rollRadians += (targetRoll - self.rollRadians) * self.smoothing
        }
        #else
        pitchRadians = manualPitch
        rollRadians = manualRoll
        #endif
    }

    private func clampTilt(_ value: Float) -> Float {
        min(max(-maxTiltRadians, value), maxTiltRadians)
    }
}
