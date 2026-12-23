import MetalKit
import SwiftUI

struct MaterialStudyScreen: View {
    @StateObject private var motion = MotionController()
    @State private var yaw = 0
    @State private var hasWindow = true
    @State private var shadingMode: MaterialRenderer.ShadingMode = .anisotropicGGX
    @State private var dynamicLighting = true
    @State private var manualRoll: Double = 0
    @State private var manualPitch: Double = 0
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Picker("观察角度", selection: $yaw) {
                    Text("左 15°").tag(-15)
                    Text("正视").tag(0)
                    Text("右 15°").tag(15)
                }
                .pickerStyle(.segmented)

                Picker("拉丝着色", selection: $shadingMode) {
                    Text("方向性粗糙度").tag(MaterialRenderer.ShadingMode.directionalRoughness)
                    Text("各向异性 GGX").tag(MaterialRenderer.ShadingMode.anisotropicGGX)
                }
                .pickerStyle(.segmented)

                if let error {
                    ContentUnavailableView("材质样片不可用", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    MaterialStudyView(
                        yaw: Float(yaw),
                        hasWindow: hasWindow,
                        shadingMode: shadingMode,
                        envRotation: motion.environmentRotation
                    ) { error = $0 }
                        .aspectRatio(0.9, contentMode: .fit)
                        .accessibilityLabel("银色金属面板、磁带窗与播放控制键")
                }

                Toggle("窗片", isOn: $hasWindow)
                Toggle("姿态动态反光", isOn: $dynamicLighting)
                    .onChange(of: dynamicLighting) { _, newValue in
                        motion.isEnabled = newValue
                        if !motion.sensorAvailable {
                            motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                        }
                    }

                if !motion.sensorAvailable && dynamicLighting {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("模拟左右倾斜").font(.caption)
                            Spacer()
                            Text("\(Int(manualRoll))°").font(.caption.monospacedDigit())
                        }
                        Slider(value: $manualRoll, in: -22...22)
                            .onChange(of: manualRoll) { _, _ in
                                motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                            }
                        HStack {
                            Text("模拟前后倾斜").font(.caption)
                            Spacer()
                            Text("\(Int(manualPitch))°").font(.caption.monospacedDigit())
                        }
                        Slider(value: $manualPitch, in: -22...22)
                            .onChange(of: manualPitch) { _, _ in
                                motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                            }
                    }
                    .padding(.top, 4)
                }
            }
            .padding()
        }
        .onAppear {
            motion.isEnabled = dynamicLighting
            motion.start()
        }
        .onDisappear {
            motion.stop()
        }
    }
}

private struct MaterialStudyView: UIViewRepresentable {
    let yaw: Float
    let hasWindow: Bool
    let shadingMode: MaterialRenderer.ShadingMode
    let envRotation: simd_float4x4
    let failed: @MainActor (String) -> Void

    func makeUIView(context: Context) -> MTKView {
        let device = MTLCreateSystemDefaultDevice()
        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = MaterialRenderer.colorFormat
        view.depthStencilPixelFormat = MaterialRenderer.depthFormat
        view.clearColor = MaterialRenderer.backdrop
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        do {
            guard let device, let library = device.makeDefaultLibrary() else { throw MaterialRenderer.RenderError.resources }
            let renderer = try MaterialRenderer(device: device, library: library)
            view.sampleCount = renderer.sampleCount
            context.coordinator.renderer = renderer
            view.delegate = context.coordinator
        } catch {
            let message = error.localizedDescription
            Task { @MainActor in failed(message) }
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.state.yaw = yaw
        context.coordinator.state.hasWindow = hasWindow
        context.coordinator.state.shadingMode = shadingMode
        context.coordinator.state.envRotation = envRotation
        view.setNeedsDisplay()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MTKViewDelegate {
        var renderer: MaterialRenderer?
        var state = MaterialRenderer.RenderState()

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let renderer, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let commands = renderer.queue.makeCommandBuffer() else { return }
            if renderer.draw(commandBuffer: commands, pass: pass, size: view.drawableSize, state: state) {
                commands.present(drawable)
                commands.commit()
            }
        }
    }
}
