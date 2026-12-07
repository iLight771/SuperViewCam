import AVFoundation
import Metal
import CoreVideo
import UIKit
import CoreImage
import Photos

final class CameraSessionManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "camera.queue")
    
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var videoDevice: AVCaptureDevice?
    
    var useAIEnhancement = false
    private var isVideoMode = false
    
    private let ciContext = CIContext()

    func configure() {
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let videoInput = try? AVCaptureDeviceInput(device: device) else { return }
        
        self.videoDevice = device
        if session.canAddInput(videoInput) { session.addInput(videoInput) }

        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice) {
            if session.canAddInput(audioInput) {
                session.addInput(audioInput)
            }
        }

        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        
        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }

        // ЖЕСТКО ФИКСИРУЕМ ПОВОРОТ ДЛЯ ВИДЕО И ПРЕВЬЮ
        if let connection = output.connection(with: .video) {
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
        }
        if let connection = movieOutput.connection(with: .video) {
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
        }
        
        do {
            try device.lockForConfiguration()
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            device.unlockForConfiguration()
        } catch { print("Ошибка автофокуса: \(error)") }
        
        NotificationCenter.default.addObserver(self, selector: #selector(orientationChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()

        session.commitConfiguration()
    }
    
    func setVideoMode(isVideo: Bool) {
        guard self.isVideoMode != isVideo else { return }
        self.isVideoMode = isVideo
        
        session.beginConfiguration()
        
        if isVideo {
            // Включаем 4K 60fps
            if session.canSetSessionPreset(.hd4K3840x2160) {
                session.sessionPreset = .hd4K3840x2160
            } else {
                session.sessionPreset = .high
            }
            
            if let device = videoDevice {
                var bestFormat: AVCaptureDevice.Format? = nil
                var maxFps: Double = 0
                
                for format in device.formats {
                    let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                    if dimensions.width >= 1920 {
                        for range in format.videoSupportedFrameRateRanges {
                            if range.maxFrameRate >= 60.0 && range.maxFrameRate > maxFps {
                                maxFps = range.maxFrameRate
                                bestFormat = format
                            }
                        }
                    }
                }
                
                if let format = bestFormat {
                    do {
                        try device.lockForConfiguration()
                        device.activeFormat = format
                        let targetFps = min(60.0, maxFps)
                        let duration = CMTime(value: 1, timescale: CMTimeScale(targetFps))
                        device.activeVideoMinFrameDuration = duration
                        device.activeVideoMaxFrameDuration = duration
                        device.unlockForConfiguration()
                    } catch { print("Ошибка настройки 60fps: \(error)") }
                }
            }
        } else {
            session.sessionPreset = .hd1920x1080
            if let device = videoDevice {
                do {
                    try device.lockForConfiguration()
                    device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
                    device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
                    device.unlockForConfiguration()
                } catch { print("Ошибка сброса FPS: \(error)") }
            }
        }
        
        session.commitConfiguration()
    }

    // Поворачиваем соединения при повороте телефона
    @objc private func orientationChanged() {
        let deviceOrientation = UIDevice.current.orientation
        
        if let connection = output.connection(with: .video) {
            if connection.isVideoOrientationSupported {
                switch deviceOrientation {
                case .portrait: connection.videoOrientation = .portrait
                case .landscapeLeft: connection.videoOrientation = .landscapeRight
                case .landscapeRight: connection.videoOrientation = .landscapeLeft
                case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
                default: break
                }
            }
        }
        
        if let connection = movieOutput.connection(with: .video) {
            if connection.isVideoOrientationSupported {
                switch deviceOrientation {
                case .portrait: connection.videoOrientation = .portrait
                case .landscapeLeft: connection.videoOrientation = .landscapeRight
                case .landscapeRight: connection.videoOrientation = .landscapeLeft
                case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
                default: break
                }
            }
        }
    }

    func start() {
        DispatchQueue.global(qos: .userInitiated).async { 
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        session.stopRunning()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        onSampleBuffer?(sampleBuffer)
    }

    func setZoom(level: CGFloat) {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            let zoomFactor = max(1.0, min(level, 15.0))
            device.videoZoomFactor = zoomFactor
            device.unlockForConfiguration()
        } catch { print("Ошибка зума: \(error)") }
    }
    
    func setExposureBias(_ bias: Float) {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            let clampedBias = max(-2.0, min(bias, 2.0))
            device.setExposureTargetBias(clampedBias, completionHandler: nil)
            device.unlockForConfiguration()
        } catch { print("Ошибка экспозиции: \(error)") }
    }

    func focus(at point: CGPoint) {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        try? device.lockForConfiguration()
                        device.focusMode = .continuousAutoFocus
                        device.unlockForConfiguration()
                    }
                }
            }
            if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch { print("Ошибка фокуса: \(error)") }
    }

    func startRecording() {
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        movieOutput.startRecording(to: tempURL, recordingDelegate: self)
    }

    func stopRecording() {
        movieOutput.stopRecording()
    }
    
    // Сохранение видео
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        guard error == nil else { return }
        
        // Сохраняем оригинальное видео в галерею
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputFileURL)
        }) { saved, error in
            if saved { print("Видео сохранено!") }
        }
    }
    
    deinit {
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.removeObserver(self)
    }
}
