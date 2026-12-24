import Foundation

struct TrackRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    let fileName: String
    let duration: Double?
    let fileExtension: String
    var catalogID: String?
    /// V06 Mixtape support: references audio file in another local tape's directory without duplicating files!
    var sourceTapeID: String?
    /// P01: Explicit Side A / Side B assignment (nil falls back to balanced half split).
    var side: TapeSide?

    var effectiveDuration: Double { duration ?? 0 }

    init(
        id: String,
        title: String,
        fileName: String,
        duration: Double?,
        fileExtension: String,
        catalogID: String? = nil,
        sourceTapeID: String? = nil,
        side: TapeSide? = nil
    ) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.duration = duration
        self.fileExtension = fileExtension
        self.catalogID = catalogID
        self.sourceTapeID = sourceTapeID
        self.side = side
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
    var lengthSpec: String
    let createdAt: Date

    var totalDuration: Double {
        tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    }

    var tapeLengthSpec: TapeLengthSpec {
        TapeLengthSpec(rawValue: lengthSpec) ?? .c60
    }

    /// P01: Returns the side (`A` or `B`) for track at `index` (honors explicit assignment or splits evenly).
    func side(forTrackAt index: Int) -> TapeSide {
        guard tracks.indices.contains(index) else { return .sideA }
        if let explicit = tracks[index].side { return explicit }
        guard tracks.count > 1 else { return .sideA }
        let split = (tracks.count + 1) / 2
        return index < split ? .sideA : .sideB
    }

    func trackIndices(for side: TapeSide) -> [Int] {
        tracks.indices.filter { self.side(forTrackAt: $0) == side }
    }

    func totalDuration(for side: TapeSide) -> Double {
        trackIndices(for: side).reduce(0) { $0 + (tracks[$1].duration ?? 0) }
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
        lengthSpec: String = "C60",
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
        self.lengthSpec = lengthSpec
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
        lengthSpec = try c.decodeIfPresent(String.self, forKey: .lengthSpec) ?? "C60"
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

/// Write-ahead journal entry for crash-safe import & delete recovery (P0-03 / S02).
private struct StoreJournal: Codable {
    enum Operation: String, Codable { case importing, deleting }
    let txID: String
    let operation: Operation
    let tapeID: String
    let stagingDirName: String

    init(txID: String = UUID().uuidString.lowercased(), operation: Operation, tapeID: String, stagingDirName: String) {
        self.txID = txID
        self.operation = operation
        self.tapeID = tapeID
        self.stagingDirName = stagingDirName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        txID = try c.decodeIfPresent(String.self, forKey: .txID) ?? "legacy"
        operation = try c.decode(Operation.self, forKey: .operation)
        tapeID = try c.decode(String.self, forKey: .tapeID)
        stagingDirName = try c.decode(String.self, forKey: .stagingDirName)
    }
}

/// Crash-safe, strictly serialized transactional cassette library store (B01 / P0-03 / S02):
/// - All index read-modify-write transactions are serialized by `txLock` so concurrent background
///   imports, 5-second resume checkpoints, renames, and deletes can NEVER clobber each other!
/// - File copying during import happens in an isolated per-transaction staging directory OUTSIDE `txLock`.
/// - Uses `journal.json` (with `txID`) + `Quarantine/` (separate from `Staging/`).
/// - If journal recovery fails on disk error, `journal.json` is PRESERVED (never silently deleted) so
///   the next launch or retry can recover safely.
final class LibraryStore: @unchecked Sendable {
    let rootURL: URL
    let tapesRootURL: URL
    let stagingRootURL: URL
    let quarantineRootURL: URL
    let indexURL: URL
    let journalURL: URL

    private let txLock = NSRecursiveLock()
    private let fm = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    var testFaultBeforeIndexWrite: (() throws -> Void)?
    private(set) var lastRecoveryError: String?

    private var _index: LibraryIndex
    var index: LibraryIndex {
        txLock.lock()
        defer { txLock.unlock() }
        return _index
    }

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
                self._index = loaded
            } catch {
                let backup = rootURL.appendingPathComponent("index.corrupted.\(Int(Date().timeIntervalSince1970)).json")
                try? fm.copyItem(at: indexURL, to: backup)
                throw StoreError.corruptedIndex(backupPath: backup.path)
            }
        } else {
            let initial = LibraryIndex(version: 3, activeTapeID: nil, tapes: [])
            self._index = initial
            try writeIndexAtomically(initial)
        }

        // P0-03 / S02: Replay journal BEFORE cleaning staging; preserve journal if recovery fails!
        recoverJournalIfNeededLocked()
        cleanUncommittedStaging()
    }

    @discardableResult
    func recoverJournalIfNeeded() -> Bool {
        txLock.lock()
        defer { txLock.unlock() }
        return recoverJournalIfNeededLocked()
    }

    @discardableResult
    private func recoverJournalIfNeededLocked() -> Bool {
        guard fm.fileExists(atPath: journalURL.path) else {
            lastRecoveryError = nil
            return true
        }
        guard let data = try? Data(contentsOf: journalURL),
              let journal = try? decoder.decode(StoreJournal.self, from: data) else {
            lastRecoveryError = "journal.json unreadable"
            return false
        }
        let referenced = _index.tapes.contains { $0.id == journal.tapeID }
        let finalDir = tapesRootURL.appendingPathComponent(journal.tapeID, isDirectory: true)

        do {
            switch journal.operation {
            case .deleting:
                let qDir = quarantineRootURL.appendingPathComponent(journal.stagingDirName, isDirectory: true)
                if referenced {
                    if fm.fileExists(atPath: qDir.path) && !fm.fileExists(atPath: finalDir.path) {
                        try fm.moveItem(at: qDir, to: finalDir)
                    }
                } else if fm.fileExists(atPath: qDir.path) {
                    try fm.removeItem(at: qDir)
                }
            case .importing:
                if !referenced && fm.fileExists(atPath: finalDir.path) {
                    try fm.removeItem(at: finalDir)
                }
                let sDir = stagingRootURL.appendingPathComponent(journal.stagingDirName, isDirectory: true)
                if fm.fileExists(atPath: sDir.path) {
                    try fm.removeItem(at: sDir)
                }
            }
            try fm.removeItem(at: journalURL)
            lastRecoveryError = nil
            return true
        } catch {
            // S02: Preserve journal.json on failed recovery so next retry can still recover!
            lastRecoveryError = error.localizedDescription
            return false
        }
    }

    func cleanUncommittedStaging() {
        txLock.lock()
        defer { txLock.unlock() }
        guard let items = try? fm.contentsOfDirectory(at: stagingRootURL, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fm.removeItem(at: item)
        }
    }

    func ensureBuiltInTapes(_ builtIns: [TapeRecord]) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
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
            try commitCandidateLocked(candidate)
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
        let ownerID = track.sourceTapeID ?? tapeID
        return tapesRootURL
            .appendingPathComponent(ownerID, isDirectory: true)
            .appendingPathComponent(track.fileName)
    }

    func customCoverURL(tapeID: String) -> URL {
        tapesRootURL
            .appendingPathComponent(tapeID, isDirectory: true)
            .appendingPathComponent("custom-cover.jpg")
    }

    /// G03: Persists a user-selected custom album cover JPEG inside the tape directory and bumps artworkVersion.
    func saveCustomCover(id: String, jpegData: Data) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        let dir = tapesRootURL.appendingPathComponent(id, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try jpegData.write(to: customCoverURL(tapeID: id), options: .atomic)
        candidate.tapes[idx].artworkVersion &+= 1
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
    }

    /// V06 / P01: Updates custom cassette appearance (shell material, title, artist, accent stripe, tape length spec).
    func updateCustomization(
        id: String,
        title: String,
        artist: String,
        accentHex: String,
        shellStyle: CassetteShellStyle,
        lengthSpec: TapeLengthSpec = .c60
    ) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { candidate.tapes[idx].title = trimmedTitle }
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedArtist.isEmpty { candidate.tapes[idx].artist = trimmedArtist }
        candidate.tapes[idx].accentHex = accentHex
        candidate.tapes[idx].shellStyle = shellStyle.rawValue
        candidate.tapes[idx].lengthSpec = lengthSpec.rawValue
        candidate.tapes[idx].artworkVersion &+= 1
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
    }

    /// V06 / P01: Creates a Mixtape referencing existing local tracks WITHOUT duplicating audio files on disk!
    func createMixtape(
        title: String,
        artist: String,
        accentHex: String,
        shellStyle: CassetteShellStyle,
        lengthSpec: TapeLengthSpec = .c60,
        tracks: [TrackRecord]
    ) throws -> TapeRecord {
        guard !tracks.isEmpty else { throw StoreError.noValidTracks }
        txLock.lock()
        defer { txLock.unlock() }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = TapeRecord(
            id: "mix-\(UUID().uuidString.lowercased().prefix(8))",
            title: trimmedTitle.isEmpty ? "My Mixtape" : trimmedTitle,
            artist: artist.isEmpty ? "CUSTOM MIXTAPE" : artist,
            isBuiltInDemo: false,
            sourceType: .local,
            tracks: tracks,
            resume: nil,
            accentHex: accentHex,
            artworkVersion: 1,
            builtInCoverStyle: nil,
            shellStyle: shellStyle.rawValue,
            lengthSpec: lengthSpec.rawValue,
            createdAt: Date()
        )
        var candidate = _index
        candidate.tapes.append(record)
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
        return record
    }

    /// S02: File copying happens in an isolated staging dir OUTSIDE `txLock`;
    /// journal write, directory move, and index commit execute atomically INSIDE `txLock`!
    func commitImport(title: String, artist: String = "本地专辑", orderedCandidates: [ImportCandidate], accentHex: String = "#D95D2B") throws -> TapeRecord {
        let valid = orderedCandidates.filter { $0.isValid }
        guard !valid.isEmpty else { throw StoreError.noValidTracks }

        let txID = UUID().uuidString.lowercased()
        let tapeID = UUID().uuidString.lowercased()
        let stagingDir = stagingRootURL.appendingPathComponent("imp-\(txID)", isDirectory: true)
        let finalDir = tapesRootURL.appendingPathComponent(tapeID, isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        var trackRecords: [TrackRecord] = []
        do {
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
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }

        // Serialized commit phase under txLock
        txLock.lock()
        defer { txLock.unlock() }
        guard recoverJournalIfNeededLocked() else {
            try? fm.removeItem(at: stagingDir)
            throw StoreError.unrecoveredJournal
        }

        var movedToFinal = false
        do {
            try writeJournal(StoreJournal(txID: txID, operation: .importing, tapeID: tapeID, stagingDirName: "imp-\(txID)"))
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
            var candidate = _index
            candidate.tapes.append(record)
            try commitCandidateLocked(candidate)
            clearJournal()
            PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
            return record
        } catch {
            if movedToFinal {
                try? fm.removeItem(at: finalDir)
            } else {
                try? fm.removeItem(at: stagingDir)
            }
            clearJournal()
            PlaybackDiagnostics.shared.recordStoreTransaction(success: false)
            throw error
        }
    }

    func renameTape(id: String, newTitle: String) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        candidate.tapes[idx].title = trimmed
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
    }

    func saveResume(tapeID: String, trackIndex: Int, offsetSeconds: Double) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == tapeID }) else { return }
        guard candidate.tapes[idx].tracks.indices.contains(trackIndex), offsetSeconds.isFinite else { return }
        let trackDur = candidate.tapes[idx].tracks[trackIndex].duration
        let clamped = trackDur.map { min(max(0, offsetSeconds), $0) } ?? max(0, offsetSeconds)
        candidate.tapes[idx].resume = ResumePoint(trackIndex: trackIndex, offsetSeconds: clamped, updatedAt: Date())
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
    }

    func clearResume(tapeID: String) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == tapeID }) else { return }
        candidate.tapes[idx].resume = nil
        try commitCandidateLocked(candidate)
        PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
    }

    func setActiveTape(id: String?) throws {
        txLock.lock()
        defer { txLock.unlock() }
        var candidate = _index
        candidate.activeTapeID = id
        try commitCandidateLocked(candidate)
    }

    /// P0-03 / S02 Crash-Safe Serialized Delete: refuses to run over an unrecovered journal;
    /// writes txID journal -> moves to `Quarantine/` -> commits index -> deletes quarantine.
    func deleteTape(id: String) throws {
        txLock.lock()
        defer { txLock.unlock() }
        guard recoverJournalIfNeededLocked() else {
            throw StoreError.unrecoveredJournal
        }
        var candidate = _index
        guard let idx = candidate.tapes.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
        guard !candidate.tapes[idx].isBuiltInDemo else { throw StoreError.cannotDeleteBuiltIn }

        // P1-3: Prevent deleting a source album while any Mixtape references its audio files via sourceTapeID!
        let referencingMixtapes = candidate.tapes
            .filter { $0.id != id && $0.tracks.contains(where: { $0.sourceTapeID == id }) }
            .map(\.title)
        if !referencingMixtapes.isEmpty {
            throw StoreError.referencedByMixtape(referencingMixtapes)
        }

        let targetDir = tapesRootURL.appendingPathComponent(id, isDirectory: true).standardizedFileURL
        let parent = tapesRootURL.standardizedFileURL
        guard targetDir.deletingLastPathComponent() == parent, targetDir != parent else {
            throw StoreError.unsafeDeletePath
        }

        let txID = UUID().uuidString.lowercased()
        let qName = "del-\(id)"
        let quarantine = quarantineRootURL.appendingPathComponent(qName, isDirectory: true)
        var quarantined = false
        try writeJournal(StoreJournal(txID: txID, operation: .deleting, tapeID: id, stagingDirName: qName))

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
            try commitCandidateLocked(candidate)
            if quarantined {
                try? fm.removeItem(at: quarantine)
            }
            clearJournal()
            PlaybackDiagnostics.shared.recordStoreTransaction(success: true)
        } catch {
            var rollbackSucceeded = true
            if quarantined {
                do {
                    try fm.moveItem(at: quarantine, to: targetDir)
                } catch {
                    rollbackSucceeded = false
                }
            }
            // P1-6: Only clear journal if rollback actually succeeded; otherwise preserve journal.json for recovery!
            if rollbackSucceeded {
                clearJournal()
            }
            PlaybackDiagnostics.shared.recordStoreTransaction(success: false)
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

    private func commitCandidateLocked(_ candidate: LibraryIndex) throws {
        try testFaultBeforeIndexWrite?()
        try writeIndexAtomically(candidate)
        self._index = candidate
    }

    private func writeIndexAtomically(_ candidate: LibraryIndex) throws {
        let data = try encoder.encode(candidate)
        try data.write(to: indexURL, options: .atomic)
    }

    enum StoreError: Error, LocalizedError, Equatable {
        case noValidTracks
        case notFound
        case cannotDeleteBuiltIn
        case referencedByMixtape([String])
        case unsafeDeletePath
        case unrecoveredJournal
        case corruptedIndex(backupPath: String)

        var errorDescription: String? {
            switch self {
            case .noValidTracks: return "没有可播放的有效音频曲目"
            case .notFound: return "未找到对应磁带"
            case .cannotDeleteBuiltIn: return "内置示例带不可删除"
            case .referencedByMixtape(let names): return "无法删除：该专辑音频正被 Mixtape（\(names.joined(separator: "、"))）引用"
            case .unsafeDeletePath: return "拒绝删除应用专属目录外的路径"
            case .unrecoveredJournal: return "存在未恢复的曲库事务日志，请重试恢复后再操作"
            case .corruptedIndex(let path): return "磁带索引损坏，已保留备份至：\(path)"
            }
        }
    }
}
