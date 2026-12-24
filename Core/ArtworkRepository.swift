import CoreGraphics
import Foundation

/// S07 / P1-D: Bounded-memory artwork cache distinguishing `.builtIn`, `.fallback`, and `.embedded`
/// artwork with explicit content revisions so 3D cassette label textures NEVER suffer cache-key collisions.
@MainActor
final class ArtworkRepository {
    enum SourceKind: Int, Equatable {
        case none = 0
        case fallback = 1
        case builtIn = 2
        case embedded = 3
    }

    struct Entry {
        let image: CGImage
        let kind: SourceKind
        let revision: Int
    }

    private let maxEntries: Int
    private var entries: [String: Entry] = [:]
    private var lruOrder: [String] = []
    private var nextRevision: Int = 1

    init(maxEntries: Int = 32) {
        self.maxEntries = maxEntries
    }

    func resolveImmediate(for tape: TapeRecord) -> Entry? {
        if let cached = entries[tape.id] {
            touchLRU(tape.id)
            return cached
        }
        if let style = tape.builtInCoverStyle,
           let img = ArtworkGenerator.builtInCover(
               style: style,
               title: tape.title,
               artist: tape.artist.isEmpty ? "TAPE LAB" : tape.artist,
               accentHex: tape.accentHex
           ) {
            return store(tapeID: tape.id, image: img, kind: .builtIn)
        }
        if let img = ArtworkGenerator.fallbackCover(
            tapeID: tape.id,
            title: tape.title,
            artist: tape.artist.isEmpty ? "LOCAL TAPE" : tape.artist,
            accentHex: tape.accentHex
        ) {
            return store(tapeID: tape.id, image: img, kind: .fallback)
        }
        return nil
    }

    func storeEmbedded(tapeID: String, image: CGImage) -> Entry {
        store(tapeID: tapeID, image: image, kind: .embedded)
    }

    func hasEmbedded(tapeID: String) -> Bool {
        entries[tapeID]?.kind == .embedded
    }

    func remove(tapeID: String) {
        entries.removeValue(forKey: tapeID)
        lruOrder.removeAll { $0 == tapeID }
    }

    private func store(tapeID: String, image: CGImage, kind: SourceKind) -> Entry {
        nextRevision &+= 1
        let entry = Entry(image: image, kind: kind, revision: nextRevision)
        entries[tapeID] = entry
        touchLRU(tapeID)
        while lruOrder.count > maxEntries, let oldest = lruOrder.first {
            lruOrder.removeFirst()
            entries.removeValue(forKey: oldest)
        }
        return entry
    }

    private func touchLRU(_ id: String) {
        lruOrder.removeAll { $0 == id }
        lruOrder.append(id)
    }
}
