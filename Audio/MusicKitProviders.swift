import Foundation
import AVFoundation
#if canImport(MusicKit)
import MusicKit
#endif

/// Local PCM playback provider wrapping `TapeAudioEngine` + optional `TapeDSPProcessor`.
@MainActor
final class LocalAudioProvider: PlaybackProvider {
    let sourceType: PlaybackSourceType = .local
    let engine: TapeAudioEngine
    let dsp = TapeDSPProcessor()

    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onNaturalEnd: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)?

    init(engine: TapeAudioEngine) {
        self.engine = engine
        engine.onTrackAdvanced = { [weak self] ticket, nextTrack in
            self?.dsp.resetState()
            self?.onTrackAdvanced?(ticket, nextTrack)
        }
        engine.onPlaybackEnded = { [weak self] ticket in
            self?.onNaturalEnd?(ticket)
        }
        engine.onCrossTrackFailed = { [weak self] ticket, idx, reason in
            self?.onCrossTrackFailure?(ticket, idx, reason)
        }
    }

    func prepare(tape: TapeRecord, resolveLocalURL: (TrackRecord) -> URL) async throws -> [Double?] {
        let urls = tape.tracks.map(resolveLocalURL)
        let durations = try engine.prepare(urls: urls)
        dsp.resetState()
        return durations.map { Optional($0) }
    }

    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws {
        dsp.resetState()
        try engine.start(ticket: ticket, track: track, at: seconds)
    }

    func pause() { engine.pause() }
    func halt() { engine.halt() }

    func readPosition() -> ProviderPosition? {
        guard let r = engine.read() else { return nil }
        return ProviderPosition(
            ticket: r.ticket,
            track: r.track,
            offset: r.offset,
            sampleRate: r.sampleRate,
            hostTime: r.hostTime
        )
    }
}

/// Simulator & Contract Test Mock Apple Music Provider (P09 / H02 / H03).
/// Allows complete E2E testing of Apple Music shelf, authorization failure states,
/// nil-duration catalog items, and cross-source race conditions in iOS Simulator.
@MainActor
final class MockMusicKitProvider: PlaybackProvider {
    let sourceType: PlaybackSourceType = .mockAppleMusic
    var simulatedAuth: PlaybackAuthState = .authorized
    var simulateCrossTrackFailureAt: Int? = nil

    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onNaturalEnd: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)?

    private var activeTicket: Deck.Ticket?
    private var durations: [Double] = []
    private var currentTrack = 0
    private var baseOffset = 0.0
    private var startWallTime: Date?

    static func sampleCatalogTapes() -> [TapeRecord] {
        [
            TapeRecord(
                id: "mock-am-midnight-city",
                title: "Midnight City (Apple Music Mock)",
                isBuiltInDemo: false,
                sourceType: .mockAppleMusic,
                tracks: [
                    TrackRecord(id: "am-1", title: "01 · Neon Overpass", fileName: "", duration: 16.0, fileExtension: "am", catalogID: "1001"),
                    TrackRecord(id: "am-2", title: "02 · Rainy Platform", fileName: "", duration: nil, fileExtension: "am", catalogID: "1002")
                ],
                resume: nil,
                accentHex: "#2F6690",
                createdAt: Date()
            ),
            TapeRecord(
                id: "mock-am-tokyo-84",
                title: "Tokyo 1984 (Apple Music Mock)",
                isBuiltInDemo: false,
                sourceType: .mockAppleMusic,
                tracks: [
                    TrackRecord(id: "am-3", title: "01 · Shibuya Crossing", fileName: "", duration: 18.0, fileExtension: "am", catalogID: "1003"),
                    TrackRecord(id: "am-4", title: "02 · Last Yamanote", fileName: "", duration: 20.0, fileExtension: "am", catalogID: "1004")
                ],
                resume: nil,
                accentHex: "#C75B39",
                createdAt: Date()
            )
        ]
    }

    func prepare(tape: TapeRecord, resolveLocalURL: (TrackRecord) -> URL) async throws -> [Double?] {
        guard simulatedAuth == .authorized else {
            throw PlaybackFailure.unauthorized(simulatedAuth)
        }
        guard !tape.tracks.isEmpty else {
            throw PlaybackFailure.trackUnavailable(tape.title)
        }
        durations = tape.tracks.map { $0.duration ?? 180.0 }
        return tape.tracks.map(\.duration)
    }

    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws {
        guard simulatedAuth == .authorized else {
            throw PlaybackFailure.unauthorized(simulatedAuth)
        }
        guard durations.indices.contains(track) else {
            throw PlaybackFailure.invalidPosition
        }
        activeTicket = ticket
        currentTrack = track
        baseOffset = min(max(0, seconds), durations[track])
        startWallTime = Date()
    }

    func pause() {
        if let pos = readPosition() {
            baseOffset = pos.offset
        }
        startWallTime = nil
    }

    func halt() {
        startWallTime = nil
        activeTicket = nil
    }

    func readPosition() -> ProviderPosition? {
        guard let ticket = activeTicket, let start = startWallTime, durations.indices.contains(currentTrack) else {
            return nil
        }
        let elapsed = baseOffset + Date().timeIntervalSince(start)
        let dur = durations[currentTrack]
        if elapsed >= dur {
            let nextTrack = currentTrack + 1
            if let failIdx = simulateCrossTrackFailureAt, failIdx == nextTrack {
                halt()
                onCrossTrackFailure?(ticket, nextTrack, "模拟 Apple Music 曲目不可用")
                return nil
            }
            if durations.indices.contains(nextTrack) {
                currentTrack = nextTrack
                baseOffset = 0
                startWallTime = Date()
                onTrackAdvanced?(ticket, nextTrack)
                return ProviderPosition(ticket: ticket, track: nextTrack, offset: 0, sampleRate: 44_100, hostTime: mach_absolute_time())
            } else {
                halt()
                onNaturalEnd?(ticket)
                return nil
            }
        }
        return ProviderPosition(ticket: ticket, track: currentTrack, offset: elapsed, sampleRate: 44_100, hostTime: mach_absolute_time())
    }
}

