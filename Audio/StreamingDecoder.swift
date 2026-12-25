import AVFoundation
import Foundation
import Synchronization

/// S03: Background streaming audio file decoder feeding a fixed-capacity lock-free `PCMBufferQueue`.
/// - Seeks directly to `startFrame` without decoding from frame 0.
/// - Keeps PCM memory strictly flat (~1 MiB) even for 60+ minute tracks.
/// - Never performs disk I/O on MainActor or on the real-time CoreAudio thread.
final class StreamingDecoder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.cassette.streaming.decoder", qos: .userInitiated)
    private let ring: PCMBufferQueue
    private let activeEpoch = Atomic<UInt64>(0)

    private var file: AVAudioFile?
    private var readBuffer: AVAudioPCMBuffer?
    private var chunkSize: AVAudioFrameCount = 8192
    private var refillTimer: DispatchSourceTimer?
    private var fileEOF = false

    init(ring: PCMBufferQueue) {
        self.ring = ring
    }

    deinit {
        stop()
    }

    /// Synchronously primes the first ~32,768 frames (~0.68s) on the decoder queue so playback
    /// starts immediately without underrun, then schedules periodic background refills.
    func start(url: URL, startFrame: AVAudioFramePosition, epoch: UInt64) throws -> Double {
        activeEpoch.store(epoch, ordering: .releasing)
        var capturedRate: Double = 48_000
        var capturedError: Error?

        queue.sync {
            self.stopTimerLocked()
            self.file = nil
            self.readBuffer = nil
            self.fileEOF = false
            self.ring.reset()

            do {
                let opened = try AVAudioFile(forReading: url)
                let fmt = opened.processingFormat
                guard fmt.sampleRate.isFinite, fmt.sampleRate > 0, opened.length > 0 else {
                    throw TapeAudioEngine.EngineError.invalidAudioFile(url.lastPathComponent)
                }
                capturedRate = fmt.sampleRate
                let clampedStart = min(max(0, startFrame), opened.length)
                opened.framePosition = clampedStart
                self.file = opened
                self.readBuffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: self.chunkSize)
                // Prime initial buffer (~32k frames) immediately so first render has audio
                self.pumpUntilWatermarkLocked(targetFrames: 32_768, epoch: epoch)
                self.startTimerLocked(epoch: epoch)
            } catch {
                capturedError = error
            }
        }

        if let capturedError { throw capturedError }
        return capturedRate
    }

    func stop() {
        let next = activeEpoch.load(ordering: .relaxed) &+ 1
        activeEpoch.store(next, ordering: .releasing)
        queue.sync {
            self.stopTimerLocked()
            self.file = nil
            self.readBuffer = nil
            self.fileEOF = false
        }
    }

    /// Deterministic synchronous refill helper for offline manual rendering verification tests.
    func pumpForOfflineTest() {
        let epoch = activeEpoch.load(ordering: .acquiring)
        queue.sync {
            self.pumpUntilWatermarkLocked(targetFrames: 65_536, epoch: epoch)
        }
    }

    private func startTimerLocked(epoch: UInt64) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(15), repeating: .milliseconds(15))
        timer.setEventHandler { [weak self] in
            guard let self, self.activeEpoch.load(ordering: .acquiring) == epoch else { return }
            self.pumpUntilWatermarkLocked(targetFrames: 65_536, epoch: epoch)
        }
        refillTimer = timer
        timer.resume()
    }

    private func stopTimerLocked() {
        refillTimer?.cancel()
        refillTimer = nil
    }

    private func pumpUntilWatermarkLocked(targetFrames: Int, epoch: UInt64) {
        guard activeEpoch.load(ordering: .acquiring) == epoch,
              !fileEOF,
              let file,
              let buf = readBuffer else { return }

        while ring.availableToRead < targetFrames && ring.availableToWrite >= Int(chunkSize) {
            if file.framePosition >= file.length {
                fileEOF = true
                ring.eofFlag.store(true, ordering: .releasing)
                stopTimerLocked()
                break
            }
            let remaining = file.length - file.framePosition
            let toRead = AVAudioFrameCount(min(Int64(chunkSize), remaining))
            buf.frameLength = 0
            do {
                try file.read(into: buf, frameCount: toRead)
            } catch {
                fileEOF = true
                // P2-8: Signal decode error distinctly from normal EOF so engine halts & preserves resume!
                ring.decodeErrorFlag.store(true, ordering: .releasing)
                ring.eofFlag.store(true, ordering: .releasing)
                stopTimerLocked()
                break
            }
            let n = Int(buf.frameLength)
            if n == 0 {
                fileEOF = true
                ring.eofFlag.store(true, ordering: .releasing)
                stopTimerLocked()
                break
            }
            guard let ch = buf.floatChannelData else { break }
            let leftPtr = ch[0]
            let rightPtr = (file.processingFormat.channelCount >= 2) ? ch[1] : ch[0]
            _ = ring.write(left: leftPtr, right: rightPtr, count: n)
        }
    }
}
