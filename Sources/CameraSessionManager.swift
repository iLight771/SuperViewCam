import AVFoundation
import Metal
import CoreVideo
import UIKit
import CoreImage
import CoreML
import Vision
import Photos

final class CameraSessionManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "camera.queue")
    
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var videoDevice: AVCaptureDevice?
    
    // Флаг для ИИ
    var useAIEnhancement = false
    
    private let ciContext = CIContext()

    func configure() {
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        
        self.videoDevice = device
        if session.canAddInput(input) { session.addInput(input) }

        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        
        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }

        if let connection = output.connection(with: .video) {
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait 
            }
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(orientationChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()

        session.commitConfiguration()
    }

    @objc private func orientationChanged() {
        guard let connection = output.connection(with: .video) else { return }
        let deviceOrientation = UIDevice.current.orientation
        
        if connection.isVideoOrientationSupported {
            switch deviceOrientation {
            case .portrait:
                connection.videoOrientation = .portrait
            case .landscapeLeft:
                connection.videoOrientation = .landscapeRight
            case .landscapeRight:
                connection.videoOrientation = .landscapeLeft
            case .portraitUpsideDown:
                connection.videoOrientation = .portraitUpsideDown
            default:
                break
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

    // --- ЗУМ ---
    func setZoom(level: CGFloat) {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            // Ограничиваем зум от 1.0 до 15.0
            let zoomFactor = max(1.0, min(level, 15.0))
            device.videoZoomFactor = zoomFactor
            device.unlockForConfiguration()
        } catch { print("Ошибка зума: \(error)") }
    }

    func focus(at point: CGPoint) {
        guard let device = videoDevice else { return }
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch { print("Ошибка фокуса: \(error)") }
    }

    func takePhoto(from pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let width = ciImage.extent.width
        let height = ciImage.extent.height
        
        // 1. Применяем эффект линзы
        let filter = CIFilter(name: "CIBumpDistortion")!
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: width/2, y: height/2), forKey: kCIInputCenterKey)
        filter.setValue(min(width, height) * 0.6, forKey: kCIInputRadiusKey)
        filter.setValue(0.4, forKey: kCIInputScaleKey)
        
        guard var outputImage = filter.outputImage else { return }
        
        // 2. Обрезаем
        let cropRect = CGRect(x: width * 0.1, y: height * 0.1, width: width * 0.8, height: height * 0.8)
        outputImage = outputImage.cropped(to: cropRect)
        outputImage = outputImage.transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))
        
        guard let cgImage = ciContext.createCGImage(outputImage, from: outputImage.extent) else { return }
        
        var finalImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: getOrientation())
        
        // 3. ИИ ОБРАБОТКА (если включена)
        if useAIEnhancement {
            finalImage = applyAIEnhancement(to: finalImage) ?? finalImage
        }
        
        UIImageWriteToSavedPhotosAlbum(finalImage, nil, nil, nil)
    }

    private func getOrientation() -> UIImage.Orientation {
        switch UIDevice.current.orientation {
        case .portrait: return .right
        case .landscapeLeft: return .up
        case .landscapeRight: return .down
        default: return .right
        }
    }

    // --- ЗАГЛУШКА ДЛЯ ИИ ---
    private func applyAIEnhancement(to image: UIImage) -> UIImage? {
        // ВАЖНО: Здесь будет код для Core ML.
        // Пока что мы просто повышаем резкость и контраст стандартными средствами,
        // чтобы ты увидел разницу.
        
        guard let ciImage = CIImage(image: image) else { return nil }
        
        let sharpenFilter = CIFilter(name: "CISharpenLuminance")!
        sharpenFilter.setValue(ciImage, forKey: kCIInputImageKey)
        sharpenFilter.setValue(0.8, forKey: kCIInputSharpnessKey) // Сила резкости
        
        guard let output = sharpenFilter.outputImage,
              let cgImage = ciContext.createCGImage(output, from: output.extent) else { return nil }
        
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }

    func startRecording() {
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        movieOutput.startRecording(to: tempURL, recordingDelegate: self)
    }

    func stopRecording() {
        movieOutput.stopRecording()
    }
    
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        guard error == nil else { return }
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
