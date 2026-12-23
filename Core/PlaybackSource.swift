import Foundation

/// Identifies the audio origin of a cassette tape.
enum PlaybackSourceType: String, Codable, Equatable, Sendable {
    case local
    case appleMusic
    case mockAppleMusic

    /// Per MRD B02: auto-play on lid close, DSP, static noise, and 3D label cover recompositing
    /// are restricted to local or authorized mock assets.
    var capabilities: PlaybackCapabilities {
        switch self {
        case .local:
            return PlaybackCapabilities(
                supportsDSP: true,
                supportsStaticNoise: true,
                supportsCoverRecomposite: true,
                supportsAutoPlayOnClose: true
            )
        case .mockAppleMusic:
            return PlaybackCapabilities(
                supportsDSP: false,
                supportsStaticNoise: true,
                supportsCoverRecomposite: true,
                supportsAutoPlayOnClose: false
            )
        case .appleMusic:
            return PlaybackCapabilities(
                supportsDSP: false,
                supportsStaticNoise: false,
                supportsCoverRecomposite: false,
                supportsAutoPlayOnClose: false
            )
        }
    }
}

struct PlaybackCapabilities: Equatable, Sendable {
    let supportsDSP: Bool
    let supportsStaticNoise: Bool
    let supportsCoverRecomposite: Bool
    let supportsAutoPlayOnClose: Bool
}

enum PlaybackAuthState: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
    case noSubscription
    case offline
}

enum PlaybackFailure: Error, Equatable, LocalizedError, Sendable {
    case unauthorized(PlaybackAuthState)
    case trackUnavailable(String)
    case crossTrackFailed(trackIndex: Int, reason: String)
    case invalidPosition
    case providerUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized(let state): return "Apple Music 不可用（\(state.rawValue)）"
        case .trackUnavailable(let name): return "曲目不可播放：\(name)"
        case .crossTrackFailed(let idx, let reason): return "切入第 \(idx + 1) 曲失败：\(reason)"
        case .invalidPosition: return "无效的播放位置"
        case .providerUnavailable(let msg): return msg
        }
    }
}

struct ProviderPosition: Equatable, Sendable {
    let ticket: Deck.Ticket
    let track: Int
    let offset: Double
    let sampleRate: Double
    let hostTime: UInt64
}

/// Unified playback provider contract shared by LocalAudioProvider, MusicKitProvider, and MockMusicKitProvider.
@MainActor
protocol PlaybackProvider: AnyObject {
    var sourceType: PlaybackSourceType { get }
    var onTrackAdvanced: ((Deck.Ticket, Int) -> Void)? { get set }
    var onNaturalEnd: ((Deck.Ticket) -> Void)? { get set }
    var onCrossTrackFailure: ((Deck.Ticket, Int, String) -> Void)? { get set }

    func prepare(tape: TapeRecord, resolveLocalURL: (TrackRecord) -> URL) async throws -> [Double?]
    func start(ticket: Deck.Ticket, track: Int, at seconds: Double) async throws
    func pause()
    func halt()
    func readPosition() -> ProviderPosition?
}
