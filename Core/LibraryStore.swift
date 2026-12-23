import Foundation

struct TrackRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    let fileName: String
    /// Optional to support MusicKit songs whose duration may be nil (H03).
    let duration: Double?
    let fileExtension: String
    var catalogID: String?

    var effectiveDuration: Double { duration ?? 0 }

    init(
        id: String,
        title: String,
        fileName: String,
        duration: Double?,
        fileExtension: String,
        catalogID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.duration = duration
        self.fileExtension = fileExtension
        self.catalogID = catalogID
    }
}

struct ResumePoint: Codable, Equatable, Sendable {
    let trackIndex: Int
    let offsetSeconds: Double
    let updatedAt: Date
}

struct TapeRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    let isBuiltInDemo: Bool
    var sourceType: PlaybackSourceType
    var tracks: [TrackRecord]
    var resume: ResumePoint?
    var accentHex: String
    var artworkVersion: Int
    var shellStyle: String
    let createdAt: Date

    var totalDuration: Double {
        tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    }

    init(
        id: String,
        title: String,
        isBuiltInDemo: Bool,
        sourceType: PlaybackSourceType = .local,
        tracks: [TrackRecord],
        resume: ResumePoint?,
        accentHex: String,
        artworkVersion: Int = 1,
        shellStyle: String = "classic",
        createdAt: Date
    ) {
        self.id = id
        self.title = title
        self.isBuiltInDemo = isBuiltInDemo
        self.sourceType = sourceType
        self.tracks = tracks
        self.resume = resume
        self.accentHex = accentHex
        self.artworkVersion = artworkVersion
        self.shellStyle = shellStyle
        self.createdAt = createdAt
    }

    // v0.4 index migration compatibility (missing sourceType/artworkVersion/shellStyle default cleanly)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        isBuiltInDemo = try c.decode(Bool.self, forKey: .isBuiltInDemo)
        sourceType = try c.decodeIfPresent(PlaybackSourceType.self, forKey: .sourceType) ?? .local
        tracks = try c.decode([TrackRecord].self, forKey: .tracks)
        resume = try c.decodeIfPresent(ResumePoint.self, forKey: .resume)
        accentHex = try c.decode(String.self, forKey: .accentHex)
        artworkVersion = try c.decodeIfPresent(Int.self, forKey: .artworkVersion) ?? 1
        shellStyle = try c.decodeIfPresent(String.self, forKey: .shellStyle) ?? "classic"
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }
}

struct LibraryIndex: Codable, Equatable, Sendable {
    var version: Int = 2
    var activeTapeID: String?
    var tapes: [TapeRecord]
}

struct ImportCandidate: Sendable {
    let sourceURL: URL
    let displayTitle: String
    let duration: Double?
    let failureReason: String?

    var isValid: Bool { duration != nil && (duration ?? 0) > 0 && failureReason == nil }
}

/// Transactional local cassette library store (B01 & H03 hardened):
/// - Candidate index is written & atomically committed BEFORE mutating in-memory `index`.
/// - If index commit fails after moving files, `finalDir` is rolled back cleanly.
/// - Corrupted existing `index.json` is NEVER overwritten with an empty library; it is backed up and throws `.corruptedIndex`.
/// - `deleteTape` validates path and removes sandbox copy BEFORE committing index removal.
final class LibraryStore {
    let rootURL: URL
    let tapesRootURL: URL
    let stagingRootURL: URL
    let indexURL: URL
    private let fm = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// Optional fault-injection hook for automated transaction testing.
    var testFaultBeforeIndexWrite: (() throws -> Void)?

    private(set) var index: LibraryIndex

