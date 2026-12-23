import AVFoundation
import Darwin
import Foundation
#if os(iOS)
import MediaPlayer
#endif

/// Multi-track local audio playback engine with ticket-guarded callbacks,
/// natural cross-track continuation, and iOS Now Playing / Remote Command integration.
@MainActor
final class TapeAudioEngine {
    struct PositionReading {
        let ticket: Deck.Ticket
        let track: Int
        let offset: Double
        let sampleRate: Double
        let hostTime: UInt64
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var files: [AVAudioFile] = []
    private var anchor: MediaAnchor?
    private var connected = false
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
        engine.attach(player)
        setupNotificationsAndRemoteCommands()
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// Validates an audio file for local import (supports MP3, AAC/M4A, standalone .aac, CAF, WAV).
    nonisolated static func inspectAudioFile(at url: URL) -> (duration: Double?, error: String?) {
        do {
            let file = try AVAudioFile(forReading: url)
            let rate = file.processingFormat.sampleRate
            guard rate.isFinite, rate > 0, file.length > 0 else {
                return (nil, "音频时长无效或为空文件")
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

    /// Generates a 3-track musical Demo Tape in `directory` if missing.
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
                let format = AVAudioFormat(standardFormatWithSampleRate: spec.rate, channels: 1)!
                let frameCount = AVAudioFrameCount(spec.rate * spec.seconds)
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
                buffer.frameLength = frameCount
                let data = buffer.floatChannelData![0]
                for i in 0..<Int(frameCount) {
                    let t = Double(i) / spec.rate
                    let step = Int(t * 2.0) % spec.freqs.count
                    let f = spec.freqs[step]
                    let localT = t.truncatingRemainder(dividingBy: 0.5)
                    let env = min(1.0, localT / 0.02) * exp(-2.8 * localT)
                    let pad = 0.05 * sin(2.0 * .pi * spec.freqs[0] * 0.5 * t)
                    let note = 0.14 * env * (sin(2.0 * .pi * f * t) + 0.25 * sin(4.0 * .pi * f * t))
                    let fadeOut = t > spec.seconds - 0.5 ? max(0.0, (spec.seconds - t) / 0.5) : 1.0
                    data[i] = Float((pad + note) * fadeOut)
                }
                let out = try AVAudioFile(forWriting: url, settings: format.settings)
                try out.write(from: buffer)
                out.close()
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
        player.stop()
        anchor = nil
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
        player.stop()
        anchor = nil
    }

    func halt() {
        scheduleGeneration += 1
        player.stop()
        anchor = nil
        activeTicket = nil
    }

    func read() -> PositionReading? {
        guard let ticket = activeTicket,
              let anchor,
              files.indices.contains(currentTrack),
              let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid,
              playerTime.sampleTime >= 0 else { return nil }
        let file = files[currentTrack]
        let dur = Double(file.length) / file.processingFormat.sampleRate
        let pos = min(dur, anchor.position(at: playerTime.sampleTime))
        return PositionReading(
            ticket: ticket,
            track: currentTrack,
            offset: pos,
            sampleRate: playerTime.sampleRate,
            hostTime: nodeTime.isHostTimeValid ? nodeTime.hostTime : mach_absolute_time()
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
        canNext: Bool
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
                MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
            ]
            info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
            center.nowPlayingInfo = info
        } else {
            center.nowPlayingInfo = nil
        }

        let remote = MPRemoteCommandCenter.shared()
        remote.previousTrackCommand.isEnabled = canPrevious
        remote.nextTrackCommand.isEnabled = canNext
        #endif
    }

    private func scheduleAndPlay(ticket: Deck.Ticket, generation: UInt64, track index: Int, at seconds: Double) throws {
        guard files.indices.contains(index) else { return }
        let file = files[index]
        let format = file.processingFormat
        let duration = Double(file.length) / format.sampleRate
        let clampedSeconds = min(max(0, seconds), duration)
        let startFrame = AVAudioFramePosition(clampedSeconds * format.sampleRate)
        let remaining = file.length - startFrame

        if remaining <= 0 {
            advanceOrFinish(ticket: ticket, generation: generation, finishedTrack: index)
            return
        }

        if !connected || player.outputFormat(forBus: 0) != format {
            engine.stop()
            engine.disconnectNodeOutput(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            connected = true
        }
        if !engine.isRunning {
            try engine.start()
        }

        currentTrack = index
        let actualOffset = Double(startFrame) / format.sampleRate
        player.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(remaining),
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.scheduleGeneration == generation, self.activeTicket == ticket else { return }
                self.advanceOrFinish(ticket: ticket, generation: generation, finishedTrack: index)
            }
        }
        anchor = MediaAnchor(offset: actualOffset, playerSample: 0, sampleRate: format.sampleRate)
        player.play()
    }

    private func advanceOrFinish(ticket: Deck.Ticket, generation: UInt64, finishedTrack: Int) {
        guard scheduleGeneration == generation, activeTicket == ticket else { return }
        let nextIndex = finishedTrack + 1
        if files.indices.contains(nextIndex) {
            player.stop()
            anchor = nil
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
        remote.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePlay?() }
            return .success
        }
        remote.pauseCommand.isEnabled = true
        remote.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePause?() }
            return .success
        }
        remote.togglePlayPauseCommand.isEnabled = true
        remote.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteTogglePlayPause?() }
            return .success
        }
        remote.stopCommand.isEnabled = true
        remote.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteStop?() }
            return .success
        }
        remote.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteNextTrack?() }
            return .success
        }
        remote.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePreviousTrack?() }
            return .success
        }
        #endif
    }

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
