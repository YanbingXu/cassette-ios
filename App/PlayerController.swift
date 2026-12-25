import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import simd
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shared single-instance coordinator (H04: prevents iPad multi-window player/store races)
/// binding Deck, DeckMechanics, TapePhysics (XPBD), FoldableHingeState, LibraryStore,
/// Dual-Source PlaybackProviders, MechanicalFeedback, and MotionController.
@MainActor
final class PlayerController: ObservableObject {
    static let shared = PlayerController()

    @Published private(set) var tapes: [TapeRecord] = []
    @Published private(set) var activeTape: TapeRecord?
    @Published private(set) var phase: Deck.Phase = .empty
    @Published private(set) var currentTrackIndex: Int = 0
    @Published private(set) var displayPosition: Double = 0
    @Published private(set) var totalDuration: Double = 0
    @Published private(set) var hasUnknownDuration: Bool = false
    @Published private(set) var isPreviewing: Bool = false
    @Published private(set) var isJammed: Bool = false
    @Published private(set) var slackLengthMM: Float = 0
    @Published private(set) var activeSideLabel: String = "SIDE A"
    @Published private(set) var errorBanner: String?
    // Non-published render state read directly by MTKView.Coordinator at 60 FPS (avoids 60 Hz SwiftUI re-layouts!)
    private(set) var renderState = MaterialRenderer.RenderState()
    private(set) var ribbonVertices: [MaterialRenderer.RibbonVertex] = []
    private(set) var activeCoverImage: CGImage?
    private(set) var activeCoverRevision: Int = 0
    private(set) var labelCacheKey: MaterialRenderer.LabelCacheKey?
    @Published private(set) var renderTick: UInt64 = 0

    // S07: Bounded-memory artwork cache with explicit source/revision identity (eliminates P1-D cache collisions!)
    let artworkRepository = ArtworkRepository(maxEntries: 32)
    let mockCatalogClient = MockMusicCatalogClient()

    // v1.2 Theme, Language, Foldable & Realism settings
    @Published var theme: ChassisTheme = .t01Silver {
        didSet {
            renderState.theme = theme
            refreshLabelCacheKey()
            requestRender()
        }
    }
    @Published var language: AppLanguage = .zhHans
    @Published var foldableSimulatorEnabled: Bool = false
    @Published var autoPlayOnClose: Bool = true
    @Published var foldAngleDegrees: Double = 0 {
        didSet { applyFoldAngle(foldAngleDegrees) }
    }
    @Published private(set) var foldablePosture: FoldablePosture = .closed
    // Default OFF so the shelf only displays 100% real audible albums unless user opts into silent Mock testing
    @Published var includeMockAppleMusic: Bool = false {
        didSet { rebuildTapeList() }
    }
    @Published var dynamicReflectionEnabled: Bool = true {
        didSet { motion.isEnabled = dynamicReflectionEnabled }
    }
    @Published var mechanicalSFXEnabled: Bool = true {
        didSet { feedback.sfxEnabled = mechanicalSFXEnabled }
    }
    @Published var staticNoiseEnabled: Bool = false {
        didSet {
            var p = localProvider.dspParameters
            p.staticNoiseEnabled = staticNoiseEnabled
            localProvider.dspParameters = p
        }
    }
    @Published var tapeDSPEnabled: Bool = false {
        didSet {
            var p = localProvider.dspParameters
            p.dspEnabled = tapeDSPEnabled
            localProvider.dspParameters = p
        }
    }
    @Published var hapticsEnabled: Bool = true {
        didSet { feedback.hapticsEnabled = hapticsEnabled }
    }
    @Published var anisotropicShading: Bool = true {
        didSet {
            renderState.shadingMode = anisotropicShading ? .anisotropicGGX : .directionalRoughness
            requestRender()
        }
    }
    @Published var skipLongAnimations: Bool = false

    let motion = MotionController()
    private let localAudioEngine = TapeAudioEngine()
    // H10: Mechanical SFX shares the single TapeAudioEngine mixer (bypassing TapeDSP)
    lazy var feedback = MechanicalFeedback(sharedAudioEngine: localAudioEngine)
    private lazy var localProvider = LocalAudioProvider(engine: localAudioEngine)
    let mockMusicKitProvider = MockMusicKitProvider()
    private let musicKitProvider = MusicKitProvider()
    private var activeProvider: any PlaybackProvider {
        switch activeTape?.sourceType ?? .local {
        case .local: return localProvider
        case .mockAppleMusic: return mockMusicKitProvider
        case .appleMusic: return musicKitProvider
        }
    }

    private let reelGeometry = ReelGeometry(hubRadius: 11, fullRadius: 23, speed: 47.6)
    private var store: LibraryStore?
    private var deck = Deck()
    private var mechanics = DeckMechanics()
    private var tapePhysics = TapePhysics()
    private var foldable = FoldableHingeState()
    private var lastFrameTimestamp: CFTimeInterval = CACurrentMediaTime()
    private var isBackground = false
    private var headEngageCurrent: Float = 0
    private var manualWindAngle: Float = 0
    // V07: Interactive 3D inspection orbit (yaw/pitch degrees, springs smoothly back to 0 on release)
    private var inspectYaw: Float = 0
    private var inspectPitch: Float = 0
    private var isInspectDragging: Bool = false
    private var checkpointTask: Task<Void, Never>?
    private var coverTask: Task<Void, Never>?
    // S04: Serialized active provider task so rapid A->B->A cancels prior in-flight start/seek!
    private var activeProviderTask: Task<Void, Never>?
    private var ratchetAccumulator: Float = 0

    func tr(_ key: String) -> String { L10n.t(key, lang: language) }

    /// Current track's elapsed playback time (distinct from whole-tape `displayPosition`, S07).
    var currentTrackElapsed: Double {
        if deck.previewPosition != nil {
            let mapped = deck.mapTapePosition(deck.previewPosition ?? 0)
            return mapped.offset
        }
        return deck.offset
    }

