import AVFoundation
import CoreGraphics
import Darwin
import Foundation
import os
#if os(iOS)
import MediaPlayer
import UIKit
#endif

/// Thread-safe real-time stereo PCM playback core rendered through `AVAudioSourceNode`
/// so `TapeDSPProcessor` (head bump, saturation, HF rolloff, wow/flutter) and independent
/// `staticNoiseEnabled` tape hiss execute LIVE on the audio graph with zero allocation in render!
final class DSPPlaybackCore: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let dsp = TapeDSPProcessor()

    private var leftSamples: [Float] = []
    private var rightSamples: [Float] = []
    private var totalFrames: Int = 0
    private var readCursor: Int = 0
    private var sampleRate: Double = 48_000
    private var playing: Bool = false
    private var activeTicket: Deck.Ticket?
    private var activeGeneration: UInt64 = 0
    private var currentTrack: Int = 0
    private var endSignaled: Bool = false
    private var lastHostTime: UInt64 = 0

    var onTrackFinished: (@Sendable (Deck.Ticket, UInt64, Int) -> Void)?

    var dspParameters: TapeDSPProcessor.Parameters {
        get { lock.withLock { dsp.parameters } }
        set { lock.withLock { dsp.parameters = newValue } }
    }

    func resetDSPState() {
        lock.withLock { dsp.resetState() }
    }

    func loadTrack(
        left: [Float],
        right: [Float],
        sampleRate: Double,
        startFrame: Int,
        ticket: Deck.Ticket,
        generation: UInt64,
        trackIndex: Int
    ) {
        lock.withLock {
            self.leftSamples = left
            self.rightSamples = right
            self.totalFrames = min(left.count, right.count)
            self.readCursor = min(max(0, startFrame), self.totalFrames)
            self.sampleRate = sampleRate
            self.activeTicket = ticket
            self.activeGeneration = generation
            self.currentTrack = trackIndex
            self.endSignaled = false
            self.playing = true
            self.lastHostTime = mach_absolute_time()
            self.dsp.resetState()
        }
    }

    func pause() {
        lock.withLock {
            self.playing = false
        }
    }

    func halt() {
        lock.withLock {
            self.playing = false
            self.activeTicket = nil
            self.endSignaled = false
        }
    }

    func readPosition() -> (ticket: Deck.Ticket, track: Int, offset: Double, sampleRate: Double, hostTime: UInt64)? {
        lock.withLock {
            guard playing, let ticket = activeTicket, sampleRate > 0 else { return nil }
            let offset = Double(min(readCursor, totalFrames)) / sampleRate
            return (ticket, currentTrack, offset, sampleRate, lastHostTime)
        }
    }

    /// Real-time audio render callback invoked by `AVAudioSourceNode` (stereo non-interleaved Float32).
    func render(frameCount: Int, outputBuffers: UnsafeMutableAudioBufferListPointer, hostTime: UInt64) -> OSStatus {
        var finishEvent: (Deck.Ticket, UInt64, Int)?

        lock.lock()
        let n = frameCount
        if outputBuffers.count >= 2,
           let outL = outputBuffers[0].mData?.assumingMemoryBound(to: Float.self),
           let outR = outputBuffers[1].mData?.assumingMemoryBound(to: Float.self) {
            if !playing || totalFrames == 0 {
                memset(outL, 0, n * MemoryLayout<Float>.size)
                memset(outR, 0, n * MemoryLayout<Float>.size)
            } else {
                let available = max(0, totalFrames - readCursor)
                let toCopy = min(n, available)

                if toCopy > 0 {
                    leftSamples.withUnsafeBufferPointer { srcL in
                        rightSamples.withUnsafeBufferPointer { srcR in
                            if let baseL = srcL.baseAddress, let baseR = srcR.baseAddress {
                                memcpy(outL, baseL + readCursor, toCopy * MemoryLayout<Float>.size)
                                memcpy(outR, baseR + readCursor, toCopy * MemoryLayout<Float>.size)
                            }
                        }
                    }
                    readCursor += toCopy
                }
                if toCopy < n {
                    memset(outL + toCopy, 0, (n - toCopy) * MemoryLayout<Float>.size)
                    memset(outR + toCopy, 0, (n - toCopy) * MemoryLayout<Float>.size)
                }

                // LIVE stereo Tape DSP + independent Static Noise processing!
                dsp.processStereo(left: outL, right: outR, frameCount: n, sampleRate: sampleRate)
                lastHostTime = hostTime > 0 ? hostTime : mach_absolute_time()

                if readCursor >= totalFrames && !endSignaled, let ticket = activeTicket {
                    endSignaled = true
                    playing = false
                    finishEvent = (ticket, activeGeneration, currentTrack)
                }
            }
        } else {
            for b in outputBuffers {
                if let ptr = b.mData { memset(ptr, 0, Int(b.mDataByteSize)) }
            }
        }
        lock.unlock()

        if let (ticket, gen, track) = finishEvent {
            onTrackFinished?(ticket, gen, track)
        }
        return noErr
    }
}

