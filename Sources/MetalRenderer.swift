import MetalKit
import AVFoundation
import CoreVideo
import UIKit

final class MetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private var inputTexture: MTLTexture?
    
    var currentPixelBuffer: CVPixelBuffer?
    private weak var metalView: MTKView?

    init(metalView: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { fatalError("Metal недоступен") }
        self.device = device
        self.commandQueue = queue
        self.metalView = metalView
        super.init()

        metalView.device = device
        metalView.framebufferOnly = false
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.delegate = self

        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)

        let library = device.makeDefaultLibrary()
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library?.makeFunction(name: "vertex_main")
        desc.fragmentFunction = library?.makeFunction(name: "fragment_main")
        desc.colorAttachments[0].pixelFormat = metalView.colorPixelFormat
        pipelineState = try? device.makeRenderPipelineState(descriptor: desc)
    }

    func update(with sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let cache = textureCache else { return }
        
        currentPixelBuffer = pixelBuffer

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var cvTexture: CVMetalTexture?
        
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pixelBuffer, nil,
            .bgra8Unorm, width, height, 0, &cvTexture
        )
        
        if let cvTex = cvTexture { inputTexture = CVMetalTextureGetTexture(cvTex) }
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let pipeline = pipelineState,
              let input = inputTexture,
              let buffer = commandQueue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: view.currentRenderPassDescriptor!) else { return }

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(input, index: 0)
        
        var aspect = Float(view.drawableSize.width / view.drawableSize.height)
        encoder.setFragmentBytes(&aspect, length: MemoryLayout<Float>.size, index: 0)
        
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    
    // --- МЕТОД ДЛЯ СНИМКА ЭКРАНА ---
    func captureCurrentFrame() -> UIImage? {
        guard let view = metalView else { return nil }
        let renderer = UIGraphicsImageRenderer(size: view.bounds.size)
        return renderer.image { context in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
    }
}