    /// Current track's known duration, or nil if unknown (S04 / S07).
    var currentTrackDuration: Double? {
        guard deck.optionalDurations.indices.contains(deck.track) else {
            return activeTape?.tracks.indices.contains(deck.track) == true ? activeTape?.tracks[deck.track].duration : nil
        }
        return deck.optionalDurations[deck.track]
    }

    /// P2-10: Unified cover resolution priority (custom-cover.jpg > embedded ID3/MP4 > built-in / fallback).
    func coverImage(for tape: TapeRecord) -> CGImage? {
        if !artworkRepository.hasEmbedded(tapeID: tape.id),
           let customURL = store?.customCoverURL(tapeID: tape.id),
           FileManager.default.fileExists(atPath: customURL.path),
           let data = try? Data(contentsOf: customURL),
           let cg = UIImage(data: data)?.cgImage {
            return artworkRepository.storeEmbedded(tapeID: tape.id, image: cg).image
        }
        return artworkRepository.resolveImmediate(for: tape)?.image
    }

    var needsContinuousRendering: Bool {
        guard !isBackground else { return false }
        if phase == .playing || phase == .loading || phase == .starting || phase == .seeking || isPreviewing {
            return true
        }
        if isJammed && !tapePhysics.isSettled { return true }
        if mechanics.isAnimating { return true }
        let targetHead: Float = (phase == .playing || phase == .paused) ? 1.0 : 0.0
        if abs(headEngageCurrent - targetHead) > 0.01 { return true }
        if isInspectDragging || abs(inspectYaw) > 0.1 || abs(inspectPitch) > 0.1 { return true }
        if motion.effectiveDynamicMotionEnabled && motion.sensorAvailable { return true }
        return false
    }

    var canPreviousTrack: Bool { deck.canPreviousTrack }
    var canNextTrack: Bool { deck.canNextTrack }
    var playLatched: Bool { deck.latched }
    var pauseLatched: Bool { deck.pauseLatched }

    var currentTrackTitle: String {
        guard let tape = activeTape, tape.tracks.indices.contains(currentTrackIndex) else {
            return phase == .empty ? tr("track.empty") : tr("track.loading")
        }
        return tape.tracks[currentTrackIndex].title
    }

    var statusLabel: String {
        switch phase {
        case .empty: return tr("status.empty")
        case .loading: return tr("status.loading")
        case .failed: return tr("status.failed")
        case .ready: return deck.atEnd ? tr("status.ready_end") : tr("status.ready")
        case .starting: return tr("status.starting")
        case .playing: return tr("status.playing")
        case .paused: return isPreviewing ? tr("status.preview") : tr("status.paused")
        case .seeking: return tr("status.seeking")
        case .jammed: return tr("status.jammed")
        }
    }

    init() {
        applyLaunchArgumentsIfNeeded()
        setupCallbacks()
        initializeStore()
        startIndependentCheckpointLoop()
    }

