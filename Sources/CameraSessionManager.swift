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

        session.commitConfiguration()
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

    // --- СОХРАНЕНИЕ ФОТО С ПРАВИЛЬНЫМ ЭФФЕКТОМ ---
    func takePhoto(from pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let width = ciImage.extent.width
        let height = ciImage.extent.height
        
        // Применяем тот же эффект, что и в шейдере
        let filter = CIFilter(name: "CIBumpDistortion")!
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: width/2, y: height/2), forKey: kCIInputCenterKey)
        filter.setValue(min(width, height) * 0.6, forKey: kCIInputRadiusKey)
        filter.setValue(0.35, forKey: kCIInputScaleKey)
        
        guard var outputImage = filter.outputImage else { return }
        
        // Легкая обрезка (зум), чтобы убрать черные края, сохраняя пропорции 16:9
        let cropRect = CGRect(x: width * 0.075, y: height * 0.075, width: width * 0.85, height: height * 0.85)
        outputImage = outputImage.cropped(to: cropRect)
        outputImage = outputImage.transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))
        
        // Рендерим в UIImage
        guard let cgImage = ciContext.createCGImage(outputImage, from: outputImage.extent) else { return }
        
        // Определяем ориентацию
        let deviceOrientation = UIDevice.current.orientation
        var finalImage: UIImage
        
        if deviceOrientation == .landscapeLeft {
            finalImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        } else if deviceOrientation == .landscapeRight {
            finalImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .left)
        } else {
            finalImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        }
        
        UIImageWriteToSavedPhotosAlbum(finalImage, nil, nil, nil)
        print("Фото сохранено")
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
}
