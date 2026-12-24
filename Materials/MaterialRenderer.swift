import Foundation
import CoreGraphics
import CoreText
import Metal
import simd

final class MaterialRenderer {
    enum ShadingMode: UInt32 {
        case directionalRoughness = 0
        case anisotropicGGX = 1
    }

    struct LabelCacheKey: Equatable {
        let sourceType: PlaybackSourceType
        let tapeID: String
        let artworkVersion: Int
        let theme: ChassisTheme
        let title: String
        var sideLabel: String = "SIDE A"
        var lengthSpec: String = "C60"
    }

    struct RibbonVertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    struct StudyUniforms {
        var screen: SIMD4<Float>
        var view: SIMD4<Float>
        var envRotation: simd_float4x4
        var params: SIMD4<Float>
        var reelState: SIMD4<Float>
        var keyTravelA: SIMD4<Float>
        var keyTravelB: SIMD4<Float>
        var extra: SIMD4<Float>
        var cameraPose: SIMD4<Float>
        var driveAngles: SIMD4<Float>
        var shellColor: SIMD4<Float>
    }

    struct RenderState {
        var yaw: Float = 0
        var pitch: Float = 0
        var hasWindow: Bool = true
        var shadingMode: ShadingMode = .anisotropicGGX
        var theme: ChassisTheme = .t01Silver
        var envRotation: simd_float4x4 = matrix_identity_float4x4
        var doorAngle: Float = 0
        var cassetteOffsetY: Float = 0
        var cassetteOffsetZ: Float = 0
        var cassettePitch: Float = 0
        var cassetteFlipYaw: Float = 0
        var cassetteVisible: Bool = true
        var supplyRadiusScale: Float = 1.0
        var takeUpRadiusScale: Float = 1.0
        var supplyAngle: Float = 0
        var takeUpAngle: Float = 0
        var keyTravels: [Float] = [0, 0, 0, 0, 0, 0]
        var ledState: Float = 1.0 // 0=off, 1=ready, 2=playing, 3=jammed
        var headEngage: Float = 0.0
        var hasCoverArt: Bool = false
        var shellStyle: CassetteShellStyle = .classicBrown
        var exposure: Float = 1.05
    }

    static let colorFormat = MTLPixelFormat.bgra8Unorm_srgb
    static let depthFormat = MTLPixelFormat.depth32Float
    static let backdrop = MTLClearColor(red: 0.028, green: 0.033, blue: 0.045, alpha: 1)
    private static let maxFramesInFlight = 3
    private static let maxRibbonVertices = 512

    let device: MTLDevice
    let queue: MTLCommandQueue
    let sampleCount: Int
    let layout: MaterialScene.KeyLayout

    private let solid: MTLBuffer
    private let glass: MTLBuffer
    private let translucentShell: MTLBuffer
    private let uniformSlots: [MTLBuffer]
    private let ribbonSlots: [MTLBuffer]
    private let frameSemaphore = DispatchSemaphore(value: MaterialRenderer.maxFramesInFlight)
    private var slotIndex = 0

    private var markings: MTLTexture
    private var labelTexture: MTLTexture
    private var labelCacheKey: LabelCacheKey?
    private let envSpec: MTLTexture
    private let envDiff: MTLTexture
    private let brdfLUT: MTLTexture

    private let solidDepth: MTLDepthStencilState
    private let glassDepth: MTLDepthStencilState
    private let solidPipeline: MTLRenderPipelineState
    private let glassPipeline: MTLRenderPipelineState
    private let ribbonPipeline: MTLRenderPipelineState
    private let solidCount: Int
    private let glassCount: Int
    private let translucentShellCount: Int

