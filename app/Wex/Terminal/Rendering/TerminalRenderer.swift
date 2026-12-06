import Ghostty
import Metal
import QuartzCore

/// Draws ``FrameLayout``s into a Metal layer: one instanced draw of solid and glyph quads.
@MainActor
final class TerminalRenderer {
    var font: TerminalFont {
        didSet { if font != oldValue { atlas = nil } }
    }
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var atlas: GlyphAtlas?
    private var scale: CGFloat = 0

    init?(font: TerminalFont) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "quad_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "quad_fragment")
        let color = descriptor.colorAttachments[0]
        color?.pixelFormat = Self.pixelFormat
        color?.isBlendingEnabled = true
        color?.sourceRGBBlendFactor = .one
        color?.sourceAlphaBlendFactor = .one
        color?.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.font = font
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    func configure(_ layer: CAMetalLayer) {
        layer.device = device
        layer.pixelFormat = Self.pixelFormat
        layer.framebufferOnly = true
        layer.isOpaque = true
    }

    /// Draws `frame` with its grid origin at `shift` device pixels (padding, smooth
    /// scrolling); edge backgrounds extend into `margins`.
    func draw(
        _ frame: FrameLayout, in layer: CAMetalLayer, shift: SIMD2<Float> = .zero, margins: Margins = Margins(),
        cursor: CursorDrawing = CursorDrawing()
    ) {
        let scale = layer.contentsScale
        if scale != self.scale || atlas == nil {
            self.scale = scale
            atlas = GlyphAtlas(device: device, font: font, scale: scale)
        }
        guard let atlas, layer.drawableSize.width > 0, layer.drawableSize.height > 0 else { return }
        let quads = buildQuads(frame, atlas: atlas, metrics: CellMetrics(font: font, scale: scale), margins: margins, cursor: cursor)
        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let background = frame.background.simd()
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(background.x), green: Double(background.y), blue: Double(background.z), alpha: 1
        )
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        if !quads.isEmpty, let buffer = quads.withUnsafeBytes({ bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }) {
            // Matches `Uniforms` in Shaders.metal: viewport size, then shift.
            var uniforms = SIMD4(Float(layer.drawableSize.width), Float(layer.drawableSize.height), shift.x, shift.y)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.setFragmentTexture(atlas.texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: quads.count)
        }
        encoder.endEncoding()
        if layer.presentsWithTransaction {
            // In the current Core Animation transaction, with the layout change that asked
            // for it: commit, wait until scheduled, then present.
            commands.commit()
            commands.waitUntilScheduled()
            drawable.present()
        } else {
            commands.present(drawable)
            commands.commit()
        }
    }

    /// If the atlas filled up and started over while building, earlier glyphs point at
    /// reused slots; building once more against the fresh atlas fixes that.
    private func buildQuads(
        _ frame: FrameLayout, atlas: GlyphAtlas, metrics: CellMetrics, margins: Margins, cursor: CursorDrawing
    ) -> [QuadInstance] {
        let builder = QuadBuilder(metrics: metrics, margins: margins) { atlas.entry(for: $0) }
        let generation = atlas.generation
        let quads = builder.quads(for: frame, cursor: cursor)
        return atlas.generation == generation ? quads : builder.quads(for: frame, cursor: cursor)
    }
}
