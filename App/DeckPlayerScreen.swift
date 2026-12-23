import MetalKit
import SwiftUI

struct DeckPlayerScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @ObservedObject private var controller = PlayerController.shared

    @State private var showShelf = false
    @State private var showTracks = false
    @State private var showSettings = false
    @State private var lastWindAngle: Double?

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if controller.foldableSimulatorEnabled {
                    FoldableSimulatorBar(controller: controller)
                        .padding(.horizontal, 12)
                }

                // Multi-form-factor adaptive body (iPhone / Native iPad / Foldable 4-mode)
                if controller.foldableSimulatorEnabled && controller.foldablePosture == .tent {
                    InlineCarouselShelfView(controller: controller, compact: false)
                } else if controller.foldableSimulatorEnabled && controller.foldablePosture == .laptop {
                    VStack(spacing: 8) {
                        InlineCarouselShelfView(controller: controller, compact: true)
                            .frame(maxHeight: 165)
                        deckColumn
                    }
                } else if (hSizeClass == .regular) || (controller.foldableSimulatorEnabled && controller.foldablePosture == .open) {
                    HStack(spacing: 12) {
                        InlineCarouselShelfView(controller: controller, compact: false)
                            .frame(maxWidth: 340)
                        deckColumn
                    }
                    .padding(.horizontal, 8)
                } else {
                    deckColumn
                }
            }
            .padding(.vertical, 6)
            .navigationBarHidden(true)
            .sheet(isPresented: $showShelf) {
                TapeShelfSheet(controller: controller)
            }
            .sheet(isPresented: $showTracks) {
                TrackListSheet(controller: controller)
            }
            .sheet(isPresented: $showSettings) {
                SettingsAndDiagnosticsSheet(controller: controller)
            }
            .onChange(of: scenePhase) { _, newPhase in
                controller.setBackground(newPhase != .active)
            }
            .onAppear {
                controller.motion.start()
            }
        }
    }

    private var deckColumn: some View {
        VStack(spacing: 10) {
            // Header strip with Theme quick-switch & Shelf button
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.activeTape?.title ?? controller.tr("app.title"))
                        .font(.headline)
                        .lineLimit(1)
                    Text(controller.statusLabel)
                        .font(.caption)
                        .foregroundStyle(controller.isJammed ? Color.red : (controller.phase == .playing ? Color.orange : Color.secondary))
                        .lineLimit(1)
                }
                Spacer()
                Menu {
                    ForEach(ChassisTheme.allCases, id: \.self) { t in
                        Button {
                            controller.theme = t
                        } label: {
                            Label(controller.tr(t.l10nKey), systemImage: controller.theme == t ? "checkmark" : "square.3.layers.3d")
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                        .frame(minWidth: 40, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(controller.tr("settings.theme"))

                Button {
                    showShelf = true
                } label: {
                    Label(controller.tr("btn.shelf"), systemImage: "rectangle.stack")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.85, green: 0.34, blue: 0.14))
                .accessibilityLabel(controller.tr("btn.shelf"))
            }
            .padding(.horizontal)

            if let error = controller.errorBanner {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    if controller.phase == .failed {
                        Button(controller.tr("btn.retry")) { controller.retryPreparation() }
                            .font(.caption.bold())
                        Button(controller.tr("btn.eject")) { controller.pressEject() }
                            .font(.caption)
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal)
            }

            // 3D Metal Deck Canvas with Finger/Pencil Circular Winding Gesture when Jammed (P06)
            ZStack(alignment: .bottom) {
                InteractiveDeckMetalView(controller: controller)
                    .aspectRatio(0.92, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        if controller.isJammed {
                            GeometryReader { geo in
                                Color.clear
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 2)
                                            .onChanged { value in
                                                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.36)
                                                let dx = Double(value.location.x - center.x)
                                                let dy = Double(value.location.y - center.y)
                                                // Center deadzone prevents angle jitter near hub center (H08)
                                                guard hypot(dx, dy) > 14 else { return }
                                                let angle = atan2(dy, dx)
                                                if let prev = lastWindAngle {
                                                    var delta = angle - prev
                                                    // Wrap across ±π cleanly
                                                    if delta > .pi { delta -= 2 * .pi }
                                                    if delta < -.pi { delta += 2 * .pi }
                                                    controller.windReel(deltaRadians: Float(abs(delta)))
                                                }
                                                lastWindAngle = angle
                                            }
                                            .onEnded { _ in
                                                lastWindAngle = nil
                                            }
                                    )
                            }
                        }
                    }

                if controller.isJammed {
                    HStack(spacing: 10) {
                        Text(String(format: "松弛 %.0f mm", controller.slackLengthMM))
                            .font(.caption.monospacedDigit().bold())
                            .foregroundStyle(.white)
                        Button(controller.tr("btn.wind_auto")) {
                            controller.autoWindJam()
                        }
                        .font(.caption.bold())
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 10)
                }
            }
            .padding(.horizontal, 12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(controller.tr("app.title"))
            .accessibilityValue("\(controller.activeTape?.title ?? controller.tr("track.empty"))，\(controller.statusLabel)，\(formatTime(controller.displayPosition))")

            // LCD Readout Strip
            VStack(spacing: 6) {
                HStack {
                    Text(controller.currentTrackTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text("\(formatTime(controller.displayPosition)) / \(formatTime(controller.totalDuration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(controller.isPreviewing ? .orange : .white.opacity(0.8))
                }
                GeometryReader { geo in
                    let progress = controller.totalDuration > 0 ? min(max(controller.displayPosition / controller.totalDuration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.15))
                        Capsule()
                            .fill(controller.isJammed ? Color.red : (controller.isPreviewing ? Color.orange : Color(red: 0.90, green: 0.42, blue: 0.18)))
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 5)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(red: 0.10, green: 0.11, blue: 0.13), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)

            // Six-Key Tactile Transport Deck
            TransportKeyBar(controller: controller)
                .padding(.horizontal, 12)

            // Bottom Utility Bar: Tracks, Simulate Jam, Settings
            HStack {
                Button {
                    showTracks = true
                } label: {
                    Label(controller.tr("btn.tracks"), systemImage: "list.bullet")
                        .frame(minWidth: 68, minHeight: 44)
                }
                .disabled(controller.activeTape == nil)

                Spacer()

                Button {
                    controller.triggerTapeJam()
                } label: {
                    Label(controller.tr("btn.jam"), systemImage: "scribble.variable")
                        .frame(minWidth: 88, minHeight: 44)
                }
                .disabled(controller.activeTape == nil || controller.isJammed)
                .tint(.orange)

                Spacer()

                Button {
                    showSettings = true
                } label: {
                    Label(controller.tr("btn.settings"), systemImage: "slider.horizontal.3")
                        .frame(minWidth: 68, minHeight: 44)
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct FoldableSimulatorBar: View {
    @ObservedObject var controller: PlayerController

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(controller.language == .en ? controller.foldablePosture.displayTitleEN : controller.foldablePosture.displayTitleZH)
                    .font(.caption.bold())
                Spacer()
                Text("\(Int(controller.foldAngleDegrees))°")
                    .font(.caption.monospacedDigit())
                Button("Tent") {
                    controller.setTentMode(controller.foldablePosture != .tent)
                }
                .font(.caption2.bold())
                .buttonStyle(.bordered)
            }
            Slider(value: $controller.foldAngleDegrees, in: 0...180, step: 1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct TransportKeyBar: View {
    @ObservedObject var controller: PlayerController

    var body: some View {
        HStack(spacing: 6) {
            SeekHoldKeyButton(
                title: controller.tr("key.rew"),
                symbol: "backward.fill",
                accessibilityHint: "轻按后退 10 秒，长按连续静音倒带预览",
                onShortTap: { controller.shortSeek(forward: false) },
                onLongPressStart: { controller.beginPreview(forward: false) },
                onLongPressEnd: { controller.commitPreview(forward: false) },
                onLongPressCancel: { controller.cancelPreview(forward: false) }
            )

            KeyButton(
                title: controller.tr("key.play"),
                symbol: "play.fill",
                isAccent: true,
                isLatched: controller.playLatched,
                action: { controller.pressPlay() }
            )

            KeyButton(
                title: controller.tr("key.pause"),
                symbol: "pause.fill",
                isAccent: false,
                isLatched: controller.pauseLatched,
                action: { controller.togglePause() }
            )

            KeyButton(
                title: controller.tr("key.stop"),
                symbol: "stop.fill",
                isAccent: false,
                isLatched: false,
                action: { controller.pressStop() }
            )

            SeekHoldKeyButton(
                title: controller.tr("key.fwd"),
                symbol: "forward.fill",
                accessibilityHint: "轻按前进 10 秒，长按连续静音快进预览",
                onShortTap: { controller.shortSeek(forward: true) },
                onLongPressStart: { controller.beginPreview(forward: true) },
                onLongPressEnd: { controller.commitPreview(forward: true) },
                onLongPressCancel: { controller.cancelPreview(forward: true) }
            )

            KeyButton(
                title: controller.tr("key.eject"),
                symbol: "eject.fill",
                isAccent: false,
                isLatched: false,
                action: { controller.pressEject() }
            )
        }
    }
}

private struct KeyButton: View {
    let title: String
    let symbol: String
    let isAccent: Bool
    let isLatched: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(isAccent ? .white : (isLatched ? .orange : .primary))
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isAccent ? Color(red: 0.86, green: 0.34, blue: 0.14) : Color(.secondarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isLatched ? Color.orange : Color.clear, lineWidth: 2)
            )
            .scaleEffect(isLatched ? 0.96 : 1.0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isLatched ? "已锁止" : "未锁止")
    }
}

/// H06 Hardened: once cancelled by dragging out, stays cancelled until touch lifts (never re-arms!).
private struct SeekHoldKeyButton: View {
    let title: String
    let symbol: String
    let accessibilityHint: String
    let onShortTap: () -> Void
    let onLongPressStart: () -> Void
    let onLongPressEnd: () -> Void
    let onLongPressCancel: () -> Void

    @State private var isHolding = false
    @State private var previewActive = false
    @State private var gestureCancelled = false
    @State private var holdTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
            Text(title)
                .font(.system(size: 11, weight: .semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .foregroundStyle(previewActive ? .orange : .primary)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(.secondarySystemFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(previewActive ? Color.orange : Color.clear, lineWidth: 2)
        )
        .scaleEffect(isHolding ? 0.96 : 1.0)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !gestureCancelled else { return }
                    if !isHolding {
                        isHolding = true
                        previewActive = false
                        holdTask?.cancel()
                        holdTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            guard !Task.isCancelled, isHolding, !gestureCancelled else { return }
                            previewActive = true
                            onLongPressStart()
                        }
                    } else if abs(value.translation.width) > 48 || abs(value.translation.height) > 48 {
                        gestureCancelled = true
                        holdTask?.cancel()
                        if previewActive {
                            previewActive = false
                            onLongPressCancel()
                        }
                        isHolding = false
                    }
                }
                .onEnded { _ in
                    holdTask?.cancel()
                    if !gestureCancelled {
                        if previewActive {
                            previewActive = false
                            onLongPressEnd()
                        } else if isHolding {
                            onShortTap()
                        }
                    }
                    isHolding = false
                    gestureCancelled = false
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityHint(accessibilityHint)
        .accessibilityAction {
            onShortTap()
        }
    }
}

private struct InteractiveDeckMetalView: UIViewRepresentable {
    @ObservedObject var controller: PlayerController

    func makeUIView(context: Context) -> MTKView {
        let device = MTLCreateSystemDefaultDevice()
        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = MaterialRenderer.colorFormat
        view.depthStencilPixelFormat = MaterialRenderer.depthFormat
        view.clearColor = MaterialRenderer.backdrop
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        view.enableSetNeedsDisplay = true
        if let device, let library = device.makeDefaultLibrary(),
           let renderer = try? MaterialRenderer(device: device, library: library, layout: .sixKey) {
            view.sampleCount = renderer.sampleCount
            context.coordinator.renderer = renderer
            view.delegate = context.coordinator
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.controller = controller
        let shouldRun = controller.needsContinuousRendering
        if view.isPaused == shouldRun {
            view.isPaused = !shouldRun
        }
        if !shouldRun {
            view.setNeedsDisplay()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject, MTKViewDelegate {
        var renderer: MaterialRenderer?
        var controller: PlayerController

        init(controller: PlayerController) {
            self.controller = controller
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                controller.tickFrame()
                guard let renderer,
                      let pass = view.currentRenderPassDescriptor,
                      let drawable = view.currentDrawable,
                      let commands = renderer.queue.makeCommandBuffer() else { return }
                if let key = controller.labelCacheKey {
                    let accent = hexToRGB(controller.activeTape?.accentHex ?? "#E85D2A")
                    renderer.updateLabelIfNeeded(key: key, accentRGB: accent, artwork: controller.activeCoverImage)
                }
                if renderer.draw(
                    commandBuffer: commands,
                    pass: pass,
                    size: view.drawableSize,
                    state: controller.renderState,
                    ribbonVertices: controller.ribbonVertices
                ) {
                    commands.present(drawable)
                    commands.commit()
                }
                // Auto-pause Metal loop as soon as animations settle so idle CPU/GPU is 0%
                let shouldRun = controller.needsContinuousRendering
                if view.isPaused == shouldRun {
                    view.isPaused = !shouldRun
                }
            }
        }

        private func hexToRGB(_ hex: String) -> (CGFloat, CGFloat, CGFloat) {
            let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            var int: UInt64 = 0
            Scanner(string: cleaned).scanHexInt64(&int)
            return (
                CGFloat((int >> 16) & 0xFF) / 255.0,
                CGFloat((int >> 8) & 0xFF) / 255.0,
                CGFloat(int & 0xFF) / 255.0
            )
        }
    }
}
