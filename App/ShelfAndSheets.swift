import SwiftUI
import UniformTypeIdentifiers

enum InlineShelfMode {
    case compactStrip
    case sidebarGrid
    case gridFull
}

/// Album-Cover Cassette Gallery used inline on iPhone (compact strip), iPad (full-height left sidebar),
/// and Foldable Tent/Open/Laptop modes (P04 / P07 / R05).
struct InlineCarouselShelfView: View {
    @ObservedObject var controller: PlayerController
    let mode: InlineShelfMode
    @State private var searchText = ""

    private var filteredTapes: [TapeRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return controller.tapes }
        return controller.tapes.filter { tape in
            tape.title.lowercased().contains(q) ||
            tape.artist.lowercased().contains(q) ||
            tape.tracks.contains { $0.title.lowercased().contains(q) }
        }
    }

    var body: some View {
        switch mode {
        case .compactStrip:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(filteredTapes) { tape in
                        AlbumCassetteCard(
                            tape: tape,
                            coverImage: controller.coverImage(for: tape),
                            isActive: controller.activeTape?.id == tape.id,
                            compact: true,
                            activeBadge: controller.tr("shelf.current"),
                            tracksUnit: controller.tr("shelf.tracks_unit")
                        ) {
                            controller.selectTape(tape)
                        }
                        .draggable(tape.id)
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(height: 112)

        case .sidebarGrid, .gridFull:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(controller.tr("shelf.title"))
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    TextField(controller.tr("shelf.search"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.10), in: Capsule())
                        .foregroundStyle(.white)
                        .frame(maxWidth: 190)
                }
                .padding(.horizontal, 12)

                let columns = mode == .gridFull
                    ? [GridItem(.adaptive(minimum: 170), spacing: 14)]
                    : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(filteredTapes) { tape in
                            AlbumCassetteCard(
                                tape: tape,
                                coverImage: controller.coverImage(for: tape),
                                isActive: controller.activeTape?.id == tape.id,
                                compact: false,
                                activeBadge: controller.tr("shelf.current"),
                                tracksUnit: controller.tr("shelf.tracks_unit")
                            ) {
                                controller.selectTape(tape)
                            }
                            .draggable(tape.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
            .padding(.top, 6)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
        }
    }
}

/// Realistic Album-Cover Cassette Card showing 1:1 album artwork inside a tactile cassette sleeve!
private struct AlbumCassetteCard: View {
    let tape: TapeRecord
    let coverImage: CGImage?
    let isActive: Bool
    let compact: Bool
    let activeBadge: String
    let tracksUnit: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            if compact {
                // Horizontal cassette card with square 1:1 album cover on left + reels/title on right
                HStack(spacing: 10) {
                    albumArtworkView(size: 82)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            if isActive {
                                Text(activeBadge)
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.orange, in: Capsule())
                                    .foregroundStyle(.black)
                            }
                            if tape.sourceType == .mockAppleMusic {
                                Text("MOCK")
                                    .font(.system(size: 8, weight: .bold))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(Color.pink.opacity(0.28), in: Capsule())
                                    .foregroundStyle(.pink)
                            }
                        }
                        Text(tape.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(tape.artist.isEmpty ? "\(tape.tracks.count) \(tracksUnit)" : tape.artist)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.60))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        // Mini cassette dual-reel strip
                        HStack(spacing: 6) {
                            Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 2).frame(width: 12, height: 12)
                            Rectangle().fill(Color(hex: tape.accentHex)).frame(height: 3).clipShape(Capsule())
                            Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 2).frame(width: 12, height: 12)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
                .frame(width: 214, height: 102)
                .background(Color(red: 0.11, green: 0.12, blue: 0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isActive ? Color.orange : Color.white.opacity(0.10), lineWidth: isActive ? 2 : 1)
                )
            } else {
                // Square 1:1 album cover top + cassette window footer (for iPad Grid & Full Shelf)
                VStack(alignment: .leading, spacing: 8) {
                    ZStack(alignment: .topTrailing) {
                        albumArtworkView(size: nil)
                            .aspectRatio(1.0, contentMode: .fit)
                        if isActive {
                            Text(activeBadge)
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.orange, in: Capsule())
                                .foregroundStyle(.black)
                                .padding(6)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(tape.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack {
                            Text(tape.artist)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.58))
                                .lineLimit(1)
                            Spacer()
                            Text("\(tape.tracks.count) \(tracksUnit)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.50))
                        }
                    }

                    // Cassette reel window bar
                    HStack {
                        Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 2).frame(width: 14, height: 14)
                        Spacer()
                        Capsule().fill(Color(hex: tape.accentHex)).frame(width: 36, height: 4)
                        Spacer()
                        Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 2).frame(width: 14, height: 14)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.40), in: RoundedRectangle(cornerRadius: 6))
                }
                .padding(10)
                .background(Color(red: 0.11, green: 0.12, blue: 0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isActive ? Color.orange : Color.white.opacity(0.10), lineWidth: isActive ? 2 : 1)
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shelf.card.\(tape.id)")
    }

    @ViewBuilder
    private func albumArtworkView(size: CGFloat?) -> some View {
        if let cg = coverImage {
            Image(decorative: cg, scale: 1.0)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: tape.accentHex))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: "recordingtape")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.75))
                )
        }
    }
}

