import AVFoundation

enum ProbeTracks {
    static let markerTimes: [Double] = [0.125, 0.625, 1.125, 1.625]

    static func make(in directory: URL, duration: Int = 2) throws -> [AVAudioFile] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try [48_000.0, 44_100.0].enumerated().map { index, rate in
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
            let capacity = AVAudioFrameCount(rate * Double(duration))
            let samples = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
            samples.frameLength = capacity
            let data = samples.floatChannelData![0]
            for frame in 0..<Int(capacity) {
                let time = Double(frame) / rate
                let frequency = index == 0 ? 440.0 : 660.0
                let localTime = time.truncatingRemainder(dividingBy: 2)
                let inMarker = markerTimes.contains { localTime >= $0 && localTime < $0 + 0.0625 }
                data[frame] = inMarker ? Float(0.14 * sin(2 * .pi * frequency * time)) : 0
            }
            let url = directory.appendingPathComponent("marker-\(index + 1).caf")
            let output = try AVAudioFile(forWriting: url, settings: format.settings)
            try output.write(from: samples)
            output.close()
            return try AVAudioFile(forReading: url)
        }
    }
}