/// Production MusicKit adapter (P09 / B02 / H02).
/// Compiles cleanly against `iphoneos` SDK; real DRM playback is `Device-Verification Pending`
/// because iOS Simulator does not support signed-in Apple Music DRM playback.
@MainActor
final class MusicKitProvider: PlaybackProvider {
    let sourceType: PlaybackSourceType = .appleMusic
    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onNaturalEnd: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)?

    private var activeTicket: Deck.Ticket?
    private var currentTrack = 0

    func requestAuthorization() async -> PlaybackAuthState {
        #if canImport(MusicKit) && os(iOS)
        let status = await MusicAuthorization.request()
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
        #else
        return .notDetermined
        #endif
    }

    func prepare(tape: TapeRecord, resolveLocalURL: (TrackRecord) -> URL) async throws -> [Double?] {
        let auth = await requestAuthorization()
        guard auth == .authorized else {
            throw PlaybackFailure.unauthorized(auth)
        }
        #if canImport(MusicKit) && os(iOS)
        let sub = try? await MusicSubscription.current
        guard sub?.canPlayCatalogContent == true else {
            throw PlaybackFailure.unauthorized(.noSubscription)
        }
        return tape.tracks.map(\.duration)
        #else
        throw PlaybackFailure.providerUnavailable("当前平台不支持 MusicKit 播放")
        #endif
    }

    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws {
        #if canImport(MusicKit) && os(iOS)
        activeTicket = ticket
        currentTrack = track
        let player = ApplicationMusicPlayer.shared
        player.playbackTime = seconds
        try await player.play()
        #else
        throw PlaybackFailure.providerUnavailable("当前平台不支持 MusicKit 播放")
        #endif
    }

    func pause() {
        #if canImport(MusicKit) && os(iOS)
        ApplicationMusicPlayer.shared.pause()
        #endif
    }

    func halt() {
        #if canImport(MusicKit) && os(iOS)
        ApplicationMusicPlayer.shared.stop()
        #endif
        activeTicket = nil
    }

    func readPosition() -> ProviderPosition? {
        #if canImport(MusicKit) && os(iOS)
        guard let ticket = activeTicket else { return nil }
        let t = ApplicationMusicPlayer.shared.playbackTime
        return ProviderPosition(ticket: ticket, track: currentTrack, offset: max(0, t), sampleRate: 44_100, hostTime: mach_absolute_time())
        #else
        return nil
        #endif
    }
}
