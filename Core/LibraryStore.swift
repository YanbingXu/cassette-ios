import Foundation

struct TrackRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    let fileName: String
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
    var artist: String
    let isBuiltInDemo: Bool
    var sourceType: PlaybackSourceType
    var tracks: [TrackRecord]
    var resume: ResumePoint?
    var accentHex: String
    var artworkVersion: Int
    var builtInCoverStyle: String?
    var shellStyle: String
    let createdAt: Date

    var totalDuration: Double {
        tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    }

    init(
        id: String,
        title: String,
        artist: String = "Original Session",
        isBuiltInDemo: Bool,
        sourceType: PlaybackSourceType = .local,
        tracks: [TrackRecord],
        resume: ResumePoint?,
        accentHex: String,
        artworkVersion: Int = 1,
        builtInCoverStyle: String? = nil,
        shellStyle: String = "classic",
        createdAt: Date
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.isBuiltInDemo = isBuiltInDemo
        self.sourceType = sourceType
        self.tracks = tracks
        self.resume = resume
        self.accentHex = accentHex
        self.artworkVersion = artworkVersion
        self.builtInCoverStyle = builtInCoverStyle
        self.shellStyle = shellStyle
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? "Original Session"
        isBuiltInDemo = try c.decode(Bool.self, forKey: .isBuiltInDemo)
        sourceType = try c.decodeIfPresent(PlaybackSourceType.self, forKey: .sourceType) ?? .local
        tracks = try c.decode([TrackRecord].self, forKey: .tracks)
        resume = try c.decodeIfPresent(ResumePoint.self, forKey: .resume)
        accentHex = try c.decode(String.self, forKey: .accentHex)
        artworkVersion = try c.decodeIfPresent(Int.self, forKey: .artworkVersion) ?? 1
        builtInCoverStyle = try c.decodeIfPresent(String.self, forKey: .builtInCoverStyle)
        shellStyle = try c.decodeIfPresent(String.self, forKey: .shellStyle) ?? "classic"
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }
}

struct LibraryIndex: Codable, Equatable, Sendable {
    var version: Int = 3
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

/// Write-ahead journal entry for crash-safe import & delete recovery (P0-03).
private struct StoreJournal: Codable {
    enum Operation: String, Codable { case importing, deleting }
    let operation: Operation
    let tapeID: String
    let stagingDirName: String
}

/// Crash-safe transactional cassette library store (B01 & P0-03 hardened):
/// - Uses a dedicated `journal.json` + `Quarantine/` (separate from `Staging/`).
/// - On relaunch after crash during delete:
///   - If `index.json` STILL references `tapeID`, restores `Quarantine/<id>` back to `Tapes/<id>` (NEVER loses live audio!).
///   - If `index.json` NO LONGER references `tapeID`, finishes deleting `Quarantine/<id>`.
/// - On relaunch after crash during import:
///   - If `index.json` does NOT reference `tapeID`, cleans up orphaned `Tapes/<id>` or `Staging/<id>`.
/// - Corrupted `index.json` is backed up and throws `.corruptedIndex` (never overwritten with empty library).
final class LibraryStore: @unchecked Sendable {
    let rootURL: URL
    let tapesRootURL: URL
    let stagingRootURL: URL
    let quarantineRootURL: URL
    let indexURL: URL
    let journalURL: URL

    private let fm = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    var testFaultBeforeIndexWrite: (() throws -> Void)?

    private(set) var index: LibraryIndex

