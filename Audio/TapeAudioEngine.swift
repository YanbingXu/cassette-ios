import AVFoundation
import CoreGraphics
import Darwin
import Foundation
import Synchronization
#if os(iOS)
import MediaPlayer
import UIKit
#endif

/// S03: True lock-free real-time stereo PCM render core invoked by `AVAudioSourceNode`.
/// - ZERO locks, ZERO heap allocations, ZERO disk I/O, ZERO Task creation inside `render()`!
/// - Consumes fixed-capacity (~1 MiB) SPSC `PCMBufferQueue` fed by background `StreamingDecoder`.
/// - Parameters & control state cross the real-time boundary exclusively via `Synchronization.Atomic`.
final class DSPPlaybackCore: @unchecked Sendable {
    let ring = PCMBufferQueue(capacityPowerOfTwo: 17) // 131,072 stereo frames (~1.0 MiB flat!)
    lazy var decoder = StreamingDecoder(ring: ring)

    private let dsp = TapeDSPProcessor()
    private let playingFlag = Atomic<Bool>(false)
    private let endSignaledFlag = Atomic<Bool>(false)
    private let errorSignaledFlag = Atomic<Bool>(false)
    private let playedFrames = Atomic<Int>(0)
    private let startFrame = Atomic<Int>(0)
    private let sampleRateBits = Atomic<UInt64>(Double(48_000).bitPattern)
    private let dspFlags = Atomic<UInt32>(0) // bit 0: dspEnabled, bit 1: staticNoiseEnabled
    private let dspResetNeeded = Atomic<Bool>(false)
    private let underrunCount = Atomic<Int>(0)
    private let lastHostTime = Atomic<UInt64>(0)
    private let activeRenderCallbacks = Atomic<Int32>(0)

    var dspParameters: TapeDSPProcessor.Parameters {
        get {
            let f = dspFlags.load(ordering: .acquiring)
            return TapeDSPProcessor.Parameters(
                dspEnabled: (f & 1) != 0,
                staticNoiseEnabled: (f & 2) != 0
            )
        }
        set {
            var bits: UInt32 = 0
            if newValue.dspEnabled { bits |= 1 }
            if newValue.staticNoiseEnabled { bits |= 2 }
            dspFlags.store(bits, ordering: .releasing)
        }
    }

    var underruns: Int {
        underrunCount.load(ordering: .acquiring)
    }

    func resetDSPState() {
        dspResetNeeded.store(true, ordering: .releasing)
    }

    /// P1-1: Waits for any in-flight real-time render callback to exit after `playingFlag = false`
    /// before resetting the SPSC ring buffer or starting a new decoder epoch.
    private func waitForRenderQuiescence() {
        let deadline = mach_absolute_time() + 20_000_000 // ~20ms bounded safety cap
        while activeRenderCallbacks.load(ordering: .acquiring) > 0 && mach_absolute_time() < deadline {
            sched_yield()
        }
    }

    func beginTrack(url: URL, startFrame: AVAudioFramePosition, epoch: UInt64) throws -> Double {
        playingFlag.store(false, ordering: .releasing)
        endSignaledFlag.store(false, ordering: .releasing)
        errorSignaledFlag.store(false, ordering: .releasing)
        waitForRenderQuiescence()
        let rate = try decoder.start(url: url, startFrame: startFrame, epoch: epoch)
        self.startFrame.store(Int(startFrame), ordering: .releasing)
        self.playedFrames.store(0, ordering: .releasing)
        self.sampleRateBits.store(rate.bitPattern, ordering: .releasing)
        self.dspResetNeeded.store(true, ordering: .releasing)
        self.lastHostTime.store(mach_absolute_time(), ordering: .releasing)
        self.playingFlag.store(true, ordering: .releasing)
        return rate
    }

    func pause() {
        playingFlag.store(false, ordering: .releasing)
    }

    func halt() {
        playingFlag.store(false, ordering: .releasing)
        endSignaledFlag.store(false, ordering: .releasing)
        errorSignaledFlag.store(false, ordering: .releasing)
        waitForRenderQuiescence()
        decoder.stop()
        ring.reset()
    }

