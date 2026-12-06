import UIKit
import MetalKit
import AVFoundation
import Photos

class ViewController: UIViewController {
    private var camera: CameraSessionManager!
    private var renderer: MetalRenderer!
    private var metalView: MTKView!
    private var recordButton: UIButton!
    private var modeControl: UISegmentedControl!
    private var innerCircle: UIView!
    
    private var isRecording = false
    private var isVideoMode = false

    // Принудительно поворачиваем экран в горизонталь
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return .landscapeRight
    }
    override var shouldAutorotate: Bool {
        return false
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupMetalView()
        setupUI()
        
        renderer = MetalRenderer(metalView: metalView)
        camera = CameraSessionManager()
        
        camera.onSampleBuffer = { [weak self] buffer in
            self?.renderer.update(with: buffer)
        }
        
        camera.configure()
        
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        metalView.addGestureRecognizer(tapGesture)
        
        PHPhotoLibrary.requestAuthorization { _ in }
    }

    private func setupMetalView() {
        metalView = MTKView(frame: view.bounds)
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(metalView)
    }
    
    private func setupUI() {
        modeControl = UISegmentedControl(items: ["ФОТО", "ВИДЕО"])
        modeControl.selectedSegmentIndex = 0
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        view.addSubview(modeControl)
        
        recordButton = UIButton(type: .custom)
        recordButton.translatesAutoresizingMaskIntoConstraints = false
        recordButton.layer.cornerRadius = 35
        recordButton.layer.borderWidth = 5
        recordButton.layer.borderColor = UIColor.white.cgColor
        recordButton.backgroundColor = .clear
        
        innerCircle = UIView()
        innerCircle.backgroundColor = .red
        innerCircle.layer.cornerRadius = 25
        innerCircle.isUserInteractionEnabled = false
        innerCircle.translatesAutoresizingMaskIntoConstraints = false
        recordButton.addSubview(innerCircle)
        
        NSLayoutConstraint.activate([
            innerCircle.centerXAnchor.constraint(equalTo: recordButton.centerXAnchor),
            innerCircle.centerYAnchor.constraint(equalTo: recordButton.centerYAnchor),
            innerCircle.widthAnchor.constraint(equalToConstant: 50),
            innerCircle.heightAnchor.constraint(equalToConstant: 50)
        ])
        
        recordButton.addTarget(self, action: #selector(recordButtonTapped), for: .touchUpInside)
        view.addSubview(recordButton)
        
        NSLayoutConstraint.activate([
            modeControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            modeControl.bottomAnchor.constraint(equalTo: recordButton.topAnchor, constant: -20),
            recordButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            recordButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -30),
            recordButton.widthAnchor.constraint(equalToConstant: 70),
            recordButton.heightAnchor.constraint(equalToConstant: 70)
        ])
    }

    @objc private func modeChanged() {
        isVideoMode = modeControl.selectedSegmentIndex == 1
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        camera.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        camera.stop()
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: metalView)
        let focusPoint = CGPoint(x: point.x / metalView.bounds.width, y: point.y / metalView.bounds.height)
        camera.focus(at: focusPoint)
        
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
            if let buffer = renderer.currentPixelBuffer {
                camera.takePhoto(from: buffer)
            }
            UIView.animate(withDuration: 0.1, animations: {
                self.recordButton.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
            }) { _ in
                UIView.animate(withDuration: 0.1) { self.recordButton.transform = .identity }
            }
        } else {
            if isRecording {
                camera.stopRecording()
                isRecording = false
                innerCircle.layer.cornerRadius = 25
                UIView.animate(withDuration: 0.2) { self.innerCircle.transform = .identity }
            } else {
                camera.startRecording()
                isRecording = true
                innerCircle.layer.cornerRadius = 10
                UIView.animate(withDuration: 0.2) { self.innerCircle.transform = CGAffineTransform(scaleX: 0.6, y: 0.6) }
            }
        }
    }
}
