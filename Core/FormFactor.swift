import Foundation

/// Multi-form-factor & Foldable Hinge State Machine (E07 / B03 / H05).
/// Angle intervals (degrees):
/// - Closed: [0, 20]
/// - Hysteresis band: (20, 75) -> keeps previous stable posture (defaults to Closed initially)
/// - Laptop: [75, 130)
/// - Open: [130, 180]
/// - Tent: explicit toggle with clean exit back to angle-derived posture.
enum FoldablePosture: String, CaseIterable, Equatable, Sendable {
    case closed
    case laptop
    case open
    case tent

    var displayTitleZH: String {
        switch self {
        case .closed: return "合盖播放 (Closed)"
        case .laptop: return "桌面半折 (Laptop)"
        case .open: return "展开选带 (Open)"
        case .tent: return "帐篷选带 (Tent)"
        }
    }

    var displayTitleEN: String {
        switch self {
        case .closed: return "Closed"
        case .laptop: return "Laptop Mode"
        case .open: return "Open"
        case .tent: return "Tent Mode"
        }
    }
}

struct FoldableHingeState {
    enum Action: Equatable, Sendable {
        case pauseOnOpen
        case consumeClosePlayIntent(source: PlaybackSourceType, load: UInt64, command: UInt64)
    }

    struct ClosePlayIntent: Equatable, Sendable {
        let source: PlaybackSourceType
        let load: UInt64
        let command: UInt64
    }

    private(set) var angleDegrees: Double = 0
    private(set) var posture: FoldablePosture = .closed
    private(set) var isTentOverride: Bool = false
    private(set) var pendingCloseIntent: ClosePlayIntent?

    /// Arms a one-shot play-on-close intent (B02: only allowed for local/authorized sources!).
    mutating func armClosePlayIntent(source: PlaybackSourceType, load: UInt64, command: UInt64) {
        guard source.capabilities.supportsAutoPlayOnClose else {
            pendingCloseIntent = nil
            return
        }
        pendingCloseIntent = ClosePlayIntent(source: source, load: load, command: command)
    }

    /// Revokes any pending close-to-play intent (Stop, Eject, tape switch, jam, interrupt, error, relaunch).
    mutating func revokeClosePlayIntent() {
        pendingCloseIntent = nil
    }

    mutating func setTentMode(_ enabled: Bool) -> [Action] {
        isTentOverride = enabled
        if enabled {
            let wasClosed = (posture == .closed)
            posture = .tent
            return wasClosed ? [.pauseOnOpen] : []
        } else {
            return updateAngle(angleDegrees)
        }
    }

    /// Updates continuous fold angle [0...180] with complete interval coverage & hysteresis in (20, 75).
    mutating func updateAngle(_ rawDegrees: Double) -> [Action] {
        guard rawDegrees.isFinite else { return [] }
        let clamped = min(max(0, rawDegrees), 180)
        angleDegrees = clamped
        guard !isTentOverride else { return [] }

        let prev = posture
        let next: FoldablePosture
        if clamped <= 20.0 {
            next = .closed
        } else if clamped < 75.0 {
            // Hysteresis band (20, 75): retain previous stable posture (default Closed if coming from Tent)
            next = (prev == .tent) ? .closed : prev
        } else if clamped < 130.0 {
            next = .laptop
        } else {
            next = .open
        }

        posture = next
        if prev != .open && next == .open {
            return [.pauseOnOpen]
        }
        if prev != .closed && next == .closed, let intent = pendingCloseIntent {
            pendingCloseIntent = nil
            return [.consumeClosePlayIntent(source: intent.source, load: intent.load, command: intent.command)]
        }
        return []
    }
}