    /// Consumes a one-shot natural-end signal from the non-real-time control thread.
    func takeEndSignaled() -> Bool {
        endSignaledFlag.exchange(false, ordering: .acquiringAndReleasing)
    }

    /// P2-8: Consumes a one-shot streaming decode error signal (distinct from normal EOF).
    func takeErrorSignaled() -> Bool {
        errorSignaledFlag.exchange(false, ordering: .acquiringAndReleasing)
    }

    func readPosition() -> (offset: Double, sampleRate: Double, hostTime: UInt64)? {
        guard playingFlag.load(ordering: .acquiring) else { return nil }
        let sr = Double(bitPattern: sampleRateBits.load(ordering: .acquiring))
        guard sr > 0 else { return nil }
        let totalFrame = startFrame.load(ordering: .acquiring) + playedFrames.load(ordering: .acquiring)
        let host = lastHostTime.load(ordering: .acquiring)
        return (Double(totalFrame) / sr, sr, host)
    }

    /// Real-time audio render callback invoked by `AVAudioSourceNode` (stereo non-interleaved Float32).
    /// STRICTLY LOCK-FREE, ALLOCATION-FREE, I/O-FREE, AND TASK-FREE!
    func render(frameCount: Int, outputBuffers: UnsafeMutableAudioBufferListPointer, hostTime: UInt64) -> OSStatus {
        let n = frameCount
        guard outputBuffers.count >= 2,
              let outL = outputBuffers[0].mData?.assumingMemoryBound(to: Float.self),
              let outR = outputBuffers[1].mData?.assumingMemoryBound(to: Float.self) else {
            for b in outputBuffers {
                if let ptr = b.mData { memset(ptr, 0, Int(b.mDataByteSize)) }
            }
            return noErr
        }

        guard playingFlag.load(ordering: .acquiring) else {
            memset(outL, 0, n * MemoryLayout<Float>.size)
            memset(outR, 0, n * MemoryLayout<Float>.size)
            return noErr
        }

        _ = activeRenderCallbacks.wrappingAdd(1, ordering: .acquiringAndReleasing)
        defer { _ = activeRenderCallbacks.wrappingSubtract(1, ordering: .acquiringAndReleasing) }
        // Re-check playingFlag after entering active section to close the check-then-enter window!
        guard playingFlag.load(ordering: .acquiring) else {
            memset(outL, 0, n * MemoryLayout<Float>.size)
            memset(outR, 0, n * MemoryLayout<Float>.size)
            return noErr
        }

        if dspResetNeeded.exchange(false, ordering: .acquiringAndReleasing) {
            dsp.resetState()
        }

        let got = ring.read(outLeft: outL, outRight: outR, count: n)
        if got < n {
            memset(outL + got, 0, (n - got) * MemoryLayout<Float>.size)
            memset(outR + got, 0, (n - got) * MemoryLayout<Float>.size)
            if ring.eofFlag.load(ordering: .acquiring) && ring.availableToRead == 0 {
                playingFlag.store(false, ordering: .releasing)
                if ring.decodeErrorFlag.load(ordering: .acquiring) {
                    errorSignaledFlag.store(true, ordering: .releasing)
                } else {
                    endSignaledFlag.store(true, ordering: .releasing)
                }
            } else {
                _ = underrunCount.wrappingAdd(1, ordering: .relaxed)
            }
        }

        let flags = dspFlags.load(ordering: .acquiring)
        dsp.parameters.dspEnabled = (flags & 1) != 0
        dsp.parameters.staticNoiseEnabled = (flags & 2) != 0
        let sr = Double(bitPattern: sampleRateBits.load(ordering: .acquiring))
        dsp.processStereo(left: outL, right: outR, frameCount: n, sampleRate: sr > 0 ? sr : 48_000)

        _ = playedFrames.wrappingAdd(got, ordering: .releasing)
        lastHostTime.store(hostTime > 0 ? hostTime : mach_absolute_time(), ordering: .releasing)
        return noErr
    }
}

/// Multi-track local audio playback engine with STREAMING background decoding,
/// LOCK-FREE real-time stereo Tape DSP + Static Noise processing, unified SFX mixer attachment (H10),
/// non-real-time completion polling, and iOS Now Playing / Remote Command integration.
@MainActor
final class TapeAudioEngine {
    struct PositionReading {
        let ticket: Deck.Ticket
        let track: Int
        let offset: Double
        let sampleRate: Double
        let hostTime: UInt64
    }

