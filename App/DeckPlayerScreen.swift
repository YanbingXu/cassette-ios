import MetalKit
import SwiftUI

struct DeckPlayerScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @ObservedObject private var controller = PlayerController.shared

    @State private var showShelf = false
    @State private var showTracks = false
    @State private var showSettings = false
    @State private var showEditor = false
    @State private var focusMode = false
    @State private var isDropTargeted = false
    @State private var windingState = WindingGestureState()

    private let studioBG = Color(red: 0.04, green: 0.045, blue: 0.06)

    var body: some View {
        NavigationStack {
            ZStack {
                studioBG.ignoresSafeArea()

                if focusMode {
                    ZStack(alignment: .topTrailing) {
                        VStack {
                            Spacer(minLength: 12)
                            deckMetalCanvas
                            Spacer(minLength: 12)
                        }
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                focusMode = false
                            }
                        } label: {
                            Label(controller.tr("btn.focus"), systemImage: "arrow.down.right.and.arrow.up.left")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(.ultraThinMaterial, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .padding(.top, 14)
                        .padding(.trailing, 16)
                        .accessibilityIdentifier("deck.btn.focus.exit")
                    }
                } else {
                    VStack(spacing: 8) {
                        if controller.foldableSimulatorEnabled {
                            FoldableSimulatorBar(controller: controller)
                                .padding(.horizontal, 12)
                        }

                        // Multi-form-factor adaptive body (iPhone / Native iPad / Foldable 4-mode)
                        if controller.foldableSimulatorEnabled && controller.foldablePosture == .tent {
                            InlineCarouselShelfView(controller: controller, mode: .gridFull)
                        } else if controller.foldableSimulatorEnabled && controller.foldablePosture == .laptop {
                            VStack(spacing: 8) {
                                InlineCarouselShelfView(controller: controller, mode: .compactStrip)
                                    .frame(maxHeight: 136)
                                deckColumn(showInlineStrip: false, showInlineQueue: false)
                            }
                        } else if (hSizeClass == .regular) || (controller.foldableSimulatorEnabled && controller.foldablePosture == .open) {
                            HStack(spacing: 14) {
                                InlineCarouselShelfView(controller: controller, mode: .sidebarGrid)
                                    .frame(minWidth: 320, maxWidth: 390)
                                deckColumn(showInlineStrip: false, showInlineQueue: true)
                            }
                            .padding(.horizontal, 12)
                        } else {
                            deckColumn(showInlineStrip: true, showInlineQueue: false)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .preferredColorScheme(.dark)
            .navigationBarHidden(true)
            .sheet(isPresented: $showShelf) {
                TapeShelfSheet(controller: controller)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showTracks) {
                TrackListSheet(controller: controller)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showSettings) {
                SettingsAndDiagnosticsSheet(controller: controller)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showEditor) {
                CassetteEditorSheet(controller: controller)
                    .preferredColorScheme(.dark)
            }
            .onChange(of: scenePhase) { _, newPhase in
                controller.setBackground(newPhase != .active)
            }
            .onAppear {
                controller.motion.start()
            }
        }
    }

    private func deckColumn(showInlineStrip: Bool, showInlineQueue: Bool) -> some View {
        VStack(spacing: 9) {
            deckHeader
            if let error = controller.errorBanner {
                errorBannerView(error)
            }
            deckMetalCanvas
            Text(controller.tr("key.hint"))
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .padding(.horizontal, 16)
            deckLCDReadout
            if showInlineQueue {
                inlineTrackQueueCard
            }
            if showInlineStrip {
                InlineCarouselShelfView(controller: controller, mode: .compactStrip)
            }
            deckUtilityBar
        }
    }

    @ViewBuilder
    private var inlineTrackQueueCard: some View {
        if let tape = controller.activeTape, !tape.tracks.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(tape.tracks.enumerated()), id: \.element.id) { idx, track in
                        inlineQueueChip(index: idx, title: track.title, isCurrent: idx == controller.currentTrackIndex)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func inlineQueueChip(index: Int, title: String, isCurrent: Bool) -> some View {
        let bgColor: Color = isCurrent ? Color.orange.opacity(0.22) : Color.white.opacity(0.06)
        let borderColor: Color = isCurrent ? Color.orange.opacity(0.7) : Color.white.opacity(0.08)
        let idxColor: Color = isCurrent ? .orange : .white.opacity(0.48)
        let fontWeight: Font.Weight = isCurrent ? .semibold : .regular
        return Button {
            controller.selectTrack(index)
        } label: {
            HStack(spacing: 6) {
                Text(String(format: "%02d", index + 1))
                    .font(.caption2.monospacedDigit().bold())
                    .foregroundStyle(idxColor)
                Text(title)
                    .font(.caption.weight(fontWeight))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(bgColor, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var deckHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(ledDotColor)
                        .frame(width: 7, height: 7)
                    Text(controller.activeTape?.title ?? controller.tr("app.title"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Text(controller.statusLabel)
                    .font(.caption2.monospaced())
                    .foregroundStyle(controller.isJammed ? Color.red : (controller.phase == .playing ? Color.orange : Color.white.opacity(0.66)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("deck.status")
            }
            Spacer(minLength: 4)
            Menu {
                ForEach(ChassisTheme.allCases, id: \.self) { t in
                    Button {
                        controller.theme = t
                    } label: {
                        Label(controller.tr(t.l10nKey), systemImage: controller.theme == t ? "checkmark" : "square.3.layers.3d")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "paintpalette")
                    Text(controller.theme.modelCode)
                        .font(.caption.monospaced().bold())
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(Color.white.opacity(0.10), in: Capsule())
                .foregroundStyle(.white)
            }
            .accessibilityLabel(controller.tr("settings.theme"))
            .accessibilityIdentifier("deck.btn.theme")

            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    focusMode.toggle()
                }
            } label: {
                Image(systemName: "viewfinder")
                    .font(.caption.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.10), in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(controller.tr("btn.focus"))
            .accessibilityIdentifier("deck.btn.focus")

            Button {
                showShelf = true
            } label: {
                Label(controller.tr("btn.shelf"), systemImage: "rectangle.stack.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 11)
                    .frame(minHeight: 34)
                    .background(Color(red: 0.86, green: 0.34, blue: 0.14), in: Capsule())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(controller.tr("btn.shelf"))
            .accessibilityIdentifier("deck.btn.shelf")
        }
        .padding(.horizontal, 16)
    }

    private func errorBannerView(_ error: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(error)
                .font(.caption)
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer()
            if controller.phase == .failed {
                Button(controller.tr("btn.retry")) { controller.retryPreparation() }
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                Button(controller.tr("btn.eject")) { controller.pressEject() }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
    }

    private var deckMetalCanvas: some View {
        ZStack(alignment: .bottom) {
            InteractiveDeckMetalView(controller: controller)
                .aspectRatio(0.92, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(isDropTargeted ? Color.orange : Color.white.opacity(0.08), lineWidth: isDropTargeted ? 2.5 : 1)
                )
                .dropDestination(for: String.self) { items, _ in
                    guard let tapeID = items.first,
                          let tape = controller.tapes.first(where: { $0.id == tapeID }) else { return false }
                    controller.selectTape(tape)
                    return true
                } isTargeted: { targeted in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isDropTargeted = targeted
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(controller.tr("app.title"))
                .accessibilityValue("\(controller.activeTape?.title ?? controller.tr("track.empty"))，\(controller.statusLabel)，\(formatTime(controller.displayPosition))")
                .overlay {
                    GeometryReader { geo in
                        deckInteractionOverlay(in: geo.size)
                    }
                }

            if controller.isJammed {
                HStack(spacing: 10) {
                    Text(String(format: "SLACK %.0f mm", controller.slackLengthMM))
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(.white)
                    Button(controller.tr("btn.wind_auto")) {
                        controller.autoWindJam()
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .accessibilityIdentifier("deck.btn.autowind")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func deckInteractionOverlay(in size: CGSize) -> some View {
        let proj = DeckProjection(
            viewSize: size,
            yawDegrees: controller.renderState.yaw,
            pitchDegrees: controller.renderState.pitch
        )
        let keys = proj.sixKeyGeometry()

        Direct3DKeyOverlay(
            controller: controller,
            keyStepX: keys.stepWidth,
            keyHeight: keys.hitHeight,
            centerX: keys.centerX,
            centerY: keys.centerY
        )

        if controller.isJammed {
            Color.clear
                .frame(width: size.width, height: size.height * 0.62)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if let delta = windingState.update(
                                location: value.location,
                                startLocation: value.startLocation,
                                leftCenter: proj.leftReelCenter,
                                rightCenter: proj.rightReelCenter
                            ) {
                                controller.windReel(deltaRadians: delta)
                            }
                        }
                        .onEnded { _ in
                            windingState.reset()
                        }
                )
        } else {
            Color.clear
                .frame(width: size.width, height: size.height * 0.62)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            let yaw = Float(value.translation.width) * 0.14
                            let pitch = Float(-value.translation.height) * 0.08
                            controller.setInspectOrbit(yawDegrees: yaw, pitchDegrees: pitch, dragging: true)
                        }
                        .onEnded { _ in
                            controller.endInspectOrbit()
                        }
                )
        }
    }

    private var deckLCDReadout: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(controller.currentTrackTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if controller.tapeDSPEnabled {
                    Text("DSP")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25), in: Capsule())
                        .foregroundStyle(.orange)
                }
                if controller.staticNoiseEnabled {
                    Text("HISS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.cyan.opacity(0.22), in: Capsule())
                        .foregroundStyle(.cyan)
                }
                let trackDurText = controller.currentTrackDuration.map { formatTime($0) } ?? "--:--"
                Text("\(formatTime(controller.currentTrackElapsed)) / \(trackDurText)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(controller.isPreviewing ? .orange : .white.opacity(0.88))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    if controller.hasUnknownDuration {
                        Capsule()
                            .fill(Color.orange.opacity(0.65))
                            .frame(width: geo.size.width * 0.32)
                            .offset(x: geo.size.width * 0.34)
                    } else {
                        let progress = controller.totalDuration > 0 ? min(max(controller.displayPosition / controller.totalDuration, 0), 1) : 0
                        Capsule()
                            .fill(controller.isJammed ? Color.red : (controller.isPreviewing ? Color.orange : Color(red: 0.92, green: 0.42, blue: 0.16)))
                            .frame(width: geo.size.width * progress)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { value in
                            guard !controller.hasUnknownDuration, geo.size.width > 0 else { return }
                            let frac = Double(value.location.x / geo.size.width)
                            controller.seekToTapeFraction(frac)
                        }
                )
            }
            .frame(height: 8)
            HStack {
                let count = controller.activeTape?.tracks.count ?? 0
                Button {
                    controller.flipCassetteSide()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9, weight: .bold))
                        Text(controller.activeSideLabel)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .disabled(controller.activeTape == nil || controller.isJammed)
                .accessibilityLabel("Flip Cassette Side")
                .accessibilityIdentifier("deck.btn.flip")

                if count > 0 {
                    Text("· TRACK \(controller.currentTrackIndex + 1)/\(count)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer()
                Text("\(controller.tr("lcd.tape_total")) \(formatTime(controller.displayPosition)) / \(controller.hasUnknownDuration ? "--:--" : formatTime(controller.totalDuration))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.48))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(red: 0.09, green: 0.10, blue: 0.13), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .padding(.horizontal, 14)
    }

    private var deckUtilityBar: some View {
        HStack {
            Button {
                showTracks = true
            } label: {
                Label(controller.tr("btn.tracks"), systemImage: "list.bullet")
                    .frame(minHeight: 40)
            }
            .disabled(controller.activeTape == nil)
            .accessibilityIdentifier("deck.btn.tracks")

            Spacer()

            Button {
                showEditor = true
            } label: {
                Label(controller.tr("btn.customize"), systemImage: "wand.and.stars")
                    .frame(minHeight: 40)
            }
            .accessibilityIdentifier("deck.btn.customize")

            Spacer()

            Button {
                controller.triggerTapeJam()
            } label: {
                Label(controller.tr("btn.jam"), systemImage: "scribble.variable")
                    .frame(minHeight: 40)
            }
            .disabled(controller.activeTape == nil || controller.isJammed || controller.phase == .failed)
            .tint(.orange)
            .accessibilityIdentifier("deck.btn.jam")

            Spacer()

            Button {
                showSettings = true
            } label: {
                Label(controller.tr("btn.settings"), systemImage: "slider.horizontal.3")
                    .frame(minHeight: 40)
            }
            .accessibilityIdentifier("deck.btn.settings")
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white.opacity(0.88))
        .padding(.horizontal, 20)
    }

    private var ledDotColor: Color {
        if controller.isJammed { return .red }
        switch controller.phase {
        case .playing: return Color(red: 1.0, green: 0.36, blue: 0.12)
        case .ready, .paused: return Color(red: 0.40, green: 0.85, blue: 0.55)
        default: return Color.white.opacity(0.3)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Transparent hit-testing zones aligned 1:1 with the 6 physical 3D keys on the Metal Walkman.
/// Replaces the duplicate SwiftUI button bar while preserving full short-tap, 350ms long-press scrub,
/// drag-out cancel (H06), and VoiceOver accessibility (P1-10)!
private struct Direct3DKeyOverlay: View {
    @ObservedObject var controller: PlayerController
    let keyStepX: Double
    let keyHeight: Double
    let centerX: Double
    let centerY: Double

    var body: some View {
        HStack(spacing: 0) {
            Direct3DSeekKeyZone(
                title: controller.tr("key.rew"),
                accessibilityHint: "轻按后退 10 秒，长按连续静音倒带预览",
                onShortTap: { controller.shortSeek(forward: false) },
                onLongPressStart: { controller.beginPreview(forward: false) },
                onLongPressEnd: { controller.commitPreview(forward: false) },
                onLongPressCancel: { controller.cancelPreview(forward: false) }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.rew")

            Direct3DButtonZone(
                title: controller.tr("key.play"),
                isLatched: controller.playLatched,
                latchedText: controller.tr("key.latched"),
                unlatchedText: controller.tr("key.unlatched"),
                action: { controller.pressPlay() }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.play")

            Direct3DButtonZone(
                title: controller.tr("key.pause"),
                isLatched: controller.pauseLatched,
                latchedText: controller.tr("key.latched"),
                unlatchedText: controller.tr("key.unlatched"),
                action: { controller.togglePause() }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.pause")

            Direct3DButtonZone(
                title: controller.tr("key.stop"),
                isLatched: false,
                latchedText: controller.tr("key.latched"),
                unlatchedText: controller.tr("key.unlatched"),
                action: { controller.pressStop() }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.stop")

            Direct3DSeekKeyZone(
                title: controller.tr("key.fwd"),
                accessibilityHint: "轻按前进 10 秒，长按连续静音快进预览",
                onShortTap: { controller.shortSeek(forward: true) },
                onLongPressStart: { controller.beginPreview(forward: true) },
                onLongPressEnd: { controller.commitPreview(forward: true) },
                onLongPressCancel: { controller.cancelPreview(forward: true) }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.fwd")

            Direct3DButtonZone(
                title: controller.tr("key.eject"),
                isLatched: false,
                latchedText: controller.tr("key.latched"),
                unlatchedText: controller.tr("key.unlatched"),
                action: { controller.pressEject() }
            )
            .frame(width: keyStepX, height: keyHeight)
            .accessibilityIdentifier("deck.key.eject")
        }
        .position(x: centerX, y: centerY)
    }
}

private struct Direct3DButtonZone: View {
    let title: String
    let isLatched: Bool
    let latchedText: String
    let unlatchedText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isLatched ? latchedText : unlatchedText)
    }
}

/// H06 Hardened: once cancelled by dragging out, stays cancelled until touch lifts (never re-arms!).
private struct Direct3DSeekKeyZone: View {
    let title: String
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
        Color.clear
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

private struct FoldableSimulatorBar: View {
    @ObservedObject var controller: PlayerController

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(controller.language == .en ? controller.foldablePosture.displayTitleEN : controller.foldablePosture.displayTitleZH)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text("\(Int(controller.foldAngleDegrees))°")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Button("Tent") {
                    controller.setTentMode(controller.foldablePosture != .tent)
                }
                .font(.caption2.bold())
                .buttonStyle(.bordered)
                .tint(.orange)
            }
            Slider(value: $controller.foldAngleDegrees, in: 0...180, step: 1)
                .tint(.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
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
                    renderer.updateLabelIfNeeded(
                        key: key,
                        artist: controller.activeTape?.artist ?? "",
                        accentRGB: accent,
                        artwork: controller.activeCoverImage
                    )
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
