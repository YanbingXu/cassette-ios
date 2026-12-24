import Foundation
#if canImport(MusicKit)
import MusicKit
#endif

/// S05: Searchable Apple Music album model for the formal Apple Music Browser.
struct CatalogAlbumItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let accentHex: String
    let tracks: [TrackRecord]
    let isMock: Bool

    func toTapeRecord() -> TapeRecord {
        TapeRecord(
            id: (isMock ? "mock-am-" : "am-") + id,
            title: title,
            artist: artist,
            isBuiltInDemo: false,
            sourceType: isMock ? .mockAppleMusic : .appleMusic,
            tracks: tracks,
            resume: nil,
            accentHex: accentHex,
            builtInCoverStyle: isMock ? "tokyo-84" : nil,
            createdAt: Date()
        )
    }
}

protocol MusicCatalogClient: Sendable {
    func authorizationState() async -> PlaybackAuthState
    func searchAlbums(query: String) async throws -> [CatalogAlbumItem]
}

/// Production MusicKit catalog search client (compiles against iOS 18+ SDK; real catalog/DRM requires signed-in device).
struct LiveMusicCatalogClient: MusicCatalogClient {
    func authorizationState() async -> PlaybackAuthState {
        #if canImport(MusicKit) && os(iOS)
        let status = await MusicAuthorization.request()
        switch status {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
        #else
        return .notDetermined
        #endif
    }

    func searchAlbums(query: String) async throws -> [CatalogAlbumItem] {
        let auth = await authorizationState()
        guard auth == .authorized else {
            throw PlaybackFailure.unauthorized(auth)
        }
        #if canImport(MusicKit) && os(iOS)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var req = MusicCatalogSearchRequest(term: trimmed, types: [Album.self])
        req.limit = 12
        let resp = try await req.response()
        var results: [CatalogAlbumItem] = []
        for album in resp.albums {
            let detailed = try? await album.with([.tracks])
            let tracks = (detailed?.tracks ?? []).enumerated().map { idx, tr in
                TrackRecord(
                    id: "\(album.id.rawValue)-\(idx)-\(tr.id.rawValue)",
                    title: tr.title,
                    fileName: "",
                    duration: tr.duration,
                    fileExtension: "am",
                    catalogID: tr.id.rawValue
                )
            }
            guard !tracks.isEmpty else { continue }
            results.append(CatalogAlbumItem(
                id: album.id.rawValue,
                title: album.title,
                artist: album.artistName,
                accentHex: "#2F6690",
                tracks: tracks,
                isMock: false
            ))
        }
        return results
        #else
        throw PlaybackFailure.providerUnavailable("当前平台不支持 MusicKit 搜索")
        #endif
    }
}

/// Deterministic Mock catalog client for Simulator E2E verification of all auth/network/empty/partial-unavailable paths.
final class MockMusicCatalogClient: MusicCatalogClient, @unchecked Sendable {
    var simulatedAuth: PlaybackAuthState = .authorized
    var simulateNetworkError: Bool = false

    func authorizationState() async -> PlaybackAuthState {
        simulatedAuth
    }

    func searchAlbums(query: String) async throws -> [CatalogAlbumItem] {
        guard simulatedAuth == .authorized else {
            throw PlaybackFailure.unauthorized(simulatedAuth)
        }
        if simulateNetworkError {
            throw PlaybackFailure.providerUnavailable("模拟网络请求失败，请检查网络连接")
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = MockMusicKitProvider.sampleCatalogTapes().map { tape in
            CatalogAlbumItem(
                id: tape.id,
                title: tape.title,
                artist: tape.artist,
                accentHex: tape.accentHex,
                tracks: tape.tracks,
                isMock: true
            )
        }
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }
}
