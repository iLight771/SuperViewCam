import AVFoundation
import Metal
import CoreVideo
import UIKit
import CoreImage
import Photos

final class CameraSessionManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "camera.queue")
    
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var videoDevice: AVCaptureDevice?
    
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var isRecording = false
    private var videoURL: URL?
    
    // Контекст для обработки фото (Core Image)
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

        if let conn = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
            } else {
                if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
            }
        }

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
        
        if isRecording, let writer = assetWriter, let input = videoInput {
            if writer.status == .writing && input.isReadyForMoreMediaData {
                if let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                    let time = CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 600)
                    input.append(CMSampleBufferCreate(
                        allocator: kCFAllocatorDefault,
                        dataBuffer: imageBuffer,
                        dataReady: true,
                        makeDataReadyCallback: nil,
                        refcon: nil,
                        formatDescription: CMSampleBufferGetFormatDescription(sampleBuffer),
                        sampleCount: 1,
                        sampleTimingEntryCount: 1,
                        sampleTimingArray: [CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: time, decodeTimeStamp: .invalid)],
                        sampleSizeEntryCount: 0,
                        sampleSizeArray: nil,
                        sampleBufferOut: nil
                    )!)
                }
            }
        }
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

    // --- ФОТО С ЭФФЕКТОМ ---
    func takePhoto(from pixelBuffer: CVPixelBuffer) {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        
        // Применяем тот же эффект, что и на экране
        let filter = CIFilter(name: "CIBumpDistortion")
        filter?.setValue(ciImage, forKey: kCIInputImageKey)
        filter?.setValue(CIVector(x: ciImage.extent.midX, y: ciImage.extent.midY), forKey: kCIInputCenterKey)
        filter?.setValue(min(ciImage.extent.width, ciImage.extent.height) * 0.8, forKey: kCIInputRadiusKey)
        filter?.setValue(0.45, forKey: kCIInputScaleKey) // Сила эффекта
        
        guard let outputImage = filter?.outputImage,
              let cgImage = ciContext.createCGImage(outputImage, from: outputImage.extent) else { return }
        
        // Поворачиваем фото для правильной ориентации
        let finalImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        UIImageWriteToSavedPhotosAlbum(finalImage, nil, nil, nil)
    }

    // --- ВИДЕО С ЭФФЕКТОМ ---
    func startRecording() {
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        videoURL = tempURL
        
        do {
            assetWriter = try AVAssetWriter(outputURL: tempURL, fileType: .mp4)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 1080,
                AVVideoHeightKey: 1920
            ]
            videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            videoInput?.expectsMediaDataInRealTime = true
            
            if let input = videoInput, assetWriter!.canAdd(input) {
                assetWriter!.add(input)
            }
            
            assetWriter?.startWriting()
            assetWriter?.startSession(atSourceTime: CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 600))
            isRecording = true
        } catch { print("Ошибка записи: \(error)") }
    }

    func stopRecording() {
        isRecording = false
        videoInput?.markAsFinished()
        assetWriter?.finishWriting { [weak self] in
            guard let self = self, let url = self.videoURL else { return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { saved, error in
                if saved { print("Видео сохранено!") }
            }
        }
    }
}