    static let demoTapeID = "demo-tape-builtin"

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        self.tapesRootURL = rootURL.appendingPathComponent("Tapes", isDirectory: true)
        self.stagingRootURL = rootURL.appendingPathComponent("Staging", isDirectory: true)
        self.indexURL = rootURL.appendingPathComponent("index.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try fm.createDirectory(at: tapesRootURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: stagingRootURL, withIntermediateDirectories: true)

        if fm.fileExists(atPath: indexURL.path) {
            let data = try Data(contentsOf: indexURL)
            do {
                var loaded = try decoder.decode(LibraryIndex.self, from: data)
                if loaded.version < 2 {
                    loaded.version = 2
                }
                self.index = loaded
            } catch {
                // B01: Preserve corrupted index as backup and refuse to overwrite with empty library!
                let backup = rootURL.appendingPathComponent("index.corrupted.\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: indexURL, to: backup)
                throw StoreError.corruptedIndex(backupPath: backup.path)
            }
        } else {
            let initial = LibraryIndex(version: 2, activeTapeID: nil, tapes: [])
            self.index = initial
            try writeIndexAtomically(initial)
        }
        cleanUncommittedStaging()
    }

    func cleanUncommittedStaging() {
        guard let items = try? fm.contentsOfDirectory(at: stagingRootURL, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fm.removeItem(at: item)
        }
    }

    func ensureBuiltInDemoTape(tracks: [TrackRecord]) throws {
        var candidate = index
        if let idx = candidate.tapes.firstIndex(where: { $0.id == Self.demoTapeID }) {
            if candidate.tapes[idx].tracks != tracks {
                candidate.tapes[idx].tracks = tracks
                try commitCandidate(candidate)
            }
            return
        }
        let demo = TapeRecord(
            id: Self.demoTapeID,
            title: "DEMO TAPE · 示例磁带",
            isBuiltInDemo: true,
            sourceType: .local,
            tracks: tracks,
            resume: nil,
            accentHex: "#E85D2A",
            createdAt: Date()
        )
        candidate.tapes.insert(demo, at: 0)
        try commitCandidate(candidate)
    }

    func trackURL(tapeID: String, track: TrackRecord) -> URL {
        tapesRootURL
            .appendingPathComponent(tapeID, isDirectory: true)
            .appendingPathComponent(track.fileName)
    }

    func commitImport(title: String, orderedCandidates: [ImportCandidate], accentHex: String = "#D95D2B") throws -> TapeRecord {
        let valid = orderedCandidates.filter { $0.isValid }
        guard !valid.isEmpty else { throw StoreError.noValidTracks }

        let tapeID = UUID().uuidString.lowercased()
        let stagingDir = stagingRootURL.appendingPathComponent(tapeID, isDirectory: true)
        let finalDir = tapesRootURL.appendingPathComponent(tapeID, isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        var movedToFinal = false
        do {
            var trackRecords: [TrackRecord] = []
            for (idx, item) in valid.enumerated() {
                let ext = item.sourceURL.pathExtension.lowercased()
                let trackID = UUID().uuidString.lowercased()
                let safeName = String(format: "%02d-%@.%@", idx + 1, trackID.prefix(8) as CVarArg, ext.isEmpty ? "audio" : ext)
                let destURL = stagingDir.appendingPathComponent(safeName)
                try fm.copyItem(at: item.sourceURL, to: destURL)
                trackRecords.append(TrackRecord(
                    id: trackID,
                    title: item.displayTitle,
                    fileName: safeName,
                    duration: item.duration,
                    fileExtension: ext
                ))
            }

            try fm.moveItem(at: stagingDir, to: finalDir)
            movedToFinal = true

            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let record = TapeRecord(
                id: tapeID,
                title: trimmedTitle.isEmpty ? "未命名磁带" : trimmedTitle,
                isBuiltInDemo: false,
                sourceType: .local,
                tracks: trackRecords,
                resume: nil,
                accentHex: accentHex,
                createdAt: Date()
            )
            var candidate = index
            candidate.tapes.append(record)
            // Commit candidate index BEFORE publishing in-memory state
            try commitCandidate(candidate)
            return record
        } catch {
            // Full rollback: remove staging OR already-moved finalDir so zero orphan remains!
            if movedToFinal {
                try? fm.removeItem(at: finalDir)
            } else {
                try? fm.removeItem(at: stagingDir)
            }
            throw error
        }
    }

    func renameTape(id: String, newTitle: String) throws {
        var candidate = index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        candidate.tapes[idx].title = trimmed
        try commitCandidate(candidate)
    }

    func saveResume(tapeID: String, trackIndex: Int, offsetSeconds: Double) throws {
        var candidate = index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == tapeID }) else { return }
        guard candidate.tapes[idx].tracks.indices.contains(trackIndex), offsetSeconds.isFinite else { return }
        let trackDur = candidate.tapes[idx].tracks[trackIndex].duration
        let clamped = trackDur.map { min(max(0, offsetSeconds), $0) } ?? max(0, offsetSeconds)
        candidate.tapes[idx].resume = ResumePoint(trackIndex: trackIndex, offsetSeconds: clamped, updatedAt: Date())
        try commitCandidate(candidate)
    }

    func clearResume(tapeID: String) throws {
        var candidate = index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == tapeID }) else { return }
        candidate.tapes[idx].resume = nil
        try commitCandidate(candidate)
    }

    func setActiveTape(id: String?) throws {
        var candidate = index
        candidate.activeTapeID = id
        try commitCandidate(candidate)
    }

    /// B01: Strictly validates path and removes sandbox copy FIRST, then commits index atomically.
    func deleteTape(id: String) throws {
        var candidate = index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        guard !candidate.tapes[idx].isBuiltInDemo else { throw StoreError.cannotDeleteBuiltIn }

        let targetDir = tapesRootURL.appendingPathComponent(id, isDirectory: true).standardizedFileURL
        let parent = tapesRootURL.standardizedFileURL
        guard targetDir.deletingLastPathComponent() == parent, targetDir != parent else {
            throw StoreError.unsafeDeletePath
        }

        // Move target dir to temporary quarantine first so we can restore if index write fails
        let quarantine = stagingRootURL.appendingPathComponent("del-\(id)", isDirectory: true)
        var quarantined = false
        if fm.fileExists(atPath: targetDir.path) {
            try? fm.removeItem(at: quarantine)
            try fm.moveItem(at: targetDir, to: quarantine)
            quarantined = true
        }

        candidate.tapes.remove(at: idx)
        if candidate.activeTapeID == id {
            candidate.activeTapeID = nil
        }

        do {
            try commitCandidate(candidate)
            if quarantined {
                try? fm.removeItem(at: quarantine)
            }
        } catch {
            // Rollback directory if index write failed
            if quarantined {
                try? fm.moveItem(at: quarantine, to: targetDir)
            }
            throw error
        }
    }

    private func commitCandidate(_ candidate: LibraryIndex) throws {
        try testFaultBeforeIndexWrite?()
        try writeIndexAtomically(candidate)
        self.index = candidate
    }

    private func writeIndexAtomically(_ candidate: LibraryIndex) throws {
        let data = try encoder.encode(candidate)
        try data.write(to: indexURL, options: .atomic)
    }

    enum StoreError: Error, LocalizedError, Equatable {
        case noValidTracks
        case notFound
        case cannotDeleteBuiltIn
        case unsafeDeletePath
        case corruptedIndex(backupPath: String)

        var errorDescription: String? {
            switch self {
            case .noValidTracks: return "没有可播放的有效音频曲目"
            case .notFound: return "未找到对应磁带"
            case .cannotDeleteBuiltIn: return "内置示例带不可删除"
            case .unsafeDeletePath: return "拒绝删除应用专属目录外的路径"
            case .corruptedIndex(let path): return "磁带索引损坏，已保留备份至：\(path)"
            }
        }
    }
}
