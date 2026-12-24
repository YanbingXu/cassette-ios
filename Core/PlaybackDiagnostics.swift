import Foundation

/// S01 Structured, privacy-safe playback & store event diagnostics ring buffer.
/// Never stores user file paths, account identifiers, or authorization tokens.
final class PlaybackDiagnostics: @unchecked Sendable {
    static let shared = PlaybackDiagnostics()

    struct Event: Codable, Equatable, Sendable {
        let timestamp: Double
        let source: String
        let tapeID: String
        let trackIndex: Int
        let loadID: UInt64
        let commandID: UInt64
        let phaseBefore: String
        let event: String
        let phaseAfter: String
        let mediaPosition: Double
        let result: String
    }

    struct Counters: Equatable, Sendable {
        var audioUnderruns: Int = 0
        var crossTrackTransitions: Int = 0
        var storeTransactions: Int = 0
        var storeFailures: Int = 0
    }

    private let lock = NSLock()
    private let maxEvents = 256
    private var events: [Event] = []
    private var counters = Counters()

    func record(
        source: PlaybackSourceType,
        tapeID: String?,
        trackIndex: Int,
        ticket: Deck.Ticket,
        phaseBefore: Deck.Phase,
        event: String,
        phaseAfter: Deck.Phase,
        mediaPosition: Double,
        result: String = "ok"
    ) {
        let entry = Event(
            timestamp: Date().timeIntervalSince1970,
            source: source.rawValue,
            tapeID: tapeID ?? "none",
            trackIndex: trackIndex,
            loadID: ticket.load,
            commandID: ticket.command,
            phaseBefore: "\(phaseBefore)",
            event: event,
            phaseAfter: "\(phaseAfter)",
            mediaPosition: (mediaPosition.isFinite ? mediaPosition : -1),
            result: result
        )
        lock.lock()
        events.append(entry)
        if events.count > maxEvents {
            events.removeFirst(events.count - maxEvents)
        }
        lock.unlock()
    }

    func incrementUnderrun() {
        lock.lock()
        counters.audioUnderruns += 1
        lock.unlock()
    }

    func incrementCrossTrack() {
        lock.lock()
        counters.crossTrackTransitions += 1
        lock.unlock()
    }

    func recordStoreTransaction(success: Bool) {
        lock.lock()
        counters.storeTransactions += 1
        if !success { counters.storeFailures += 1 }
        lock.unlock()
    }

    func snapshot() -> (events: [Event], counters: Counters) {
        lock.lock()
        defer { lock.unlock() }
        return (events, counters)
    }

    func reset() {
        lock.lock()
        events.removeAll()
        counters = Counters()
        lock.unlock()
    }
}
