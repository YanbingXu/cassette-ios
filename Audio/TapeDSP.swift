import Foundation

/// Real-time-safe analog cassette Tape DSP & Static Noise processor (P10 / P11 / H10).
/// - Zero heap allocations in `process(buffer:frameCount:sampleRate:)`.
/// - Smooth parameter ramping prevents clicks/pops when toggling DSP or static noise live.
/// - Includes soft-clipping magnetic saturation, HF roll-off, Wow & Flutter fractional delay,
///   filtered tape hiss (static noise), and output brickwall limiter with NaN/Inf protection.
final class TapeDSPProcessor {
    struct Parameters: Equatable, Sendable {
        var dspEnabled: Bool = false
        var staticNoiseEnabled: Bool = false
        var saturationDrive: Float = 1.65      // 1.0..3.0
        var hfCutoffHz: Float = 9_500.0        // Gentle cassette HF roll-off
        var wowDepthMs: Float = 0.45           // ~0.6 Hz slow pitch drift
        var flutterDepthMs: Float = 0.14       // ~6.5 Hz fast micro-flutter
        var staticNoiseGain: Float = 0.008     // Subtle vintage tape hiss
    }

    private let maxDelaySamples = 2048
    private var delayLine: [Float]
    private var writeIndex: Int = 0
    private var lpState: Float = 0
    private var hissLPState: Float = 0
    private var wowPhase: Double = 0
    private var flutterPhase: Double = 0
    private var noiseState: UInt32 = 0x2468_ACE1

    // Smoothed wet mixes [0..1] for click-free toggling
    private var currentDSPMix: Float = 0
    private var currentNoiseMix: Float = 0
    private var lastSampleRate: Double = 48_000

    var parameters = Parameters()

    init() {
        self.delayLine = Array(repeating: 0, count: maxDelaySamples)
    }

    /// Resets delay line & filter state on seek, track change, or sample-rate change (H10).
    func resetState() {
        for i in 0..<maxDelaySamples { delayLine[i] = 0 }
        writeIndex = 0
        lpState = 0
        hissLPState = 0
        wowPhase = 0
        flutterPhase = 0
    }

    /// Processes mono float samples in-place with zero allocations.
    func process(samples: UnsafeMutablePointer<Float>, frameCount: Int, sampleRate: Double) {
        guard frameCount > 0, sampleRate.isFinite, sampleRate > 0 else { return }
        if abs(sampleRate - lastSampleRate) > 1.0 {
            lastSampleRate = sampleRate
            resetState()
        }

        let targetDSP: Float = parameters.dspEnabled ? 1.0 : 0.0
        let targetNoise: Float = parameters.staticNoiseEnabled ? 1.0 : 0.0
        if targetDSP == 0 && currentDSPMix < 1e-5 && targetNoise == 0 && currentNoiseMix < 1e-5 {
            // Exact bypass when both DSP and static noise are off
            currentDSPMix = 0
            currentNoiseMix = 0
            return
        }

        let rampCoeff: Float = Float(1.0 - exp(-1.0 / (0.015 * sampleRate)))
        let rc = 1.0 / (2.0 * Float.pi * max(parameters.hfCutoffHz, 500))
        let dt = Float(1.0 / sampleRate)
        let lpAlpha = dt / (rc + dt)
        let wowInc = 2.0 * Double.pi * 0.62 / sampleRate
        let flutterInc = 2.0 * Double.pi * 6.4 / sampleRate
        let baseDelaySamples = Float(0.004 * sampleRate) // 4 ms nominal center delay
        let wowAmp = Float(parameters.wowDepthMs * 0.001) * Float(sampleRate)
        let flutterAmp = Float(parameters.flutterDepthMs * 0.001) * Float(sampleRate)
        let drive = max(1.0, parameters.saturationDrive)
        let normGain = 1.0 / tanh(drive)

        for i in 0..<frameCount {
            currentDSPMix += (targetDSP - currentDSPMix) * rampCoeff
            currentNoiseMix += (targetNoise - currentNoiseMix) * rampCoeff

            let dry = samples[i].isFinite ? samples[i] : 0.0
            delayLine[writeIndex] = dry

            // Wow & Flutter fractional-delay interpolation
            let modDelay = max(1.0, min(Float(maxDelaySamples - 3),
                baseDelaySamples + Float(sin(wowPhase)) * wowAmp + Float(sin(flutterPhase)) * flutterAmp))
            wowPhase += wowInc
            if wowPhase > 2.0 * .pi { wowPhase -= 2.0 * .pi }
            flutterPhase += flutterInc
            if flutterPhase > 2.0 * .pi { flutterPhase -= 2.0 * .pi }

            let readPos = Float(writeIndex) - modDelay
            let wrapped = readPos < 0 ? readPos + Float(maxDelaySamples) : readPos
            let idx0 = Int(wrapped) % maxDelaySamples
            let idx1 = (idx0 + 1) % maxDelaySamples
            let frac = wrapped - floor(wrapped)
            let delayed = delayLine[idx0] * (1.0 - frac) + delayLine[idx1] * frac

            // Soft-clipping magnetic saturation + HF roll-off
            let saturated = tanh(delayed * drive) * normGain
            lpState += lpAlpha * (saturated - lpState)

            // Filtered tape hiss (static noise)
            noiseState = noiseState &* 1664525 &+ 1013904223
            let white = (Float(noiseState & 0xFFFF) / 32768.0) - 1.0
            hissLPState += 0.22 * (white - hissLPState)
            let hiss = (white * 0.45 + hissLPState * 0.55) * parameters.staticNoiseGain * currentNoiseMix

            var out = dry * (1.0 - currentDSPMix) + lpState * currentDSPMix + hiss
            if !out.isFinite { out = 0 }
            // Brickwall output limiter
            out = min(max(out, -0.98), 0.98)
            samples[i] = out

            writeIndex = (writeIndex + 1) % maxDelaySamples
        }
    }
}
