import AVFoundation

@main
@MainActor
struct AudioChecks {
    static func main() {
        do { try verifyEngine() }
        catch {
            FileHandle.standardError.write(Data("FAIL \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func verifyEngine() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixtures")
        let files = try ProbeTracks.make(in: directory)
        let probe = AudioProbe(files: files)
        let rate = 48_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let quantum: AVAudioFrameCount = 256
        try probe.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: quantum)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: quantum)!

        func render(_ seconds: Double) throws -> [Float] {
            var samples: [Float] = []
            let target = Int(seconds * rate)
            while samples.count < target {
                let frames = min(Int(quantum), target - samples.count)
                let status = try probe.engine.renderOffline(AVAudioFrameCount(frames), to: buffer)
                guard status == .success, buffer.frameLength > 0 else {
                    throw TestFailure("manual render status \(status.rawValue)")
                }
                samples.append(contentsOf: UnsafeBufferPointer(
                    start: buffer.floatChannelData![0], count: Int(buffer.frameLength)
                ))
            }
            return samples
        }

        func verify(track: Int, offset: Double, marker: Double) throws -> AudioProbe.Reading {
            try probe.start(track: track, at: offset)
            let startOutputSample = probe.engine.manualRenderingSampleTime
            let samples = try render(0.32)
            let endOutputSample = probe.engine.manualRenderingSampleTime
            guard let firstSignal = samples.firstIndex(where: { abs($0) > 0.025 }),
                  abs(Double(firstSignal) / rate - (marker - offset)) < 0.01 else {
                throw TestFailure("rendered marker did not match track \(track), offset \(offset)")
            }
            let wave = samples[(firstSignal + 100)..<(firstSignal + 2200)]
            let crossings = zip(wave, wave.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
            let frequency = Double(crossings) * rate / Double(wave.count)
            guard abs(frequency - (track == 0 ? 440 : 660)) < 25 else { throw TestFailure("wrong track tone") }
            guard let reading = probe.read(), reading.track == track else {
                throw TestFailure("missing live node clock")
            }
            let outputAnchor = MediaAnchor(offset: offset, playerSample: startOutputSample, sampleRate: rate)
            let outputSeconds = outputAnchor.position(at: endOutputSample)
            let expectedSeconds = offset + Double(samples.count) / rate
            guard abs(outputSeconds - expectedSeconds) < 0.000_001 else {
                throw TestFailure("manual output clock diverges from independently counted frames")
            }
            let nodeLead = reading.seconds - outputSeconds
            print("PASS track=\(reading.track + 1) gen=\(reading.generation) nodeRate=\(reading.sampleRate) nodeSample=\(reading.sample) nodeMedia=\(reading.seconds) outputMedia=\(outputSeconds) host=\(reading.hostTime) markerOutputFrame=\(firstSignal)")
            print("OBSERVE node minus output = \(nodeLead * 1000) ms (manual rendering)")
            return reading
        }
        let first = try verify(track: 0, offset: 0, marker: 0.125)
        probe.stop()
        let stopped = try render(0.10)
        guard probe.read() == nil, abs(probe.offset - first.seconds) < 1e-9,
              stopped.allSatisfy({ abs($0) < 1e-5 }) else { throw TestFailure("Stop must freeze and render silence") }
        print("PASS Stop gen=\(probe.generation) frozen=\(probe.offset), 4800 silent frames")
        let seek = try verify(track: 0, offset: 0.5, marker: 0.625)
        let next = try verify(track: 1, offset: 0, marker: 0.125)
        guard first.generation < seek.generation, seek.generation < next.generation,
              first.sampleRate == 48_000, next.sampleRate == 44_100 else { throw TestFailure("node was not reanchored") }
        print("PASS seek and explicit track change rebuilt anchors at distinct rates")

        // Verify production TapeAudioEngine (AVAudioSourceNode + live stereo TapeDSP)
        // rendered from a NON-MainActor background thread to catch any Swift 6 isolation traps!
        try verifyProductionTapeAudioEngine(in: directory)
    }

    static func verifyProductionTapeAudioEngine(in directory: URL) throws {
        let tapeEngine = TapeAudioEngine()
        let demoTracks = try TapeAudioEngine.ensureBuiltInDemoTracks(in: directory.appendingPathComponent("demo", isDirectory: true))
        let urls = demoTracks.map { directory.appendingPathComponent("demo", isDirectory: true).appendingPathComponent($0.fileName) }
        _ = try tapeEngine.prepare(urls: urls)

        let stereoFmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let quantum: AVAudioFrameCount = 512
        try tapeEngine.engine.enableManualRenderingMode(.offline, format: stereoFmt, maximumFrameCount: quantum)

        let ticket = Deck.Ticket(load: 1, command: 1)
        try tapeEngine.start(ticket: ticket, track: 0, at: 0)

        // Render on a background DispatchQueue to mirror CoreAudio's AURemoteIO::IOThread!
        final class RenderBox: @unchecked Sendable {
            let engine: AVAudioEngine
            let format: AVAudioFormat
            var samplesL: [Float] = []
            var samplesR: [Float] = []
            var error: Error?
            init(engine: AVAudioEngine, format: AVAudioFormat) {
                self.engine = engine
                self.format = format
            }
        }

        func renderOffMainThread(frames: Int) throws -> ([Float], [Float]) {
            let box = RenderBox(engine: tapeEngine.engine, format: stereoFmt)
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.global(qos: .userInitiated).async {
                defer { sem.signal() }
                let buf = AVAudioPCMBuffer(pcmFormat: box.format, frameCapacity: quantum)!
                var remaining = frames
                while remaining > 0 {
                    let n = AVAudioFrameCount(min(Int(quantum), remaining))
                    do {
                        let status = try box.engine.renderOffline(n, to: buf)
                        guard status == .success, buf.frameLength > 0, let ch = buf.floatChannelData else {
                            box.error = TestFailure("TapeAudioEngine offline render failed: \(status.rawValue)")
                            return
                        }
                        box.samplesL.append(contentsOf: UnsafeBufferPointer(start: ch[0], count: Int(buf.frameLength)))
                        box.samplesR.append(contentsOf: UnsafeBufferPointer(start: ch[1], count: Int(buf.frameLength)))
                        remaining -= Int(buf.frameLength)
                    } catch {
                        box.error = error
                        return
                    }
                }
            }
            sem.wait()
            if let err = box.error { throw err }
            return (box.samplesL, box.samplesR)
        }

        // Mode 1: All-Off
        tapeEngine.dspCore.dspParameters = TapeDSPProcessor.Parameters(dspEnabled: false, staticNoiseEnabled: false)
        let (dryL, dryR) = try renderOffMainThread(frames: 4096)
        guard dryL.contains(where: { abs($0) > 0.01 }) && dryR.contains(where: { abs($0) > 0.01 }) else {
            throw TestFailure("TapeAudioEngine rendered silence in dry mode")
        }

        // Mode 2: DSP-On + Static-Noise-On (rewind to 0 for direct comparison)
        try tapeEngine.start(ticket: Deck.Ticket(load: 1, command: 2), track: 0, at: 0)
        tapeEngine.dspCore.dspParameters = TapeDSPProcessor.Parameters(dspEnabled: true, staticNoiseEnabled: true)
        let (wetL, wetR) = try renderOffMainThread(frames: 4096)
        var diffSum = 0.0
        for i in 0..<4096 {
            guard wetL[i].isFinite && abs(wetL[i]) <= 0.99 && wetR[i].isFinite && abs(wetR[i]) <= 0.99 else {
                throw TestFailure("TapeAudioEngine wet output non-finite or clipped")
            }
            diffSum += abs(Double(wetL[i] - dryL[i]))
        }
        guard diffSum / 4096.0 > 0.005 else {
            throw TestFailure("Live TapeDSP did not audibly transform TapeAudioEngine output")
        }
        tapeEngine.halt()
        print(String(format: "PASS TapeAudioEngine off-MainActor AVAudioSourceNode render + live stereo TapeDSP (meanDiff=%.4f)", diffSum / 4096.0))
    }

    struct TestFailure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}
