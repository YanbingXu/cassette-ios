import Foundation
import simd

enum ChassisTheme: UInt32, CaseIterable, Codable, Equatable, Sendable {
    case t01Silver = 0
    case b02BlueSilver = 1
    case c03Transparent = 2

    var l10nKey: String {
        switch self {
        case .t01Silver: return "theme.t01"
        case .b02BlueSilver: return "theme.b02"
        case .c03Transparent: return "theme.c03"
        }
    }

    var modelCode: String {
        switch self {
        case .t01Silver: return "T-01"
        case .b02BlueSilver: return "B-02"
        case .c03Transparent: return "C-03"
        }
    }

    var editionSubtitle: String {
        switch self {
        case .t01Silver: return "PORTABLE STEREO"
        case .b02BlueSilver: return "RETRO BLUE EDITION"
        case .c03Transparent: return "CLEAR EDITION"
        }
    }
}

struct MaterialScene {
    // Millimeters. +Y points up and +Z faces the camera.
    // The door hinge runs parallel to X at (0, 42, 4.4).
    static let doorHinge = SIMD3<Float>(0, 42, 4.4)
    static let leftReelCenter = SIMD3<Float>(-15, 13, 6.45)
    static let rightReelCenter = SIMD3<Float>(15, 13, 6.45)
    // V05: Exact pitch-circle meshing gear train (15.0 mm center-to-center = 8.4 + 6.6 mm!)
    static let leftGearCenter = SIMD3<Float>(-15.0, -9.5, 2.2)
    static let middleGearCenter = SIMD3<Float>(0.0, -9.5, 2.2)
    static let rightGearCenter = SIMD3<Float>(15.0, -9.5, 2.2)
    static let flywheelCenter = SIMD3<Float>(31.0, -9.5, 1.55)

    enum Surface: UInt32 {
        case aluminum = 0
        case plastic = 1
        case orange = 2
        case window = 3
        case tape = 4
        case hub = 5
        case engraving = 6
        case control = 7
        case led = 8
        case chrome = 9
        case copperPCB = 10
        case translucentShell = 11
        case rubber = 12
    }

    enum Part: UInt32 {
        case chassis = 0
        case door = 1
        case cassetteBody = 2
        case supplyTapePack = 3
        case takeUpTapePack = 4
        case supplyHub = 5
        case takeUpHub = 6
        case key0 = 7   // 3-key: PLAY  | 6-key: REW
        case key1 = 8   // 3-key: STOP  | 6-key: PLAY
        case key2 = 9   // 3-key: EJECT | 6-key: PAUSE
        case key3 = 10  // 6-key: STOP
        case key4 = 11  // 6-key: FWD
        case key5 = 12  // 6-key: EJECT
        case statusLED = 13
        case leftGear = 14
        case rightGear = 15
        case headAssembly = 16
        case frontShell = 17
        case middleGear = 18
        case flywheel = 19
    }

