import Foundation
import simd

/// V06: Physical cassette shell material & color styles rendered directly by Metal.
enum CassetteShellStyle: String, CaseIterable, Codable, Equatable, Sendable {
    case classicBrown = "classic-brown"
    case matteBlack = "matte-black"
    case vintageCream = "vintage-cream"
    case studioOrange = "studio-orange"
    case midnightBlue = "midnight-blue"

    var displayNameZH: String {
        switch self {
        case .classicBrown: return "经典胡桃褐"
        case .matteBlack: return "曜石磨砂黑"
        case .vintageCream: return "复古奶油白"
        case .studioOrange: return "限量工业橙"
        case .midnightBlue: return "午夜钴蓝"
        }
    }

    var displayNameEN: String {
        switch self {
        case .classicBrown: return "Classic Walnut"
        case .matteBlack: return "Matte Obsidian"
        case .vintageCream: return "Vintage Cream"
        case .studioOrange: return "Studio Orange"
        case .midnightBlue: return "Midnight Cobalt"
        }
    }

    /// Linear-space RGB albedo for the 3D cassette shell in `MaterialStudy.metal`.
    var shellRGB: SIMD3<Float> {
        switch self {
        case .classicBrown:  return SIMD3<Float>(0.17, 0.095, 0.052)
        case .matteBlack:    return SIMD3<Float>(0.032, 0.035, 0.042)
        case .vintageCream:  return SIMD3<Float>(0.76, 0.72, 0.64)
        case .studioOrange:  return SIMD3<Float>(0.72, 0.22, 0.045)
        case .midnightBlue:  return SIMD3<Float>(0.055, 0.13, 0.28)
        }
    }

    /// Numeric index passed to GPU uniforms (`extra.w`).
    var gpuIndex: Float {
        switch self {
        case .classicBrown:  return 0
        case .matteBlack:    return 1
        case .vintageCream:  return 2
        case .studioOrange:  return 3
        case .midnightBlue:  return 4
        }
    }
}

/// P01: Physical cassette tape side (Side A vs Side B).
enum TapeSide: String, CaseIterable, Codable, Equatable, Sendable {
    case sideA = "A"
    case sideB = "B"

    var label: String {
        switch self {
        case .sideA: return "SIDE A"
        case .sideB: return "SIDE B"
        }
    }
}

/// P01: Classic cassette tape duration specifications printed on the 3D shell label.
enum TapeLengthSpec: String, CaseIterable, Codable, Equatable, Sendable {
    case c46 = "C46"
    case c60 = "C60"
    case c90 = "C90"

    var totalMinutes: Int {
        switch self {
        case .c46: return 46
        case .c60: return 60
        case .c90: return 90
        }
    }

    var sideMinutes: Int { totalMinutes / 2 }

    var labelBadge: String {
        "\(rawValue) · \(sideMinutes)m/side"
    }
}