struct TapeShelfSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController

    @State private var searchText = ""
    @State private var viewMode = 0 // 0 = Carousel, 1 = Grid, 2 = List
    @State private var showFileImporter = false
    @State private var showAppleMusicBrowser = false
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
            tape.artist.lowercased().contains(q) ||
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
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(controller.tr("shelf.probing"))
                                .font(.caption)
                        }
                    }
                }
                if viewMode == 0 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(filteredTapes) { tape in
                                    AlbumCassetteCard(
                                        tape: tape,
                                        coverImage: controller.coverImage(for: tape),
                                        isActive: controller.activeTape?.id == tape.id,
                                        compact: false,
                                        activeBadge: controller.tr("shelf.current"),
                                        tracksUnit: controller.tr("shelf.tracks_unit")
                                    ) {
                                        controller.selectTape(tape)
                                        dismiss()
                                    }
                                    .frame(width: 185)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                } else if viewMode == 1 {
                    Section {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(filteredTapes) { tape in
                                AlbumCassetteCard(
                                    tape: tape,
                                    coverImage: controller.coverImage(for: tape),
                                    isActive: controller.activeTape?.id == tape.id,
                                    compact: false,
                                    activeBadge: controller.tr("shelf.current"),
                                    tracksUnit: controller.tr("shelf.tracks_unit")
                                ) {
                                    controller.selectTape(tape)
                                    dismiss()
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                Section(controller.tr("shelf.title")) {
                    ForEach(filteredTapes) { tape in
                        Button {
                            controller.selectTape(tape)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                if let cg = controller.coverImage(for: tape) {
                                    Image(decorative: cg, scale: 1.0)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                } else {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color(hex: tape.accentHex))
                                        .frame(width: 48, height: 48)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(tape.title)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        if controller.activeTape?.id == tape.id {
                                            Text(controller.tr("shelf.current"))
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.orange.opacity(0.22), in: Capsule())
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    HStack(spacing: 8) {
                                        Text("\(tape.tracks.count) \(controller.tr("shelf.tracks_unit")) · \(formatTime(tape.totalDuration))")
                                        if let resume = tape.resume {
                                            Text("\(controller.tr("shelf.resume")) #\(resume.trackIndex + 1) \(formatTime(resume.offsetSeconds))")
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
                                    Label(controller.tr("btn.remove"), systemImage: "trash")
                                }
                                Button {
                                    renamingTape = tape
                                    renameText = tape.title
                                } label: {
                                    Label(controller.tr("btn.rename"), systemImage: "pencil")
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
                        Text(controller.tr("shelf.grid")).tag(1)
                        Text(controller.tr("shelf.list")).tag(2)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showAppleMusicBrowser = true
                    } label: {
                        Image(systemName: "music.note")
                    }
                    .accessibilityLabel("Apple Music")
                    .accessibilityIdentifier("shelf.btn.applemusic")

                    Button {
                        importError = nil
                        showFileImporter = true
                    } label: {
                        Label(controller.tr("btn.import"), systemImage: "plus")
                    }
                    .accessibilityIdentifier("shelf.btn.import")
                }
            }
            .sheet(isPresented: $showAppleMusicBrowser) {
                AppleMusicBrowserSheet(controller: controller)
                    .preferredColorScheme(.dark)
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
                    importError = error.localizedDescription
                }
            }
            .sheet(isPresented: $showImportPreview) {
                ImportPreviewSheet(controller: controller, candidates: pendingCandidates) { title, ordered in
                    showImportPreview = false
                    isProbingFiles = true
                    Task {
                        do {
                            let created = try await controller.commitImportAsync(title: title, orderedCandidates: ordered)
                            isProbingFiles = false
                            controller.selectTape(created)
                            dismiss()
                        } catch {
                            isProbingFiles = false
                            importError = error.localizedDescription
                        }
                    }
                }
            }
            .alert(controller.tr("shelf.rename_title"), isPresented: Binding(
                get: { renamingTape != nil },
                set: { if !$0 { renamingTape = nil } }
            )) {
                TextField(controller.tr("shelf.rename_placeholder"), text: $renameText)
                Button(controller.tr("btn.cancel"), role: .cancel) { renamingTape = nil }
                Button(controller.tr("btn.save")) {
                    if let target = renamingTape {
                        controller.renameTape(id: target.id, newTitle: renameText)
                    }
                    renamingTape = nil
                }
            }
            .confirmationDialog(
                controller.tr("shelf.delete_title"),
                isPresented: Binding(
                    get: { deletingTape != nil },
                    set: { if !$0 { deletingTape = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(controller.tr("shelf.delete_confirm"), role: .destructive) {
                    if let target = deletingTape {
                        controller.deleteTape(id: target.id)
                    }
                    deletingTape = nil
                }
                Button(controller.tr("btn.cancel"), role: .cancel) { deletingTape = nil }
            } message: {
                Text(controller.tr("shelf.delete_msg"))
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
    @ObservedObject var controller: PlayerController
    @State var candidates: [ImportCandidate]
    @State private var albumTitle: String
    let onCommit: (String, [ImportCandidate]) -> Void

    init(controller: PlayerController, candidates: [ImportCandidate], onCommit: @escaping (String, [ImportCandidate]) -> Void) {
        self.controller = controller
        self._candidates = State(initialValue: candidates)
        let defaultName = candidates.first?.sourceURL.deletingLastPathComponent().lastPathComponent ?? "New Album Tape"
        self._albumTitle = State(initialValue: defaultName.isEmpty ? "New Album Tape" : defaultName)
        self.onCommit = onCommit
    }

    private var validCount: Int { candidates.filter(\.isValid).count }
    private var invalidCount: Int { candidates.count - validCount }

    var body: some View {
        NavigationStack {
            List {
                Section(controller.tr("import.label_section")) {
                    TextField(controller.tr("import.label_placeholder"), text: $albumTitle)
                }
                if invalidCount > 0 {
                    Section {
                        Text("\(invalidCount) invalid / \(validCount) valid")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Section(controller.tr("import.order_section")) {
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
            .navigationTitle(controller.tr("import.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(controller.tr("btn.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(controller.tr("import.create")) {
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
                    ForEach(TapeSide.allCases, id: \.self) { side in
                        let indices = tape.trackIndices(for: side)
                        if !indices.isEmpty {
                            let sideDur = tape.totalDuration(for: side)
                            Section("\(side.label) · \(tape.lengthSpec) · \(String(format: "%02d:%02d", Int(sideDur) / 60, Int(sideDur) % 60))") {
                                ForEach(indices, id: \.self) { index in
                                    let track = tape.tracks[index]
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
                                    .accessibilityIdentifier("tracks.row.\(index)")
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
                    .accessibilityLabel(controller.tr("btn.prev_track"))

                    Button {
                        controller.nextTrack()
                    } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .disabled(!controller.canNextTrack)
                    .accessibilityLabel(controller.tr("btn.next_track"))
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
                        .accessibilityIdentifier("settings.toggle.hiss")
                    Toggle(controller.tr("settings.tape_dsp"), isOn: $controller.tapeDSPEnabled)
                        .accessibilityIdentifier("settings.toggle.dsp")
                    Toggle(controller.tr("settings.haptics"), isOn: $controller.hapticsEnabled)
                    Toggle(controller.tr("settings.aniso"), isOn: $controller.anisotropicShading)
                    Toggle(controller.tr("settings.skip_anim"), isOn: $controller.skipLongAnimations)
                }

                Section(controller.tr("settings.form_factor")) {
                    Toggle(controller.tr("settings.foldable"), isOn: $controller.foldableSimulatorEnabled)
                        .accessibilityIdentifier("settings.toggle.foldable")
                    Toggle(controller.tr("settings.auto_play_close"), isOn: $controller.autoPlayOnClose)
                }

                if !controller.motion.sensorAvailable && controller.dynamicReflectionEnabled {
                    Section(controller.tr("settings.sim_tilt")) {
                        VStack(alignment: .leading) {
                            Text("\(controller.tr("settings.sim_roll"))：\(Int(manualRoll))°").font(.caption)
                            Slider(value: $manualRoll, in: -22...22)
                                .onChange(of: manualRoll) { _, _ in
                                    controller.motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                                }
                            Text("\(controller.tr("settings.sim_pitch"))：\(Int(manualPitch))°").font(.caption)
                            Slider(value: $manualPitch, in: -22...22)
                                .onChange(of: manualPitch) { _, _ in
                                    controller.motion.setManualTilt(pitchDegrees: Float(manualPitch), rollDegrees: Float(manualRoll))
                                }
                        }
                    }
                }

                Section {
                    DisclosureGroup(controller.tr("settings.engineering")) {
                        Toggle(controller.tr("settings.mock_am"), isOn: $controller.includeMockAppleMusic)
                            .accessibilityIdentifier("settings.toggle.mockam")
                        NavigationLink(controller.tr("settings.material_study")) {
                            MaterialStudyScreen()
                                .navigationTitle(controller.tr("settings.material_study"))
                        }
                        NavigationLink(controller.tr("settings.audio_probe")) {
                            ProbeScreen()
                                .navigationTitle(controller.tr("settings.audio_probe"))
                        }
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
