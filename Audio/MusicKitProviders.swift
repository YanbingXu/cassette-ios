import Foundation
import AVFoundation
#if canImport(MusicKit)
import MusicKit
#endif

/// Local PCM playback provider wrapping `TapeAudioEngine` + LIVE `TapeDSPProcessor` (`dspCore`).
@MainActor
final class LocalAudioProvider: PlaybackProvider {
    let sourceType: PlaybackSourceType = .local
    let engine: TapeAudioEngine

    var dspParameters: TapeDSPProcessor.Parameters {
        get { engine.dspCore.dspParameters }
        set { engine.dspCore.dspParameters = newValue }
    }

    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onNaturalEnd: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)?

    init(engine: TapeAudioEngine) {
        self.engine = engine
        engine.onTrackAdvanced = { [weak self] ticket, nextTrack in
            self?.engine.dspCore.resetDSPState()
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
        let durations = try await engine.prepareAsync(urls: urls)
        engine.dspCore.resetDSPState()
        return durations.map { Optional($0) }
    }

    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws {
        engine.dspCore.resetDSPState()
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

    nonisolated static func sampleCatalogTapes() -> [TapeRecord] {
        [
            TapeRecord(
                id: "mock-am-midnight-city",
                title: "Midnight City (Apple Music Mock)",
                artist: "APPLE MUSIC · CATALOG MOCK",
                isBuiltInDemo: false,
                sourceType: .mockAppleMusic,
                tracks: [
                    TrackRecord(id: "am-1", title: "01 · Neon Overpass", fileName: "", duration: 16.0, fileExtension: "am", catalogID: "1001"),
                    TrackRecord(id: "am-2", title: "02 · Rainy Platform (Unknown Duration)", fileName: "", duration: nil, fileExtension: "am", catalogID: "1002")
                ],
                resume: nil,
                accentHex: "#2F6690",
                builtInCoverStyle: "night-train",
                createdAt: Date()
            ),
            TapeRecord(
                id: "mock-am-tokyo-84",
                title: "Shibuya FM (Apple Music Mock)",
                artist: "APPLE MUSIC · CATALOG MOCK",
                isBuiltInDemo: false,
                sourceType: .mockAppleMusic,
                tracks: [
                    TrackRecord(id: "am-3", title: "01 · Shibuya Crossing", fileName: "", duration: 18.0, fileExtension: "am", catalogID: "1003"),
                    TrackRecord(id: "am-4", title: "02 · Last Yamanote", fileName: "", duration: 20.0, fileExtension: "am", catalogID: "1004")
                ],
                resume: nil,
                accentHex: "#C75B39",
                builtInCoverStyle: "tokyo-84",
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

/// Production MusicKit adapter (P09 / B02 / H02 / P0-02).
/// Resolves real `Song` items from `TrackRecord.catalogID` via `MusicCatalogResourceRequest<Song>`,
/// assigns `ApplicationMusicPlayer.shared.queue`, and polls/tracks playback transitions.
/// Real DRM playback remains `Device-Verification Pending` (iOS Simulator has no Apple Music DRM).
@MainActor
final class MusicKitProvider: PlaybackProvider {
    let sourceType: PlaybackSourceType = .appleMusic
    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onNaturalEnd: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)?

    private var activeTicket: Deck.Ticket?
    private var currentTrack = 0
    private var opGeneration: UInt64 = 0
    #if canImport(MusicKit) && os(iOS)
    /// S05: Preserves exact 1:1 index alignment with `tape.tracks` (nil = delisted/unavailable track, NEVER shifts indices!).
    private var resolvedSongs: [Song?] = []
    private var activeQueueTrackIndices: [Int] = []
    #endif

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
        opGeneration &+= 1
        let gen = opGeneration
        let auth = await requestAuthorization()
        guard !Task.isCancelled, opGeneration == gen else { throw CancellationError() }
        guard auth == .authorized else {
            throw PlaybackFailure.unauthorized(auth)
        }
        #if canImport(MusicKit) && os(iOS)
        let sub = try? await MusicSubscription.current
        guard !Task.isCancelled, opGeneration == gen else { throw CancellationError() }
        guard sub?.canPlayCatalogContent == true else {
            throw PlaybackFailure.unauthorized(.noSubscription)
        }
        let ids = tape.tracks.compactMap { $0.catalogID }.map { MusicItemID($0) }
        guard !ids.isEmpty else {
            throw PlaybackFailure.trackUnavailable("缺少 Apple Music Catalog ID")
        }
        let request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids)
        let response = try await request.response()
        guard !Task.isCancelled, opGeneration == gen else { throw CancellationError() }
        let songByID = Dictionary(uniqueKeysWithValues: response.items.map { ($0.id, $0) })
        // S05: Keep exact index alignment with tape.tracks so unavailable tracks never shift later track titles!
        let alignedSongs: [Song?] = tape.tracks.map { tr in
            guard let cid = tr.catalogID else { return nil }
            return songByID[MusicItemID(cid)]
        }
        guard alignedSongs.contains(where: { $0 != nil }) else {
            throw PlaybackFailure.trackUnavailable(tape.title)
        }
        resolvedSongs = alignedSongs
        return alignedSongs.enumerated().map { idx, song in
            song?.duration ?? tape.tracks[idx].duration
        }
        #else
        throw PlaybackFailure.providerUnavailable("当前平台不支持 MusicKit 播放")
        #endif
    }

    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws {
        opGeneration &+= 1
        let gen = opGeneration
        #if canImport(MusicKit) && os(iOS)
        guard resolvedSongs.indices.contains(track) else {
            throw PlaybackFailure.invalidPosition
        }
        guard resolvedSongs[track] != nil else {
            throw PlaybackFailure.trackUnavailable("第 \(track + 1) 曲在 Apple Music 不可用")
        }
        activeTicket = ticket
        currentTrack = track
        let player = ApplicationMusicPlayer.shared
        var queueSongs: [Song] = []
        var queueIndices: [Int] = []
        for idx in track..<resolvedSongs.count {
            if let song = resolvedSongs[idx] {
                queueSongs.append(song)
                queueIndices.append(idx)
            }
        }
        activeQueueTrackIndices = queueIndices
        player.queue = ApplicationMusicPlayer.Queue(for: queueSongs, startingAt: queueSongs.first)
        try await player.prepareToPlay()
        guard !Task.isCancelled, opGeneration == gen else { throw CancellationError() }
        player.playbackTime = max(0, seconds)
        try await player.play()
        #else
        throw PlaybackFailure.providerUnavailable("当前平台不支持 MusicKit 播放")
        #endif
    }

    func pause() {
        opGeneration &+= 1
        #if canImport(MusicKit) && os(iOS)
        ApplicationMusicPlayer.shared.pause()
        #endif
    }

    func halt() {
        opGeneration &+= 1
        #if canImport(MusicKit) && os(iOS)
        ApplicationMusicPlayer.shared.stop()
        #endif
        activeTicket = nil
    }

    func readPosition() -> ProviderPosition? {
        #if canImport(MusicKit) && os(iOS)
        guard let ticket = activeTicket else { return nil }
        let player = ApplicationMusicPlayer.shared
        // Detect queue advancement by queue entry position (supports duplicate songs in same tape!)
        if let currentEntry = player.queue.currentEntry,
           let slotIdx = player.queue.entries.firstIndex(where: { $0.id == currentEntry.id }),
           activeQueueTrackIndices.indices.contains(slotIdx) {
            let mappedTrack = activeQueueTrackIndices[slotIdx]
            if mappedTrack != currentTrack {
                currentTrack = mappedTrack
                onTrackAdvanced?(ticket, mappedTrack)
            }
        } else if player.state.playbackStatus == .stopped && player.playbackTime == 0 {
            let endedTicket = ticket
            halt()
            onNaturalEnd?(endedTicket)
            return nil
        }
        let t = player.playbackTime
        return ProviderPosition(ticket: ticket, track: currentTrack, offset: max(0, t), sampleRate: 44_100, hostTime: mach_absolute_time())
        #else
        return nil
        #endif
    }
}
