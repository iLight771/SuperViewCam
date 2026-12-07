import UIKit
import AVFoundation
import Photos
import BBMetalImage

class ViewController: UIViewController {
    private var camera: CameraSessionManager!
    private var metalView: BBMetalView! // Заменили на BBMetalView
    private var recordButton: UIButton!
    // ... остальные кнопки
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Создаем BBMetalView вместо MTKView
        metalView = BBMetalView(frame: view.bounds)
        view.addSubview(metalView)
        
        camera = CameraSessionManager()
        camera.setup(metalView: metalView) { buffer in
            // Этот коллбэк нам больше не нужен для экрана, 
            // так как BBMetalImage сам рисует на BBMetalView
        }
        
        // ... настройка кнопок ...
    }
    
    @objc private func recordButtonTapped() {
        if isRecording {
            camera.stopRecording()
            // ... анимация ...
        } else {
            camera.startRecording()
            // ... анимация ...
        }
    }
}
