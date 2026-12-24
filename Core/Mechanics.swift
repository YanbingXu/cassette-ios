import Foundation
import simd

enum TransportKey: Int, CaseIterable, Equatable, Sendable {
    case rew = 0
    case play = 1
    case pause = 2
    case stop = 3
    case fwd = 4
    case eject = 5

    var title: String {
        switch self {
        case .rew: return "倒带"
        case .play: return "播放"
        case .pause: return "暂停"
        case .stop: return "停止"
        case .fwd: return "快进"
        case .eject: return "退带"
        }
    }
}

enum MechanicalEvent: Equatable, Sendable {
    case keyPress(TransportKey)
    case keyLatch(TransportKey)
    case keyRelease(TransportKey)
    case doorOpen
    case doorClose
    case cassetteSeated
}

/// Pure-math reparenting utility guaranteeing zero world-space corner jump across parent changes.
enum SceneTransform {
    static func reparentLocal(oldWorld: simd_float4x4, newParentWorld: simd_float4x4) -> simd_float4x4 {
        simd_inverse(newParentWorld) * oldWorld
    }

    static func doorWorldMatrix(hinge: SIMD3<Float>, angle: Float) -> simd_float4x4 {
        let toOrigin = translation(-hinge)
        let rot = rotationX(angle)
        let back = translation(hinge)
        return back * rot * toOrigin
    }

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(t.x, t.y, t.z, 1)
        ))
    }

    static func rotationX(_ angle: Float) -> simd_float4x4 {
        let c = cos(angle), s = sin(angle)
        return simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }
}

/// Mechanical animation state for door hinge, cassette loading/ejection, and 6 damped keys.
struct DeckMechanics {
    enum DoorMotion: Equatable {
        case closed
        case opening(elapsed: Double)
        case open
        case closing(elapsed: Double, loadInstance: UInt64?)
    }

    enum CassetteMotion: Equatable {
        case absent
        case inserting(elapsed: Double, loadInstance: UInt64)
        case seated(loadInstance: UInt64)
        case flipping(elapsed: Double, loadInstance: UInt64, apexEmitted: Bool)
        case ejecting(elapsed: Double)
    }

    static let openAngle: Float = 0.52 // radians (~30 deg)
    static let openDuration: Double = 0.42
    static let closeDuration: Double = 0.24
    static let insertDuration: Double = 0.28
    static let ejectDuration: Double = 0.26
    static let flipDuration: Double = 0.62
    static let kDown: Double = 38.0
    static let kUp: Double = 26.0
    static let latchThreshold: Float = 0.68
    static let momentaryHold: Double = 0.15

    private(set) var doorMotion: DoorMotion = .closed
    private(set) var cassetteMotion: CassetteMotion = .absent
    private(set) var doorAngle: Float = 0
    private(set) var cassetteOffsetY: Float = 56
    private(set) var cassetteOffsetZ: Float = 0
    private(set) var cassettePitch: Float = 0
    private(set) var cassetteFlipYaw: Float = 0
    private(set) var cassetteVisible: Bool = false

    // Per-key continuous travel [0..1], latched target, and momentary bounce timer
    private(set) var keyTravel: [Float] = Array(repeating: 0, count: 6)
    private var keyLatched: [Bool] = Array(repeating: false, count: 6)
    private var keyMomentaryRemaining: [Double] = Array(repeating: 0, count: 6)
    private var keyCrossedLatch: [Bool] = Array(repeating: false, count: 6)
    private(set) var pendingDoorClosedLoad: UInt64?
    private var pendingFlipApex: Bool = false

    var isAnimating: Bool {
        if case .opening = doorMotion { return true }
        if case .closing = doorMotion { return true }
        if case .inserting = cassetteMotion { return true }
        if case .flipping = cassetteMotion { return true }
        if case .ejecting = cassetteMotion { return true }
        for i in 0..<6 {
            let target: Float = (keyLatched[i] || keyMomentaryRemaining[i] > 0) ? 1.0 : 0.0
            if abs(keyTravel[i] - target) > 0.004 || keyMomentaryRemaining[i] > 0 { return true }
        }
        return false
    }

    mutating func beginLoad(loadInstance: UInt64, skipAnimations: Bool) -> [MechanicalEvent] {
        pendingDoorClosedLoad = nil
        cassetteVisible = true
        if skipAnimations {
            doorMotion = .closed
            doorAngle = 0
            cassetteMotion = .seated(loadInstance: loadInstance)
            cassetteOffsetY = 0
            cassetteOffsetZ = 0
            cassettePitch = 0
            pendingDoorClosedLoad = loadInstance
            return [.cassetteSeated, .doorClose]
        }
        doorMotion = .opening(elapsed: 0)
        cassetteMotion = .inserting(elapsed: 0, loadInstance: loadInstance)
        cassetteOffsetY = 54
        cassetteOffsetZ = 18
        cassettePitch = -0.26
        return [.doorOpen]
    }

