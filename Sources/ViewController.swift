import UIKit
import MetalKit
import AVFoundation

class ViewController: UIViewController {
    private var camera: CameraSessionManager!
    private var renderer: MetalRenderer!
    private var metalView: MTKView!

    override func viewDidLoad() {
        super.viewDidLoad()
        metalView = MTKView(frame: view.bounds)
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(metalView)

        renderer = MetalRenderer(metalView: metalView)
        camera = CameraSessionManager()
        camera.onSampleBuffer = { [weak self] buffer in
            self?.renderer.update(with: buffer)
        }
        camera.configure()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        camera.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        camera.stop()
    }
}
