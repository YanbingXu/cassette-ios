import AVFoundation
import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// P03: Dedicated coordinator extracted from `PlayerController` handling library root resolution,
/// off-main-thread multi-format audio probing, atomic album import, 1:1 custom cover cropping,
/// and embedded ID3/MP4 artwork extraction.
enum LibraryCoordinator {
    static func resolveLibraryRootURL() -> URL {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-CASSETTE_TEST_LIBRARY") {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("CassetteUITestLibrary", isDirectory: true)
            try? FileManager.default.removeItem(at: root)
            return root
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("CassetteLibrary", isDirectory: true)
    }

    static func inspectImportURLsAsync(_ urls: [URL]) async -> [ImportCandidate] {
        await Task.detached(priority: .userInitiated) {
            urls.map { url in
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let result = TapeAudioEngine.inspectAudioFile(at: url)
                let name = url.deletingPathExtension().lastPathComponent
                return ImportCandidate(
                    sourceURL: url,
                    displayTitle: name.isEmpty ? url.lastPathComponent : name,
                    duration: result.duration,
                    failureReason: result.error
                )
            }
        }.value
    }

    static func commitImportAsync(
        store: LibraryStore,
        title: String,
        orderedCandidates: [ImportCandidate],
        accentHex: String
    ) async throws -> TapeRecord {
        let accessedURLs = orderedCandidates.filter { $0.isValid }.map { cand -> (URL, Bool) in
            (cand.sourceURL, cand.sourceURL.startAccessingSecurityScopedResource())
        }
        defer {
            for (u, ok) in accessedURLs where ok {
                u.stopAccessingSecurityScopedResource()
            }
        }
        return try await Task.detached(priority: .userInitiated) {
            try store.commitImport(title: title, orderedCandidates: orderedCandidates, accentHex: accentHex)
        }.value
    }

    #if canImport(UIKit)
    static func cropSquareCoverJPEG(from imageData: Data, dimension: CGFloat = 512) -> (jpeg: Data, cgImage: CGImage)? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let side = min(uiImage.size.width, uiImage.size.height)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: dimension, height: dimension))
        let square = renderer.image { _ in
            let scale = dimension / max(side, 1.0)
            let drawW = uiImage.size.width * scale
            let drawH = uiImage.size.height * scale
            uiImage.draw(in: CGRect(x: (dimension - drawW) * 0.5, y: (dimension - drawH) * 0.5, width: drawW, height: drawH))
        }
        guard let jpeg = square.jpegData(compressionQuality: 0.88), let cg = square.cgImage else { return nil }
        return (jpeg, cg)
    }
    #endif

    static func extractEmbeddedArtwork(from url: URL) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in items where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue) {
                #if canImport(UIKit)
                if let cg = UIImage(data: data)?.cgImage { return cg }
                #endif
            }
        }
        return nil
    }
}
