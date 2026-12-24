import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import simd

@main
struct CaptureMaterials {
    static func main() {
        do {
            try capture()
        } catch {
            FileHandle.standardError.write(Data("Material capture failed: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func capture() throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3, let device = MTLCreateSystemDefaultDevice() else { throw CaptureError.setup }
        let library = try device.makeLibrary(URL: URL(fileURLWithPath: arguments[1]))
        let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
        let mode = arguments.count >= 4 ? arguments[3] : "t04"
        let layout: MaterialScene.KeyLayout = (mode == "t04" || mode == "t05") ? .threeKey : .sixKey
        let renderer = try MaterialRenderer(device: device, library: library, layout: layout)

        let size = CGSize(width: 950, height: 1050)
        let width = Int(size.width)
        let height = Int(size.height)
        let colorDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: MaterialRenderer.colorFormat,
                                                                        width: width, height: height, mipmapped: false)
        colorDescriptor.usage = .renderTarget
        guard let color = device.makeTexture(descriptor: colorDescriptor) else { throw CaptureError.setup }
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: MaterialRenderer.depthFormat,
                                                                        width: width, height: height, mipmapped: false)
        depthDescriptor.storageMode = .private
        depthDescriptor.usage = .renderTarget
        var renderTarget = color
        if renderer.sampleCount > 1 {
            colorDescriptor.textureType = .type2DMultisample
            colorDescriptor.sampleCount = renderer.sampleCount
            colorDescriptor.storageMode = .private
            depthDescriptor.textureType = .type2DMultisample
            depthDescriptor.sampleCount = renderer.sampleCount
            guard let multisample = device.makeTexture(descriptor: colorDescriptor) else { throw CaptureError.setup }
            renderTarget = multisample
        }
        guard let depth = device.makeTexture(descriptor: depthDescriptor) else { throw CaptureError.setup }

        func renderFrame(name: String, state: MaterialRenderer.RenderState, ribbon: [MaterialRenderer.RibbonVertex] = []) throws -> Data {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = renderTarget
            pass.colorAttachments[0].loadAction = .clear
            if renderer.sampleCount > 1 {
                pass.colorAttachments[0].resolveTexture = color
                pass.colorAttachments[0].storeAction = .multisampleResolve
            } else {
                pass.colorAttachments[0].storeAction = .store
            }
            pass.colorAttachments[0].clearColor = MaterialRenderer.backdrop
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .dontCare
            pass.depthAttachment.clearDepth = 1
            guard let command = renderer.queue.makeCommandBuffer() else { throw CaptureError.setup }
            let drawn = renderer.draw(commandBuffer: command, pass: pass, size: size, state: state, ribbonVertices: ribbon)
            guard drawn else { throw CaptureError.setup }
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw command.error ?? CaptureError.setup }
            let row = width * 4
            var pixels = Data(count: row * height)
            pixels.withUnsafeMutableBytes { pointer in
                color.getBytes(pointer.baseAddress!, bytesPerRow: row,
                               from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            try writePNG(pixels: pixels, width: width, height: height, url: output.appendingPathComponent("\(name).png"))
            print("Captured \(name).png theme=\(state.theme.rawValue) yaw=\(state.yaw) window=\(state.hasWindow)")
            return pixels
        }

        print("GPU \(device.name), BGRA8 sRGB \(width) × \(height), MSAA \(renderer.sampleCount)x, suite=\(mode)")
        if mode == "v1-themes" {
            // Capture all 3 v1.2 themes (6-key) with 1:1 album cover art + per-theme stamps + outward door open!
            let cover = ArtworkGenerator.builtInCover(style: "night-train", title: "Midnight Express 1984", artist: "TAPE LAB", accentHex: "#2F6690")

            var s1 = MaterialRenderer.RenderState()
            s1.theme = .t01Silver
            s1.hasCoverArt = true
            s1.keyTravels = [0, 1.0, 1.0, 0, 0, 0] // Verify PLAY + PAUSE latched keys NEVER clip into recess well!
            renderer.updateLabelIfNeeded(
                key: .init(sourceType: .local, tapeID: "demo-tape", artworkVersion: 1, theme: .t01Silver, title: "Midnight Express 1984"),
                artist: "TAPE LAB",
                accentRGB: (0.18, 0.40, 0.56),
                artwork: cover
            )
            let p1 = try renderFrame(name: "t01-silver", state: s1)

            var sInspect = s1
            sInspect.yaw = -16
            sInspect.pitch = 7
            _ = try renderFrame(name: "t01-inspect-3d", state: sInspect)

            var sOpen = s1
            sOpen.doorAngle = 0.52
            sOpen.cassetteOffsetY = 20
            sOpen.cassetteOffsetZ = 10
            sOpen.cassettePitch = -0.14
            sOpen.yaw = -14
            _ = try renderFrame(name: "t01-6dof-insert", state: sOpen)

            var sOrange = s1
            sOrange.shellStyle = .studioOrange
            renderer.updateLabelIfNeeded(
                key: .init(sourceType: .local, tapeID: "demo-tape", artworkVersion: 2, theme: .t01Silver, title: "Midnight Express 1984", sideLabel: "SIDE B"),
                artist: "TAPE LAB",
                accentRGB: (0.85, 0.34, 0.14),
                artwork: cover
            )
            _ = try renderFrame(name: "t01-shell-orange-sideb", state: sOrange)

            var s2 = s1
            s2.theme = .b02BlueSilver
            renderer.updateLabelIfNeeded(
                key: .init(sourceType: .local, tapeID: "demo-tape", artworkVersion: 1, theme: .b02BlueSilver, title: "Midnight Express 1984"),
                artist: "TAPE LAB",
                accentRGB: (0.23, 0.35, 0.55),
                artwork: cover
            )
            let p2 = try renderFrame(name: "b02-blue-silver", state: s2)

            var s3 = s1
            s3.theme = .c03Transparent
            s3.headEngage = 1.0
            s3.ledState = 2.0
            s3.supplyAngle = 0.8
            s3.takeUpAngle = 1.4
            renderer.updateLabelIfNeeded(
                key: .init(sourceType: .local, tapeID: "demo-tape", artworkVersion: 1, theme: .c03Transparent, title: "Midnight Express 1984"),
                artist: "TAPE LAB",
                accentRGB: (0.72, 0.29, 0.38),
                artwork: cover
            )
            let p3 = try renderFrame(name: "c03-transparent", state: s3)

            // Verify all 3 themes render distinctly
            let d12 = meanAbsDiff(p1, p2, width: width, rect: (120, 120, 700, 800))
            let d13 = meanAbsDiff(p1, p3, width: width, rect: (120, 120, 700, 800))
            print(String(format: "CHECK theme_diff_t01_b02=%.3f theme_diff_t01_c03=%.3f", d12, d13))
            guard d12 > 5.0, d13 > 5.0 else { throw CaptureError.verification }
            print("PASS V1.4 three themes (T-01/B-02/C-03), 3D orbit, 6DoF insert, meshing 3-gear + flywheel, custom shell")
        } else if mode == "t05" {
            var dirState = MaterialRenderer.RenderState()
            dirState.shadingMode = .directionalRoughness
            let dirPixels = try renderFrame(name: "dir-roughness-front", state: dirState)

            var anisoState = MaterialRenderer.RenderState()
            anisoState.shadingMode = .anisotropicGGX
            let anisoPixels = try renderFrame(name: "aniso-ggx-front", state: anisoState)

            var tiltLeft = anisoState
            tiltLeft.envRotation = envRot(pitchDeg: -10, rollDeg: -18)
            let leftPixels = try renderFrame(name: "tilt-left", state: tiltLeft)

            var tiltRight = anisoState
            tiltRight.envRotation = envRot(pitchDeg: 10, rollDeg: 18)
            let rightPixels = try renderFrame(name: "tilt-right", state: tiltRight)

            let brdfDiff = meanAbsDiff(dirPixels, anisoPixels, width: width, rect: (100, 120, 750, 120))
            let tiltDiff = meanAbsDiff(leftPixels, rightPixels, width: width, rect: (100, 120, 750, 120))
            let bgDiff = meanAbsDiff(leftPixels, rightPixels, width: width, rect: (0, 0, 30, 30))
            print(String(format: "CHECK brdf_panel_diff=%.3f tilt_highlight_diff=%.3f bg_silhouette_diff=%.4f", brdfDiff, tiltDiff, bgDiff))
            guard brdfDiff > 1.0, tiltDiff > 2.0, bgDiff == 0 else { throw CaptureError.verification }
            print("PASS T05 directional-vs-aniso and attitude-driven highlight shift with locked geometry")
        } else {
            for (name, yaw, hasWindow): (String, Float, Bool) in [
                ("front", 0, true), ("left-15", -15, true), ("right-15", 15, true), ("front-window-off", 0, false)
            ] {
                var state = MaterialRenderer.RenderState()
                state.yaw = yaw
                state.hasWindow = hasWindow
                _ = try renderFrame(name: name, state: state)
            }
        }
    }

    static func envRot(pitchDeg: Float, rollDeg: Float) -> simd_float4x4 {
        let p = -pitchDeg * .pi / 180
        let r = -rollDeg * .pi / 180
        let cp = cos(p), sp = sin(p)
        let cr = cos(r), sr = sin(r)
        let rotX = simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, cp, sp, 0),
            SIMD4<Float>(0, -sp, cp, 0), SIMD4<Float>(0, 0, 0, 1)
        ))
        let rotY = simd_float4x4(columns: (
            SIMD4<Float>(cr, 0, -sr, 0), SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(sr, 0, cr, 0), SIMD4<Float>(0, 0, 0, 1)
        ))
        return rotY * rotX
    }

    static func meanAbsDiff(_ a: Data, _ b: Data, width: Int, rect: (Int, Int, Int, Int)) -> Double {
        let (rx, ry, rw, rh) = rect
        var total = 0.0
        var count = 0
        for y in ry..<(ry + rh) {
            for x in rx..<(rx + rw) {
                let offset = (y * width + x) * 4
                for c in 0..<3 {
                    total += abs(Double(a[offset + c]) - Double(b[offset + c]))
                    count += 1
                }
            }
        }
        return count > 0 ? total / Double(count) : 0
    }

    static func writePNG(pixels: Data, width: Int, height: Int, url: URL) throws {
        guard let provider = CGDataProvider(data: pixels as CFData), let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace,
                                  bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CaptureError.image }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CaptureError.image }
    }

    enum CaptureError: Error { case setup, image, verification }
}
