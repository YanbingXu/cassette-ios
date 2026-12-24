import Foundation
import ModelIO
import simd

/// O01 USDZ Chassis Extension Specification v1.5 & Validator (Model I/O).
/// Enforces the full 6-key + door pivot + dual reel + magnetic head + label UV node contract
/// and triangle budget before any external USDZ asset can be activated.
enum USDZChassisLoader {
    static let specVersion = "1.5"
    static let requiredNodes: [String] = [
        "Chassis",
        "DoorPivot",
        "Key_REW",
        "Key_PLAY",
        "Key_PAUSE",
        "Key_STOP",
        "Key_FWD",
        "Key_EJECT",
        "Reel_Supply",
        "Reel_TakeUp",
        "Head_Assembly",
        "Cassette_Label"
    ]
    static let maxTriangleBudget: Int = 150_000

    struct ValidatedChassis: Equatable {
        let foundNodes: Set<String>
        let doorPivot: SIMD3<Float>
        let totalTriangles: Int
    }

    enum LoadError: Error, Equatable, LocalizedError {
        case fileNotFound
        case unreadableAsset
        case missingRequiredNodes([String])
        case invalidPivot
        case triangleBudgetExceeded(Int)

        var errorDescription: String? {
            switch self {
            case .fileNotFound: return "USDZ 资产文件不存在"
            case .unreadableAsset: return "无法通过 Model I/O 解析 USDZ 资产"
            case .missingRequiredNodes(let names): return "缺少必需机械节点：\(names.joined(separator: ", "))"
            case .invalidPivot: return "门铰链轴心坐标无效（包含 NaN/Inf）"
            case .triangleBudgetExceeded(let count): return "网格三角形数超出预算（\(count) > \(maxTriangleBudget)）"
            }
        }
    }

    /// Loads and validates a USDZ chassis asset against the Cassette v1.1 node & budget spec.
    static func loadAndValidate(url: URL) throws -> ValidatedChassis {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LoadError.fileNotFound
        }
        let asset = MDLAsset(url: url)
        guard asset.count > 0 else {
            throw LoadError.unreadableAsset
        }
        return try validate(asset: asset)
    }

    /// Validates an in-memory `MDLAsset` (used for automated minimal-fixture & negative testing).
    static func validate(asset: MDLAsset) throws -> ValidatedChassis {
        var found: Set<String> = []
        var doorPivot: SIMD3<Float>?
        var totalTriangles = 0

        func visit(_ object: MDLObject) {
            if !object.name.isEmpty {
                found.insert(object.name)
                if object.name == "DoorPivot" {
                    let m = object.transform?.matrix ?? matrix_identity_float4x4
                    doorPivot = SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
                }
            }
            if let mesh = object as? MDLMesh {
                for sub in (mesh.submeshes as? [MDLSubmesh]) ?? [] {
                    totalTriangles += sub.indexCount / 3
                }
            }
            for child in object.children.objects {
                visit(child)
            }
        }

        for i in 0..<asset.count {
            visit(asset.object(at: i))
        }

        let missing = requiredNodes.filter { !found.contains($0) }
        if !missing.isEmpty {
            throw LoadError.missingRequiredNodes(missing)
        }
        guard let pivot = doorPivot, pivot.x.isFinite, pivot.y.isFinite, pivot.z.isFinite else {
            throw LoadError.invalidPivot
        }
        if totalTriangles > maxTriangleBudget {
            throw LoadError.triangleBudgetExceeded(totalTriangles)
        }
        return ValidatedChassis(foundNodes: found, doorPivot: pivot, totalTriangles: totalTriangles)
    }

    /// Builds a valid minimal in-memory MDLAsset conforming to the spec for regression tests.
    static func makeMinimalTestAsset() -> MDLAsset {
        let asset = MDLAsset()
        for name in requiredNodes {
            let obj = MDLObject()
            obj.name = name
            if name == "DoorPivot" {
                let xf = MDLTransform()
                xf.translation = MaterialScene.doorHinge
                obj.transform = xf
            }
            asset.add(obj)
        }
        return asset
    }
}
