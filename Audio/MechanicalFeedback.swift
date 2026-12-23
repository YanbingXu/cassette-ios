import AVFoundation
import Foundation
#if os(iOS)
import CoreHaptics
import UIKit
#endif

struct HapticRecord: Equatable, Sendable {
    let intensity: Float
    let sharpness: Float
    let suppressed: Bool
}

/// Independent mechanical SFX + Core Haptics (+ Simulator Mock logger) feedback module (P10 / M05).
/// Volume is decoupled from music playback; suppressed automatically in background.
@MainActor
final class MechanicalFeedback {
    var sfxEnabled: Bool = true
    var hapticsEnabled: Bool = true
    var isBackground: Bool = false

    /// Deterministic haptic event log for automated Simulator/Host contract verification (M05).
    private(set) var recordedHaptics: [HapticRecord] = []

    private var standaloneEngine: AVAudioEngine?
    private weak var sharedAudioEngine: TapeAudioEngine?
    private let player = AVAudioPlayerNode()
    private var buffers: [SoundKind: AVAudioPCMBuffer] = [:]
    private var audioReady = false

    #if os(iOS)
    private var hapticEngine: CHHapticEngine?
    private var supportsHaptics = false
    #endif

    enum SoundKind {
        case press, latch, release, doorOpen, doorClose, seat, jamStall, windRatchet
    }

    init(sharedAudioEngine: TapeAudioEngine? = nil) {
        self.sharedAudioEngine = sharedAudioEngine
        prepareAudio()
        prepareHaptics()
    }

    func resetHapticLog() {
        recordedHaptics.removeAll()
    }

    func triggerJamStall() {
        guard !isBackground else {
            recordedHaptics.append(HapticRecord(intensity: 0.95, sharpness: 0.30, suppressed: true))
            return
        }
        play(.jamStall)
        triggerHaptic(intensity: 0.95, sharpness: 0.30)
    }

    func triggerWindRatchet() {
        guard !isBackground else {
            recordedHaptics.append(HapticRecord(intensity: 0.35, sharpness: 0.80, suppressed: true))
            return
        }
        play(.windRatchet)
        triggerHaptic(intensity: 0.35, sharpness: 0.80)
    }

    func handle(_ events: [MechanicalEvent]) {
        guard !events.isEmpty else { return }
        if isBackground {
            for _ in events {
                recordedHaptics.append(HapticRecord(intensity: 0.5, sharpness: 0.5, suppressed: true))
            }
            return
        }
        for event in events {
            switch event {
            case .keyPress:
                play(.press)
                triggerHaptic(intensity: 0.45, sharpness: 0.65)
            case .keyLatch:
                play(.latch)
                triggerHaptic(intensity: 0.92, sharpness: 0.88)
            case .keyRelease:
                play(.release)
                triggerHaptic(intensity: 0.55, sharpness: 0.50)
            case .doorOpen:
                play(.doorOpen)
                triggerHaptic(intensity: 0.60, sharpness: 0.45)
            case .doorClose:
                play(.doorClose)
                triggerHaptic(intensity: 0.85, sharpness: 0.72)
            case .cassetteSeated:
                play(.seat)
                triggerHaptic(intensity: 0.50, sharpness: 0.35)
            }
        }
    }

    private func prepareAudio() {
        let rate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        if let shared = sharedAudioEngine {
            shared.attachAuxiliaryNode(player, format: format)
        } else {
            let local = AVAudioEngine()
            local.attach(player)
            local.connect(player, to: local.mainMixerNode, format: format)
            standaloneEngine = local
        }
        buffers[.press] = synthesizeTransient(format: format, duration: 0.022, freq: 920, noiseMix: 0.45, decay: 180, gain: 0.22)
        buffers[.latch] = synthesizeTransient(format: format, duration: 0.042, freq: 1480, noiseMix: 0.60, decay: 110, gain: 0.38)
        buffers[.release] = synthesizeTransient(format: format, duration: 0.036, freq: 680, noiseMix: 0.40, decay: 130, gain: 0.28)
        buffers[.doorOpen] = synthesizeTransient(format: format, duration: 0.065, freq: 340, noiseMix: 0.55, decay: 65, gain: 0.32)
        buffers[.doorClose] = synthesizeTransient(format: format, duration: 0.055, freq: 240, noiseMix: 0.50, decay: 85, gain: 0.42)
        buffers[.seat] = synthesizeTransient(format: format, duration: 0.038, freq: 460, noiseMix: 0.35, decay: 120, gain: 0.25)
        buffers[.jamStall] = synthesizeTransient(format: format, duration: 0.140, freq: 145, noiseMix: 0.65, decay: 26, gain: 0.45)
        buffers[.windRatchet] = synthesizeTransient(format: format, duration: 0.016, freq: 1850, noiseMix: 0.50, decay: 240, gain: 0.18)
        audioReady = true
    }

    private func synthesizeTransient(
        format: AVAudioFormat, duration: Double, freq: Double, noiseMix: Float, decay: Double, gain: Float
    ) -> AVAudioPCMBuffer? {
        let count = AVAudioFrameCount(format.sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return nil }
        buffer.frameLength = count
        guard let samples = buffer.floatChannelData?[0] else { return nil }
        var state: UInt32 = 0x1357_9BDF
        for i in 0..<Int(count) {
            let t = Double(i) / format.sampleRate
            let env = Float(exp(-decay * t))
            let tone = Float(sin(2.0 * .pi * freq * t) + 0.35 * sin(2.0 * .pi * freq * 1.93 * t))
            state = state &* 1664525 &+ 1013904223
            let noise = (Float(state & 0xFFFF) / 32768.0) - 1.0
            samples[i] = gain * env * ((1.0 - noiseMix) * tone + noiseMix * noise)
        }
        return buffer
    }

    private func play(_ kind: SoundKind) {
        guard sfxEnabled, audioReady, let buffer = buffers[kind] else { return }
        if let shared = sharedAudioEngine {
            shared.ensureEngineRunningForAuxiliary()
        } else if let local = standaloneEngine, !local.isRunning {
            try? local.start()
        }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying {
            player.play()
        }
    }

    private func prepareHaptics() {
        #if os(iOS)
        supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        guard supportsHaptics else { return }
        hapticEngine = try? CHHapticEngine()
        hapticEngine?.isAutoShutdownEnabled = true
        try? hapticEngine?.start()
        #endif
    }

    private func triggerHaptic(intensity: Float, sharpness: Float) {
        guard hapticsEnabled else {
            recordedHaptics.append(HapticRecord(intensity: intensity, sharpness: sharpness, suppressed: true))
            return
        }
        recordedHaptics.append(HapticRecord(intensity: intensity, sharpness: sharpness, suppressed: false))
        #if os(iOS)
        guard supportsHaptics, let hapticEngine else { return }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: 0
        )
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? hapticEngine.makePlayer(with: pattern) {
            try? hapticEngine.start()
            try? player.start(atTime: 0)
        }
        #endif
    }
}
