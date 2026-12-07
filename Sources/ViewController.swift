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
    
    private var focusSquare: UIView!
    private var exposureSlider: UISlider!
    
    private var isRecording = false
    private var isVideoMode = false
    private var hideFocusTimer: Timer?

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
        // Переключатель ФОТО/ВИДЕО
        modeControl = UISegmentedControl(items: ["ФОТО", "ВИДЕО"])
        modeControl.selectedSegmentIndex = 0
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        view.addSubview(modeControl)
        
        // Кнопка записи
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
        
        // Желтый квадрат фокуса
        focusSquare = UIView()
        focusSquare.layer.borderColor = UIColor.yellow.cgColor
        focusSquare.layer.borderWidth = 2
        focusSquare.isHidden = true
        view.addSubview(focusSquare)
        
        // Ползунок яркости (появляется только при тапе)
        exposureSlider = UISlider()
        exposureSlider.minimumValue = -2.0
        exposureSlider.maximumValue = 2.0
        exposureSlider.value = 0.0
        exposureSlider.isHidden = true
        exposureSlider.transform = CGAffineTransform(rotationAngle: -CGFloat.pi / 2) // Делаем вертикальным
        exposureSlider.addTarget(self, action: #selector(exposureChanged), for: .valueChanged)
        view.addSubview(exposureSlider)
        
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
        camera.setVideoMode(isVideo: isVideoMode)
    }
    
    @objc private func exposureChanged() {
        camera.setExposureBias(exposureSlider.value)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        camera.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        camera.stop()
    }

    // --- ОБРАБОТКА ТАПА (ФОКУС + ЯРКОСТЬ) ---
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: metalView)
        
        // Запрещаем фокусировку в нижней панели (где кнопки), чтобы не мешало
        if point.y > view.bounds.height - 120 { return }
        
        let focusPoint = CGPoint(x: point.x / metalView.bounds.width, y: point.y / metalView.bounds.height)
        camera.focus(at: focusPoint)
        
        // Показываем квадрат
        focusSquare.frame = CGRect(x: point.x - 40, y: point.y - 40, width: 80, height: 80)
        focusSquare.isHidden = false
        
        // Показываем ползунок яркости справа от квадрата
        exposureSlider.isHidden = false
        exposureSlider.value = 0.0
        exposureSlider.frame = CGRect(x: point.x + 50, y: point.y - 50, width: 30, height: 100)
        exposureSlider.center = CGPoint(x: point.x + 60, y: point.y)
        
        // Таймер на скрытие через 3 секунды
        hideFocusTimer?.invalidate()
        hideFocusTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            self?.hideFocusUI()
        }
        
        // Анимация квадрата
        focusSquare.transform = CGAffineTransform(scaleX: 1.2, y: 1.2)
        UIView.animate(withDuration: 0.3) {
            self.focusSquare.transform = .identity
        }
    }
    
    private func hideFocusUI() {
        UIView.animate(withDuration: 0.3, animations: {
            self.focusSquare.alpha = 0
            self.exposureSlider.alpha = 0
        }) { _ in
            self.focusSquare.isHidden = true
            self.exposureSlider.isHidden = true
            self.focusSquare.alpha = 1
            self.exposureSlider.alpha = 1
        }
    }

    @objc private func recordButtonTapped() {
        if !isVideoMode {
            if let image = renderer.captureCurrentFrame() {
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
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
