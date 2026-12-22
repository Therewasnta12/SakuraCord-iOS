import Metal
import OSLog
import UIKit

/// A textured rectangle in a `MetalFrameView`'s points, optionally clipped to a rectangle.
struct MetalQuad {
    let texture: any MTLTexture
    let rect: CGRect
    let clip: CGRect?
}

/// The device, queue and pipeline every Metal frame view shares. The project is built
/// without the Metal compiler, so the shader is compiled from source on the device,
/// as `MetalShaderSurface` does.
@MainActor
final class MetalFrameRenderer {
    static let shared = MetalFrameRenderer()

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let pipeline: any MTLRenderPipelineState

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Varying { float4 position [[position]]; float2 uv; };
    vertex Varying quadVertex(uint id [[vertex_id]], constant float4 &rect [[buffer(0)]]) {
        float2 corner = float2(float(id & 1), float(id >> 1));
        Varying out;
        out.position = float4(mix(rect.xy, rect.zw, corner), 0, 1);
        out.uv = float2(corner.x, 1.0 - corner.y);
        return out;
    }
    fragment half4 quadFragment(Varying in [[stage_in]], texture2d<half> image [[texture(0)]]) {
        constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
        return image.sample(linearSampler, in.uv);
    }
    """

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "quadVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "quadFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            Logger(subsystem: "dev.sakuracord.SakuraCord", category: "Shaders")
                .error("Could not build the frame shader: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    func texture(for image: CGImage) -> (any MTLTexture)? {
        // MTKTextureLoader keeps the source's channel order, so ImageIO's little-endian BGRA frames came out
        // red/blue-swapped (blue GIFs); redrawing into BGRA matches the layer's pixel format whatever the source.
        let width = image.width, height = image.height, bytesPerRow = width * 4
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: descriptor),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ),
              let pixels = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: bytesPerRow)
        return texture
    }
}

/// Draws animation frames and decoration images on the GPU through a `CAMetalLayer`,
/// so the main thread only uploads a frame when it changes.
final class MetalFrameView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let renderer = MetalFrameRenderer.shared
    private var content: ((CGSize) -> [MetalQuad])?
    private var animation: DecodedAnimatedImage?
    private var frameTextures: [Int: any MTLTexture] = [:]
    private var frameTextureBytes = 0
    private var imageTextures: [ObjectIdentifier: (image: CGImage, texture: any MTLTexture)] = [:]
    private var metalLayer: CAMetalLayer { unsafeDowncast(layer, to: CAMetalLayer.self) }

    /// Textures kept per view so a looping animation uploads each frame once.
    private static let frameTextureBudget = 12 * 1_024 * 1_024

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        metalLayer.device = renderer?.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
    }

    required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows one frame of an animation, scaled to fit or fill the view.
    func show(_ image: DecodedAnimatedImage, index: Int, fills: Bool) {
        if animation !== image {
            animation = image
            frameTextures = [:]
            frameTextureBytes = 0
        }
        guard let texture = frameTextures[index] ?? renderer?.texture(for: CompressedAnimatedFrame.transientImage(image.frames[index])) else { return }
        if frameTextures[index] == nil {
            // shortcut: a full cache is dropped wholesale, so a very large animation re-uploads as it loops.
            if frameTextureBytes + texture.width * texture.height * 4 > Self.frameTextureBudget {
                frameTextures = [:]
                frameTextureBytes = 0
            }
            frameTextures[index] = texture
            frameTextureBytes += texture.width * texture.height * 4
        }
        content = { size in
            let pixels = CGSize(width: texture.width, height: texture.height)
            let scale = fills ? max(size.width / pixels.width, size.height / pixels.height) : min(size.width / pixels.width, size.height / pixels.height)
            let fitted = CGSize(width: pixels.width * scale, height: pixels.height * scale)
            let rect = CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2, width: fitted.width, height: fitted.height)
            return [MetalQuad(texture: texture, rect: rect, clip: nil)]
        }
        render()
    }

    /// Shows decoration images at the placements computed for the view's size.
    func display(_ placements: @escaping (CGSize) -> [ProfileFramePlacement]) {
        animation = nil
        content = { [weak self] size in
            placements(size).compactMap { placement in
                self?.texture(for: placement.image).map { MetalQuad(texture: $0, rect: placement.rect, clip: placement.clip) }
            }
        }
        render()
    }

    private func texture(for image: CGImage) -> (any MTLTexture)? {
        let key = ObjectIdentifier(image)
        if let cached = imageTextures[key] { return cached.texture }
        guard let texture = renderer?.texture(for: image) else { return nil }
        if imageTextures.count > 16 { imageTextures = [:] }
        imageTextures[key] = (image, texture)
        return texture
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        render()
    }

    private func render() {
        let target = metalLayer.drawableSize
        guard let renderer, bounds.width > 0, bounds.height > 0, target.width >= 1, target.height >= 1,
              let drawable = metalLayer.nextDrawable(), let buffer = renderer.queue.makeCommandBuffer()
        else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(renderer.pipeline)
        let toPixels = CGAffineTransform(scaleX: target.width / bounds.width, y: target.height / bounds.height)
        for quad in content?(bounds.size) ?? [] {
            let clip = (quad.clip ?? bounds).intersection(bounds).applying(toPixels)
            let x = max(0, Int(clip.minX.rounded(.down))), y = max(0, Int(clip.minY.rounded(.down)))
            let width = min(Int(target.width), Int(clip.maxX.rounded(.up))) - x
            let height = min(Int(target.height), Int(clip.maxY.rounded(.up))) - y
            guard !clip.isNull, width > 0, height > 0 else { continue }
            // Clip space runs from -1 at the left/bottom to 1 at the right/top.
            var rect = SIMD4<Float>(
                Float(quad.rect.minX / bounds.width * 2 - 1), Float(1 - quad.rect.maxY / bounds.height * 2),
                Float(quad.rect.maxX / bounds.width * 2 - 1), Float(1 - quad.rect.minY / bounds.height * 2)
            )
            encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: width, height: height))
            encoder.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
            encoder.setFragmentTexture(quad.texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}