    let engine = AVAudioEngine()
    let dspCore = DSPPlaybackCore()
    private var sourceNode: AVAudioSourceNode?
    private var connectedSampleRate: Double = 0
    private var trackURLs: [URL] = []
    private var trackDurations: [Double] = []
    private var trackSampleRates: [Double] = []
    private var activeTicket: Deck.Ticket?
    private var currentTrack = 0
    private var scheduleGeneration: UInt64 = 0
    private var completionMonitorTask: Task<Void, Never>?

    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)?
    var onPlaybackEnded: ((Deck.Ticket) -> Void)?
    var onCrossTrackFailed: ((Deck.Ticket, Int, String) -> Void)?
    var onInterruptionOrRouteDisconnect: (() -> Void)?

    // Remote command callbacks routed through the same Deck state machine as on-screen keys
    var onRemotePlay: (() -> Void)?
    var onRemotePause: (() -> Void)?
    var onRemoteTogglePlayPause: (() -> Void)?
    var onRemoteStop: (() -> Void)?
    var onRemoteNextTrack: (() -> Void)?
    var onRemotePreviousTrack: (() -> Void)?

    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init() {
        setupNotificationsAndRemoteCommands()
        startCompletionMonitor()
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func startCompletionMonitor() {
        completionMonitorTask?.cancel()
        completionMonitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard let self else { return }
                if self.dspCore.takeErrorSignaled(), let ticket = self.activeTicket {
                    let failedTrack = self.currentTrack
                    self.halt()
                    self.onCrossTrackFailed?(ticket, failedTrack, "音频流解码失败（文件可能损坏）")
                } else if self.dspCore.takeEndSignaled(), let ticket = self.activeTicket {
                    self.advanceOrFinish(ticket: ticket, generation: self.scheduleGeneration, finishedTrack: self.currentTrack)
                }
            }
        }
    }

    /// Unified audio graph attachment for MechanicalFeedback SFX (H10).
    /// Bypasses TapeDSPProcessor so mechanical clicks remain crisp even when Tape DSP is on.
    func attachAuxiliaryNode(_ node: AVAudioNode, format: AVAudioFormat) {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func ensureEngineRunningForAuxiliary() {
        if !engine.isRunning {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default)
            try? session.setActive(true)
            #endif
            try? engine.start()
        }
    }

    /// Validates an audio file for local import (MP3, M4A/AAC, standalone .aac, WAV, FLAC, CAF)
    /// by actually decoding PCM frames to catch corrupted or truncated files (P1-05 / S02).
    nonisolated static func inspectAudioFile(at url: URL) -> (duration: Double?, error: String?) {
        do {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            let rate = format.sampleRate
            guard rate.isFinite, rate > 0, file.length > 0 else {
                return (nil, "音频时长无效或为空文件")
            }
            let probeCount = AVAudioFrameCount(min(file.length, 4096))
            guard let probe = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: probeCount) else {
                return (nil, "无法分配音频解码缓冲")
            }
            try file.read(into: probe, frameCount: probeCount)
            guard probe.frameLength > 0 else {
                return (nil, "音频文件已损坏或无法解码 PCM 数据")
            }
            let seconds = Double(file.length) / rate
            guard seconds.isFinite, seconds > 0 else {
                return (nil, "音频时长无法解析")
            }
            return (seconds, nil)
        } catch {
            return (nil, "无法解码：\(error.localizedDescription)")
        }
    }

    /// Generates 4 curated, copyright-free retro cassette albums (nonisolated so it can run off MainActor!).
    nonisolated static func ensureBuiltInAlbums(in tapesRoot: URL) throws -> [TapeRecord] {
        struct TrackSeed {
            let id: String
            let title: String
            let file: String
            let rate: Double
            let seconds: Double
            let rootFreqs: [Double]
            let tempo: Double
            let style: Int
        }
        struct AlbumDef {
            let id: String
            let title: String
            let artist: String
            let accentHex: String
            let coverStyle: String
            let isDefaultDemo: Bool
            let tracks: [TrackSeed]
        }

        let albums: [AlbumDef] = [
            AlbumDef(
                id: LibraryStore.demoTapeID,
                title: "Midnight Express 1984",
                artist: "TAPE LAB · TOKYO",
                accentHex: "#2F6690",
                coverStyle: "night-train",
                isDefaultDemo: true,
                tracks: [
                    TrackSeed(id: "demo-01", title: "01 · Night Train (48 kHz)", file: "01-night-train.caf", rate: 48_000, seconds: 16, rootFreqs: [220.0, 261.63, 329.63, 392.0], tempo: 2.0, style: 0),
                    TrackSeed(id: "demo-02", title: "02 · Rainy Platform (44.1 kHz)", file: "02-blue-hour.caf", rate: 44_100, seconds: 14, rootFreqs: [196.0, 246.94, 293.66, 392.0], tempo: 1.8, style: 0),
                    TrackSeed(id: "demo-03", title: "03 · Last Express (48 kHz)", file: "03-long-waves.caf", rate: 48_000, seconds: 14, rootFreqs: [174.61, 220.0, 261.63, 349.23], tempo: 2.2, style: 0)
                ]
            ),
            AlbumDef(
                id: "builtin-blue-hour",
                title: "Blue Hour Sessions",
                artist: "KAZUO & QUARTET",
                accentHex: "#3A5A8C",
                coverStyle: "blue-hour",
                isDefaultDemo: true,
                tracks: [
                    TrackSeed(id: "bh-01", title: "01 · Velvet Rhodes", file: "01-velvet-rhodes.caf", rate: 48_000, seconds: 16, rootFreqs: [261.63, 311.13, 392.0, 466.16], tempo: 1.4, style: 1),
                    TrackSeed(id: "bh-02", title: "02 · Indigo Lounge", file: "02-indigo-lounge.caf", rate: 44_100, seconds: 15, rootFreqs: [233.08, 293.66, 349.23, 440.0], tempo: 1.25, style: 1)
                ]
            ),
            AlbumDef(
                id: "builtin-sunny-tape",
                title: "Sunny Day Cassette",
                artist: "SUMMER ROOFTOP",
                accentHex: "#D95D2B",
                coverStyle: "sunny-tape",
                isDefaultDemo: true,
                tracks: [
                    TrackSeed(id: "sun-01", title: "01 · Golden Hour Walk", file: "01-golden-hour.caf", rate: 48_000, seconds: 16, rootFreqs: [293.66, 369.99, 440.0, 587.33], tempo: 2.5, style: 2),
                    TrackSeed(id: "sun-02", title: "02 · Seaside Polaroid", file: "02-seaside-polaroid.caf", rate: 48_000, seconds: 14, rootFreqs: [261.63, 329.63, 392.0, 523.25], tempo: 2.2, style: 2)
                ]
            ),
            AlbumDef(
                id: "builtin-tokyo-84",
                title: "Tokyo 1984 FM",
                artist: "SHIBUYA FM 84.7",
                accentHex: "#B84A62",
                coverStyle: "tokyo-84",
                isDefaultDemo: true,
                tracks: [
                    TrackSeed(id: "tk-01", title: "01 · Shibuya Neon", file: "01-shibuya-neon.caf", rate: 48_000, seconds: 16, rootFreqs: [246.94, 311.13, 369.99, 493.88], tempo: 3.0, style: 3),
                    TrackSeed(id: "tk-02", title: "02 · Arcade Sunset", file: "02-arcade-sunset.caf", rate: 44_100, seconds: 15, rootFreqs: [220.0, 277.18, 329.63, 440.0], tempo: 2.8, style: 3)
                ]
            )
        ]

        var builtIns: [TapeRecord] = []
        for album in albums {
            let dir = tapesRoot.appendingPathComponent(album.id, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var trackRecords: [TrackRecord] = []
            for spec in album.tracks {
                let url = dir.appendingPathComponent(spec.file)
                if !FileManager.default.fileExists(atPath: url.path) {
                    try synthesizeStereoTrack(
                        to: url,
                        rate: spec.rate,
                        seconds: spec.seconds,
                        freqs: spec.rootFreqs,
                        tempo: spec.tempo,
                        style: spec.style
                    )
                }
                trackRecords.append(TrackRecord(
                    id: spec.id,
                    title: spec.title,
                    fileName: spec.file,
                    duration: spec.seconds,
                    fileExtension: "caf"
                ))
            }
            builtIns.append(TapeRecord(
                id: album.id,
                title: album.title,
                artist: album.artist,
                isBuiltInDemo: album.isDefaultDemo,
                sourceType: .local,
                tracks: trackRecords,
                resume: nil,
                accentHex: album.accentHex,
                builtInCoverStyle: album.coverStyle,
                createdAt: Date(timeIntervalSince1970: 1_735_000_000)
            ))
        }
        return builtIns
    }

    nonisolated static func ensureBuiltInDemoTracks(in directory: URL) throws -> [TrackRecord] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let specs: [(id: String, title: String, file: String, rate: Double, seconds: Double, freqs: [Double])] = [
            ("demo-01", "01 · Night Train (48 kHz)", "01-night-train.caf", 48_000, 14, [220.0, 277.18, 329.63, 440.0]),
            ("demo-02", "02 · Blue Hour (44.1 kHz)", "02-blue-hour.caf", 44_100, 14, [196.0, 246.94, 293.66, 392.0]),
            ("demo-03", "03 · Long Waves (48 kHz)", "03-long-waves.caf", 48_000, 12, [174.61, 220.0, 261.63, 349.23])
        ]
        var records: [TrackRecord] = []
        for spec in specs {
            let url = directory.appendingPathComponent(spec.file)
            if !FileManager.default.fileExists(atPath: url.path) {
                try synthesizeStereoTrack(to: url, rate: spec.rate, seconds: spec.seconds, freqs: spec.freqs, tempo: 2.0, style: 0)
            }
            records.append(TrackRecord(
                id: spec.id,
                title: spec.title,
                fileName: spec.file,
                duration: spec.seconds,
                fileExtension: "caf"
            ))
        }
        return records
    }

    nonisolated private static func synthesizeStereoTrack(
        to url: URL, rate: Double, seconds: Double, freqs: [Double], tempo: Double, style: Int
    ) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let frameCount = AVAudioFrameCount(rate * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        let dataL = buffer.floatChannelData![0]
        let dataR = buffer.floatChannelData![1]
        let stepDur = 1.0 / tempo
        for i in 0..<Int(frameCount) {
            let t = Double(i) / rate
            let step = Int(t * tempo) % freqs.count
            let f = freqs[step]
            let localT = t.truncatingRemainder(dividingBy: stepDur)
            let env = min(1.0, localT / 0.018) * exp(-3.2 * localT)
            let bass = 0.08 * sin(2.0 * .pi * freqs[0] * 0.5 * t)
            let chord = 0.05 * sin(2.0 * .pi * freqs[1] * 0.5 * t) + 0.04 * sin(2.0 * .pi * freqs[2] * 0.5 * t)
            let harmonic = style == 3 ? 0.35 * sin(6.0 * .pi * f * t) : 0.22 * sin(4.0 * .pi * f * t)
            let lead = 0.16 * env * (sin(2.0 * .pi * f * t) + harmonic)
            let pan = 0.5 + 0.22 * sin(2.0 * .pi * 0.35 * t + Double(style))
            let fadeIn = min(1.0, t / 0.08)
            let fadeOut = t > seconds - 0.5 ? max(0.0, (seconds - t) / 0.5) : 1.0
            let gain = fadeIn * fadeOut
            dataL[i] = Float((bass + chord * 0.9 + lead * (1.0 - pan * 0.45)) * gain)
            dataR[i] = Float((bass + chord * 1.1 + lead * (0.55 + pan * 0.45)) * gain)
        }
        let out = try AVAudioFile(forWriting: url, settings: format.settings)
        try out.write(from: buffer)
        out.close()
    }

    func prepare(urls: [URL]) throws -> [Double] {
        halt()
        var durations: [Double] = []
        var rates: [Double] = []
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let rate = file.processingFormat.sampleRate
            guard rate.isFinite, rate > 0, file.length > 0 else {
                throw EngineError.invalidAudioFile(url.lastPathComponent)
            }
            durations.append(Double(file.length) / rate)
            rates.append(rate)
        }
        trackURLs = urls
        trackDurations = durations
        trackSampleRates = rates
        return durations
    }

    /// P2-11: Off-MainActor audio file probing so opening multi-track albums never blocks UI!
    func prepareAsync(urls: [URL]) async throws -> [Double] {
        halt()
        let probed: [(Double, Double)] = try await Task.detached(priority: .userInitiated) {
            var results: [(Double, Double)] = []
            results.reserveCapacity(urls.count)
            for url in urls {
                let file = try AVAudioFile(forReading: url)
                let rate = file.processingFormat.sampleRate
                guard rate.isFinite, rate > 0, file.length > 0 else {
                    throw EngineError.invalidAudioFile(url.lastPathComponent)
                }
                results.append((Double(file.length) / rate, rate))
            }
            return results
        }.value
        trackURLs = urls
        trackDurations = probed.map(\.0)
        trackSampleRates = probed.map(\.1)
        return trackDurations
    }

    func start(ticket: Deck.Ticket, track index: Int, at seconds: Double) throws {
        guard trackURLs.indices.contains(index), seconds.isFinite else {
            throw EngineError.invalidTrack
        }
        scheduleGeneration &+= 1
        let gen = scheduleGeneration
        dspCore.pause()
        activeTicket = ticket
        currentTrack = index

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        #endif

        try scheduleAndPlay(ticket: ticket, generation: gen, track: index, at: seconds)
    }

    func pause() {
        scheduleGeneration &+= 1
        dspCore.pause()
    }

    func halt() {
        scheduleGeneration &+= 1
        dspCore.halt()
        activeTicket = nil
    }

    func read() -> PositionReading? {
        guard let ticket = activeTicket,
              let r = dspCore.readPosition(),
              trackDurations.indices.contains(currentTrack) else { return nil }
        let clamped = min(r.offset, trackDurations[currentTrack])
        return PositionReading(
            ticket: ticket,
            track: currentTrack,
            offset: clamped,
            sampleRate: r.sampleRate,
            hostTime: r.hostTime
        )
    }

    func updateNowPlaying(
        albumTitle: String?,
        trackTitle: String?,
        trackIndex: Int,
        trackCount: Int,
        trackDuration: Double,
        elapsed: Double,
        isPlaying: Bool,
        canPrevious: Bool,
        canNext: Bool,
        artwork: CGImage? = nil
    ) {
        #if os(iOS)
        let center = MPNowPlayingInfoCenter.default()
        if let albumTitle, let trackTitle {
            var info: [String: Any] = [
                MPMediaItemPropertyAlbumTitle: albumTitle,
                MPMediaItemPropertyTitle: trackTitle,
                MPMediaItemPropertyAlbumTrackNumber: trackIndex + 1,
                MPMediaItemPropertyAlbumTrackCount: trackCount,
                MPMediaItemPropertyPlaybackDuration: trackDuration,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
                MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
                MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
            ]
            if let artwork {
                info[MPMediaItemPropertyArtwork] = Self.makeMediaArtwork(from: artwork)
            }
            center.nowPlayingInfo = info
        } else {
            center.nowPlayingInfo = nil
        }

        let remote = MPRemoteCommandCenter.shared()
        remote.previousTrackCommand.isEnabled = canPrevious
        remote.nextTrackCommand.isEnabled = canNext
        #endif
    }

    #if os(iOS)
    private nonisolated static func makeMediaArtwork(from cgImage: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        return MPMediaItemArtwork(boundsSize: size) { _ in
            UIImage(cgImage: cgImage)
        }
    }
    #endif

    /// nonisolated factory so AVAudioSourceNode's ObjC render block NEVER inherits @MainActor isolation.
    private nonisolated static func makeSourceNode(format: AVAudioFormat, core: DSPPlaybackCore) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, timestamp, frameCount, audioBufferList in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let hostTime = (timestamp.pointee.mFlags.contains(.hostTimeValid)) ? timestamp.pointee.mHostTime : mach_absolute_time()
            return core.render(frameCount: Int(frameCount), outputBuffers: abl, hostTime: hostTime)
        }
    }

    private func ensureSourceNode(sampleRate: Double) throws {
        if sourceNode != nil && abs(connectedSampleRate - sampleRate) < 1.0 {
            return
        }
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        if let old = sourceNode {
            engine.disconnectNodeOutput(old)
            engine.detach(old)
        }
        guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw EngineError.invalidTrack
        }
        let node = Self.makeSourceNode(format: stereoFormat, core: dspCore)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: stereoFormat)
        sourceNode = node
        connectedSampleRate = sampleRate
    }

    private func scheduleAndPlay(ticket: Deck.Ticket, generation: UInt64, track index: Int, at seconds: Double) throws {
        guard trackURLs.indices.contains(index) else { return }
        let url = trackURLs[index]
        let duration = trackDurations[index]
        let rate = trackSampleRates[index]
        let clampedSeconds = min(max(0, seconds), duration)
        let startFrame = AVAudioFramePosition(clampedSeconds * rate)

        if clampedSeconds >= duration - 0.005 {
            advanceOrFinish(ticket: ticket, generation: generation, finishedTrack: index)
            return
        }

        let actualRate = try dspCore.beginTrack(url: url, startFrame: startFrame, epoch: generation)
        try ensureSourceNode(sampleRate: actualRate)
        if !engine.isRunning {
            try engine.start()
        }
        currentTrack = index
    }

    private func advanceOrFinish(ticket: Deck.Ticket, generation: UInt64, finishedTrack: Int) {
        guard scheduleGeneration == generation, activeTicket == ticket else { return }
        let nextIndex = finishedTrack + 1
        if trackURLs.indices.contains(nextIndex) {
            dspCore.pause()
            do {
                try scheduleAndPlay(ticket: ticket, generation: generation, track: nextIndex, at: 0)
                PlaybackDiagnostics.shared.incrementCrossTrack()
                onTrackAdvanced?(ticket, nextIndex)
            } catch {
                halt()
                onCrossTrackFailed?(ticket, nextIndex, error.localizedDescription)
            }
        } else {
            halt()
            onPlaybackEnded?(ticket)
        }
    }

    private func setupNotificationsAndRemoteCommands() {
        #if os(iOS)
        let nc = NotificationCenter.default
        let intToken = nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if kind == AVAudioSession.InterruptionType.began.rawValue {
                Task { @MainActor in self?.onInterruptionOrRouteDisconnect?() }
            }
        }
        let routeToken = nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                Task { @MainActor in self?.onInterruptionOrRouteDisconnect?() }
            }
        }
        observers = [intToken, routeToken]

        let remote = MPRemoteCommandCenter.shared()
        remote.playCommand.isEnabled = true
        Self.registerRemoteTarget(remote.playCommand) { [weak self] in
            Task { @MainActor in self?.onRemotePlay?() }
        }
        remote.pauseCommand.isEnabled = true
        Self.registerRemoteTarget(remote.pauseCommand) { [weak self] in
            Task { @MainActor in self?.onRemotePause?() }
        }
        remote.togglePlayPauseCommand.isEnabled = true
        Self.registerRemoteTarget(remote.togglePlayPauseCommand) { [weak self] in
            Task { @MainActor in self?.onRemoteTogglePlayPause?() }
        }
        remote.stopCommand.isEnabled = true
        Self.registerRemoteTarget(remote.stopCommand) { [weak self] in
            Task { @MainActor in self?.onRemoteStop?() }
        }
        Self.registerRemoteTarget(remote.nextTrackCommand) { [weak self] in
            Task { @MainActor in self?.onRemoteNextTrack?() }
        }
        Self.registerRemoteTarget(remote.previousTrackCommand) { [weak self] in
            Task { @MainActor in self?.onRemotePreviousTrack?() }
        }
        #endif
    }

    #if os(iOS)
    private nonisolated static func registerRemoteTarget(
        _ command: MPRemoteCommand,
        action: @escaping @Sendable () -> Void
    ) {
        command.addTarget { _ in
            action()
            return .success
        }
    }
    #endif

    enum EngineError: Error, LocalizedError {
        case invalidAudioFile(String)
        case invalidTrack

        var errorDescription: String? {
            switch self {
            case .invalidAudioFile(let name): return "无法读取音频文件：\(name)"
            case .invalidTrack: return "无效的曲目索引或定位时间"
            }
        }
    }
}
