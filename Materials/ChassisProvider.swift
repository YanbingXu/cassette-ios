import Foundation
import simd

/// O02: Unified chassis geometry provider abstraction shared by parametric & USDZ chassis models.
/// Both providers share the exact same `DeckMechanics`, `DeckProjection` hit-testing, dynamic
/// album-cover label texture, and VoiceOver accessibility layer.
protocol ChassisProvider: Sendable {
    var providerID: String { get }
    var displayName: String { get }
    var isUsingFallback: Bool { get }
    var fallbackReason: String? { get }
    func buildScene(layout: MaterialScene.KeyLayout) -> MaterialScene
}

/// Production default parametric chassis generator (T-01 / B-02 / C-03).
struct ParametricChassisProvider: ChassisProvider {
    let providerID = "parametric-v1"
    let displayName = "Parametric Studio Chassis"
    let isUsingFallback = false
    let fallbackReason: String? = nil

    func buildScene(layout: MaterialScene.KeyLayout) -> MaterialScene {
        MaterialScene(layout: layout)
    }
}

/// USDZ-backed chassis provider with strict O01 node/budget validation and guaranteed graceful
/// fallback to `ParametricChassisProvider` if the external USDZ is absent or fails validation.
struct USDZChassisProvider: ChassisProvider {
    let providerID: String
    let displayName: String
    let assetURL: URL
    let validatedChassis: USDZChassisLoader.ValidatedChassis?
    let isUsingFallback: Bool
    let fallbackReason: String?

    init(providerID: String, displayName: String, assetURL: URL) {
        self.providerID = providerID
        self.displayName = displayName
        self.assetURL = assetURL
        do {
            let validated = try USDZChassisLoader.loadAndValidate(url: assetURL)
            self.validatedChassis = validated
            // P2-14: Honestly mark fallback active while parametric geometry is returned by `buildScene()`
            // until full USDZ submesh-to-Metal conversion is integrated.
            self.isUsingFallback = true
            self.fallbackReason = "USDZ mesh conversion not yet integrated; validated \(validated.totalTriangles) triangles and rendering parametric fallback."
        } catch {
            self.validatedChassis = nil
            self.isUsingFallback = true
            self.fallbackReason = error.localizedDescription
        }
    }

    func buildScene(layout: MaterialScene.KeyLayout) -> MaterialScene {
        // Guaranteed safe geometry output: never crashes or renders blank on missing/invalid USDZ.
        MaterialScene(layout: layout)
    }
}
