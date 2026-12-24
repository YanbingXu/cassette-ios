import PhotosUI
import SwiftUI

/// V06 / G03: Custom Cassette Appearance, Photo Cover Picker & Zero-Duplication Mixtape Studio.
struct CassetteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController

    @State private var mode = 0 // 0 = Customize Current Tape, 1 = Create Mixtape
    @State private var editTitle = ""
    @State private var editArtist = ""
    @State private var editShell: CassetteShellStyle = .classicBrown
    @State private var editLengthSpec: TapeLengthSpec = .c60
    @State private var editAccent = "#D95D2B"
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoStatusMessage: String?

    // Mixtape builder state
    @State private var mixTitle = "Late Night Mix Vol. 1"
    @State private var mixArtist = "CUSTOM MIXTAPE"
    @State private var mixShell: CassetteShellStyle = .studioOrange
    @State private var mixLengthSpec: TapeLengthSpec = .c60
    @State private var mixAccent = "#D95D2B"
    @State private var selectedTrackKeys: Set<String> = []
    @State private var selectedTrackSides: [String: TapeSide] = [:]
    @State private var errorMessage: String?

    private let accentChoices = ["#D95D2B", "#2F6690", "#C89B3C", "#5B8A5A", "#B84A62", "#6C5CE7"]

    private var localTrackPool: [(key: String, tape: TapeRecord, track: TrackRecord)] {
        controller.tapes
            .filter { $0.sourceType == .local }
            .flatMap { tape in
                tape.tracks.map { tr in
                    (key: "\(tape.id)::\(tr.id)", tape: tape, track: tr)
                }
            }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    Text(controller.tr("editor.tab.shell")).tag(0)
                    Text(controller.tr("editor.tab.mixtape")).tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                if mode == 0 {
                    customizeForm
                } else {
                    mixtapeForm
                }
            }
            .navigationTitle(controller.tr("editor.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(controller.tr("btn.close")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if mode == 0 {
                        Button(controller.tr("btn.save")) { saveCustomization() }
                            .disabled(controller.activeTape == nil || controller.activeTape?.sourceType != .local)
                    } else {
                        Button(controller.tr("editor.create_mix")) { createMixtape() }
                            .disabled(selectedTrackKeys.isEmpty)
                    }
                }
            }
            .onAppear { loadCurrentTapeFields() }
        }
    }

    private var customizeForm: some View {
        Form {
            if let errorMessage {
                Section { Text(errorMessage).font(.caption).foregroundStyle(.red) }
            }
            Section(controller.tr("editor.shell_section")) {
                ForEach(CassetteShellStyle.allCases, id: \.self) { style in
                    Button {
                        editShell = style
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(
                                    red: Double(min(1, style.shellRGB.x * 1.6 + 0.08)),
                                    green: Double(min(1, style.shellRGB.y * 1.6 + 0.08)),
                                    blue: Double(min(1, style.shellRGB.z * 1.6 + 0.08))
                                ))
                                .frame(width: 28, height: 20)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.25), lineWidth: 1))
                            Text(controller.language == .en ? style.displayNameEN : style.displayNameZH)
                                .foregroundStyle(.primary)
                            Spacer()
                            if editShell == style {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }

            Section(controller.tr("editor.label_section")) {
                TextField(controller.tr("import.label_placeholder"), text: $editTitle)
                TextField("Artist / Subtitle", text: $editArtist)
                Picker(controller.language == .en ? "Tape Length" : "磁带规格", selection: $editLengthSpec) {
                    ForEach(TapeLengthSpec.allCases, id: \.self) { spec in
                        Text(spec.labelBadge).tag(spec)
                    }
                }
                accentPicker(selection: $editAccent)
                if let tape = controller.activeTape, tape.sourceType == .local {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        HStack {
                            Label(
                                controller.language == .en ? "Choose Cover Photo" : "从相册选择自定义封面",
                                systemImage: "photo.on.rectangle.angled"
                            )
                            Spacer()
                            if let cg = controller.activeCoverImage {
                                Image(decorative: cg, scale: 1.0)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 32, height: 32)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                    .accessibilityIdentifier("editor.btn.pickphoto")
                    .onChange(of: selectedPhotoItem) { _, newItem in
                        guard let newItem, let tapeID = controller.activeTape?.id else { return }
                        Task {
                            if let data = try? await newItem.loadTransferable(type: Data.self) {
                                do {
                                    try controller.saveCustomCover(tapeID: tapeID, imageData: data)
                                    photoStatusMessage = controller.language == .en ? "Cover updated!" : "封面已贴合到 3D 磁带"
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        }
                    }
                    if let photoStatusMessage {
                        Text(photoStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
        }
    }

    private var mixtapeForm: some View {
        Form {
            if let errorMessage {
                Section { Text(errorMessage).font(.caption).foregroundStyle(.red) }
            }
            Section(controller.tr("editor.mix_meta")) {
                TextField("Mixtape Title", text: $mixTitle)
                TextField("Curator / Subtitle", text: $mixArtist)
                Picker(controller.tr("editor.shell_section"), selection: $mixShell) {
                    ForEach(CassetteShellStyle.allCases, id: \.self) { style in
                        Text(controller.language == .en ? style.displayNameEN : style.displayNameZH).tag(style)
                    }
                }
                Picker(controller.language == .en ? "Tape Length" : "磁带规格", selection: $mixLengthSpec) {
                    ForEach(TapeLengthSpec.allCases, id: \.self) { spec in
                        Text(spec.labelBadge).tag(spec)
                    }
                }
                accentPicker(selection: $mixAccent)
            }

            Section("\(controller.tr("editor.pick_tracks")) (\(selectedTrackKeys.count))") {
                ForEach(localTrackPool, id: \.key) { item in
                    let isSelected = selectedTrackKeys.contains(item.key)
                    let assignedSide = selectedTrackSides[item.key] ?? .sideA
                    HStack {
                        Button {
                            if isSelected {
                                selectedTrackKeys.remove(item.key)
                            } else {
                                selectedTrackKeys.insert(item.key)
                                if selectedTrackSides[item.key] == nil {
                                    selectedTrackSides[item.key] = (selectedTrackKeys.count % 2 == 0) ? .sideB : .sideA
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? .orange : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.track.title)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(item.tape.title)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        if isSelected {
                            Button {
                                selectedTrackSides[item.key] = (assignedSide == .sideA) ? .sideB : .sideA
                            } label: {
                                Text(assignedSide.label)
                                    .font(.caption2.monospaced().bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(assignedSide == .sideA ? Color.orange.opacity(0.24) : Color.cyan.opacity(0.24), in: Capsule())
                                    .foregroundStyle(assignedSide == .sideA ? .orange : .cyan)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func accentPicker(selection: Binding<String>) -> some View {
        HStack(spacing: 12) {
            ForEach(accentChoices, id: \.self) { hex in
                Circle()
                    .fill(colorFromHex(hex))
                    .frame(width: 26, height: 26)
                    .overlay(
                        Circle().stroke(selection.wrappedValue == hex ? Color.white : Color.clear, lineWidth: 2.5)
                    )
                    .onTapGesture { selection.wrappedValue = hex }
            }
        }
        .padding(.vertical, 4)
    }

    private func loadCurrentTapeFields() {
        guard let tape = controller.activeTape else { return }
        editTitle = tape.title
        editArtist = tape.artist
        editAccent = tape.accentHex
        editShell = CassetteShellStyle(rawValue: tape.shellStyle) ?? .classicBrown
        editLengthSpec = tape.tapeLengthSpec
    }

    private func saveCustomization() {
        guard let tape = controller.activeTape else { return }
        do {
            try controller.updateTapeCustomization(
                id: tape.id,
                title: editTitle,
                artist: editArtist,
                accentHex: editAccent,
                shellStyle: editShell,
                lengthSpec: editLengthSpec
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createMixtape() {
        // P1-5: Partition chosen tracks strictly into Side A followed by Side B so playback never interleaves [A, B, A]!
        let rawChosen = localTrackPool.filter { selectedTrackKeys.contains($0.key) }.map { item in
            TrackRecord(
                id: UUID().uuidString.lowercased(),
                title: item.track.title,
                fileName: item.track.fileName,
                duration: item.track.duration,
                fileExtension: item.track.fileExtension,
                catalogID: item.track.catalogID,
                sourceTapeID: item.track.sourceTapeID ?? item.tape.id,
                side: selectedTrackSides[item.key] ?? .sideA
            )
        }
        let chosen = rawChosen.filter { ($0.side ?? .sideA) == .sideA } + rawChosen.filter { $0.side == .sideB }
        do {
            let created = try controller.createMixtape(
                title: mixTitle,
                artist: mixArtist,
                accentHex: mixAccent,
                shellStyle: mixShell,
                lengthSpec: mixLengthSpec,
                tracks: chosen
            )
            controller.selectTape(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        return Color(
            red: Double((int >> 16) & 0xFF) / 255.0,
            green: Double((int >> 8) & 0xFF) / 255.0,
            blue: Double(int & 0xFF) / 255.0
        )
    }
}