/// Multi-track local audio playback engine with LIVE Tape DSP + Static Noise processing,
/// ticket-guarded callbacks, natural cross-track continuation, unified SFX mixer attachment (H10),
/// and iOS Now Playing / Remote Command integration.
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
    private var files: [AVAudioFile] = []
    private var activeTicket: Deck.Ticket?
    private var currentTrack = 0
    private var scheduleGeneration: UInt64 = 0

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
        dspCore.onTrackFinished = { [weak self] ticket, gen, trackIdx in
            Task { @MainActor [weak self] in
                guard let self, self.scheduleGeneration == gen, self.activeTicket == ticket else { return }
                self.advanceOrFinish(ticket: ticket, generation: gen, finishedTrack: trackIdx)
            }
        }
        setupNotificationsAndRemoteCommands()
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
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

    /// Validates an audio file for local import (supports MP3, AAC/M4A, standalone .aac, CAF, WAV)
    /// by actually decoding PCM frames to catch corrupted or truncated files (P1-05).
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

    /// Generates 4 curated, copyright-free retro cassette albums for immediate DECK-MAN-style immersion.
    static func ensureBuiltInAlbums(in tapesRoot: URL) throws -> [TapeRecord] {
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

    /// Backward-compatible single demo tape generator used by older test scripts.
    static func ensureBuiltInDemoTracks(in directory: URL) throws -> [TrackRecord] {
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

    private static func synthesizeStereoTrack(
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
            // Subtle stereo chorus width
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
        var opened: [AVAudioFile] = []
        var durations: [Double] = []
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let rate = file.processingFormat.sampleRate
            guard rate.isFinite, rate > 0, file.length > 0 else {
                throw EngineError.invalidAudioFile(url.lastPathComponent)
            }
            opened.append(file)
            durations.append(Double(file.length) / rate)
        }
        files = opened
        return durations
    }

    func start(ticket: Deck.Ticket, track index: Int, at seconds: Double) throws {
        guard files.indices.contains(index), seconds.isFinite else {
            throw EngineError.invalidTrack
        }
        scheduleGeneration += 1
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
        scheduleGeneration += 1
        dspCore.pause()
    }

    func halt() {
        scheduleGeneration += 1
        dspCore.halt()
        activeTicket = nil
    }

    func read() -> PositionReading? {
        guard let r = dspCore.readPosition() else { return nil }
        return PositionReading(
            ticket: r.ticket,
            track: r.track,
            offset: r.offset,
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
    /// nonisolated helper so MPMediaItemArtwork's requestHandler closure does NOT inherit @MainActor
    /// isolation (MPNowPlayingInfoCenter invokes it on a background accessQueue under Swift 6).
    private nonisolated static func makeMediaArtwork(from cgImage: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        return MPMediaItemArtwork(boundsSize: size) { _ in
            UIImage(cgImage: cgImage)
        }
    }
    #endif

    /// nonisolated factory so AVAudioSourceNode's ObjC render block does NOT inherit @MainActor
    /// isolation (CoreAudio invokes it on the real-time AURemoteIO::IOThread under Swift 6).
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

    private func decodeStereoPCM(from file: AVAudioFile) throws -> (left: [Float], right: [Float], sampleRate: Double) {
        let format = file.processingFormat
        let rate = format.sampleRate
        let total = Int(file.length)
        guard total > 0, rate > 0 else {
            throw EngineError.invalidAudioFile(file.url.lastPathComponent)
        }
        file.framePosition = 0
        var left = [Float]()
        var right = [Float]()
        left.reserveCapacity(total)
        right.reserveCapacity(total)

        let chunkCapacity: AVAudioFrameCount = 16_384
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkCapacity) else {
            throw EngineError.invalidAudioFile(file.url.lastPathComponent)
        }
        while file.framePosition < file.length {
            buf.frameLength = 0
            try file.read(into: buf, frameCount: chunkCapacity)
            let n = Int(buf.frameLength)
            if n == 0 { break }
            guard let chData = buf.floatChannelData else { break }
            let ch0 = UnsafeBufferPointer(start: chData[0], count: n)
            left.append(contentsOf: ch0)
            if format.channelCount >= 2 {
                let ch1 = UnsafeBufferPointer(start: chData[1], count: n)
                right.append(contentsOf: ch1)
            } else {
                right.append(contentsOf: ch0)
            }
        }
        guard !left.isEmpty else {
            throw EngineError.invalidAudioFile(file.url.lastPathComponent)
        }
        return (left, right, rate)
    }

    private func scheduleAndPlay(ticket: Deck.Ticket, generation: UInt64, track index: Int, at seconds: Double) throws {
        guard files.indices.contains(index) else { return }
        let file = files[index]
        let format = file.processingFormat
        let duration = Double(file.length) / format.sampleRate
        let clampedSeconds = min(max(0, seconds), duration)
        let startFrame = Int(clampedSeconds * format.sampleRate)
        let remaining = Int(file.length) - startFrame

        if remaining <= 0 {
            advanceOrFinish(ticket: ticket, generation: generation, finishedTrack: index)
            return
        }

        let pcm = try decodeStereoPCM(from: file)
        try ensureSourceNode(sampleRate: pcm.sampleRate)
        if !engine.isRunning {
            try engine.start()
        }

        currentTrack = index
        dspCore.loadTrack(
            left: pcm.left,
            right: pcm.right,
            sampleRate: pcm.sampleRate,
            startFrame: startFrame,
            ticket: ticket,
            generation: generation,
            trackIndex: index
        )
    }

    private func advanceOrFinish(ticket: Deck.Ticket, generation: UInt64, finishedTrack: Int) {
        guard scheduleGeneration == generation, activeTicket == ticket else { return }
        let nextIndex = finishedTrack + 1
        if files.indices.contains(nextIndex) {
            dspCore.pause()
            do {
                try scheduleAndPlay(ticket: ticket, generation: generation, track: nextIndex, at: 0)
                onTrackAdvanced?(ticket, nextIndex)
            } catch {
                // H07: Cross-track scheduling failure is distinct from natural end!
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
    /// nonisolated helper so MPRemoteCommand's ObjC target block does NOT inherit @MainActor
    /// isolation if MediaRemote dispatches on a background queue under Swift 6.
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
