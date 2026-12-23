import AVFoundation
import MetalKit
import SwiftUI

@main
struct CassetteSmokeApp: App {
    var body: some Scene {
        WindowGroup {
            DeckPlayerScreen()
        }
    }
}

struct ProbeScreen: View {
    @Environment(\.scenePhase) private var scene
    @State private var audio: AudioProbe?
    @State private var status = "等待播放"
    @State private var reading = ""
    @State private var metalStatus = "等待创建管线"

    var body: some View {
        VStack(spacing: 18) {
            Text("磁带随身听").font(.title)
            MetalSmokeView { metalStatus = $0 }
                .frame(height: 115)
                .accessibilityHidden(true)
            Text(metalStatus)
            HStack {
                Button("播放") { play() }
                Button("停止") { silence("已停止") }
                Button("定位 0.5 秒") { seek() }
                Button("下一曲") { next() }
            }
            .buttonStyle(.bordered)
            Text(status)
            Text(reading).font(.caption.monospacedDigit())
        }
        .padding()
        .task(id: scene) {
            guard scene == .active else { return }
            while !Task.isCancelled {
                if let value = audio?.read() {
                    reading = String(
                        format: "曲 %d · 代次 %llu · %.0f Hz\n采样 %lld · %.3f s · 主机 %llu",
                        value.track + 1, value.generation, value.sampleRate, value.sample, value.seconds, value.hostTime
                    )
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            let kind = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if kind == AVAudioSession.InterruptionType.began.rawValue { silence("音频中断 · 等待主动播放") }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { event in
            let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                silence("音频输出断开 · 等待主动播放")
            }
        }
    }

    private func play() {
        if audio?.isPlaying == true { return }
        start(track: audio?.track ?? 0, offset: audio?.offset ?? 0)
    }

    private func seek() {
        if audio?.isPlaying == true {
            start(track: audio?.track ?? 0, offset: 0.5)
        } else {
            status = "先播放，再定位"
        }
    }

    private func next() {
        guard let audio, audio.isPlaying, audio.track == 0 else { return }
        start(track: 1, offset: 0)
    }

    private func start(track: Int, offset: Double) {
        do {
            if audio == nil {
                let fixtures = FileManager.default.temporaryDirectory.appendingPathComponent("cassette-m0")
                audio = AudioProbe(files: try ProbeTracks.make(in: fixtures, duration: 12))
                audio?.onTrackEnd = { _ in
                    if audio?.track == 0 { next() }
                    else {
                        audio?.reset()
                        status = "试听完成"
                    }
                }
            }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            try audio?.start(track: track, at: offset)
            status = "正在试听第 \(track + 1) 曲"
        } catch {
            silence("试听失败 · \(error.localizedDescription)")
        }
    }

    private func silence(_ message: String) {
        audio?.stop()
        status = message
    }
}

private struct MetalSmokeView: UIViewRepresentable {
    let report: @MainActor (String) -> Void

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.clearColor = MTLClearColorMake(0.12, 0.13, 0.15, 1)
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        context.coordinator.configure(view, report: report)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    func makeCoordinator() -> Renderer { Renderer() }

    final class Renderer: NSObject, MTKViewDelegate {
        private var queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?

        @MainActor
        func configure(_ view: MTKView, report: @MainActor @escaping (String) -> Void) {
            let result: String
            if let device = view.device, let library = device.makeDefaultLibrary() {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "smokeVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "smokeFragment")
                descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                do {
                    pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
                    queue = device.makeCommandQueue()
                    result = queue == nil ? "Metal 队列不可用" : "Metal 管线已创建"
                } catch {
                    result = "Metal 管线创建失败 · \(error.localizedDescription)"
                }
            } else {
                result = "Metal 设备或默认着色器库不可用"
            }
            Task { @MainActor in report(result) }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipeline, let queue, let buffer = queue.makeCommandBuffer(),
                  let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
