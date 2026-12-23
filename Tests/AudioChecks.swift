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
    }

    struct TestFailure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }
}
