import Foundation

/// P02: Lightweight playback snapshot shared between the Cassette app and CassetteWidget Extension.
struct CassetteWidgetSnapshot: Codable, Equatable, Sendable {
    let tapeTitle: String
    let artist: String
    let trackTitle: String
    let sideLabel: String
    let lengthSpec: String
    let shellStyleRaw: String
    let accentHex: String
    let isPlaying: Bool
    let progress: Double
    let updatedAt: Date

    static let placeholder = CassetteWidgetSnapshot(
        tapeTitle: "Midnight Express 1984",
        artist: "TAPE LAB · TOKYO",
        trackTitle: "01 · Night Train",
        sideLabel: "SIDE A",
        lengthSpec: "C60",
        shellStyleRaw: CassetteShellStyle.classicBrown.rawValue,
        accentHex: "#2F6690",
        isPlaying: false,
        progress: 0.32,
        updatedAt: Date()
    )
}

/// Persists `CassetteWidgetSnapshot` via UserDefaults (uses App Group suite when configured,
/// gracefully falling back to `.standard` for unsigned local & Simulator builds).
enum WidgetSnapshotStore {
    static let storageKey = "cassette.widget.snapshot.v1"
    static let appGroupID = "group.local.cassette.shared"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static func save(_ snapshot: CassetteWidgetSnapshot, to store: UserDefaults? = nil) {
        let target = store ?? defaults
        if let data = try? JSONEncoder().encode(snapshot) {
            target.set(data, forKey: storageKey)
        }
    }

    static func load(from store: UserDefaults? = nil) -> CassetteWidgetSnapshot {
        let target = store ?? defaults
        guard let data = target.data(forKey: storageKey),
              let snap = try? JSONDecoder().decode(CassetteWidgetSnapshot.self, from: data) else {
            return .placeholder
        }
        return snap
    }
}
