import Foundation

struct Deck {
    enum Phase: Equatable {
        case empty, loading, failed, ready, starting, playing, paused, seeking, jammed
    }
    enum Door: Equatable { case empty, closing, closed }
    enum PreviewDirection: Int, Equatable { case rewind = -1, forward = 1 }

    struct Ticket: Equatable, Sendable {
        let load: UInt64
        let command: UInt64
    }

    struct Snapshot: Equatable {
        let tape: String
        let revision: Ticket
        let track: Int
        let duration: Double
        let position: Double
        let previewPosition: Double?
        let phase: Phase
        let playLatched: Bool
        let pauseLatched: Bool
        let atEnd: Bool
        let hostTime: UInt64?
    }

    enum Effect: Equatable {
        case prepare(Ticket)
        case start(Ticket, Int, Double)
        case seek(Ticket, Int, Double, resume: Bool)
        case pauseAudio
        case halt
        case eject
        case playLatched
        case saveResume(tape: String, track: Int, offset: Double)
        case clearResume(tape: String)
    }

    static let shortStepSeconds: Double = 10.0
    static let previewSpeedMultiplier: Double = 8.0

    private(set) var phase = Phase.empty
    private(set) var door = Door.empty
    private(set) var tape: String?
    private(set) var latched = false
    private(set) var pauseLatched = false
    private(set) var load: UInt64 = 0
    private var command: UInt64 = 0
    private var preparation: Ticket?
    private(set) var durations: [Double] = []
    private(set) var optionalDurations: [Double?] = []
    private(set) var hasUnknownDuration: Bool = false
    private(set) var failedTrackIndex: Int? = nil
    private(set) var track = 0
    private(set) var offset = 0.0
    private var sampleHostTime: UInt64?
    private var resumeAfterSeek = false
    private(set) var atEnd = false

    // Preview (long-press REW / FWD) state — kept separate from confirmed position
    private(set) var previewDirection: PreviewDirection?
    private(set) var previewPosition: Double?
    private var previewRestorePlaying = false

    var ticket: Ticket { Ticket(load: load, command: command) }

    var totalDuration: Double { durations.reduce(0, +) }

    var confirmedPosition: Double {
        guard !durations.isEmpty else { return 0 }
        return durations.prefix(track).reduce(0, +) + offset
    }

    var canPreviousTrack: Bool {
        !durations.isEmpty && track > 0 && phase != .empty && phase != .loading && phase != .failed && phase != .jammed
    }

    var canNextTrack: Bool {
        !durations.isEmpty && track + 1 < durations.count && phase != .empty && phase != .loading && phase != .failed && phase != .jammed
    }

    var snapshot: Snapshot? {
        guard let tape else { return nil }
        return Snapshot(
            tape: tape,
            revision: ticket,
            track: track,
            duration: totalDuration,
            position: confirmedPosition,
            previewPosition: previewPosition,
            phase: phase,
            playLatched: latched,
            pauseLatched: pauseLatched,
            atEnd: atEnd,
            hostTime: sampleHostTime
        )
    }

    // MARK: - Loading & Preparation

    mutating func loadTape(_ id: String) -> [Effect] {
        guard phase == .empty else { return [] }
        load += 1
        tape = id
        door = .closing
        atEnd = false
        hasUnknownDuration = false
        clearPreviewState()
        return beginPreparation()
    }

    mutating func closeDoor(load instance: UInt64) {
        guard instance == load, door == .closing else { return }
        door = .closed
        becomeReadyIfPrepared()
    }

    mutating func retry() -> [Effect] {
        guard phase == .failed else { return [] }
        durations = []
        track = 0
        offset = 0
        atEnd = false
        hasUnknownDuration = false
        return beginPreparation()
    }

    mutating func prepared(
        _ callback: Ticket,
        durations trackDurations: [Double],
        initialTrack: Int = 0,
        initialOffset: Double = 0
    ) {
        preparedOptional(callback, durations: trackDurations.map { Optional($0) }, initialTrack: initialTrack, initialOffset: initialOffset)
    }

