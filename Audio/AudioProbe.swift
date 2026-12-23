import AVFoundation
import Darwin

@MainActor
final class AudioProbe {
    struct Reading {
        let track: Int
        let generation: UInt64
        let sampleRate: Double
        let sample: AVAudioFramePosition
        let seconds: Double
        let hostTime: UInt64
    }

    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let files: [AVAudioFile]
    private var anchor: MediaAnchor?
    private var connected = false
    private(set) var generation: UInt64 = 0
    private(set) var track = 0
    private(set) var offset = 0.0
    var onTrackEnd: ((UInt64) -> Void)?

    init(files: [AVAudioFile]) {
        self.files = files
        engine.attach(player)
    }

    var isPlaying: Bool { player.isPlaying }

    func reset() {
        stop()
        track = 0
        offset = 0
    }

    var trackDuration: Double {
        Double(files[track].length) / files[track].processingFormat.sampleRate
    }

    func start(track index: Int, at seconds: Double) throws {
        stop()
        guard files.indices.contains(index), seconds.isFinite else { throw ProbeError.invalidPosition }
        track = index
        let file = files[index]
        let format = file.processingFormat
        let frame = AVAudioFramePosition(min(trackDuration, max(0, seconds)) * format.sampleRate)
        offset = Double(frame) / format.sampleRate
        let remaining = file.length - frame
        guard remaining > 0 else { return }
        // Manual output keeps its 48 kHz format across both fixtures. The node uses
        // the file's actual rate, so its anchor is rebuilt on every schedule.
        if !connected || player.outputFormat(forBus: 0) != format {
            engine.stop()
            engine.disconnectNodeOutput(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            connected = true
        }
        if !engine.isRunning { try engine.start() }
        let command = generation
        player.scheduleSegment(
            file, startingFrame: frame, frameCount: AVAudioFrameCount(remaining),
            at: nil, completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == command else { return }
                self.onTrackEnd?(command)
            }
        }
        anchor = MediaAnchor(offset: offset, playerSample: 0, sampleRate: format.sampleRate)
        player.play()
    }

    func stop() {
        if let current = read() { offset = current.seconds }
        generation += 1
        player.stop()
        anchor = nil
    }

    func read() -> Reading? {
        guard let anchor, let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid, playerTime.sampleTime >= 0 else { return nil }
        return Reading(
            track: track, generation: generation, sampleRate: playerTime.sampleRate,
            sample: playerTime.sampleTime,
            seconds: min(trackDuration, anchor.position(at: playerTime.sampleTime)),
            hostTime: nodeTime.isHostTimeValid ? nodeTime.hostTime : mach_absolute_time()
        )
    }

    enum ProbeError: Error { case invalidPosition }
}