    init(device: MTLDevice, library: MTLLibrary, layout: MaterialScene.KeyLayout = .sixKey, tapeTitle: String = "DEMO TAPE") throws {
        self.device = device
        self.layout = layout
        let scene = MaterialScene(layout: layout)
        guard let queue = device.makeCommandQueue(),
              let solid = device.makeBuffer(bytes: scene.solid, length: scene.solid.count * MemoryLayout<MaterialScene.Vertex>.stride),
              let glass = device.makeBuffer(bytes: scene.window, length: scene.window.count * MemoryLayout<MaterialScene.Vertex>.stride),
              let translucentShell = device.makeBuffer(bytes: scene.translucentFront, length: scene.translucentFront.count * MemoryLayout<MaterialScene.Vertex>.stride),
              let vertex = library.makeFunction(name: "materialStudyVertex"),
              let fragment = library.makeFunction(name: "materialStudyFragment"),
              let ribbonV = library.makeFunction(name: "ribbonVertex"),
              let ribbonF = library.makeFunction(name: "ribbonFragment") else { throw RenderError.resources }

        var uSlots: [MTLBuffer] = []
        var rSlots: [MTLBuffer] = []
        for _ in 0..<Self.maxFramesInFlight {
            guard let ub = device.makeBuffer(length: MemoryLayout<StudyUniforms>.stride, options: .storageModeShared),
                  let rb = device.makeBuffer(length: Self.maxRibbonVertices * MemoryLayout<RibbonVertex>.stride, options: .storageModeShared) else {
                throw RenderError.resources
            }
            uSlots.append(ub)
            rSlots.append(rb)
        }

        self.queue = queue
        self.uniformSlots = uSlots
        self.ribbonSlots = rSlots
        #if targetEnvironment(simulator)
        sampleCount = 1
        #else
        sampleCount = device.supportsTextureSampleCount(4) ? 4 : 1
        #endif
        self.solid = solid
        self.glass = glass
        self.translucentShell = translucentShell
        solidCount = scene.solid.count
        glassCount = scene.window.count
        translucentShellCount = scene.translucentFront.count

        let pipeline = MTLRenderPipelineDescriptor()
        pipeline.vertexFunction = vertex
        pipeline.fragmentFunction = fragment
        pipeline.depthAttachmentPixelFormat = Self.depthFormat
        pipeline.rasterSampleCount = sampleCount
        pipeline.colorAttachments[0].pixelFormat = Self.colorFormat
        solidPipeline = try device.makeRenderPipelineState(descriptor: pipeline)

        let attachment = pipeline.colorAttachments[0]!
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .sourceAlpha
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        glassPipeline = try device.makeRenderPipelineState(descriptor: pipeline)

        let rPipe = MTLRenderPipelineDescriptor()
        rPipe.vertexFunction = ribbonV
        rPipe.fragmentFunction = ribbonF
        rPipe.depthAttachmentPixelFormat = Self.depthFormat
        rPipe.rasterSampleCount = sampleCount
        rPipe.colorAttachments[0].pixelFormat = Self.colorFormat
        ribbonPipeline = try device.makeRenderPipelineState(descriptor: rPipe)

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let opaqueDepth = device.makeDepthStencilState(descriptor: depth) else { throw RenderError.resources }
        depth.isDepthWriteEnabled = false
        guard let transparentDepth = device.makeDepthStencilState(descriptor: depth) else { throw RenderError.resources }
        solidDepth = opaqueDepth
        glassDepth = transparentDepth

        markings = try Self.makeMarkings(device, layout: layout, tapeTitle: tapeTitle, theme: .t01Silver)
        labelTexture = try Self.makeLabelTexture(device, title: tapeTitle, artist: "TAPE LAB", accentRGB: (0.85, 0.34, 0.14), artwork: nil, sideLabel: "SIDE A")
        (envSpec, envDiff) = try Self.makeStudioIBLTextures(device)
        brdfLUT = try Self.makeBRDFLUT(device)
    }

    /// Updates dynamic label / cover texture using full cache identity (H12).
    func updateLabelIfNeeded(key: LabelCacheKey, artist: String = "", accentRGB: (CGFloat, CGFloat, CGFloat), artwork: CGImage?) {
        guard key != labelCacheKey else { return }
        if let tex = try? Self.makeLabelTexture(device, title: key.title, artist: artist, accentRGB: accentRGB, artwork: artwork, sideLabel: key.sideLabel, lengthSpec: key.lengthSpec) {
            labelTexture = tex
            labelCacheKey = key
        }
        if let mk = try? Self.makeMarkings(device, layout: layout, tapeTitle: key.title, theme: key.theme) {
            markings = mk
        }
    }