    /// H03: Supports optional durations (e.g. MusicKit Song.duration == nil).
    /// Nil durations fall back to safe nominal positive placeholder while flagging `hasUnknownDuration`.
    mutating func preparedOptional(
        _ callback: Ticket,
        durations optionalDurations: [Double?],
        initialTrack: Int = 0,
        initialOffset: Double = 0
    ) {
        guard preparation == callback else { return }
        preparation = nil
        guard !optionalDurations.isEmpty else {
            phase = .failed
            return
        }
        var resolved: [Double] = []
        var anyUnknown = false
        for item in optionalDurations {
            if let d = item {
                guard d.isFinite, d > 0 else {
                    phase = .failed
                    return
                }
                resolved.append(d)
            } else {
                anyUnknown = true
                resolved.append(180.0) // Safe nominal fallback when catalog duration is nil
            }
        }
        guard resolved.reduce(0, +).isFinite else {
            phase = .failed
            return
        }
        durations = resolved
        self.optionalDurations = optionalDurations
        hasUnknownDuration = anyUnknown
        failedTrackIndex = nil
        if resolved.indices.contains(initialTrack), initialOffset.isFinite {
            track = initialTrack
            offset = min(max(0, initialOffset), resolved[initialTrack])
        } else {
            track = 0
            offset = 0
        }
        atEnd = (!anyUnknown && track == durations.count - 1 && offset >= durations[track])
        becomeReadyIfPrepared()
    }

    // MARK: - Transport Controls

    mutating func play() -> [Effect] {
        if phase == .paused {
            clearPreviewState()
            pauseLatched = false
            phase = .starting
            return [.start(nextCommand(), track, offset)]
        }
        guard phase == .ready else { return [] }
        if atEnd {
            track = 0
            offset = 0
            atEnd = false
        }
        phase = .starting
        return [.start(nextCommand(), track, offset)]
    }

    mutating func playbackStarted(_ callback: Ticket, success: Bool) -> [Effect] {
        guard callback == ticket, phase == .starting else { return [] }
        phase = success ? .playing : .failed
        latched = success
        pauseLatched = false
        return success ? [.playLatched] : [.halt]
    }

    mutating func pause() -> [Effect] {
        // H06: Pause during preview MUST revoke previewRestorePlaying even though phase is already .paused!
        if previewDirection != nil {
            clearPreviewState()
            _ = nextCommand()
            phase = .paused
            latched = true
            pauseLatched = true
            resumeAfterSeek = false
            var effects: [Effect] = [.pauseAudio]
            if let tape, !atEnd {
                effects.append(.saveResume(tape: tape, track: track, offset: offset))
            }
            return effects
        }
        guard phase == .playing || phase == .starting else { return [] }
        _ = nextCommand()
        clearPreviewState()
        phase = .paused
        latched = true
        pauseLatched = true
        resumeAfterSeek = false
        var effects: [Effect] = [.pauseAudio]
        if let tape, !atEnd {
            effects.append(.saveResume(tape: tape, track: track, offset: offset))
        }
        return effects
    }

    mutating func togglePause() -> [Effect] {
        if phase == .paused && previewDirection == nil { return play() }
        return pause()
    }

    mutating func updatePosition(_ callback: Ticket, track index: Int, offset seconds: Double, hostTime: UInt64) {
        guard callback == ticket, phase == .playing, durations.indices.contains(index),
              seconds.isFinite, index >= track else { return }
        guard index > track || seconds >= offset else { return }
        track = index
        // S04 / P1-A: Do NOT clamp unknown-duration tracks to a fake 180s cap!
        if optionalDurations.indices.contains(index), let knownDur = optionalDurations[index] {
            offset = min(seconds, knownDur)
        } else {
            offset = max(0, seconds)
        }
        sampleHostTime = hostTime
    }

    mutating func seek(track index: Int, offset seconds: Double) -> [Effect] {
        guard phase == .ready || phase == .playing || phase == .paused || phase == .seeking,
              durations.indices.contains(index), seconds.isFinite else { return [] }
        if phase != .seeking { resumeAfterSeek = (phase == .playing) }
        phase = .seeking
        clearPreviewState()
        let clamped = min(max(0, seconds), durations[index])
        return [.seek(nextCommand(), index, clamped, resume: resumeAfterSeek)]
    }

    mutating func seekToTapePosition(_ seconds: Double) -> [Effect] {
        guard !durations.isEmpty, seconds.isFinite else { return [] }
        let mapped = mapTapePosition(seconds)
        return seek(track: mapped.track, offset: mapped.offset)
    }

