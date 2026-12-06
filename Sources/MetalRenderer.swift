import MetalKit
import AVFoundation
import CoreVideo

final class MetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var pipelineState: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private var inputTexture: MTLTexture?
    
    var currentPixelBuffer: CVPixelBuffer?
    var currentOrientation: UIInterfaceOrientation = .portrait

    init(metalView: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { fatalError("Metal недоступен") }
        self.device = device
        self.commandQueue = queue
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

    func update(with sampleBuffer: CMSampleBuffer, orientation: UIInterfaceOrientation) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let cache = textureCache else { return }
        
        currentPixelBuffer = pixelBuffer
        currentOrientation = orientation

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
        // Передаем ориентацию: 0 - портрет, 1 - ландшафт левый, 2 - ландшафт правый
        var orientationValue: Int32 = 0
        if currentOrientation == .landscapeLeft { orientationValue = 1 }
        if currentOrientation == .landscapeRight { orientationValue = 2 }
        
        encoder.setFragmentBytes(&aspect, length: MemoryLayout<Float>.size, index: 0)
        encoder.setFragmentBytes(&orientationValue, length: MemoryLayout<Int32>.size, index: 1)
        
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}