    enum KeyLayout {
        case threeKey
        case sixKey
    }

    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var surface: UInt32
        var part: UInt32
    }

    private(set) var solid: [Vertex] = []
    private(set) var window: [Vertex] = []
    private(set) var translucentFront: [Vertex] = []
    let layout: KeyLayout

    init(layout: KeyLayout = .sixKey) {
        self.layout = layout

        // 1. Rear body, side volume dial trim & internal dark studio PCB (visible in C-03 Transparent Edition)
        plate(.plastic, part: .chassis, x: 0, y: 0, z: -4.2, width: 108, height: 117, depth: 7.4, radius: 8, bevel: 1.6)
        plate(.chrome, part: .chassis, x: 54.4, y: 18.0, z: -1.5, width: 2.2, height: 18.0, depth: 3.4, radius: 0.9, bevel: 0.35, cornerSegments: 3, bevelSteps: 1)
        plate(.copperPCB, part: .chassis, x: 0, y: -4.0, z: 0.4, width: 92, height: 96, depth: 1.4, radius: 5, bevel: 0.4)
        // PCB IC packages & brass standoffs for authentic C-03 interior depth
        plate(.plastic, part: .chassis, x: -29.0, y: -2.0, z: 1.35, width: 9.0, height: 6.5, depth: 0.7, radius: 0.6, bevel: 0.15, cornerSegments: 2, bevelSteps: 1)
        plate(.plastic, part: .chassis, x: -29.0, y: -14.0, z: 1.35, width: 7.5, height: 5.5, depth: 0.7, radius: 0.6, bevel: 0.15, cornerSegments: 2, bevelSteps: 1)
        plate(.rubber, part: .chassis, x: 8.0, y: -9.5, z: 1.35, width: 48.0, height: 1.6, depth: 0.45, radius: 0.6, bevel: 0.1, cornerSegments: 2, bevelSteps: 1)

        // V05: Physically meshing 3-gear drive train + heavy chrome flywheel (14T : 11T : 14T exact pitch touch)
        gear(x: Self.leftGearCenter.x, y: Self.leftGearCenter.y, z: Self.leftGearCenter.z, radius: 8.4, teeth: 14, part: .leftGear)
        gear(x: Self.middleGearCenter.x, y: Self.middleGearCenter.y, z: Self.middleGearCenter.z, radius: 6.6, teeth: 11, part: .middleGear)
        gear(x: Self.rightGearCenter.x, y: Self.rightGearCenter.y, z: Self.rightGearCenter.z, radius: 8.4, teeth: 14, part: .rightGear)
        plate(.chrome, part: .flywheel, x: Self.flywheelCenter.x, y: Self.flywheelCenter.y, z: Self.flywheelCenter.z, width: 17.6, height: 17.6, depth: 1.0, radius: 8.8, bevel: 0.25, cornerSegments: 6, bevelSteps: 1)
        plate(.engraving, part: .flywheel, x: Self.flywheelCenter.x, y: Self.flywheelCenter.y, z: Self.flywheelCenter.z + 0.55, width: 4.2, height: 4.2, depth: 0.25, radius: 2.1, bevel: 0.1, cornerSegments: 3, bevelSteps: 1)
        plate(.plastic, part: .flywheel, x: Self.flywheelCenter.x + 4.8, y: Self.flywheelCenter.y, z: Self.flywheelCenter.z + 0.55, width: 2.2, height: 2.2, depth: 0.25, radius: 1.1, bevel: 0.1, cornerSegments: 3, bevelSteps: 1)

        // 2. Front metal plate (opaque in T-01 / B-02; swapped with translucent polycarbonate shell in C-03)
        let frontPlateMesh = Self.roundedPlate(
            surface: .aluminum, part: .frontShell, x: 0, y: 0, z: 2.8,
            width: 105, height: 114, depth: 4.6, radius: 7, bevel: 1.8
        )
        solid += frontPlateMesh

        // Translucent front shell for C-03 Transparent Edition (front-facing triangles only to avoid double blend)
        var shellMesh = Self.roundedPlate(
            surface: .translucentShell, part: .frontShell, x: 0, y: 0, z: 2.8,
            width: 105, height: 114, depth: 4.6, radius: 7, bevel: 1.8
        )
        shellMesh = shellMesh.enumerated().compactMap { index, vertex in
            let first = index - index % 3
            return shellMesh[first..<(first + 3)].contains { $0.normal.z > 0.01 } ? vertex : nil
        }
        translucentFront = shellMesh

        // 4 corner machine screws (lightweight tessellation for sub-3mm hardware)
        for sx in [-45.5 as Float, 45.5] {
            for sy in [-50.0 as Float, 50.0] {
                plate(.chrome, part: .chassis, x: sx, y: sy, z: 5.25, width: 3.2, height: 3.2, depth: 0.45, radius: 1.6, bevel: 0.16, cornerSegments: 3, bevelSteps: 1)
                plate(.engraving, part: .chassis, x: sx, y: sy, z: 5.52, width: 1.9, height: 0.45, depth: 0.12, radius: 0.1, bevel: 0.04, cornerSegments: 2, bevelSteps: 1)
            }
        }

        // 3. Recessed cassette bay well
        plate(.plastic, part: .chassis, x: 0, y: 18.5, z: 4.1, width: 90, height: 55, depth: 2.7, radius: 6, bevel: 1.0)
        plate(.control, part: .chassis, x: 0, y: 16.5, z: 5.15, width: 72, height: 39, depth: 1.3, radius: 4, bevel: 0.5)

        // Magnetic head + capstan + rubber pinch roller assembly (slides up on Play!)
        plate(.chrome, part: .headAssembly, x: 0, y: -3.2, z: 5.95, width: 11.0, height: 4.6, depth: 1.1, radius: 1.0, bevel: 0.25)
        plate(.rubber, part: .headAssembly, x: 14.5, y: -3.4, z: 5.95, width: 5.6, height: 5.6, depth: 1.1, radius: 2.8, bevel: 0.22)
        plate(.chrome, part: .headAssembly, x: 14.5, y: -3.4, z: 6.55, width: 1.8, height: 1.8, depth: 0.4, radius: 0.9, bevel: 0.1)
        plate(.chrome, part: .headAssembly, x: -14.5, y: -3.4, z: 5.95, width: 4.0, height: 4.0, depth: 1.0, radius: 2.0, bevel: 0.2)

        // Status LED bezel & lens
        plate(.plastic, part: .chassis, x: -37.5, y: -13.5, z: 5.05, width: 5.2, height: 5.2, depth: 0.8, radius: 2.6, bevel: 0.3)
        plate(.led, part: .statusLED, x: -37.5, y: -13.5, z: 5.35, width: 3.4, height: 3.4, depth: 0.5, radius: 1.7, bevel: 0.2)

        // 4. Cassette shell (with 5 micro-screws), 59x10.6mm label strip, tape strip & dynamic reels
        plate(.tape, part: .cassetteBody, x: 0, y: 15.2, z: 5.8, width: 63, height: 31.6, depth: 0.95, radius: 3, bevel: 0.35)
        for (csx, csy) in [(-28.5 as Float, 28.5 as Float), (28.5, 28.5), (-28.5, 2.2), (28.5, 2.2), (0.0, 2.8)] {
            plate(.chrome, part: .cassetteBody, x: csx, y: csy, z: 6.28, width: 1.5, height: 1.5, depth: 0.2, radius: 0.75, bevel: 0.06, cornerSegments: 2, bevelSteps: 1)
        }
        plate(.orange, part: .cassetteBody, x: 0, y: 24.4, z: 6.14, width: 59, height: 10.6, depth: 0.58, radius: 1.0, bevel: 0.20)
        plate(.engraving, part: .cassetteBody, x: 0, y: 11.8, z: 6.16, width: 52, height: 13.6, depth: 0.5, radius: 4.2, bevel: 0.24)
        // Exposed tape strip running along bottom edge of cassette
        plate(.tape, part: .cassetteBody, x: 0, y: 1.1, z: 6.18, width: 44, height: 1.8, depth: 0.35, radius: 0.4, bevel: 0.08)

        reel(x: Self.leftReelCenter.x, y: Self.leftReelCenter.y, defaultRadius: 7.05, packPart: .supplyTapePack, hubPart: .supplyHub)
        reel(x: Self.rightReelCenter.x, y: Self.rightReelCenter.y, defaultRadius: 5.6, packPart: .takeUpTapePack, hubPart: .takeUpHub)

        // 5. Control key recess well (front face at z=5.20mm: visible framing bezel on aluminum plate, safely behind pressed keys at z>=6.7mm) & keys
        plate(.plastic, part: .chassis, x: 0, y: -31.3, z: 4.65, width: 91, height: 23, depth: 1.1, radius: 5, bevel: 0.45)

        switch layout {
        case .threeKey:
            let parts: [Part] = [.key0, .key1, .key2]
            for index in 0..<3 {
                let x = Float(index - 1) * 29
                let surface: Surface = index == 0 ? .orange : .control
                plate(surface, part: parts[index], x: x, y: -31.3, z: 6.5, width: 26.6, height: 19.3, depth: 4, radius: 3.4, bevel: 1.1)
            }
        case .sixKey:
            let parts: [Part] = [.key0, .key1, .key2, .key3, .key4, .key5]
            let step: Float = 14.5
            let startX: Float = -step * 2.5
            for index in 0..<6 {
                let x = startX + Float(index) * step
                let surface: Surface = index == 1 ? .orange : .control
                plate(surface, part: parts[index], x: x, y: -31.3, z: 6.5, width: 13.0, height: 19.3, depth: 4, radius: 2.2, bevel: 0.85)
            }
        }

        // 6. Front acrylic window (part = .door so it swings around doorHinge)
        var glassMesh = MaterialScene.roundedPlate(
            surface: .window, part: .door, x: 0, y: 18.5, z: 7.15, width: 87.4, height: 52.5, depth: 0.95, radius: 5.3, bevel: 0.4
        )
        glassMesh = glassMesh.enumerated().compactMap { index, vertex in
            let first = index - index % 3
            return glassMesh[first..<(first + 3)].contains { $0.normal.z > 0.01 } ? vertex : nil
        }
        window = glassMesh
    }

    private mutating func gear(x: Float, y: Float, z: Float, radius: Float, teeth: Int, part: Part) {
        plate(.chrome, part: part, x: x, y: y, z: z, width: radius * 1.72, height: radius * 1.72, depth: 0.8, radius: radius * 0.86, bevel: 0.18, cornerSegments: 4, bevelSteps: 1)
        plate(.engraving, part: part, x: x, y: y, z: z + 0.42, width: radius * 0.65, height: radius * 0.65, depth: 0.22, radius: radius * 0.32, bevel: 0.08, cornerSegments: 3, bevelSteps: 1)
        for i in 0..<teeth {
            let a = Float(i) * (2.0 * .pi / Float(teeth))
            let tx = x + radius * 0.92 * cos(a)
            let ty = y + radius * 0.92 * sin(a)
            plate(.chrome, part: part, x: tx, y: ty, z: z, width: 1.8, height: 1.8, depth: 0.72, radius: 0.45, bevel: 0.12, cornerSegments: 2, bevelSteps: 1)
        }
    }

    private mutating func reel(x: Float, y: Float, defaultRadius: Float, packPart: Part, hubPart: Part) {
        plate(.tape, part: packPart, x: x, y: y, z: 6.45, width: defaultRadius * 2, height: defaultRadius * 2, depth: 0.30, radius: defaultRadius, bevel: 0.14, cornerSegments: 6, bevelSteps: 2)
        plate(.hub, part: hubPart, x: x, y: y, z: 6.67, width: 7.3, height: 7.3, depth: 0.32, radius: 3.65, bevel: 0.15, cornerSegments: 5, bevelSteps: 2)
        plate(.engraving, part: hubPart, x: x, y: y, z: 6.88, width: 5.0, height: 5.0, depth: 0.28, radius: 2.5, bevel: 0.13, cornerSegments: 4, bevelSteps: 1)
        for tooth in 0..<6 {
            let angle = Float(tooth) * .pi / 3
            plate(.hub, part: hubPart, x: x + 2.4 * cos(angle), y: y + 2.4 * sin(angle), z: 7.04,
                  width: 1.0, height: 1.0, depth: 0.16, radius: 0.22, bevel: 0.07, cornerSegments: 2, bevelSteps: 1)
        }
    }

    private mutating func plate(_ surface: Surface, part: Part, x: Float, y: Float, z: Float, width: Float,
                                height: Float, depth: Float, radius: Float, bevel: Float,
                                cornerSegments: Int = 7, bevelSteps: Int = 3) {
        solid += Self.roundedPlate(surface: surface, part: part, x: x, y: y, z: z, width: width,
                                   height: height, depth: depth, radius: radius, bevel: bevel,
                                   cornerSegments: cornerSegments, bevelSteps: bevelSteps)
    }

    private static func roundedPlate(surface: Surface, part: Part, x: Float, y: Float, z: Float, width: Float,
                                     height: Float, depth: Float, radius: Float, bevel: Float,
                                     cornerSegments: Int = 7, bevelSteps: Int = 3) -> [Vertex] {
        var rings: [[Vertex]] = []
        let seg = max(1, cornerSegments)
        let bSteps = max(1, bevelSteps)
        for side in [-1 as Float, 1] {
            let steps = side < 0 ? Array((0...bSteps).reversed()) : Array(0...bSteps)
            for step in steps {
                let bevelAngle = Float(step) * (.pi / 2) / Float(bSteps)
                let inset = bevel * (1 - cos(bevelAngle))
                var ring: [Vertex] = []
                for (corner, signs) in [SIMD2<Float>(1, 1), [-1, 1], [-1, -1], [1, -1]].enumerated() {
                    for segment in 0...seg {
                        let angle = (Float(corner) + Float(segment) / Float(seg)) * .pi / 2
                        let direction = SIMD2<Float>(cos(angle), sin(angle))
                        let center = signs * (SIMD2<Float>(width, height) * 0.5 - SIMD2<Float>(repeating: radius))
                        let point = center + direction * (radius - inset)
                        ring.append(Vertex(
                            position: [x + point.x, y + point.y, z + side * (depth * 0.5 - bevel + bevel * sin(bevelAngle))],
                            normal: [direction.x * cos(bevelAngle), direction.y * cos(bevelAngle), side * sin(bevelAngle)],
                            surface: surface.rawValue,
                            part: part.rawValue
                        ))
                    }
                }
                rings.append(ring)
            }
        }
        var output: [Vertex] = []
        for ring in 0..<(rings.count - 1) {
            for index in rings[ring].indices {
                let next = (index + 1) % rings[ring].count
                output += [rings[ring][index], rings[ring][next], rings[ring + 1][index],
                           rings[ring][next], rings[ring + 1][next], rings[ring + 1][index]]
            }
        }
        for (ring, normal) in [(rings.first!, SIMD3<Float>(0, 0, -1)), (rings.last!, SIMD3<Float>(0, 0, 1))] {
            let center = Vertex(position: [x, y, ring[0].position.z], normal: normal, surface: surface.rawValue, part: part.rawValue)
            for index in ring.indices {
                let next = (index + 1) % ring.count
                output += normal.z > 0 ? [center, ring[index], ring[next]] : [center, ring[next], ring[index]]
            }
        }
        return output
    }
}