    /// Legacy convenience helper
    func updateTapeTitle(_ title: String) {
        let trimmed = title.isEmpty ? "DEMO TAPE" : title
        let key = LabelCacheKey(sourceType: .local, tapeID: trimmed, artworkVersion: 1, theme: .t01Silver, title: trimmed)
        updateLabelIfNeeded(key: key, accentRGB: (0.85, 0.34, 0.14), artwork: nil)
    }

    func draw(commandBuffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor, size: CGSize, yaw: Float, hasWindow: Bool) {
        var state = RenderState()
        state.yaw = yaw
        state.hasWindow = hasWindow
        draw(commandBuffer: commandBuffer, pass: pass, size: size, state: state, ribbonVertices: [])
    }

    /// H09 Hardened: guarantees semaphore release on ANY failure path before commandBuffer submission.
    /// Returns false if frame slots timed out or encoder creation failed (caller must NOT commit).
    @discardableResult
    func draw(
        commandBuffer: MTLCommandBuffer,
        pass: MTLRenderPassDescriptor,
        size: CGSize,
        state: RenderState,
        ribbonVertices: [RibbonVertex] = []
    ) -> Bool {
        guard frameSemaphore.wait(timeout: .now() + .milliseconds(50)) == .success else { return false }
        var handedOffToGPU = false
        let semaphore = frameSemaphore
        defer {
            if !handedOffToGPU {
                semaphore.signal()
            }
        }

        let currentSlot = slotIndex

        let aspect = Float(size.width) / Float(max(size.height, 1))
        let halfHeight = max(68, 61 / aspect)
        let yawRad = state.yaw * .pi / 180
        let pitchRad = state.pitch * .pi / 180
        let k = state.keyTravels + Array(repeating: 0, count: max(0, 6 - state.keyTravels.count))
        let drive = DriveTrainKinematics.compute(supplyAngle: state.supplyAngle, takeUpAngle: state.takeUpAngle)
        let shellRGB = state.shellStyle.shellRGB

        var uniforms = StudyUniforms(
            screen: SIMD4<Float>(1 / (aspect * halfHeight), 1 / halfHeight, 0, 0),
            view: SIMD4<Float>(sin(yawRad), 0, cos(yawRad), 0),
            envRotation: state.envRotation,
            params: SIMD4<Float>(Float(state.shadingMode.rawValue), state.doorAngle, state.cassetteOffsetY, state.ledState),
            reelState: SIMD4<Float>(state.supplyRadiusScale, state.takeUpRadiusScale, state.supplyAngle, state.takeUpAngle),
            keyTravelA: SIMD4<Float>(k[0], k[1], k[2], k[3]),
            keyTravelB: SIMD4<Float>(k[4], k[5], state.cassetteVisible ? 1.0 : 0.0, state.exposure),
            extra: SIMD4<Float>(Float(state.theme.rawValue), state.headEngage, state.hasCoverArt ? 1.0 : 0.0, state.cassettePitch),
            cameraPose: SIMD4<Float>(state.cassetteOffsetZ, sin(pitchRad), cos(pitchRad), state.cassetteFlipYaw),
            driveAngles: SIMD4<Float>(drive.leftGearAngle, drive.idlerGearAngle, drive.rightGearAngle, drive.flywheelAngle),
            shellColor: SIMD4<Float>(shellRGB.x, shellRGB.y, shellRGB.z, 1.0)
        )
        let uniformBuffer = uniformSlots[currentSlot]
        memcpy(uniformBuffer.contents(), &uniforms, MemoryLayout<StudyUniforms>.stride)

        let ribbonCount = min(ribbonVertices.count, Self.maxRibbonVertices)
        let ribbonBuffer = ribbonSlots[currentSlot]
        if ribbonCount > 0 {
            ribbonVertices.withUnsafeBytes { ptr in
                if let base = ptr.baseAddress {
                    memcpy(ribbonBuffer.contents(), base, ribbonCount * MemoryLayout<RibbonVertex>.stride)
                }
            }
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setFragmentTexture(markings, index: 0)
        encoder.setFragmentTexture(envSpec, index: 1)
        encoder.setFragmentTexture(envDiff, index: 2)
        encoder.setFragmentTexture(brdfLUT, index: 3)
        encoder.setFragmentTexture(labelTexture, index: 4)

        // Pass 1: Opaque geometry (depth write ON)
        encoder.setRenderPipelineState(solidPipeline)
        encoder.setDepthStencilState(solidDepth)
        encoder.setVertexBuffer(solid, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: solidCount)

        // Pass 1.5: Dynamic XPBD loose tape ribbon (opaque, two-sided)
        if ribbonCount >= 3 {
            encoder.setCullMode(.none)
            encoder.setRenderPipelineState(ribbonPipeline)
            encoder.setDepthStencilState(solidDepth)
            encoder.setVertexBuffer(ribbonBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: ribbonCount)
            encoder.setCullMode(.back)
        }

        // Pass 2a: C-03 Transparent Edition front polycarbonate shell (depth test ON, depth write OFF)
        if state.theme == .c03Transparent {
            encoder.setRenderPipelineState(glassPipeline)
            encoder.setDepthStencilState(glassDepth)
            encoder.setVertexBuffer(translucentShell, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: translucentShellCount)
        }

        // Pass 2b: Front acrylic window (depth test ON, depth write OFF)
        if state.hasWindow {
            encoder.setRenderPipelineState(glassPipeline)
            encoder.setDepthStencilState(glassDepth)
            encoder.setVertexBuffer(glass, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: glassCount)
        }

        encoder.endEncoding()

        // Only advance ring slot, attach completion handler & mark handed off once encoding succeeded (P1-03)!
        slotIndex = (currentSlot + 1) % Self.maxFramesInFlight
        commandBuffer.addCompletedHandler { _ in
            semaphore.signal()
        }
        handedOffToGPU = true
        return true
    }

    // MARK: - Pre-filtered Studio IBL & BRDF LUT (P02)

    private static func makeStudioIBLTextures(_ device: MTLDevice) throws -> (spec: MTLTexture, diff: MTLTexture) {
        let specW = 128, specH = 64
        let specDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: specW, height: specH, mipmapped: true)
        specDesc.usage = .shaderRead
        guard let specTex = device.makeTexture(descriptor: specDesc) else { throw RenderError.resources }

        let mipCount = specTex.mipmapLevelCount
        for mip in 0..<mipCount {
            let w = max(1, specW >> mip)
            let h = max(1, specH >> mip)
            let roughness = Float(mip) / Float(max(mipCount - 1, 1))
            var pixels = [UInt16](repeating: 0, count: w * h * 4)
            for y in 0..<h {
                let v = (Float(y) + 0.5) / Float(h)
                let theta = v * .pi
                let sinT = sin(theta), cosT = cos(theta)
                for x in 0..<w {
                    let u = (Float(x) + 0.5) / Float(w)
                    let phi = (u - 0.5) * 2.0 * .pi
                    let ray = SIMD3<Float>(sinT * sin(phi), cosT, sinT * cos(phi))
                    let col = evalStudioRadiance(ray: ray, roughness: roughness)
                    let idx = (y * w + x) * 4
                    pixels[idx + 0] = Float16(col.x).bitPattern
                    pixels[idx + 1] = Float16(col.y).bitPattern
                    pixels[idx + 2] = Float16(col.z).bitPattern
                    pixels[idx + 3] = Float16(1.0).bitPattern
                }
            }
            pixels.withUnsafeBytes { ptr in
                specTex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: mip, withBytes: ptr.baseAddress!, bytesPerRow: w * 8)
            }
        }

