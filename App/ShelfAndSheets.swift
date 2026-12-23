import SwiftUI
import UniformTypeIdentifiers

/// Inline Carousel + Search shelf used by iPad dual-column and Foldable Open/Laptop/Tent modes (P04 / P07).
struct InlineCarouselShelfView: View {
    @ObservedObject var controller: PlayerController
    let compact: Bool
    @State private var searchText = ""

    private var filteredTapes: [TapeRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return controller.tapes }
        return controller.tapes.filter { tape in
            tape.title.lowercased().contains(q) ||
            tape.tracks.contains { $0.title.lowercased().contains(q) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(controller.tr("shelf.title"))
                    .font(.headline)
                Spacer()
                TextField(controller.tr("shelf.search"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(filteredTapes) { tape in
                        CassetteCarouselCard(
                            tape: tape,
                            isActive: controller.activeTape?.id == tape.id,
                            compact: compact,
                            sourceBadge: sourceLabel(tape.sourceType)
                        ) {
                            controller.selectTape(tape)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
        }
    }

    private func sourceLabel(_ type: PlaybackSourceType) -> String {
        switch type {
        case .local: return controller.tr("shelf.source.local")
        case .mockAppleMusic: return controller.tr("shelf.source.mock_am")
        case .appleMusic: return controller.tr("shelf.source.am")
        }
    }
}

private struct CassetteCarouselCard: View {
    let tape: TapeRecord
    let isActive: Bool
    let compact: Bool
    let sourceBadge: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                // Vintage cassette label header
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(hex: tape.accentHex))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sourceBadge)
                            .font(.caption2.bold())
                            .foregroundStyle(.white.opacity(0.85))
                        Text(tape.title)
                            .font(compact ? .caption.bold() : .subheadline.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(8)
                }
                .frame(height: compact ? 48 : 64)

                // Dual reel visual motif
                HStack {
                    Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 3).frame(width: 20, height: 20)
                    Spacer()
                    Text("\(tape.tracks.count) 首")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 3).frame(width: 20, height: 20)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(10)
            .frame(width: compact ? 180 : 210)
            .background(Color(red: 0.16, green: 0.17, blue: 0.20), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isActive ? Color.orange : Color.white.opacity(0.12), lineWidth: isActive ? 2.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct TapeShelfSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController

    @State private var searchText = ""
    @State private var viewMode = 0 // 0 = Carousel + List, 1 = List only
    @State private var showFileImporter = false
    @State private var pendingCandidates: [ImportCandidate] = []
    @State private var showImportPreview = false
    @State private var isProbingFiles = false
    @State private var importError: String?

    @State private var renamingTape: TapeRecord?
    @State private var renameText = ""
    @State private var deletingTape: TapeRecord?

    private var filteredTapes: [TapeRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return controller.tapes }
        return controller.tapes.filter { tape in
            tape.title.lowercased().contains(q) ||
            tape.tracks.contains { $0.title.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let importError {
                    Section {
                        Text(importError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                if isProbingFiles {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在后台解码校验音频文件…")
                                .font(.caption)
                        }
                    }
                }
                if viewMode == 0 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(filteredTapes) { tape in
                                    CassetteCarouselCard(
                                        tape: tape,
                                        isActive: controller.activeTape?.id == tape.id,
                                        compact: false,
                                        sourceBadge: tape.sourceType == .local ? controller.tr("shelf.source.local") : controller.tr("shelf.source.mock_am")
                                    ) {
                                        controller.selectTape(tape)
                                        dismiss()
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                Section(controller.tr("shelf.title")) {
                    ForEach(filteredTapes) { tape in
                        Button {
                            controller.selectTape(tape)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(hex: tape.accentHex))
                                    .frame(width: 10, height: 46)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(tape.title)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if controller.activeTape?.id == tape.id {
                                            Text("当前")
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.orange.opacity(0.2), in: Capsule())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    HStack(spacing: 8) {
                                        Text("\(tape.tracks.count) 首 · \(formatTime(tape.totalDuration))")
                                        if let resume = tape.resume {
                                            Text("续播 第\(resume.trackIndex + 1)曲 \(formatTime(resume.offsetSeconds))")
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !tape.isBuiltInDemo && tape.sourceType == .local {
                                Button(role: .destructive) {
                                    deletingTape = tape
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                                Button {
                                    renamingTape = tape
                                    renameText = tape.title
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: controller.tr("shelf.search"))
            .navigationTitle(controller.tr("shelf.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(controller.tr("btn.close")) { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $viewMode) {
                        Text(controller.tr("shelf.carousel")).tag(0)
                        Text(controller.tr("shelf.list")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        importError = nil
                        showFileImporter = true
                    } label: {
                        Label(controller.tr("btn.import"), systemImage: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    guard !urls.isEmpty else { return }
                    isProbingFiles = true
                    Task {
                        let candidates = await controller.inspectImportURLsAsync(urls)
                        isProbingFiles = false
                        pendingCandidates = candidates
                        showImportPreview = true
                    }
                case .failure(let error):
                    importError = "文件选择失败：\(error.localizedDescription)"
                }
            }
            .sheet(isPresented: $showImportPreview) {
                ImportPreviewSheet(candidates: pendingCandidates) { title, ordered in
                    do {
                        let created = try controller.commitImport(title: title, orderedCandidates: ordered)
                        controller.selectTape(created)
                        showImportPreview = false
                        dismiss()
                    } catch {
                        importError = "导入失败：\(error.localizedDescription)"
                        showImportPreview = false
                    }
                }
            }
            .alert("重命名磁带", isPresented: Binding(
                get: { renamingTape != nil },
                set: { if !$0 { renamingTape = nil } }
            )) {
                TextField("磁带名称", text: $renameText)
                Button("取消", role: .cancel) { renamingTape = nil }
                Button("保存") {
                    if let target = renamingTape {
                        controller.renameTape(id: target.id, newTitle: renameText)
                    }
                    renamingTape = nil
                }
            }
            .confirmationDialog(
                "移除这盘磁带？",
                isPresented: Binding(
                    get: { deletingTape != nil },
                    set: { if !$0 { deletingTape = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("仅移除应用内副本", role: .destructive) {
                    if let target = deletingTape {
                        controller.deleteTape(id: target.id)
                    }
                    deletingTape = nil
                }
                Button("取消", role: .cancel) { deletingTape = nil }
            } message: {
                Text("只会删除本应用内的磁带副本，不会删除你手机中的原始音频文件。")
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct ImportPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var candidates: [ImportCandidate]
    @State private var albumTitle: String
    let onCommit: (String, [ImportCandidate]) -> Void

    init(candidates: [ImportCandidate], onCommit: @escaping (String, [ImportCandidate]) -> Void) {
        self._candidates = State(initialValue: candidates)
        let defaultName = candidates.first?.sourceURL.deletingLastPathComponent().lastPathComponent ?? "新磁带专辑"
        self._albumTitle = State(initialValue: defaultName.isEmpty ? "新磁带专辑" : defaultName)
        self.onCommit = onCommit
    }

    private var validCount: Int { candidates.filter(\.isValid).count }
    private var invalidCount: Int { candidates.count - validCount }

    var body: some View {
        NavigationStack {
            List {
                Section("磁带标签") {
                    TextField("输入专辑或磁带名称", text: $albumTitle)
                }
                if invalidCount > 0 {
                    Section {
                        Text("发现 \(invalidCount) 个不可读文件，导入时将仅保留 \(validCount) 首有效曲目。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Section("曲目顺序（可拖动排序）") {
                    ForEach(Array(candidates.enumerated()), id: \.offset) { idx, item in
                        HStack {
                            Text("\(idx + 1).")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.displayTitle)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                if let err = item.failureReason {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                } else if let dur = item.duration {
                                    Text(String(format: "%02d:%02d", Int(dur) / 60, Int(dur) % 60))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: item.isValid ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(item.isValid ? .green : .red)
                        }
                    }
                    .onMove { from, to in
                        candidates.move(fromOffsets: from, toOffset: to)
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("导入预览")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("生成磁带") {
                        onCommit(albumTitle, candidates)
                    }
                    .disabled(validCount == 0)
                }
            }
        }
    }
}

struct TrackListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController

    var body: some View {
        NavigationStack {
            List {
                if let tape = controller.activeTape {
                    Section(tape.title) {
                        ForEach(Array(tape.tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                controller.selectTrack(index)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(track.title)
                                        .foregroundStyle(index == controller.currentTrackIndex ? .orange : .primary)
                                        .lineLimit(2)
                                    Spacer()
                                    if let d = track.duration {
                                        Text(String(format: "%02d:%02d", Int(d) / 60, Int(d) % 60))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("--:--")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(controller.tr("btn.tracks"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(controller.tr("btn.close")) { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        controller.previousTrack()
                    } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .disabled(!controller.canPreviousTrack)
                    .accessibilityLabel("上一曲")

                    Button {
                        controller.nextTrack()
                    } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .disabled(!controller.canNextTrack)
                    .accessibilityLabel("下一曲")
                }
            }
        }
    }
}

struct SettingsAndDiagnosticsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController
    @State private var manualRoll: Double = 0
    @State private var manualPitch: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section(controller.tr("settings.theme")) {
                    Picker(controller.tr("settings.theme"), selection: $controller.theme) {
                        ForEach(ChassisTheme.allCases, id: \.self) { t in
                            Text(controller.tr(t.l10nKey)).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(controller.tr("settings.language")) {
                    Picker(controller.tr("settings.language"), selection: $controller.language) {
                        ForEach(AppLanguage.allCases, id: \.self) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(controller.tr("settings.effects")) {
                    Toggle(controller.tr("settings.reflection"), isOn: $controller.dynamicReflectionEnabled)
                    Toggle(controller.tr("settings.sfx"), isOn: $controller.mechanicalSFXEnabled)
                    Toggle(controller.tr("settings.static_noise"), isOn: $controller.staticNoiseEnabled)
                    Toggle(controller.tr("settings.tape_dsp"), isOn: $controller.tapeDSPEnabled)
                    Toggle(controller.tr("settings.haptics"), isOn: $controller.hapticsEnabled)
                    Toggle(controller.tr("settings.aniso"), isOn: $controller.anisotropicShading)
                    Toggle(controller.tr("settings.skip_anim"), isOn: $controller.skipLongAnimations)
                }

                Section("多形态与双音源（Simulator-First）") {
                    Toggle(controller.tr("settings.foldable"), isOn: $controller.foldableSimulatorEnabled)
                    Toggle("显示 Apple Music 模拟目录（Mock）", isOn: $controller.includeMockAppleMusic)
                }

                if !controller.motion.sensorAvailable && controller.dynamicReflectionEnabled {
                    Section("模拟器姿态调试") {
                        VStack(alignment: .leading) {
                            Text("左右倾斜：\(Int(manualRoll))°").font(.caption)
                            Slider(value: $manualRoll, in: -22...22)
                                .onChange(of: manualRoll) { _, _ in
                                    controller.motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                                }
                            Text("前后倾斜：\(Int(manualPitch))°").font(.caption)
                            Slider(value: $manualPitch, in: -22...22)
                                .onChange(of: manualPitch) { _, _ in
                                    controller.motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                                }
                        }
                    }
                }

                Section("工程验证入口（M0 / T04 / T05）") {
                    NavigationLink("材质样片对照（T04 / T05）") {
                        MaterialStudyScreen()
                            .navigationTitle("材质对照")
                    }
                    NavigationLink("音频时钟探针（M0 / T03）") {
                        ProbeScreen()
                            .navigationTitle("音频探针")
                    }
                }
            }
            .navigationTitle(controller.tr("settings.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(controller.tr("btn.done")) { dismiss() }
                }
            }
        }
    }
}

private extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