    mutating func shortSeek(deltaSeconds: Double) -> [Effect] {
        guard phase == .ready || phase == .playing || phase == .paused || phase == .seeking,
              !durations.isEmpty, !hasUnknownDuration else { return [] }
        let target = min(max(0, confirmedPosition + deltaSeconds), totalDuration)
        return seekToTapePosition(target)
    }

    mutating func nextTrack() -> [Effect] {
        guard canNextTrack else { return [] }
        return seek(track: track + 1, offset: 0)
    }

    mutating func previousTrack() -> [Effect] {
        guard canPreviousTrack else { return [] }
        return seek(track: track - 1, offset: 0)
    }

    mutating func selectTrack(_ index: Int) -> [Effect] {
        guard phase != .jammed, durations.indices.contains(index) else { return [] }
        return seek(track: index, offset: 0)
    }

    // MARK: - Long-Press Muted Preview (REW / FWD)

    mutating func beginPreview(_ direction: PreviewDirection) -> [Effect] {
        guard phase == .ready || phase == .playing || phase == .paused, !hasUnknownDuration else { return [] }
        previewRestorePlaying = (phase == .playing)
        previewDirection = direction
        previewPosition = confirmedPosition
        if phase == .playing {
            _ = nextCommand()
            phase = .paused
            return [.pauseAudio]
        }
        return []
    }

    mutating func updatePreview(dt: Double) {
        guard let dir = previewDirection, let current = previewPosition, dt > 0, dt.isFinite else { return }
        let next = current + Double(dir.rawValue) * Self.previewSpeedMultiplier * dt
        previewPosition = min(max(0, next), totalDuration)
    }

    mutating func commitPreview() -> [Effect] {
        guard let target = previewPosition else { return [] }
        let shouldResume = previewRestorePlaying
        clearPreviewState()
        let mapped = mapTapePosition(target)
        resumeAfterSeek = shouldResume
        phase = .seeking
        return [.seek(nextCommand(), mapped.track, mapped.offset, resume: shouldResume)]
    }

    mutating func cancelPreview() -> [Effect] {
        guard previewDirection != nil else { return [] }
        let shouldResume = previewRestorePlaying
        clearPreviewState()
        if shouldResume && phase == .paused {
            phase = .starting
            pauseLatched = false
            return [.start(nextCommand(), track, offset)]
        }
        return []
    }

    mutating func seekFinished(_ callback: Ticket, track index: Int, offset seconds: Double) {
        guard callback == ticket, phase == .seeking, durations.indices.contains(index),
              seconds.isFinite, seconds >= 0, seconds <= durations[index] else { return }
        track = index
        offset = seconds
        atEnd = (!hasUnknownDuration && index == durations.count - 1 && offset >= durations[index])
        if atEnd {
            phase = .ready
            latched = false
            pauseLatched = false
        } else if resumeAfterSeek {
            phase = .playing
            latched = true
            pauseLatched = false
        } else {
            if pauseLatched {
                phase = .paused
                latched = true
            } else {
                phase = .ready
                latched = false
            }
        }
        resumeAfterSeek = false
    }

    // MARK: - Jam / Unjam (H08)

    /// Enters tape-jammed state bound to current load instance:
    /// freezes confirmed position, revokes preview/seek/pending play, blocks Play until unjammed.
    mutating func triggerJam() -> [Effect] {
        guard phase == .ready || phase == .playing || phase == .paused || phase == .starting || phase == .seeking else {
            return []
        }
        _ = nextCommand()
        clearPreviewState()
        resumeAfterSeek = false
        phase = .jammed
        latched = false
        pauseLatched = false
        var effects: [Effect] = [.halt]
        if let tape, !atEnd {
            effects.append(.saveResume(tape: tape, track: track, offset: offset))
        }
        return effects
    }

    /// Transitions smoothly back to READY after slack tape is fully wound back.
    /// Does not modify confirmed media position.
    mutating func clearJam(load instance: UInt64) {
        guard instance == load, phase == .jammed else { return }
        phase = .ready
        latched = false
        pauseLatched = false
    }

    // MARK: - Natural End vs Cross-Track Failure (H07)

