import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import simd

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
    @Published private(set) var isPreviewing: Bool = false
    @Published private(set) var isJammed: Bool = false
    @Published private(set) var slackLengthMM: Float = 0
    @Published private(set) var errorBanner: String?
    // Non-published render state read directly by MTKView.Coordinator at 60 FPS (avoids 60 Hz SwiftUI re-layouts!)
    private(set) var renderState = MaterialRenderer.RenderState()
    private(set) var ribbonVertices: [MaterialRenderer.RibbonVertex] = []
    private(set) var activeCoverImage: CGImage?
    private(set) var labelCacheKey: MaterialRenderer.LabelCacheKey?
    @Published private(set) var renderTick: UInt64 = 0

    // v1.1 Theme, Language, Foldable & Realism settings
    @Published var theme: ChassisTheme = .t01Silver {
        didSet {
            renderState.theme = theme
            refreshLabelCacheKey()
            requestRender()
        }
    }
    @Published var language: AppLanguage = .zhHans
    @Published var foldableSimulatorEnabled: Bool = false
    @Published var foldAngleDegrees: Double = 0 {
        didSet { applyFoldAngle(foldAngleDegrees) }
    }
    @Published private(set) var foldablePosture: FoldablePosture = .closed
    @Published var includeMockAppleMusic: Bool = true {
        didSet { rebuildTapeList() }
    }
    @Published var dynamicReflectionEnabled: Bool = true {
        didSet { motion.isEnabled = dynamicReflectionEnabled }
    }
    @Published var mechanicalSFXEnabled: Bool = true {
        didSet { feedback.sfxEnabled = mechanicalSFXEnabled }
    }
    @Published var staticNoiseEnabled: Bool = false {
        didSet { localProvider.dsp.parameters.staticNoiseEnabled = staticNoiseEnabled }
    }
    @Published var tapeDSPEnabled: Bool = false {
        didSet { localProvider.dsp.parameters.dspEnabled = tapeDSPEnabled }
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
    let feedback = MechanicalFeedback()
    private let localAudioEngine = TapeAudioEngine()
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
    private var checkpointTask: Task<Void, Never>?
    private var coverTask: Task<Void, Never>?
    private var ratchetAccumulator: Float = 0

    func tr(_ key: String) -> String { L10n.t(key, lang: language) }

    var needsContinuousRendering: Bool {
        guard !isBackground else { return false }
        if phase == .playing || phase == .loading || phase == .starting || phase == .seeking || isPreviewing {
            return true
        }
        if isJammed && !tapePhysics.isSettled { return true }
        if mechanics.isAnimating { return true }
        let targetHead: Float = (phase == .playing || phase == .paused) ? 1.0 : 0.0
        if abs(headEngageCurrent - targetHead) > 0.01 { return true }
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
        setupCallbacks()
        initializeStore()
        startIndependentCheckpointLoop()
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
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let root = docs.appendingPathComponent("CassetteLibrary", isDirectory: true)
            let store = try LibraryStore(rootURL: root)
            let demoDir = store.tapesRootURL.appendingPathComponent(LibraryStore.demoTapeID, isDirectory: true)
            let demoTracks = try TapeAudioEngine.ensureBuiltInDemoTracks(in: demoDir)
            try store.ensureBuiltInDemoTape(tracks: demoTracks)
            self.store = store
            rebuildTapeList()

            if let lastID = store.index.activeTapeID,
               let savedTape = tapes.first(where: { $0.id == lastID }) {
                selectTape(savedTape, silentRestore: true)
            }
        } catch {
            errorBanner = "初始化磁带库失败：\(error.localizedDescription)"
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
            // Pull freshest live audio clock before saving resume on background transition (H07)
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
        }
    }

    // MARK: - Foldable Hinge Linkage (P07 / P08 / B02 / H05)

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
            case .consumeClosePlayIntent(let source, let load, _):
                // B02: Only local/authorized sources auto-play on lid close; Apple Music stays READY
                guard source.capabilities.supportsAutoPlayOnClose,
                      deck.load == load,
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
        if phase != .empty {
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
        let skip = silentRestore || skipLongAnimations || shouldSkipAnimations
        let mechEvents = mechanics.beginLoad(loadInstance: currentLoad, skipAnimations: skip)
        if !silentRestore { feedback.handle(mechEvents) }
        if let closedLoad = mechanics.takeDoorClosedLoad() {
            deck.closeDoor(load: closedLoad)
        }

        // If selected while foldable is Open/Tent and source permits close-to-play, arm one-shot intent
        if foldableSimulatorEnabled && (foldablePosture == .open || foldablePosture == .tent) {
            foldable.armClosePlayIntent(source: tape.sourceType, load: currentLoad, command: deck.ticket.command)
        }

        loadCoverAsync(for: tape, loadInstance: currentLoad)
        apply(loadEffects)
        syncPublishedState()
    }

    private func loadCoverAsync(for tape: TapeRecord, loadInstance: UInt64) {
        coverTask?.cancel()
        activeCoverImage = nil
        refreshLabelCacheKey()
        guard tape.sourceType.capabilities.supportsCoverRecomposite,
              tape.sourceType == .local,
              let firstTrack = tape.tracks.first,
              let url = store?.trackURL(tapeID: tape.id, track: firstTrack) else { return }

        coverTask = Task.detached(priority: .utility) { [weak self] in
            let asset = AVURLAsset(url: url)
            let items = (try? await asset.load(.commonMetadata)) ?? []
            var extracted: CGImage?
            for item in items where item.commonKey == .commonKeyArtwork {
                if let data = try? await item.load(.dataValue),
                   let source = CGImageSourceCreateWithData(data as CFData, nil) {
                    let opts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 512
                    ]
                    extracted = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
                    break
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.deck.load == loadInstance, self.activeTape?.id == tape.id else { return }
                self.activeCoverImage = extracted
                self.renderState.hasCoverArt = (extracted != nil)
                self.refreshLabelCacheKey()
            }
        }
    }

    private func refreshLabelCacheKey() {
        let title = activeTape?.title ?? "DEMO TAPE"
        labelCacheKey = MaterialRenderer.LabelCacheKey(
            sourceType: activeTape?.sourceType ?? .local,
            tapeID: activeTape?.id ?? "empty",
            artworkVersion: (activeTape?.artworkVersion ?? 1) + (activeCoverImage != nil ? 1000 : 0),
            theme: theme,
            title: title
        )
    }

    func retryPreparation() {
        errorBanner = nil
        let effects = deck.retry()
        apply(effects)
        syncPublishedState()
    }

    /// H12: Off-main-thread file probing & real decoding verification for 5 formats.
    func inspectImportURLsAsync(_ urls: [URL]) async -> [ImportCandidate] {
        await Task.detached(priority: .userInitiated) {
            urls.map { url in
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let result = TapeAudioEngine.inspectAudioFile(at: url)
                let name = url.deletingPathExtension().lastPathComponent
                return ImportCandidate(
                    sourceURL: url,
                    displayTitle: name.isEmpty ? url.lastPathComponent : name,
                    duration: result.duration,
                    failureReason: result.error
                )
            }
        }.value
    }

    func commitImport(title: String, orderedCandidates: [ImportCandidate]) throws -> TapeRecord {
        guard let store else { throw LibraryStore.StoreError.notFound }
        let accessedURLs = orderedCandidates.filter { $0.isValid }.map { url -> (URL, Bool) in
            (url.sourceURL, url.sourceURL.startAccessingSecurityScopedResource())
        }
        defer {
            for (u, ok) in accessedURLs where ok {
                u.stopAccessingSecurityScopedResource()
            }
        }
        let palette = ["#D95D2B", "#3B7A9E", "#C89B3C", "#5B8A5A", "#A84A67"]
        let accent = palette[tapes.count % palette.count]
        let record = try store.commitImport(title: title, orderedCandidates: orderedCandidates, accentHex: accent)
        rebuildTapeList()
        return record
    }

    func renameTape(id: String, newTitle: String) {
        do {
            try store?.renameTape(id: id, newTitle: newTitle)
            rebuildTapeList()
            if activeTape?.id == id {
                activeTape = tapes.first(where: { $0.id == id })
                refreshLabelCacheKey()
            }
        } catch {
            errorBanner = "重命名失败：\(error.localizedDescription)"
        }
    }

    func deleteTape(id: String) {
        if activeTape?.id == id {
            haltAllProviders()
            tapePhysics.reset()
            let effects = deck.eject()
            apply(effects)
            activeTape = nil
        }
        do {
            try store?.deleteTape(id: id)
            rebuildTapeList()
        } catch {
            errorBanner = "删除失败：\(error.localizedDescription)"
        }
    }

    // MARK: - XPBD Jam & Manual/Pencil Winding (P05 / P06 / H08)

    func triggerTapeJam() {
        guard phase != .empty && phase != .loading && phase != .jammed else { return }
        foldable.revokeClosePlayIntent()
        let effects = deck.triggerJam()
        apply(effects)
        tapePhysics.triggerJam(initialSlack: 44.0)
        feedback.triggerJamStall()
        syncPublishedState()
    }

    func windReel(deltaRadians: Float) {
        guard phase == .jammed else { return }
        ratchetAccumulator += abs(deltaRadians)
        if ratchetAccumulator >= 0.45 {
            ratchetAccumulator = 0
            feedback.triggerWindRatchet()
        }
        let cleared = tapePhysics.wind(deltaRadians: deltaRadians)
        if cleared {
            deck.clearJam(load: deck.load)
            feedback.handle([.cassetteSeated])
        }
        syncPublishedState()
    }

    /// M05 Accessibility equivalent for circular winding gesture.
    func autoWindJam() {
        guard phase == .jammed else { return }
        tapePhysics.reset()
        deck.clearJam(load: deck.load)
        feedback.handle([.cassetteSeated])
        syncPublishedState()
    }

    // MARK: - Mechanical Transport Actions

    func pressPlay() {
        errorBanner = nil
        if phase == .empty || phase == .loading || phase == .failed || phase == .jammed {
            feedback.handle(mechanics.triggerMomentaryPress(.play))
            return
        }
        let effects = deck.play()
        if effects.isEmpty {
            feedback.handle(mechanics.triggerMomentaryPress(.play))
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
        tapePhysics.reset()
        feedback.handle(mechanics.triggerMomentaryPress(.eject))
        let effects = deck.eject()
        if !effects.isEmpty {
            try? store?.setActiveTape(id: nil)
            activeTape = nil
            activeCoverImage = nil
            refreshLabelCacheKey()
            apply(effects)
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
    func selectTrack(_ index: Int) { apply(deck.selectTrack(index)) }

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

        let targetHead: Float = (phase == .playing || phase == .paused) ? 1.0 : 0.0
        headEngageCurrent += (targetHead - headEngageCurrent) * Float(1.0 - exp(-18.0 * dt))

        syncPublishedState()

        // M03: Visual reel radius uses SQUARED-RADIUS interpolation for strict GPU area conservation!
        let effectivePos = deck.previewPosition ?? deck.confirmedPosition
        let pose = reelGeometry.pose(at: effectivePos, duration: max(deck.totalDuration, 0))
        let rMin: Double = 4.8
        let rMax: Double = 8.2
        let fracSupply = (pose.supplyRadius * pose.supplyRadius - 121.0) / 408.0
        let fracTakeUp = (pose.takeUpRadius * pose.takeUpRadius - 121.0) / 408.0
        let leftVisual = Float(sqrt(rMin * rMin + min(max(fracSupply, 0), 1) * (rMax * rMax - rMin * rMin)))
        let rightVisual = Float(sqrt(rMin * rMin + min(max(fracTakeUp, 0), 1) * (rMax * rMax - rMin * rMin)))

        var state = renderState
        state.theme = theme
        state.shadingMode = anisotropicShading ? .anisotropicGGX : .directionalRoughness
        state.envRotation = motion.environmentRotation
        state.doorAngle = mechanics.doorAngle
        state.cassetteOffsetY = mechanics.cassetteOffsetY
        state.cassetteVisible = mechanics.cassetteVisible
        state.supplyRadiusScale = leftVisual / 7.05
        state.takeUpRadiusScale = rightVisual / 5.6
        state.supplyAngle = Float(pose.supplyAngle)
        state.takeUpAngle = Float(pose.takeUpAngle)
        state.keyTravels = mechanics.keyTravel
        state.headEngage = headEngageCurrent
        state.hasCoverArt = (activeCoverImage != nil || activeTape != nil)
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

    // MARK: - Effect Execution (Serialized across Dual Providers, H06)

    private func haltAllProviders() {
        localProvider.halt()
        mockMusicKitProvider.halt()
        musicKitProvider.halt()
    }

    private func apply(_ effects: [Deck.Effect]) {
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
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        let durations = try await provider.prepare(tape: tape, resolveLocalURL: resolver)
                        let savedTrack = tape.resume?.trackIndex ?? 0
                        let savedOffset = tape.resume?.offsetSeconds ?? 0
                        self.deck.preparedOptional(ticket, durations: durations, initialTrack: savedTrack, initialOffset: savedOffset)
                        self.syncPublishedState()
                    } catch {
                        self.errorBanner = "无法加载磁带音源：\(error.localizedDescription)"
                        self.deck.preparedOptional(ticket, durations: [])
                        self.syncPublishedState()
                    }
                }

            case .start(let ticket, let track, let offset):
                let provider = activeProvider
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        try await provider.start(ticket: ticket, track: track, at: offset)
                        // H06: If ticket became stale while awaiting async start, compensate by halting!
                        if self.deck.ticket != ticket {
                            provider.halt()
                            return
                        }
                        let followUp = self.deck.playbackStarted(ticket, success: true)
                        self.apply(followUp)
                    } catch {
                        self.errorBanner = "播放启动失败：\(error.localizedDescription)"
                        let followUp = self.deck.playbackStarted(ticket, success: false)
                        self.apply(followUp)
                    }
                }

            case .seek(let ticket, let track, let offset, let resume):
                let provider = activeProvider
                if resume {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        do {
                            try await provider.start(ticket: ticket, track: track, at: offset)
                            if self.deck.ticket != ticket {
                                provider.halt()
                                return
                            }
                            self.deck.seekFinished(ticket, track: track, offset: offset)
                            self.syncPublishedState()
                        } catch {
                            self.errorBanner = "定位失败：\(error.localizedDescription)"
                            provider.halt()
                            _ = self.deck.stop()
                            self.syncPublishedState()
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
                if activeTape?.sourceType == .local {
                    try? store?.saveResume(tapeID: tapeID, trackIndex: track, offsetSeconds: offset)
                    rebuildTapeList()
                }

            case .clearResume(let tapeID):
                if activeTape?.sourceType == .local {
                    try? store?.clearResume(tapeID: tapeID)
                    rebuildTapeList()
                }
            }
        }

        feedback.handle(mechanics.setKeyLatched(.play, latched: deck.latched))
        feedback.handle(mechanics.setKeyLatched(.pause, latched: deck.pauseLatched))
        syncPublishedState()
        updateNowPlaying()
    }

    private func requestRender() {
        renderTick &+= 1
    }

    private func syncPublishedState() {
        if phase != deck.phase { phase = deck.phase }
        if currentTrackIndex != deck.track { currentTrackIndex = deck.track }
        let nextPos = deck.previewPosition ?? deck.confirmedPosition
        if Int(nextPos) != Int(displayPosition) || abs(nextPos - displayPosition) >= 0.25 {
            displayPosition = nextPos
        }
        if abs(totalDuration - deck.totalDuration) > 0.01 { totalDuration = deck.totalDuration }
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
                trackDuration: 0, elapsed: 0, isPlaying: false, canPrevious: false, canNext: false
            )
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
            canNext: canNextTrack
        )
    }

    private var shouldSkipAnimations: Bool {
        #if os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return false
        #endif
    }
}
