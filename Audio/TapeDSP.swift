import Foundation

/// Real-time-safe stereo analog cassette Tape DSP & independent Static Noise processor (R03 / P0-01).
/// - Zero heap allocations in `processStereo(left:right:frameCount:sampleRate:)`.
/// - Independent per-channel delay lines & filters for true stereo separation.
/// - Includes soft-clipping magnetic saturation, HF roll-off, Head Bump low-shelf warmth,
///   Wow (0.62 Hz) & Flutter (6.4 Hz) modulation, independent filtered tape hiss, and brickwall limiter.
final class TapeDSPProcessor: @unchecked Sendable {
    struct Parameters: Equatable, Sendable {
        var dspEnabled: Bool = false
        var staticNoiseEnabled: Bool = false
        var saturationDrive: Float = 1.85
        var hfCutoffHz: Float = 8_800.0
        var headBumpGain: Float = 0.16         // Warm low-end ~90 Hz cassette head bump
        var wowDepthMs: Float = 0.55
        var flutterDepthMs: Float = 0.18
        var staticNoiseGain: Float = 0.014
    }

    private struct ChannelState {
        var delayLine: [Float]
        var writeIndex: Int = 0
        var lpState: Float = 0
        var bumpLP: Float = 0
        var hissLP: Float = 0
        var noiseSeed: UInt32

        init(maxDelay: Int, seed: UInt32) {
            self.delayLine = Array(repeating: 0, count: maxDelay)
            self.noiseSeed = seed
        }

        mutating func reset() {
            for i in 0..<delayLine.count { delayLine[i] = 0 }
            writeIndex = 0
            lpState = 0
            bumpLP = 0
            hissLP = 0
        }
    }

    private let maxDelaySamples = 2048
    private var leftState: ChannelState
    private var rightState: ChannelState
    private var wowPhase: Double = 0
    private var flutterPhase: Double = 0
    private var currentDSPMix: Float = 0
    private var currentNoiseMix: Float = 0
    private var lastSampleRate: Double = 48_000

    var parameters = Parameters()

    init() {
        self.leftState = ChannelState(maxDelay: maxDelaySamples, seed: 0x2468_ACE1)
        self.rightState = ChannelState(maxDelay: maxDelaySamples, seed: 0x9E37_79B9)
    }

    func resetState() {
        leftState.reset()
        rightState.reset()
        wowPhase = 0
        flutterPhase = 0
    }

    /// Mono convenience entry point (exact bypass when both off).
    func process(samples: UnsafeMutablePointer<Float>, frameCount: Int, sampleRate: Double) {
        processStereo(left: samples, right: nil, frameCount: frameCount, sampleRate: sampleRate)
    }

    /// Real-time-safe stereo processing (zero heap allocations, exact bit-identical bypass when off).
    func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>?,
        frameCount: Int,
        sampleRate: Double
    ) {
        guard frameCount > 0, sampleRate.isFinite, sampleRate > 0 else { return }
        if abs(sampleRate - lastSampleRate) > 1.0 {
            lastSampleRate = sampleRate
            resetState()
        }

        let p = parameters
        let targetDSP: Float = p.dspEnabled ? 1.0 : 0.0
        let targetNoise: Float = p.staticNoiseEnabled ? 1.0 : 0.0
        if targetDSP == 0 && currentDSPMix < 1e-5 && targetNoise == 0 && currentNoiseMix < 1e-5 {
            currentDSPMix = 0
            currentNoiseMix = 0
            return
        }

        let rampCoeff: Float = Float(1.0 - exp(-1.0 / (0.015 * sampleRate)))
        let dt = Float(1.0 / sampleRate)
        let rcHF = 1.0 / (2.0 * Float.pi * max(p.hfCutoffHz, 500))
        let lpAlpha = dt / (rcHF + dt)
        let rcBump = 1.0 / (2.0 * Float.pi * 110.0)
        let bumpAlpha = dt / (rcBump + dt)

        let wowInc = 2.0 * Double.pi * 0.62 / sampleRate
        let flutterInc = 2.0 * Double.pi * 6.4 / sampleRate
        let baseDelaySamples = Float(0.004 * sampleRate)
        let wowAmp = Float(p.wowDepthMs * 0.001) * Float(sampleRate)
        let flutterAmp = Float(p.flutterDepthMs * 0.001) * Float(sampleRate)
        let drive = max(1.0, p.saturationDrive)
        let normGain = 1.0 / tanh(drive)

        for i in 0..<frameCount {
            currentDSPMix += (targetDSP - currentDSPMix) * rampCoeff
            currentNoiseMix += (targetNoise - currentNoiseMix) * rampCoeff

            let modDelay = max(1.0, min(Float(maxDelaySamples - 3),
                baseDelaySamples + Float(sin(wowPhase)) * wowAmp + Float(sin(flutterPhase)) * flutterAmp))
            wowPhase += wowInc
            if wowPhase > 2.0 * .pi { wowPhase -= 2.0 * .pi }
            flutterPhase += flutterInc
            if flutterPhase > 2.0 * .pi { flutterPhase -= 2.0 * .pi }

            left[i] = processChannel(
                dryIn: left[i], state: &leftState, modDelay: modDelay,
                drive: drive, normGain: normGain, lpAlpha: lpAlpha, bumpAlpha: bumpAlpha,
                headBumpGain: p.headBumpGain, noiseGain: p.staticNoiseGain
            )
            if let right {
                right[i] = processChannel(
                    dryIn: right[i], state: &rightState, modDelay: modDelay,
                    drive: drive, normGain: normGain, lpAlpha: lpAlpha, bumpAlpha: bumpAlpha,
                    headBumpGain: p.headBumpGain, noiseGain: p.staticNoiseGain
                )
            }
        }
    }

    @inline(__always)
    private func processChannel(
        dryIn: Float,
        state: inout ChannelState,
        modDelay: Float,
        drive: Float,
        normGain: Float,
        lpAlpha: Float,
        bumpAlpha: Float,
        headBumpGain: Float,
        noiseGain: Float
    ) -> Float {
        let dry = dryIn.isFinite ? dryIn : 0.0
        state.delayLine[state.writeIndex] = dry

        let readPos = Float(state.writeIndex) - modDelay
        let wrapped = readPos < 0 ? readPos + Float(maxDelaySamples) : readPos
        let idx0 = Int(wrapped) % maxDelaySamples
        let idx1 = (idx0 + 1) % maxDelaySamples
        let frac = wrapped - floor(wrapped)
        let delayed = state.delayLine[idx0] * (1.0 - frac) + state.delayLine[idx1] * frac

        // Soft-clipping magnetic saturation + HF roll-off + low-end Head Bump
        let saturated = tanh(delayed * drive) * normGain
        state.lpState += lpAlpha * (saturated - state.lpState)
        state.bumpLP += bumpAlpha * (state.lpState - state.bumpLP)
        let colored = state.lpState + state.bumpLP * headBumpGain

        // Independent filtered tape hiss
        state.noiseSeed = state.noiseSeed &* 1664525 &+ 1013904223
        let white = (Float(state.noiseSeed & 0xFFFF) / 32768.0) - 1.0
        state.hissLP += 0.22 * (white - state.hissLP)
        let hiss = (white * 0.42 + state.hissLP * 0.58) * noiseGain * currentNoiseMix

        var out = dry * (1.0 - currentDSPMix) + colored * currentDSPMix + hiss
        if !out.isFinite { out = 0 }
        out = min(max(out, -0.98), 0.98)
        state.writeIndex = (state.writeIndex + 1) % maxDelaySamples
        return out
    }
}