    mutating func playbackEnded(_ callback: Ticket) -> [Effect] {
        guard callback == ticket, phase == .playing, let lastDuration = durations.last else { return [] }
        track = durations.count - 1
        offset = lastDuration
        atEnd = true
        let currentTape = tape
        _ = nextCommand()
        clearPreviewState()
        phase = .ready
        latched = false
        pauseLatched = false
        resumeAfterSeek = false
        var effects: [Effect] = [.halt]
        if let currentTape {
            effects.append(.clearResume(tape: currentTape))
        }
        return effects
    }

    /// H07 / S04: Cross-track scheduling failure preserves the LAST CONFIRMED resume point
    /// (recording `failedTrackIndex` separately instead of clobbering `track`/`offset`!).
    mutating func crossTrackFailed(_ callback: Ticket, track failedTrack: Int) -> [Effect] {
        guard callback == ticket, phase == .playing else { return [] }
        _ = nextCommand()
        clearPreviewState()
        resumeAfterSeek = false
        failedTrackIndex = failedTrack
        phase = .failed
        latched = false
        pauseLatched = false
        var effects: [Effect] = [.halt]
        if let tape {
            effects.append(.saveResume(tape: tape, track: track, offset: offset))
        }
        return effects
    }

    // MARK: - Stop, Interrupt, Route Disconnect, Eject

    mutating func handleInterruptionOrRouteDisconnect() -> [Effect] {
        guard phase == .starting || phase == .playing || phase == .seeking || previewDirection != nil else {
            clearPreviewState()
            resumeAfterSeek = false
            return []
        }
        _ = nextCommand()
        clearPreviewState()
        resumeAfterSeek = false
        if phase == .playing || phase == .paused {
            phase = .paused
            latched = true
            pauseLatched = true
        } else {
            phase = .ready
            latched = false
            pauseLatched = false
        }
        var effects: [Effect] = [.halt]
        if let tape, !atEnd {
            effects.append(.saveResume(tape: tape, track: track, offset: offset))
        }
        return effects
    }

    mutating func stop() -> [Effect] {
        guard phase == .starting || phase == .playing || phase == .paused || phase == .seeking else {
            clearPreviewState()
            return []
        }
        _ = nextCommand()
        clearPreviewState()
        phase = .ready
        latched = false
        pauseLatched = false
        resumeAfterSeek = false
        var effects: [Effect] = [.halt]
        if let tape, !atEnd {
            effects.append(.saveResume(tape: tape, track: track, offset: offset))
        }
        return effects
    }

    mutating func eject() -> [Effect] {
        guard phase != .empty else { return [] }
        let currentTape = tape
        let shouldSave = !atEnd && !durations.isEmpty
        let savedTrack = track
        let savedOffset = offset

        _ = nextCommand()
        clearPreviewState()
        preparation = nil
        tape = nil
        door = .empty
        phase = .empty
        latched = false
        pauseLatched = false
        resumeAfterSeek = false
        atEnd = false
        hasUnknownDuration = false
        durations = []
        track = 0
        offset = 0

        var effects: [Effect] = [.halt]
        if let currentTape, shouldSave {
            effects.append(.saveResume(tape: currentTape, track: savedTrack, offset: savedOffset))
        }
        effects.append(.eject)
        return effects
    }

    func mapTapePosition(_ seconds: Double) -> (track: Int, offset: Double) {
        guard !durations.isEmpty else { return (0, 0) }
        let clamped = min(max(0, seconds), totalDuration)
        var cursor = 0.0
        for i in durations.indices {
            let dur = durations[i]
            let isLast = (i == durations.count - 1)
            if clamped < cursor + dur || isLast {
                return (i, min(max(0, clamped - cursor), dur))
            }
            cursor += dur
        }
        return (durations.count - 1, durations.last ?? 0)
    }

    private mutating func beginPreparation() -> [Effect] {
        let request = nextCommand()
        preparation = request
        phase = .loading
        return [.prepare(request)]
    }

    private mutating func nextCommand() -> Ticket {
        command += 1
        sampleHostTime = nil
        return ticket
    }

    private mutating func becomeReadyIfPrepared() {
        if phase == .loading, door == .closed, !durations.isEmpty { phase = .ready }
    }

    private mutating func clearPreviewState() {
        previewDirection = nil
        previewPosition = nil
        previewRestorePlaying = false
    }
}