    /// G02: 180-degree Side A <-> Side B physical flip ritual (door opens -> cassette rises & spins -> seats -> door closes).
    mutating func beginFlipSide(loadInstance: UInt64, skipAnimations: Bool) -> [MechanicalEvent] {
        var events = releaseAllKeys()
        pendingFlipApex = false
        cassetteVisible = true
        if skipAnimations {
            doorMotion = .closed
            doorAngle = 0
            cassetteMotion = .seated(loadInstance: loadInstance)
            cassetteOffsetY = 0
            cassetteOffsetZ = 0
            cassettePitch = 0
            cassetteFlipYaw = 0
            pendingFlipApex = true
            events.append(.cassetteSeated)
            return events
        }
        doorMotion = .opening(elapsed: 0)
        cassetteMotion = .flipping(elapsed: 0, loadInstance: loadInstance, apexEmitted: false)
        events.append(.doorOpen)
        return events
    }

    mutating func takeFlipApex() -> Bool {
        defer { pendingFlipApex = false }
        return pendingFlipApex
    }

    mutating func beginEject(skipAnimations: Bool) -> [MechanicalEvent] {
        var events: [MechanicalEvent] = releaseAllKeys()
        pendingDoorClosedLoad = nil
        if skipAnimations {
            doorMotion = .closed
            doorAngle = 0
            cassetteMotion = .absent
            cassetteOffsetY = 56
            cassetteOffsetZ = 0
            cassettePitch = 0
            cassetteVisible = false
            events.append(.doorOpen)
            return events
        }
        doorMotion = .opening(elapsed: 0)
        cassetteMotion = .ejecting(elapsed: 0)
        events.append(.doorOpen)
        return events
    }

    mutating func setKeyLatched(_ key: TransportKey, latched: Bool) -> [MechanicalEvent] {
        let idx = key.rawValue
        let wasLatched = keyLatched[idx]
        keyLatched[idx] = latched
        if latched {
            keyMomentaryRemaining[idx] = 0
            if !wasLatched {
                return [.keyPress(key)]
            }
        } else if wasLatched {
            keyCrossedLatch[idx] = false
            return [.keyRelease(key)]
        }
        return []
    }

    mutating func triggerMomentaryPress(_ key: TransportKey) -> [MechanicalEvent] {
        let idx = key.rawValue
        keyMomentaryRemaining[idx] = Self.momentaryHold
        return [.keyPress(key)]
    }

    mutating func releaseAllKeys() -> [MechanicalEvent] {
        var events: [MechanicalEvent] = []
        for key in TransportKey.allCases {
            events += setKeyLatched(key, latched: false)
        }
        return events
    }

    /// Consumes the load instance whose door just finished closing, if any.
    mutating func takeDoorClosedLoad() -> UInt64? {
        defer { pendingDoorClosedLoad = nil }
        return pendingDoorClosedLoad
    }