    static let demoTapeID = "demo-tape-builtin"

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        self.tapesRootURL = rootURL.appendingPathComponent("Tapes", isDirectory: true)
        self.stagingRootURL = rootURL.appendingPathComponent("Staging", isDirectory: true)
        self.quarantineRootURL = rootURL.appendingPathComponent("Quarantine", isDirectory: true)
        self.indexURL = rootURL.appendingPathComponent("index.json")
        self.journalURL = rootURL.appendingPathComponent("journal.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try fm.createDirectory(at: tapesRootURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: stagingRootURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: quarantineRootURL, withIntermediateDirectories: true)

        if fm.fileExists(atPath: indexURL.path) {
            let data = try Data(contentsOf: indexURL)
            do {
                var loaded = try decoder.decode(LibraryIndex.self, from: data)
                if loaded.version < 3 { loaded.version = 3 }
                self.index = loaded
            } catch {
                let backup = rootURL.appendingPathComponent("index.corrupted.\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: indexURL, to: backup)
                throw StoreError.corruptedIndex(backupPath: backup.path)
            }
        } else {
            let initial = LibraryIndex(version: 3, activeTapeID: nil, tapes: [])
            self.index = initial
            try writeIndexAtomically(initial)
        }

        // P0-03: Replay journal BEFORE cleaning staging so crashed deletes restore live audio copies!
        recoverJournalIfNeeded()
        cleanUncommittedStaging()
    }

    private func recoverJournalIfNeeded() {
        guard fm.fileExists(atPath: journalURL.path),
              let data = try? Data(contentsOf: journalURL),
              let journal = try? decoder.decode(StoreJournal.self, from: data) else {
            return
        }
        let referenced = index.tapes.contains { $0.id == journal.tapeID }
        let finalDir = tapesRootURL.appendingPathComponent(journal.tapeID, isDirectory: true)

        switch journal.operation {
        case .deleting:
            let qDir = quarantineRootURL.appendingPathComponent(journal.stagingDirName, isDirectory: true)
            if referenced {
                // Index still references this tape -> crash happened BEFORE index commit -> RESTORE!
                if fm.fileExists(atPath: qDir.path) && !fm.fileExists(atPath: finalDir.path) {
                    try? fm.moveItem(at: qDir, to: finalDir)
                }
            } else {
                // Index already removed this tape -> finish cleanup
                try? fm.removeItem(at: qDir)
            }
        case .importing:
            if !referenced {
                // Index never committed this import -> remove orphaned finalDir if moved
                try? fm.removeItem(at: finalDir)
            }
            let sDir = stagingRootURL.appendingPathComponent(journal.stagingDirName, isDirectory: true)
            try? fm.removeItem(at: sDir)
        }
        try? fm.removeItem(at: journalURL)
    }

    func cleanUncommittedStaging() {
        guard let items = try? fm.contentsOfDirectory(at: stagingRootURL, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fm.removeItem(at: item)
        }
    }

    func ensureBuiltInTapes(_ builtIns: [TapeRecord]) throws {
        var candidate = index
        var changed = false
        for (insertIdx, builtIn) in builtIns.enumerated() {
            if let existing = candidate.tapes.firstIndex(where: { $0.id == builtIn.id }) {
                if candidate.tapes[existing].tracks != builtIn.tracks ||
                    candidate.tapes[existing].builtInCoverStyle != builtIn.builtInCoverStyle ||
                    candidate.tapes[existing].artist != builtIn.artist {
                    let oldResume = candidate.tapes[existing].resume
                    var updated = builtIn
                    updated.resume = oldResume
                    candidate.tapes[existing] = updated
                    changed = true
                }
            } else {
                let targetIdx = min(insertIdx, candidate.tapes.count)
                candidate.tapes.insert(builtIn, at: targetIdx)
                changed = true
            }
        }
        if changed {
            try commitCandidate(candidate)
        }
    }

    func ensureBuiltInDemoTape(tracks: [TrackRecord]) throws {
        let demo = TapeRecord(
            id: Self.demoTapeID,
            title: "深夜电车 · Night Train",
            artist: "T-01 Original Session",
            isBuiltInDemo: true,
            sourceType: .local,
            tracks: tracks,
            resume: nil,
            accentHex: "#E85D2A",
            builtInCoverStyle: "night-train",
            createdAt: Date()
        )
        try ensureBuiltInTapes([demo])
    }

    func trackURL(tapeID: String, track: TrackRecord) -> URL {
        tapesRootURL
            .appendingPathComponent(tapeID, isDirectory: true)
            .appendingPathComponent(track.fileName)
    }

    /// Performs staging copy off-main-thread safely and commits index with write-ahead journal.
    func commitImport(title: String, artist: String = "本地专辑", orderedCandidates: [ImportCandidate], accentHex: String = "#D95D2B") throws -> TapeRecord {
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

            try writeJournal(StoreJournal(operation: .importing, tapeID: tapeID, stagingDirName: tapeID))
            try fm.moveItem(at: stagingDir, to: finalDir)
            movedToFinal = true

            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let record = TapeRecord(
                id: tapeID,
                title: trimmedTitle.isEmpty ? "未命名磁带" : trimmedTitle,
                artist: artist,
                isBuiltInDemo: false,
                sourceType: .local,
                tracks: trackRecords,
                resume: nil,
                accentHex: accentHex,
                createdAt: Date()
            )
            var candidate = index
            candidate.tapes.append(record)
            try commitCandidate(candidate)
            clearJournal()
            return record
        } catch {
            if movedToFinal {
                try? fm.removeItem(at: finalDir)
            } else {
                try? fm.removeItem(at: stagingDir)
            }
            clearJournal()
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

    /// P0-03 Crash-Safe Delete: writes journal -> moves to `Quarantine/` (NOT `Staging/`) -> commits index -> deletes quarantine.
    func deleteTape(id: String) throws {
        var candidate = index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        guard !candidate.tapes[idx].isBuiltInDemo else { throw StoreError.cannotDeleteBuiltIn }

        let targetDir = tapesRootURL.appendingPathComponent(id, isDirectory: true).standardizedFileURL
        let parent = tapesRootURL.standardizedFileURL
        guard targetDir.deletingLastPathComponent() == parent, targetDir != parent else {
            throw StoreError.unsafeDeletePath
        }

        let qName = "del-\(id)"
        let quarantine = quarantineRootURL.appendingPathComponent(qName, isDirectory: true)
        var quarantined = false
        try writeJournal(StoreJournal(operation: .deleting, tapeID: id, stagingDirName: qName))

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
            clearJournal()
        } catch {
            if quarantined {
                try? fm.moveItem(at: quarantine, to: targetDir)
            }
            clearJournal()
            throw error
        }
    }

    private func writeJournal(_ entry: StoreJournal) throws {
        let data = try encoder.encode(entry)
        try data.write(to: journalURL, options: .atomic)
    }

    private func clearJournal() {
        try? fm.removeItem(at: journalURL)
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
