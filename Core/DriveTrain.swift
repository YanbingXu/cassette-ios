import Foundation

/// V05: Physically grounded gear train kinematics for C-03 Clear Edition.
/// Pitch circles touch cleanly:
/// - Left drive gear (14 teeth, r=8.4 mm) at x=-15.0
/// - Center idler gear (11 teeth, r=6.6 mm) at x=0.0  (distance = 15.0 = 8.4 + 6.6 mm)
/// - Right drive gear (14 teeth, r=8.4 mm) at x=+15.0 (distance = 15.0 = 6.6 + 8.4 mm)
/// Meshing neighbors rotate in exact opposite directions with inverse tooth-count ratios!
struct DriveTrainKinematics: Equatable, Sendable {
    static let leftTeeth: Float = 14
    static let idlerTeeth: Float = 11
    static let rightTeeth: Float = 14

    let leftGearAngle: Float
    let idlerGearAngle: Float
    let rightGearAngle: Float
    let flywheelAngle: Float

    static func compute(supplyAngle: Float, takeUpAngle: Float) -> DriveTrainKinematics {
        // Left gear driven by supply shaft; idler meshes with left gear (opposite direction, 14/11 ratio);
        // right gear meshes with idler (same direction as left, 11/14 ratio back to 1:1).
        let left = supplyAngle * 0.85
        let idler = -left * (leftTeeth / idlerTeeth) + (.pi / idlerTeeth)
        let right = left + (.pi / rightTeeth)
        let flywheel = (supplyAngle + takeUpAngle) * 1.45
        return DriveTrainKinematics(
            leftGearAngle: left,
            idlerGearAngle: idler,
            rightGearAngle: right,
            flywheelAngle: flywheel
        )
    }
}
