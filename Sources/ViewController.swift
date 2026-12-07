import UIKit
import AVFoundation
import Photos
import BBMetalImage

class ViewController: UIViewController {
    private var camera: CameraSessionManager!
    private var metalView: BBMetalView!
    private var recordButton: UIButton!
    private var isRecording = false

    override func viewDidLoad() {
        super.viewDidLoad()
        
        metalView = BBMetalView(frame: view.bounds)
        view.addSubview(metalView)
        
        camera = CameraSessionManager()
        camera.setup(metalView: metalView)
        
        recordButton = UIButton(type: .custom)
        recordButton.translatesAutoresizingMaskIntoConstraints = false
        recordButton.layer.cornerRadius = 35
        recordButton.layer.borderWidth = 5
        recordButton.layer.borderColor = UIColor.white.cgColor
        recordButton.backgroundColor = .red
        recordButton.addTarget(self, action: #selector(recordButtonTapped), for: .touchUpInside)
        view.addSubview(recordButton)
        
        NSLayoutConstraint.activate([
            recordButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            recordButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -30),
            recordButton.widthAnchor.constraint(equalToConstant: 70),
            recordButton.heightAnchor.constraint(equalToConstant: 70)
        ])
        
        PHPhotoLibrary.requestAuthorization { _ in }
    }

    @objc private func recordButtonTapped() {
        if isRecording {
            camera.stopRecording()
            recordButton.backgroundColor = .red
            isRecording = false
        } else {
            camera.startRecording()
            recordButton.backgroundColor = .white
            isRecording = true
        }
    }
}
