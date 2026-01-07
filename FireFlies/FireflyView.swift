import SwiftUI
import MetalKit

struct FireflyView: UIViewRepresentable {
    var density: Int
    var rotationSpeed: Float
    var innerRadius: Float
    var outterRadius: Float

    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.delegate = context.coordinator
        mtkView.preferredFramesPerSecond = 60
        mtkView.backgroundColor = .clear
        mtkView.isOpaque = false
        mtkView.device = MTLCreateSystemDefaultDevice()
        return mtkView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.density = density
        context.coordinator.rotationSpeed = rotationSpeed
        context.coordinator.innerRadius = innerRadius
        context.coordinator.outterRadius = outterRadius
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, MTKViewDelegate {
        var parent: FireflyView
        
        // -------------------------

        var density: Int = 2000
        var rotationSpeed: Float = 1.0
        var innerRadius: Float = 0.2
        var outterRadius: Float = 1.0
        
        // -------------------------

        var pipelineState: MTLRenderPipelineState?
        var commandQueue: MTLCommandQueue?
        var startDate = Date()

        init(_ parent: FireflyView) {
            self.parent = parent

            // -------------------------

            self.density = parent.density
            self.rotationSpeed = parent.rotationSpeed
            self.innerRadius = parent.innerRadius
            self.outterRadius = parent.outterRadius
            
            // -------------------------
    
            let device = MTLCreateSystemDefaultDevice()
            self.commandQueue = device?.makeCommandQueue()
            
            let library = device?.makeDefaultLibrary()
            let pipelineDesc = MTLRenderPipelineDescriptor()
            pipelineDesc.vertexFunction = library?.makeFunction(name: "fireflyVertex")
            pipelineDesc.fragmentFunction = library?.makeFunction(name: "fireflyFragment")
            pipelineDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            
            pipelineDesc.colorAttachments[0].isBlendingEnabled = true
            pipelineDesc.colorAttachments[0].rgbBlendOperation = .add
            pipelineDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            pipelineDesc.colorAttachments[0].destinationRGBBlendFactor = .one

            pipelineState = try? device?.makeRenderPipelineState(descriptor: pipelineDesc)
        }

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let pipelineState = pipelineState,
                  let commandBuffer = commandQueue?.makeCommandBuffer(),
                  let renderPassDescriptor = view.currentRenderPassDescriptor else { return }

            let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor)!
            renderEncoder.setRenderPipelineState(pipelineState)

            var time = Float(Date().timeIntervalSince(startDate))
            var viewport = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
            
            renderEncoder.setVertexBytes(&time, length: MemoryLayout<Float>.size, index: 0)
            renderEncoder.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.size, index: 1)

            var uniforms = SIMD3<Float>(rotationSpeed, innerRadius, outterRadius)
            renderEncoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD3<Float>>.size, index: 2)

            renderEncoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: density)

            renderEncoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    }
}
