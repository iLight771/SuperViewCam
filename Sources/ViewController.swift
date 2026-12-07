import UIKit
import GPUImage
import AVFoundation
import Photos

class ViewController: UIViewController {
    private var cameraManager: CameraSessionManager!
    private var renderView: RenderView!
    
    private var recordButton: UIButton!
    private var modeControl: UISegmentedControl!
    private var innerCircle: UIView!
    
    private var zoomSlider: UISlider!
    private var zoomLabel: UILabel!
    
    private var isRecording = false
    private var isVideoMode = false

    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Создаем RenderView (замена MetalView)
        renderView = RenderView(frame: view.bounds)
        view.addSubview(renderView)
        
        // Инициализируем камеру и передаем ей RenderView
        cameraManager = CameraSessionManager()
        cameraManager.setup(renderView: renderView)
        
        setupUI()
        
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        renderView.addGestureRecognizer(tapGesture)
        
        PHPhotoLibrary.requestAuthorization { _ in }
    }

    private func setupUI() {
        // (Здесь остается весь твой старый код для кнопок, слайдеров и т.д.)
        // ... [скопируй блок setupUI из предыдущего ViewController] ...
        // В методе modeChanged() оставь вызов camera.setVideoMode (если хочешь, можем добавить переключение качества позже)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: renderView)
        let focusPoint = CGPoint(x: point.x / renderView.bounds.width, y: point.y / renderView.bounds.height)
        cameraManager.focus(at: focusPoint)
        
        // (Анимация квадратика фокуса)
        let focusSquare = UIView(frame: CGRect(x: point.x - 40, y: point.y - 40, width: 80, height: 80))
        focusSquare.layer.borderColor = UIColor.yellow.cgColor
        focusSquare.layer.borderWidth = 2
        view.addSubview(focusSquare)
        UIView.animate(withDuration: 0.5, animations: {
            focusSquare.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
            focusSquare.alpha = 0
        }) { _ in focusSquare.removeFromSuperview() }
    }

    @objc private func recordButtonTapped() {
        if !isVideoMode {
            // Для фото (пока оставим как было, или сделаем скриншот RenderView)
            // ...
        } else {
            if isRecording {
                cameraManager.stopRecording()
                isRecording = false
                innerCircle.layer.cornerRadius = 25
                UIView.animate(withDuration: 0.2) { self.innerCircle.transform = .identity }
            } else {
                cameraManager.startRecording()
                isRecording = true
                innerCircle.layer.cornerRadius = 10
                UIView.animate(withDuration: 0.2) { self.innerCircle.transform = CGAffineTransform(scaleX: 0.6, y: 0.6) }
            }
        }
    }
}