    /// S01: Deterministic launch arguments for isolated XCUITest runs.
    private func applyLaunchArgumentsIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-CASSETTE_LANG_EN") { language = .en }
        if args.contains("-CASSETTE_ENABLE_MOCK_AM") { includeMockAppleMusic = true }
        if args.contains("-CASSETTE_SKIP_ANIM") { skipLongAnimations = true }
    }

    private func setupCallbacks() {
        let wire: (any PlaybackProvider) -> Void = { [weak self] provider in
            provider.onTrackAdvanced = { [weak self] ticket, nextTrack in
                guard let self else { return }
                self.deck.updatePosition(ticket, track: nextTrack, offset: 0, hostTime: mach_absolute_time())
                self.syncPublishedState()
                self.updateNowPlaying()
            }
            provider.onNaturalEnd = { [weak self] ticket in
                guard let self else { return }
                self.foldable.revokeClosePlayIntent()
                let effects = self.deck.playbackEnded(ticket)
                self.apply(effects)
            }
            provider.onCrossTrackFailure = { [weak self] ticket, failedIdx, reason in
                guard let self else { return }
                self.foldable.revokeClosePlayIntent()
                self.errorBanner = reason
                let effects = self.deck.crossTrackFailed(ticket, track: failedIdx)
                self.apply(effects)
            }
        }
        wire(localProvider)
        wire(mockMusicKitProvider)
        wire(musicKitProvider)

        localAudioEngine.onInterruptionOrRouteDisconnect = { [weak self] in
            guard let self else { return }
            self.foldable.revokeClosePlayIntent()
            // P1-09: Read freshest live position BEFORE pausing/saving on interruption!
            if self.phase == .playing, let pos = self.activeProvider.readPosition() {
                self.deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
            }
            let effects = self.deck.handleInterruptionOrRouteDisconnect()
            self.apply(effects)
        }
        localAudioEngine.onRemotePlay = { [weak self] in self?.pressPlay() }
        localAudioEngine.onRemotePause = { [weak self] in self?.pressPause() }
        localAudioEngine.onRemoteTogglePlayPause = { [weak self] in self?.togglePause() }
        localAudioEngine.onRemoteStop = { [weak self] in self?.pressStop() }
        localAudioEngine.onRemoteNextTrack = { [weak self] in self?.nextTrack() }
        localAudioEngine.onRemotePreviousTrack = { [weak self] in self?.previousTrack() }
    }

    /// H07: Media position checkpoint loop independent of Metal frame rendering!
    private func startIndependentCheckpointLoop() {
        checkpointTask?.cancel()
        checkpointTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.phase == .playing else { continue }
                if let pos = self.activeProvider.readPosition() {
                    self.deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
                    if let tape = self.activeTape, tape.sourceType == .local, !self.deck.atEnd {
                        try? self.store?.saveResume(tapeID: tape.id, trackIndex: self.deck.track, offsetSeconds: self.deck.offset)
                    }
                }
            }
        }
    }

    private func initializeStore() {
        do {
            let root = LibraryCoordinator.resolveLibraryRootURL()
            let store = try LibraryStore(rootURL: root)
            self.store = store
            rebuildTapeList()

            // S03: Generate built-in stereo album audio OFF MainActor so cold launch never stalls UI!
            let tapesRoot = store.tapesRootURL
            Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    let seeds = try TapeAudioEngine.ensureBuiltInAlbums(in: tapesRoot)
                    try store.ensureBuiltInTapes(seeds)
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.rebuildTapeList()
                        self.preloadImportedCovers()
                        if self.activeTape == nil {
                            if let lastID = store.index.activeTapeID,
                               let savedTape = self.tapes.first(where: { $0.id == lastID }) {
                                self.selectTape(savedTape, silentRestore: true)
                            } else if let firstTape = self.tapes.first {
                                self.selectTape(firstTape, silentRestore: true)
                            }
                        }
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        self?.errorBanner = "初始化磁带库失败：\(error.localizedDescription)"
                    }
                }
            }
        } catch {
            errorBanner = "初始化磁带库失败：\(error.localizedDescription)"
        }
    }

    private func preloadImportedCovers() {
        guard let store else { return }
        let userTapes = store.index.tapes.filter { !$0.isBuiltInDemo && $0.builtInCoverStyle == nil }
        // S07 / P2-10: Respect unified priority (custom > embedded > fallback); never overwrite saved custom-cover.jpg!
        Task.detached(priority: .utility) { [weak self] in
            for tape in userTapes.prefix(16) {
                let customURL = store.customCoverURL(tapeID: tape.id)
                if FileManager.default.fileExists(atPath: customURL.path),
                   let data = try? Data(contentsOf: customURL),
                   let customImg = UIImage(data: data)?.cgImage {
                    await MainActor.run { [weak self] in
                        _ = self?.artworkRepository.storeEmbedded(tapeID: tape.id, image: customImg)
                        self?.objectWillChange.send()
                    }
                    continue
                }
                guard let firstTrack = tape.tracks.first else { continue }
                let url = store.trackURL(tapeID: tape.id, track: firstTrack)
                if let img = await LibraryCoordinator.extractEmbeddedArtwork(from: url) {
                    await MainActor.run { [weak self] in
                        _ = self?.artworkRepository.storeEmbedded(tapeID: tape.id, image: img)
                        self?.objectWillChange.send()
                    }
                }
            }
        }
    }

    private func rebuildTapeList() {
        var list = store?.index.tapes ?? []
        if includeMockAppleMusic {
            list += MockMusicKitProvider.sampleCatalogTapes()
        }
        tapes = list
    }

    // MARK: - Scene Lifecycle

    func setBackground(_ background: Bool) {
        isBackground = background
        feedback.isBackground = background
        if background {
            motion.stop()
            if phase == .playing, let pos = activeProvider.readPosition() {
                deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
            }
            if let tape = activeTape, tape.sourceType == .local, !deck.atEnd,
               phase == .playing || phase == .paused || phase == .ready {
                try? store?.saveResume(tapeID: tape.id, trackIndex: deck.track, offsetSeconds: deck.offset)
            }
        } else {
            motion.start()
            tapePhysics.resetAccumulator()
            pollAudioAndStepMechanics(forceDt: 0)
            requestRender()
        }
    }

    // MARK: - Foldable Hinge Linkage (P07 / P08 / B02 / H05 / P1-08)

    func setTentMode(_ enabled: Bool) {
        let actions = foldable.setTentMode(enabled)
        foldablePosture = foldable.posture
        handleFoldableActions(actions)
    }

    private func applyFoldAngle(_ angle: Double) {
        let actions = foldable.updateAngle(angle)
        foldablePosture = foldable.posture
        handleFoldableActions(actions)
    }

    private func handleFoldableActions(_ actions: [FoldableHingeState.Action]) {
        for action in actions {
            switch action {
            case .pauseOnOpen:
                if phase == .playing {
                    pressPause()
                }
            case .consumeClosePlayIntent(let source, let load, let command):
                // B02 / P1-08: Explicit autoPlayOnClose setting + source capability + load & command verification!
                guard autoPlayOnClose,
                      source.capabilities.supportsAutoPlayOnClose,
                      deck.load == load,
                      deck.ticket.command == command,
                      phase == .ready else { continue }
                pressPlay()
            }
        }
    }

    // MARK: - Library & Async Cover Extraction (P03 / P04 / H12)

    func selectTape(_ tape: TapeRecord, silentRestore: Bool = false) {
        errorBanner = nil
        foldable.revokeClosePlayIntent()
        if activeTape?.id == tape.id && phase != .empty && phase != .failed { return }
        // S06 / P1-C: Reset temporary manual winding angle on every tape load change!
        manualWindAngle = 0
        activeProviderTask?.cancel()
        if phase != .empty {
            if phase == .playing, let pos = activeProvider.readPosition() {
                deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
            }
            haltAllProviders()
            tapePhysics.reset()
            let ejectEffects = deck.eject()
            apply(ejectEffects)
        }
        activeTape = tape
        if tape.sourceType == .local {
            try? store?.setActiveTape(id: tape.id)
        }
        let loadEffects = deck.loadTape(tape.id)
        let currentLoad = deck.load
        // P1-08: In Tent mode the Metal view is unmounted, so complete the door-close immediately!
        let inTentWithoutMetal = foldableSimulatorEnabled && foldablePosture == .tent
        let skip = silentRestore || skipLongAnimations || shouldSkipAnimations || inTentWithoutMetal
        let mechEvents = mechanics.beginLoad(loadInstance: currentLoad, skipAnimations: skip)
        if !silentRestore { feedback.handle(mechEvents) }
        if let closedLoad = mechanics.takeDoorClosedLoad() {
            deck.closeDoor(load: closedLoad)
        }

        if foldableSimulatorEnabled && (foldablePosture == .open || foldablePosture == .tent) {
            foldable.armClosePlayIntent(source: tape.sourceType, load: currentLoad, command: deck.ticket.command)
        }

        loadCoverAsync(for: tape, loadInstance: currentLoad)
        apply(loadEffects)
        syncPublishedState()
        requestRender()
    }

    private nonisolated static func extractEmbeddedArtwork(from url: URL) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let items = (try? await asset.load(.commonMetadata)) ?? []
        for item in items where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue),
               let source = CGImageSourceCreateWithData(data as CFData, nil) {
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512
                ]
                if let img = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) {
                    return img
                }
            }
        }
        return nil
    }

    private func loadCoverAsync(for tape: TapeRecord, loadInstance: UInt64) {
        coverTask?.cancel()
        // G03: Prefer user-picked custom cover photo if saved in the tape directory!
        if let customURL = store?.customCoverURL(tapeID: tape.id),
           let data = try? Data(contentsOf: customURL),
           let uiImg = UIImage(data: data)?.cgImage {
            let stored = artworkRepository.storeEmbedded(tapeID: tape.id, image: uiImg)
            activeCoverImage = stored.image
            activeCoverRevision = stored.revision
            renderState.hasCoverArt = true
            refreshLabelCacheKey()
            requestRender()
            return
        }
        // Immediately show built-in / cached / fallback cover with explicit revision identity (S07 / P1-D)
        let entry = artworkRepository.resolveImmediate(for: tape)
        activeCoverImage = entry?.image
        activeCoverRevision = entry?.revision ?? 0
        renderState.hasCoverArt = (entry != nil)
        refreshLabelCacheKey()
        requestRender()

        guard tape.sourceType.capabilities.supportsCoverRecomposite,
              tape.sourceType == .local,
              tape.builtInCoverStyle == nil,
              !artworkRepository.hasEmbedded(tapeID: tape.id),
              let firstTrack = tape.tracks.first,
              let url = store?.trackURL(tapeID: tape.id, track: firstTrack) else { return }

        coverTask = Task.detached(priority: .utility) { [weak self] in
            let extracted = await Self.extractEmbeddedArtwork(from: url)
            guard !Task.isCancelled, let extracted else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                let stored = self.artworkRepository.storeEmbedded(tapeID: tape.id, image: extracted)
                self.objectWillChange.send()
                guard self.deck.load == loadInstance, self.activeTape?.id == tape.id else { return }
                self.activeCoverImage = stored.image
                self.activeCoverRevision = stored.revision
                self.renderState.hasCoverArt = true
                self.refreshLabelCacheKey()
                self.updateNowPlaying()
                self.requestRender()
            }
        }
    }

    private func refreshLabelCacheKey() {
        let title = activeTape?.title ?? "DEMO TAPE"
        labelCacheKey = MaterialRenderer.LabelCacheKey(
            sourceType: activeTape?.sourceType ?? .local,
            tapeID: activeTape?.id ?? "empty",
            artworkVersion: (activeTape?.artworkVersion ?? 1) * 10_000 + activeCoverRevision,
            theme: theme,
            title: title,
            sideLabel: activeSideLabel,
            lengthSpec: activeTape?.lengthSpec ?? "C60"
        )
    }

    func retryPreparation() {
        errorBanner = nil
        let effects = deck.retry()
        apply(effects)
        syncPublishedState()
    }

    /// H12 / P1-05 / P03: Delegated to `LibraryCoordinator` for clean separation of concerns.
    func inspectImportURLsAsync(_ urls: [URL]) async -> [ImportCandidate] {
        await LibraryCoordinator.inspectImportURLsAsync(urls)
    }

    /// P1-05 / P03: Off-main-thread atomic import commit via `LibraryCoordinator`.
    func commitImportAsync(title: String, orderedCandidates: [ImportCandidate]) async throws -> TapeRecord {
        guard let store else { throw LibraryStore.StoreError.notFound }
        let palette = ["#D95D2B", "#3B7A9E", "#C89B3C", "#5B8A5A", "#A84A67"]
        let accent = palette[tapes.count % palette.count]
        let record = try await LibraryCoordinator.commitImportAsync(
            store: store,
            title: title,
            orderedCandidates: orderedCandidates,
            accentHex: accent
        )
        rebuildTapeList()
        if let firstTrack = record.tracks.first {
            let url = store.trackURL(tapeID: record.id, track: firstTrack)
            if let img = await LibraryCoordinator.extractEmbeddedArtwork(from: url) {
                _ = artworkRepository.storeEmbedded(tapeID: record.id, image: img)
                objectWillChange.send()
            }
        }
        return record
    }

    /// V07: Updates 3D inspection orbit while user drags on Walkman chassis (clamped ±18° yaw, ±10° pitch).
    func setInspectOrbit(yawDegrees: Float, pitchDegrees: Float, dragging: Bool) {
        isInspectDragging = dragging
        inspectYaw = min(max(yawDegrees, -18), 18)
        inspectPitch = min(max(pitchDegrees, -10), 10)
        requestRender()
    }

    func endInspectOrbit() {
        isInspectDragging = false
        requestRender()
    }

    /// V06 / P01: Updates custom cassette shell material, length spec & label metadata and refreshes live 3D render.
    func updateTapeCustomization(id: String, title: String, artist: String, accentHex: String, shellStyle: CassetteShellStyle, lengthSpec: TapeLengthSpec = .c60) throws {
        guard let store else { throw LibraryStore.StoreError.notFound }
        try store.updateCustomization(id: id, title: title, artist: artist, accentHex: accentHex, shellStyle: shellStyle, lengthSpec: lengthSpec)
        rebuildTapeList()
        if activeTape?.id == id {
            activeTape = tapes.first(where: { $0.id == id })
            refreshLabelCacheKey()
            updateNowPlaying()
            requestRender()
        }
    }

    /// G03 / P03: Persists user-chosen photo as 1:1 square JPEG cover via `LibraryCoordinator`.
    func saveCustomCover(tapeID: String, imageData: Data) throws {
        guard let store else { throw LibraryStore.StoreError.notFound }
        guard let cropped = LibraryCoordinator.cropSquareCoverJPEG(from: imageData) else { return }
        try store.saveCustomCover(id: tapeID, jpegData: cropped.jpeg)
        let stored = artworkRepository.storeEmbedded(tapeID: tapeID, image: cropped.cgImage)
        rebuildTapeList()
        if activeTape?.id == tapeID {
            activeTape = tapes.first(where: { $0.id == tapeID })
            activeCoverImage = stored.image
            activeCoverRevision = stored.revision
            renderState.hasCoverArt = true
            refreshLabelCacheKey()
            updateNowPlaying()
            requestRender()
        }
    }

    /// G02 / P01: Flips active cassette between SIDE A and SIDE B with 180-degree 3D flip animation.
    func flipCassetteSide() {
        guard activeTape != nil, phase != .empty, phase != .loading, phase != .jammed else { return }
        if phase == .playing {
            pressPause()
        }
        let skip = skipLongAnimations || shouldSkipAnimations
        let events = mechanics.beginFlipSide(loadInstance: deck.load, skipAnimations: skip)
        feedback.handle(events)
        if mechanics.takeFlipApex() {
            applyFlipSideSwap()
        }
        requestRender()
    }

    private func applyFlipSideSwap() {
        let nextSide: TapeSide = (activeSideLabel == TapeSide.sideA.label) ? .sideB : .sideA
        activeSideLabel = nextSide.label
        if let tape = activeTape, let targetTrack = tape.trackIndices(for: nextSide).first {
            apply(deck.selectTrack(targetTrack))
        }
        refreshLabelCacheKey()
        updateNowPlaying()
        requestRender()
    }

    /// V06 / P01: Creates a Mixtape referencing existing local audio files with zero duplication.
    func createMixtape(title: String, artist: String, accentHex: String, shellStyle: CassetteShellStyle, lengthSpec: TapeLengthSpec = .c60, tracks: [TrackRecord]) throws -> TapeRecord {
        guard let store else { throw LibraryStore.StoreError.notFound }
        let created = try store.createMixtape(title: title, artist: artist, accentHex: accentHex, shellStyle: shellStyle, lengthSpec: lengthSpec, tracks: tracks)
        rebuildTapeList()
        return created
    }

    func renameTape(id: String, newTitle: String) {
        do {
            try store?.renameTape(id: id, newTitle: newTitle)
            rebuildTapeList()
            if activeTape?.id == id {
                activeTape = tapes.first(where: { $0.id == id })
                refreshLabelCacheKey()
                requestRender()
            }
        } catch {
            errorBanner = "重命名失败：\(error.localizedDescription)"
        }
    }

    func deleteTape(id: String) {
        if activeTape?.id == id {
            if phase == .playing, let pos = activeProvider.readPosition() {
                deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
            }
            haltAllProviders()
            tapePhysics.reset()
            let effects = deck.eject()
            apply(effects)
            activeTape = nil
            activeCoverImage = nil
            refreshLabelCacheKey()
        }
        do {
            try store?.deleteTape(id: id)
            artworkRepository.remove(tapeID: id)
            rebuildTapeList()
            requestRender()
        } catch {
            errorBanner = "删除失败：\(error.localizedDescription)"
        }
    }

    // MARK: - XPBD Jam & Manual/Pencil Winding (P05 / P06 / H08 / P1-04)

    func triggerTapeJam() {
        // P1-04: Reject .empty, .loading, .failed, .jammed
        switch phase {
        case .ready, .starting, .playing, .paused, .seeking:
            break
        case .empty, .loading, .failed, .jammed:
            return
        }
        foldable.revokeClosePlayIntent()
        let effects = deck.triggerJam()
        apply(effects)
        tapePhysics.triggerJam(initialSlack: 44.0)
        feedback.triggerJamStall()
        syncPublishedState()
        requestRender()
    }

    func windReel(deltaRadians: Float) {
        guard phase == .jammed else { return }
        // P1-04: Signed rotation drives both visual reels and XPBD retraction!
        manualWindAngle += deltaRadians
        if deltaRadians > 0 {
            ratchetAccumulator += deltaRadians
            if ratchetAccumulator >= 0.45 {
                ratchetAccumulator = 0
                feedback.triggerWindRatchet()
            }
        }
        let cleared = tapePhysics.wind(deltaRadians: deltaRadians)
        if cleared {
            deck.clearJam(load: deck.load)
            feedback.handle([.cassetteSeated])
        }
        syncPublishedState()
        requestRender()
    }

    /// M05 Accessibility equivalent for circular winding gesture.
    func autoWindJam() {
        guard phase == .jammed else { return }
        tapePhysics.reset()
        deck.clearJam(load: deck.load)
        feedback.handle([.cassetteSeated])
        syncPublishedState()
        requestRender()
    }

    // MARK: - Mechanical Transport Actions

    func pressPlay() {
        errorBanner = nil
        if phase == .empty || phase == .loading || phase == .failed || phase == .jammed {
            feedback.handle(mechanics.triggerMomentaryPress(.play))
            requestRender()
            return
        }
        let effects = deck.play()
        if effects.isEmpty {
            feedback.handle(mechanics.triggerMomentaryPress(.play))
            requestRender()
            return
        }
        apply(effects)
    }

    func pressPause() {
        if phase == .playing, let pos = activeProvider.readPosition() {
            deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
        }
        let effects = deck.pause()
        if effects.isEmpty {
            feedback.handle(mechanics.triggerMomentaryPress(.pause))
            requestRender()
            return
        }
        apply(effects)
    }

    func togglePause() {
        if phase == .playing, let pos = activeProvider.readPosition() {
            deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
        }
        let effects = deck.togglePause()
        if effects.isEmpty {
            feedback.handle(mechanics.triggerMomentaryPress(.pause))
            requestRender()
            return
        }
        apply(effects)
    }

    func pressStop() {
        foldable.revokeClosePlayIntent()
        if phase == .playing, let pos = activeProvider.readPosition() {
            deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
        }
        feedback.handle(mechanics.triggerMomentaryPress(.stop))
        let effects = deck.stop()
        apply(effects)
    }

    func pressEject() {
        foldable.revokeClosePlayIntent()
        if phase == .playing, let pos = activeProvider.readPosition() {
            deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
        }
        tapePhysics.reset()
        feedback.handle(mechanics.triggerMomentaryPress(.eject))
        let effects = deck.eject()
        if !effects.isEmpty {
            manualWindAngle = 0
            activeProviderTask?.cancel()
            // P0-04: Apply eject effects (including .saveResume) BEFORE clearing activeTape = nil!
            apply(effects)
            try? store?.setActiveTape(id: nil)
            activeTape = nil
            activeCoverImage = nil
            activeCoverRevision = 0
            refreshLabelCacheKey()
            updateNowPlaying()
            requestRender()
        }
    }

    func shortSeek(forward: Bool) {
        let key: TransportKey = forward ? .fwd : .rew
        feedback.handle(mechanics.triggerMomentaryPress(key))
        let delta = forward ? Deck.shortStepSeconds : -Deck.shortStepSeconds
        let effects = deck.shortSeek(deltaSeconds: delta)
        apply(effects)
    }

    func beginPreview(forward: Bool) {
        let key: TransportKey = forward ? .fwd : .rew
        feedback.handle(mechanics.setKeyLatched(key, latched: true))
        let effects = deck.beginPreview(forward ? .forward : .rewind)
        apply(effects)
    }

    func commitPreview(forward: Bool) {
        let key: TransportKey = forward ? .fwd : .rew
        feedback.handle(mechanics.setKeyLatched(key, latched: false))
        let effects = deck.commitPreview()
        apply(effects)
    }

    func cancelPreview(forward: Bool) {
        let key: TransportKey = forward ? .fwd : .rew
        feedback.handle(mechanics.setKeyLatched(key, latched: false))
        let effects = deck.cancelPreview()
        apply(effects)
    }

    func nextTrack() { apply(deck.nextTrack()) }
    func previousTrack() { apply(deck.previousTrack()) }
    func selectTrack(_ index: Int) {
        let wasIdle = (phase == .ready || phase == .paused)
        apply(deck.selectTrack(index))
        // Tapping a track from Track List should start playing immediately!
        if wasIdle && (phase == .ready || phase == .paused) {
            pressPlay()
        }
    }

    /// S07: Scrub to a normalized whole-tape fraction [0, 1] when duration is known.
    func seekToTapeFraction(_ fraction: Double) {
        guard !hasUnknownDuration, totalDuration > 0, fraction.isFinite else { return }
        let clamped = min(max(0, fraction), 1)
        apply(deck.seekToTapePosition(clamped * totalDuration))
    }

    // MARK: - Per-Frame Update

    func tickFrame() {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastFrameTimestamp, 0), 0.1)
        lastFrameTimestamp = now
        pollAudioAndStepMechanics(forceDt: dt)
    }

    private func pollAudioAndStepMechanics(forceDt dt: Double) {
        if phase == .playing, let pos = activeProvider.readPosition() {
            deck.updatePosition(pos.ticket, track: pos.track, offset: pos.offset, hostTime: pos.hostTime)
        }
        if deck.previewDirection != nil {
            deck.updatePreview(dt: dt)
        }
        if tapePhysics.isJammed {
            tapePhysics.step(dt: dt)
        }

        let mechEvents = mechanics.step(dt: dt)
        feedback.handle(mechEvents)
        if let closedLoad = mechanics.takeDoorClosedLoad() {
            deck.closeDoor(load: closedLoad)
        }
        if mechanics.takeFlipApex() {
            applyFlipSideSwap()
        }

        let targetHead: Float = (phase == .playing || phase == .paused) ? 1.0 : 0.0
        headEngageCurrent += (targetHead - headEngageCurrent) * Float(1.0 - exp(-18.0 * dt))

        // V07: Smooth spring return of 3D inspection orbit to center when user releases drag
        if !isInspectDragging {
            let decay = Float(exp(-10.0 * dt))
            inspectYaw *= decay
            inspectPitch *= decay
            if abs(inspectYaw) < 0.08 { inspectYaw = 0 }
            if abs(inspectPitch) < 0.08 { inspectPitch = 0 }
        }

        syncPublishedState()

        // M03 & P1-07: Squared-radius area conservation; safe constant spin when duration is unknown!
        let effectivePos = deck.previewPosition ?? deck.confirmedPosition
        let leftVisual: Float
        let rightVisual: Float
        let supplyAngle: Float
        let takeUpAngle: Float

        if deck.hasUnknownDuration {
            leftVisual = 6.6
            rightVisual = 6.6
            supplyAngle = Float(effectivePos * 2.1) + manualWindAngle
            takeUpAngle = Float(effectivePos * 2.1) + manualWindAngle
        } else {
            let pose = reelGeometry.pose(at: effectivePos, duration: max(deck.totalDuration, 0))
            let rMin: Double = 4.8
            let rMax: Double = 8.2
            let fracSupply = (pose.supplyRadius * pose.supplyRadius - 121.0) / 408.0
            let fracTakeUp = (pose.takeUpRadius * pose.takeUpRadius - 121.0) / 408.0
            leftVisual = Float(sqrt(rMin * rMin + min(max(fracSupply, 0), 1) * (rMax * rMax - rMin * rMin)))
            rightVisual = Float(sqrt(rMin * rMin + min(max(fracTakeUp, 0), 1) * (rMax * rMax - rMin * rMin)))
            supplyAngle = Float(pose.supplyAngle) + manualWindAngle
            takeUpAngle = Float(pose.takeUpAngle) + manualWindAngle
        }

        var state = renderState
        state.yaw = inspectYaw
        state.pitch = inspectPitch
        state.theme = theme
        state.shadingMode = anisotropicShading ? .anisotropicGGX : .directionalRoughness
        state.envRotation = motion.environmentRotation
        state.doorAngle = mechanics.doorAngle
        state.cassetteOffsetY = mechanics.cassetteOffsetY
        state.cassetteOffsetZ = mechanics.cassetteOffsetZ
        state.cassettePitch = mechanics.cassettePitch
        state.cassetteFlipYaw = mechanics.cassetteFlipYaw
        state.cassetteVisible = mechanics.cassetteVisible
        state.supplyRadiusScale = leftVisual / 7.05
        state.takeUpRadiusScale = rightVisual / 5.6
        state.supplyAngle = supplyAngle
        state.takeUpAngle = takeUpAngle
        state.keyTravels = mechanics.keyTravel
        state.headEngage = headEngageCurrent
        state.hasCoverArt = (activeCoverImage != nil || activeTape != nil)
        state.shellStyle = CassetteShellStyle(rawValue: activeTape?.shellStyle ?? "") ?? .classicBrown
        state.ledState = (phase == .jammed) ? 3.0 : ((phase == .playing) ? 2.0 : ((phase == .ready || phase == .paused) ? 1.0 : 0.0))
        renderState = state

        if tapePhysics.isJammed {
            ribbonVertices = tapePhysics.buildRibbonTriangles().map {
                MaterialRenderer.RibbonVertex(position: $0.position, normal: $0.normal)
            }
        } else if !ribbonVertices.isEmpty {
            ribbonVertices = []
        }
    }

    // MARK: - Effect Execution (Serialized across Dual Providers, H06 / P1-06)

    private func haltAllProviders() {
        localProvider.halt()
        mockMusicKitProvider.halt()
        musicKitProvider.halt()
    }

    private func apply(_ effects: [Deck.Effect]) {
        let phaseBefore = deck.phase
        for effect in effects {
            switch effect {
            case .prepare(let ticket):
                guard let tape = activeTape else {
                    deck.preparedOptional(ticket, durations: [])
                    continue
                }
                let provider = activeProvider
                let resolver: (TrackRecord) -> URL = { [weak self] tr in
                    self?.store?.trackURL(tapeID: tape.id, track: tr) ?? URL(fileURLWithPath: "/dev/null")
                }
                activeProviderTask?.cancel()
                activeProviderTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        let durations = try await provider.prepare(tape: tape, resolveLocalURL: resolver)
                        guard !Task.isCancelled, self.deck.load == ticket.load else { return }
                        let savedTrack = tape.resume?.trackIndex ?? 0
                        let savedOffset = tape.resume?.offsetSeconds ?? 0
                        self.deck.preparedOptional(ticket, durations: durations, initialTrack: savedTrack, initialOffset: savedOffset)
                        PlaybackDiagnostics.shared.record(
                            source: provider.sourceType, tapeID: tape.id, trackIndex: self.deck.track,
                            ticket: ticket, phaseBefore: phaseBefore, event: "prepare",
                            phaseAfter: self.deck.phase, mediaPosition: self.deck.confirmedPosition
                        )
                        self.syncPublishedState()
                        self.updateNowPlaying()
                        self.requestRender()
                    } catch {
                        guard !Task.isCancelled, self.deck.load == ticket.load else { return }
                        self.errorBanner = "无法加载磁带音源：\(error.localizedDescription)"
                        self.deck.preparedOptional(ticket, durations: [])
                        PlaybackDiagnostics.shared.record(
                            source: provider.sourceType, tapeID: tape.id, trackIndex: self.deck.track,
                            ticket: ticket, phaseBefore: phaseBefore, event: "prepare",
                            phaseAfter: self.deck.phase, mediaPosition: self.deck.confirmedPosition,
                            result: "error"
                        )
                        self.syncPublishedState()
                    }
                }

            case .start(let ticket, let track, let offset):
                let provider = activeProvider
                activeProviderTask?.cancel()
                activeProviderTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard !Task.isCancelled, self.deck.ticket == ticket else { return }
                    do {
                        try await provider.start(ticket: ticket, track: track, at: offset)
                        if Task.isCancelled || self.deck.ticket != ticket {
                            let isSameActive = (provider.sourceType == self.activeProvider.sourceType)
                                && (self.phase == .playing || self.phase == .starting || self.phase == .seeking)
                            if !isSameActive {
                                provider.halt()
                            }
                            return
                        }
                        let followUp = self.deck.playbackStarted(ticket, success: true)
                        PlaybackDiagnostics.shared.record(
                            source: provider.sourceType, tapeID: self.activeTape?.id, trackIndex: track,
                            ticket: ticket, phaseBefore: phaseBefore, event: "start",
                            phaseAfter: self.deck.phase, mediaPosition: offset
                        )
                        self.apply(followUp)
                    } catch {
                        guard !Task.isCancelled, self.deck.ticket == ticket else { return }
                        self.errorBanner = "播放启动失败：\(error.localizedDescription)"
                        let followUp = self.deck.playbackStarted(ticket, success: false)
                        self.apply(followUp)
                    }
                }

            case .seek(let ticket, let track, let offset, let resume):
                let provider = activeProvider
                if resume {
                    activeProviderTask?.cancel()
                    activeProviderTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        guard !Task.isCancelled, self.deck.ticket == ticket else { return }
                        do {
                            try await provider.start(ticket: ticket, track: track, at: offset)
                            if Task.isCancelled || self.deck.ticket != ticket {
                                let isSameActive = (provider.sourceType == self.activeProvider.sourceType)
                                    && (self.phase == .playing || self.phase == .starting || self.phase == .seeking)
                                if !isSameActive {
                                    provider.halt()
                                }
                                return
                            }
                            self.deck.seekFinished(ticket, track: track, offset: offset)
                            self.syncPublishedState()
                            self.updateNowPlaying()
                        } catch {
                            guard !Task.isCancelled, self.deck.ticket == ticket else { return }
                            self.errorBanner = "定位失败：\(error.localizedDescription)"
                            provider.halt()
                            _ = self.deck.stop()
                            self.syncPublishedState()
                            self.updateNowPlaying()
                        }
                    }
                } else {
                    provider.pause()
                    deck.seekFinished(ticket, track: track, offset: offset)
                }

            case .pauseAudio:
                activeProvider.pause()

            case .halt:
                haltAllProviders()

            case .eject:
                let skip = skipLongAnimations || shouldSkipAnimations
                feedback.handle(mechanics.beginEject(skipAnimations: skip))

            case .playLatched:
                feedback.handle(mechanics.setKeyLatched(.play, latched: true))

            case .saveResume(let tapeID, let track, let offset):
                // P0-04: Persist resume by checking store membership (independent of activeTape == nil)
                if store?.index.tapes.contains(where: { $0.id == tapeID }) == true {
                    try? store?.saveResume(tapeID: tapeID, trackIndex: track, offsetSeconds: offset)
                    rebuildTapeList()
                }

            case .clearResume(let tapeID):
                if store?.index.tapes.contains(where: { $0.id == tapeID }) == true {
                    try? store?.clearResume(tapeID: tapeID)
                    rebuildTapeList()
                }
            }
        }

        feedback.handle(mechanics.setKeyLatched(.play, latched: deck.latched))
        feedback.handle(mechanics.setKeyLatched(.pause, latched: deck.pauseLatched))
        syncPublishedState()
        updateNowPlaying()
        requestRender()
    }

    private func requestRender() {
        renderTick &+= 1
    }

    private func syncPublishedState() {
        if phase != deck.phase { phase = deck.phase }
        if currentTrackIndex != deck.track {
            currentTrackIndex = deck.track
            // P1-5: Keep activeSideLabel derived from the active track's side so 3D label & OLED never drift!
            if let tape = activeTape {
                let derived = tape.side(forTrackAt: deck.track).label
                if activeSideLabel != derived {
                    activeSideLabel = derived
                    refreshLabelCacheKey()
                }
            }
        }
        let nextPos = deck.previewPosition ?? deck.confirmedPosition
        if Int(nextPos) != Int(displayPosition) || abs(nextPos - displayPosition) >= 0.25 {
            displayPosition = nextPos
        }
        if abs(totalDuration - deck.totalDuration) > 0.01 { totalDuration = deck.totalDuration }
        if hasUnknownDuration != deck.hasUnknownDuration { hasUnknownDuration = deck.hasUnknownDuration }
        let nextPrev = (deck.previewDirection != nil)
        if isPreviewing != nextPrev { isPreviewing = nextPrev }
        let nextJam = (deck.phase == .jammed)
        if isJammed != nextJam { isJammed = nextJam }
        if abs(slackLengthMM - tapePhysics.slackLength) >= 1.0 || (tapePhysics.slackLength == 0 && slackLengthMM != 0) {
            slackLengthMM = tapePhysics.slackLength
        }
    }

    private func updateNowPlaying() {
        guard let tape = activeTape, tape.tracks.indices.contains(deck.track) else {
            localAudioEngine.updateNowPlaying(
                albumTitle: nil, trackTitle: nil, trackIndex: 0, trackCount: 0,
                trackDuration: 0, elapsed: 0, isPlaying: false, canPrevious: false, canNext: false, artwork: nil
            )
            // P2-15: Publish empty-deck snapshot on Eject so Widget never shows stale tape!
            WidgetSnapshotStore.save(CassetteWidgetSnapshot(
                tapeTitle: tr("track.empty"),
                artist: "Cassette",
                trackTitle: tr("status.empty"),
                sideLabel: "SIDE A",
                lengthSpec: "C60",
                shellStyleRaw: CassetteShellStyle.classicBrown.rawValue,
                accentHex: "#D95D2B",
                isPlaying: false,
                progress: 0,
                updatedAt: Date()
            ))
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
            return
        }
        let track = tape.tracks[deck.track]
        localAudioEngine.updateNowPlaying(
            albumTitle: tape.title,
            trackTitle: track.title,
            trackIndex: deck.track,
            trackCount: tape.tracks.count,
            trackDuration: track.effectiveDuration,
            elapsed: deck.offset,
            isPlaying: phase == .playing,
            canPrevious: canPreviousTrack,
            canNext: canNextTrack,
            artwork: activeCoverImage
        )
        // P02: Publish live snapshot to CassetteWidget Extension
        let progress = totalDuration > 0 ? min(max(displayPosition / totalDuration, 0), 1) : 0
        WidgetSnapshotStore.save(CassetteWidgetSnapshot(
            tapeTitle: tape.title,
            artist: tape.artist,
            trackTitle: track.title,
            sideLabel: activeSideLabel,
            lengthSpec: tape.lengthSpec,
            shellStyleRaw: tape.shellStyle,
            accentHex: tape.accentHex,
            isPlaying: phase == .playing,
            progress: progress,
            updatedAt: Date()
        ))
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private var shouldSkipAnimations: Bool {
        #if os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return false
        #endif
    }
}
