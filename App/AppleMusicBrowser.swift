import SwiftUI

/// S05: Formal Apple Music Album Browser sheet reachable from Tape Shelf.
/// Exercises authorization, search, album preview, tape creation, and transparent error states.
/// Real DRM playback remains honestly marked `Device-Verification Pending` on iOS Simulator.
struct AppleMusicBrowserSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: PlayerController

    @State private var query = ""
    @State private var isSearching = false
    @State private var albums: [CatalogAlbumItem] = []
    @State private var errorMessage: String?
    @State private var useMockCatalog: Bool

    init(controller: PlayerController) {
        self.controller = controller
        self._useMockCatalog = State(initialValue: controller.includeMockAppleMusic)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField(controller.tr("am.search_placeholder"), text: $query)
                            .submitLabel(.search)
                            .onSubmit { runSearch() }
                            .accessibilityIdentifier("am.searchField")
                        if isSearching {
                            ProgressView()
                        } else {
                            Button(controller.tr("am.search_btn")) { runSearch() }
                                .font(.caption.bold())
                                .buttonStyle(.borderedProminent)
                                .tint(.pink)
                                .accessibilityIdentifier("am.searchButton")
                        }
                    }
                    Toggle(controller.tr("am.use_mock"), isOn: $useMockCatalog)
                        .font(.caption)
                        .accessibilityIdentifier("am.mockToggle")
                        .onChange(of: useMockCatalog) { _, enabled in
                            if enabled { runSearch() }
                        }
                } footer: {
                    Text(controller.tr("am.simulator_note"))
                        .font(.caption2)
                }

                if let errorMessage {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if !albums.isEmpty {
                    Section(controller.tr("am.results")) {
                        ForEach(albums) { album in
                            Button {
                                let tape = album.toTapeRecord()
                                controller.selectTape(tape)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.pink.opacity(0.24))
                                        .frame(width: 44, height: 44)
                                        .overlay(Image(systemName: "music.note.list").foregroundStyle(.pink))
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(album.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if album.isMock {
                                                Text("MOCK")
                                                    .font(.system(size: 8, weight: .bold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 2)
                                                    .background(Color.pink.opacity(0.25), in: Capsule())
                                                    .foregroundStyle(.pink)
                                            }
                                        }
                                        Text("\(album.artist) · \(album.tracks.count) \(controller.tr("shelf.tracks_unit"))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.circle")
                                        .foregroundStyle(.pink)
                                }
                            }
                            .accessibilityIdentifier("am.album.\(album.id)")
                        }
                    }
                }
            }
            .navigationTitle("Apple Music")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(controller.tr("btn.close")) { dismiss() }
                }
            }
            .onAppear {
                if useMockCatalog && albums.isEmpty {
                    runSearch()
                }
            }
        }
    }

    private func runSearch() {
        isSearching = true
        errorMessage = nil
        let client: any MusicCatalogClient = useMockCatalog ? controller.mockCatalogClient : LiveMusicCatalogClient()
        let q = query
        Task {
            do {
                let res = try await client.searchAlbums(query: q)
                isSearching = false
                albums = res
                if res.isEmpty {
                    errorMessage = controller.tr("am.empty")
                }
            } catch {
                isSearching = false
                albums = []
                errorMessage = error.localizedDescription
            }
        }
    }
}