        let diffW = 32, diffH = 16
        let diffDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: diffW, height: diffH, mipmapped: false)
        diffDesc.usage = .shaderRead
        guard let diffTex = device.makeTexture(descriptor: diffDesc) else { throw RenderError.resources }
        var diffPixels = [UInt16](repeating: 0, count: diffW * diffH * 4)
        for y in 0..<diffH {
            let theta = (Float(y) + 0.5) / Float(diffH) * .pi
            let sinT = sin(theta), cosT = cos(theta)
            for x in 0..<diffW {
                let phi = ((Float(x) + 0.5) / Float(diffW) - 0.5) * 2.0 * .pi
                let ray = SIMD3<Float>(sinT * sin(phi), cosT, sinT * cos(phi))
                let col = evalStudioRadiance(ray: ray, roughness: 0.95)
                let idx = (y * diffW + x) * 4
                diffPixels[idx + 0] = Float16(col.x).bitPattern
                diffPixels[idx + 1] = Float16(col.y).bitPattern
                diffPixels[idx + 2] = Float16(col.z).bitPattern
                diffPixels[idx + 3] = Float16(1.0).bitPattern
            }
        }
        diffPixels.withUnsafeBytes { ptr in
            diffTex.replace(region: MTLRegionMake2D(0, 0, diffW, diffH), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: diffW * 8)
        }
        return (specTex, diffTex)
    }

    private static func evalStudioRadiance(ray: SIMD3<Float>, roughness: Float) -> SIMD3<Float> {
        func box(_ dir: SIMD3<Float>, _ w: Float, _ h: Float) -> Float {
            let d = simd_normalize(dir)
            let ax = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), d))
            let ay = simd_normalize(simd_cross(d, ax))
            let spread = 1.0 + roughness * 2.4
            let x = simd_dot(ax, ray) / (w * spread)
            let y = simd_dot(ay, ray) / (h * spread)
            let falloff = pow(abs(x), 3.4) + pow(abs(y), 3.4)
            let facing = min(max((simd_dot(ray, d) - 0.02) / 0.32, 0), 1)
            return exp(-falloff) * facing / (1.0 + roughness * 1.45)
        }
        let warm = box(SIMD3<Float>(-0.28, 0.44, 1.0), 0.56, 0.30)
        let cool = box(SIMD3<Float>(0.60, -0.32, 1.0), 0.46, 0.38)
        let stripL = box(SIMD3<Float>(-0.84, 0.18, 0.52), 0.18, 0.72)
        let stripR = box(SIMD3<Float>(0.86, 0.34, 0.48), 0.22, 0.68)
        let horizon = 0.055 + 0.035 * min(max(ray.y * 0.5 + 0.5, 0), 1)
        return SIMD3<Float>(horizon, horizon * 1.06, horizon * 1.18)
            + warm * SIMD3<Float>(0.90, 0.84, 0.74)
            + cool * SIMD3<Float>(0.44, 0.54, 0.68)
            + stripL * SIMD3<Float>(0.48, 0.52, 0.60)
            + stripR * SIMD3<Float>(0.42, 0.51, 0.66)
    }

    private static func makeBRDFLUT(_ device: MTLDevice) throws -> MTLTexture {
        let size = 64
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: size, height: size, mipmapped: false)
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc) else { throw RenderError.resources }
        var data = [UInt16](repeating: 0, count: size * size * 2)
        // Analytical GGX split-sum approximation (fast, deterministic, zero third-party shader dependency)
        for y in 0..<size {
            let rough = (Float(y) + 0.5) / Float(size)
            for x in 0..<size {
                let nov = max((Float(x) + 0.5) / Float(size), 0.01)
                let c0 = SIMD4<Float>(-1.0, -0.0275, -0.572, 0.022)
                let c1 = SIMD4<Float>(1.0, 0.0425, 1.04, -0.04)
                let r = rough * c0 + c1
                let a004 = min(r.x * r.x, exp2(-9.28 * nov)) * r.x + r.y
                let scale = min(max(-1.04 * a004 + r.z, 0), 1)
                let bias = min(max(1.04 * a004 + r.w, 0), 1)
                let idx = (y * size + x) * 2
                data[idx + 0] = Float16(scale).bitPattern
                data[idx + 1] = Float16(bias).bitPattern
            }
        }
        data.withUnsafeBytes { ptr in
            tex.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: size * 4)
        }
        return tex
    }

    // MARK: - Dynamic Cover & Cassette Label Texture (P03 / R05 1:1 Aspect)

    private static func makeLabelTexture(_ device: MTLDevice, title: String, artist: String, accentRGB: (CGFloat, CGFloat, CGFloat), artwork: CGImage?, sideLabel: String = "SIDE A", lengthSpec: String = "C60") throws -> MTLTexture {
        // Exact 5.565:1 aspect matching 59 x 10.6 mm cassette label so square album art has ZERO horizontal distortion!
        let w = 640, h = 115
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RenderError.resources
        }
        // Vintage warm cream paper + crisp accent stripe along bottom edge
        ctx.setFillColor(red: 0.95, green: 0.92, blue: 0.85, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(red: accentRGB.0, green: accentRGB.1, blue: accentRGB.2, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 22))
        // Subtle ruled cassette label lines
        ctx.setFillColor(red: 0.14, green: 0.16, blue: 0.19, alpha: 0.12)
        ctx.fill(CGRect(x: 120.0, y: 46.0, width: Double(w - 190), height: 1.5))

        // Crisp Side A / Side B vintage square stamp on right edge
        let sideLetter = sideLabel.contains("B") ? "B" : "A"
        let badgeRect = CGRect(x: w - 58, y: 40, width: 42, height: 42)
        ctx.setFillColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1)
        ctx.fill(badgeRect)
        let badgeFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 26, nil)
        let badgeAttr = NSAttributedString(string: sideLetter, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): badgeFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.95, green: 0.92, blue: 0.85, alpha: 1)
        ])
        ctx.textPosition = CGPoint(x: CGFloat(w - 46), y: 52)
        CTLineDraw(CTLineCreateWithAttributedString(badgeAttr), ctx)

        var textX: CGFloat = 20
        if let artwork {
            // True 1:1 square album cover thumbnail on the left of the cassette label!
            let coverRect = CGRect(x: 10, y: 10, width: 95, height: 95)
            ctx.setFillColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1)
            ctx.fill(coverRect.insetBy(dx: -2, dy: -2))
            ctx.draw(artwork, in: coverRect)
            textX = 122
        }

        let titleFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 26, nil)
        let titleAttr = NSAttributedString(string: String(title.prefix(22)), attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): titleFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1)
        ])
        ctx.textPosition = CGPoint(x: textX, y: 58)
        CTLineDraw(CTLineCreateWithAttributedString(titleAttr), ctx)

        let sub = artist.isEmpty ? "\(sideLabel) · \(lengthSpec) CrO2" : "\(artist.prefix(16)) · \(sideLabel) · \(lengthSpec)"
        let subFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 15, nil)
        let subAttr = NSAttributedString(string: sub, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): subFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.34, green: 0.36, blue: 0.40, alpha: 1)
        ])
        ctx.textPosition = CGPoint(x: textX, y: 30)
        CTLineDraw(CTLineCreateWithAttributedString(subAttr), ctx)

        guard let bytes = ctx.data else { throw RenderError.resources }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return tex
    }

    // MARK: - Panel Markings

    private static func makeMarkings(_ device: MTLDevice, layout: MaterialScene.KeyLayout, tapeTitle: String, theme: ChassisTheme = .t01Silver) throws -> MTLTexture {
        let dimension = 1024
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: dimension, height: dimension, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: descriptor),
              let context = CGContext(data: nil, width: dimension, height: dimension, bitsPerComponent: 8,
                                      bytesPerRow: dimension, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw RenderError.resources }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: dimension, height: dimension))
        context.scaleBy(x: CGFloat(dimension) / 108, y: CGFloat(dimension) / 117)
        context.translateBy(x: 54, y: 58.5)
        context.textMatrix = .identity

        func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, centered: Bool = false) {
            let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
            let ink = CGColor(gray: 1, alpha: 1)
            let attr = NSAttributedString(string: value, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
                NSAttributedString.Key(kCTKernAttributeName as String): 0.14
            ])
            let line = CTLineCreateWithAttributedString(attr)
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            context.textPosition = CGPoint(x: x - (centered ? width / 2 : 0), y: y)
            CTLineDraw(line, context)
        }

        text(theme.modelCode, x: -41, y: 48.7, size: 3.6)
        text(theme.editionSubtitle, x: 6, y: 49.25, size: 1.80)
        text(String(tapeTitle.prefix(24)), x: -26, y: 23.6, size: 1.9)

        context.setFillColor(gray: 1, alpha: 1)
        switch layout {
        case .threeKey:
            text("PLAY", x: -29, y: -35.7, size: 2.3, centered: true)
            text("STOP", x: 0, y: -35.7, size: 2.3, centered: true)
            text("EJECT", x: 29, y: -35.7, size: 2.3, centered: true)
            drawPlay(context, cx: -29, cy: -28.35, scale: 1.0)
            drawStop(context, cx: 0, cy: -28.35, scale: 1.0)
            drawEject(context, cx: 29, cy: -28.35, scale: 1.0)
        case .sixKey:
            let labels = ["REW", "PLAY", "PAUSE", "STOP", "FWD", "EJECT"]
            let step: CGFloat = 14.5
            let startX: CGFloat = -step * 2.5
            for (index, label) in labels.enumerated() {
                let cx = startX + CGFloat(index) * step
                text(label, x: cx, y: -36.0, size: 1.65, centered: true)
                switch index {
                case 0: drawRew(context, cx: cx, cy: -28.4)
                case 1: drawPlay(context, cx: cx, cy: -28.4, scale: 0.78)
                case 2: drawPause(context, cx: cx, cy: -28.4)
                case 3: drawStop(context, cx: cx, cy: -28.4, scale: 0.78)
                case 4: drawFwd(context, cx: cx, cy: -28.4)
                default: drawEject(context, cx: cx, cy: -28.4, scale: 0.78)
                }
            }
        }

        guard let bytes = context.data else { throw RenderError.resources }
        texture.replace(region: MTLRegionMake2D(0, 0, dimension, dimension), mipmapLevel: 0, withBytes: bytes, bytesPerRow: dimension)
        return texture
    }

    private static func drawPlay(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, scale: CGFloat) {
        ctx.move(to: CGPoint(x: cx - 2.0 * scale, y: cy - 2.65 * scale))
        ctx.addLine(to: CGPoint(x: cx - 2.0 * scale, y: cy + 2.65 * scale))
        ctx.addLine(to: CGPoint(x: cx + 2.4 * scale, y: cy))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawStop(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, scale: CGFloat) {
        let s = 4.3 * scale
        ctx.fill(CGRect(x: cx - s / 2, y: cy - s / 2, width: s, height: s))
    }

    private static func drawPause(_ ctx: CGContext, cx: CGFloat, cy: CGFloat) {
        ctx.fill(CGRect(x: cx - 1.8, y: cy - 2.0, width: 1.2, height: 4.0))
        ctx.fill(CGRect(x: cx + 0.6, y: cy - 2.0, width: 1.2, height: 4.0))
    }

    private static func drawRew(_ ctx: CGContext, cx: CGFloat, cy: CGFloat) {
        for dx in [-1.8 as CGFloat, 0.7] {
            ctx.move(to: CGPoint(x: cx + dx + 1.5, y: cy - 1.8))
            ctx.addLine(to: CGPoint(x: cx + dx + 1.5, y: cy + 1.8))
            ctx.addLine(to: CGPoint(x: cx + dx - 1.0, y: cy))
            ctx.closePath()
            ctx.fillPath()
        }
    }

    private static func drawFwd(_ ctx: CGContext, cx: CGFloat, cy: CGFloat) {
        for dx in [-1.5 as CGFloat, 1.0] {
            ctx.move(to: CGPoint(x: cx + dx - 1.2, y: cy - 1.8))
            ctx.addLine(to: CGPoint(x: cx + dx - 1.2, y: cy + 1.8))
            ctx.addLine(to: CGPoint(x: cx + dx + 1.3, y: cy))
            ctx.closePath()
            ctx.fillPath()
        }
    }

    private static func drawEject(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, scale: CGFloat) {
        ctx.move(to: CGPoint(x: cx - 2.5 * scale, y: cy - 0.85 * scale))
        ctx.addLine(to: CGPoint(x: cx + 2.5 * scale, y: cy - 0.85 * scale))
        ctx.addLine(to: CGPoint(x: cx, y: cy + 2.55 * scale))
        ctx.closePath()
        ctx.fillPath()
        ctx.fill(CGRect(x: cx - 2.5 * scale, y: cy - 2.45 * scale, width: 5.0 * scale, height: 0.8 * scale))
    }

    enum RenderError: Error { case resources }
}