    mutating func step(dt rawDt: Double) -> [MechanicalEvent] {
        let dt = min(max(rawDt, 0), 0.1)
        var events: [MechanicalEvent] = []

        // 1. Update door & cassette choreography
        switch doorMotion {
        case .closed:
            doorAngle = 0
        case .opening(let elapsed):
            let next = elapsed + dt
            let t = min(next / Self.openDuration, 1.0)
            doorAngle = Self.openAngle * Float(Self.outBack(t))
            if t >= 1.0 {
                doorMotion = .open
                doorAngle = Self.openAngle
            } else {
                doorMotion = .opening(elapsed: next)
            }
        case .open:
            doorAngle = Self.openAngle
        case .closing(let elapsed, let loadInstance):
            let next = elapsed + dt
            let t = min(next / Self.closeDuration, 1.0)
            // Accelerated close to latch
            let eased = t * t
            doorAngle = Self.openAngle * Float(1.0 - eased)
            if t >= 1.0 {
                doorMotion = .closed
                doorAngle = 0
                pendingDoorClosedLoad = loadInstance
                events.append(.doorClose)
            } else {
                doorMotion = .closing(elapsed: next, loadInstance: loadInstance)
            }
        }

        switch cassetteMotion {
        case .absent:
            cassetteVisible = false
            cassetteOffsetY = 56
            cassetteOffsetZ = 0
            cassettePitch = 0
        case .inserting(let elapsed, let loadInstance):
            // V04 6DoF insertion: wait until door swings open, then arc from front-top (+Z/+Y, pitched) into bay!
            if doorAngle >= Self.openAngle * 0.60 || doorMotion == .open {
                let next = elapsed + dt
                let t = min(next / Self.insertDuration, 1.0)
                let eased = 1.0 - pow(1.0 - t, 3.0)
                let bounce = t > 0.85 ? sin((t - 0.85) / 0.15 * .pi) * 0.8 : 0.0
                cassetteOffsetY = Float(54.0 * (1.0 - eased) + bounce)
                // Z clears the front door edge early, then seats flush into z=0
                let zCurve = pow(max(0.0, 1.0 - t * 1.15), 2.0)
                cassetteOffsetZ = Float(18.0 * zCurve)
                cassettePitch = Float(-0.26 * pow(1.0 - t, 2.2))
                if t >= 1.0 {
                    cassetteOffsetY = 0
                    cassetteOffsetZ = 0
                    cassettePitch = 0
                    cassetteMotion = .seated(loadInstance: loadInstance)
                    doorMotion = .closing(elapsed: 0, loadInstance: loadInstance)
                    events.append(.cassetteSeated)
                } else {
                    cassetteMotion = .inserting(elapsed: next, loadInstance: loadInstance)
                }
            }
        case .seated:
            cassetteOffsetY = 0
            cassetteOffsetZ = 0
            cassettePitch = 0
            cassetteFlipYaw = 0
            cassetteVisible = true
        case .flipping(let elapsed, let loadInstance, var apexEmitted):
            if doorAngle >= Self.openAngle * 0.55 || doorMotion == .open {
                let next = elapsed + dt
                let t = min(next / Self.flipDuration, 1.0)
                let arc = sin(t * .pi)
                cassetteOffsetY = Float(28.0 * arc)
                cassetteOffsetZ = Float(22.0 * arc)
                cassettePitch = Float(-0.18 * arc)
                // Rotate 0 -> +pi/2 in first half, swap label at apex (t >= 0.5), then -pi/2 -> 0 in second half so label faces front upright!
                if t < 0.5 {
                    cassetteFlipYaw = Float((t / 0.5) * (.pi * 0.5))
                } else {
                    if !apexEmitted {
                        apexEmitted = true
                        pendingFlipApex = true
                    }
                    cassetteFlipYaw = Float(-(.pi * 0.5) * (1.0 - (t - 0.5) / 0.5))
                }
                if t >= 1.0 {
                    cassetteOffsetY = 0
                    cassetteOffsetZ = 0
                    cassettePitch = 0
                    cassetteFlipYaw = 0
                    cassetteMotion = .seated(loadInstance: loadInstance)
                    doorMotion = .closing(elapsed: 0, loadInstance: nil)
                    events.append(.cassetteSeated)
                } else {
                    cassetteMotion = .flipping(elapsed: next, loadInstance: loadInstance, apexEmitted: apexEmitted)
                }
            }
        case .ejecting(let elapsed):
            if doorAngle >= Self.openAngle * 0.55 || doorMotion == .open {
                let next = elapsed + dt
                let t = min(next / Self.ejectDuration, 1.0)
                cassetteOffsetY = Float(54.0 * (t * t))
                cassetteOffsetZ = Float(16.0 * sin(t * .pi * 0.7))
                cassettePitch = Float(-0.22 * t)
                if t >= 1.0 {
                    cassetteMotion = .absent
                    cassetteVisible = false
                    cassetteOffsetZ = 0
                    cassettePitch = 0
                    doorMotion = .closing(elapsed: 0, loadInstance: nil)
                } else {
                    cassetteMotion = .ejecting(elapsed: next)
                }
            }
        }

        // 2. Update 6 mechanical keys with first-order exponential damping
        for i in 0..<6 {
            if keyMomentaryRemaining[i] > 0 {
                keyMomentaryRemaining[i] = max(0, keyMomentaryRemaining[i] - dt)
            }
            let target: Float = (keyLatched[i] || keyMomentaryRemaining[i] > 0) ? 1.0 : 0.0
            let k = target > keyTravel[i] ? Self.kDown : Self.kUp
            let prev = keyTravel[i]
            let factor = Float(1.0 - exp(-k * dt))
            keyTravel[i] = prev + (target - prev) * factor

            if keyLatched[i] && !keyCrossedLatch[i] && keyTravel[i] >= Self.latchThreshold {
                keyCrossedLatch[i] = true
                if let key = TransportKey(rawValue: i) {
                    events.append(.keyLatch(key))
                }
            }
        }

        return events
    }

    private static func outBack(_ t: Double) -> Double {
        let c1 = 1.70158
        let c3 = c1 + 1.0
        return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)
    }
}
