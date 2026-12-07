import AVFoundation
import Metal
import CoreVideo
import UIKit
import CoreImage
import Photos

final class CameraSessionManager: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    
    private let output = AVCaptureVideoDataOutput()
    private let videoRecordingOutput = AVCaptureVideoDataOutput()
    
    private let movieOutput = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "camera.queue")
    private let recordingQueue = DispatchQueue(label: "recording.queue")
    
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var videoDevice: AVCaptureDevice?
    
    var useAIEnhancement = false
    private var isVideoMode = false
    private var isRecording = false
    
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var recordingURL: URL?
    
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

        // Выход для превью
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }
        
        // Выход для записи
        videoRecordingOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoRecordingOutput.alwaysDiscardsLateVideoFrames = true
        videoRecordingOutput.setSampleBufferDelegate(self, queue: recordingQueue)
        if session.canAddOutput(videoRecordingOutput) { session.addOutput(videoRecordingOutput) }

        if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait 
        }
        if let connection = videoRecordingOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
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
    
    // --- ВКЛЮЧАЕМ 60 FPS ---
    func setVideoMode(isVideo: Bool) {
        guard self.isVideoMode != isVideo else { return }
        self.isVideoMode = isVideo
        
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080
        
        if let device = videoDevice {
            var bestFormat: AVCaptureDevice.Format? = nil
            var maxFps: Double = 0
            
            for format in device.formats {
                let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                if dimensions.width >= 1920 && dimensions.height >= 1080 {
                    for range in format.videoSupportedFrameRateRanges {
                        // Ищем формат, который поддерживает 60 FPS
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
                    // Принудительно ставим 60 FPS
                    let duration = CMTime(value: 1, timescale: 60)
                    device.activeVideoMinFrameDuration = duration
                    device.activeVideoMaxFrameDuration = duration
                    device.unlockForConfiguration()
                } catch { print("Ошибка настройки 60fps: \(error)") }
            } else {
                // Если 60 FPS нет, ставим 30
                do {
                    try device.lockForConfiguration()
                    device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
                    device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
                    device.unlockForConfiguration()
                } catch { print("Ошибка настройки 30fps: \(error)") }
            }
        }
        session.commitConfiguration()
    }

    @objc private func orientationChanged() {
        let deviceOrientation = UIDevice.current.orientation
        
        for connection in [output.connection(with: .video), videoRecordingOutput.connection(with: .video)] {
            guard let conn = connection, conn.isVideoOrientationSupported else { continue }
            
            switch deviceOrientation {
            case .portrait: conn.videoOrientation = .portrait
            case .landscapeLeft: conn.videoOrientation = .landscapeRight
            case .landscapeRight: conn.videoOrientation = .landscapeLeft
            case .portraitUpsideDown: conn.videoOrientation = .portraitUpsideDown
            default: break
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
        if output == self.output {
            onSampleBuffer?(sampleBuffer)
        }
        
        if output == self.videoRecordingOutput && isRecording {
            guard let writer = assetWriter,
                  let adaptor = pixelBufferAdaptor,
                  let input = videoInput,
                  writer.status == .writing,
                  input.isReadyForMoreMediaData,
                  let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            
            var ciImage = CIImage(cvPixelBuffer: imageBuffer)
            let width = ciImage.extent.width
            let height = ciImage.extent.height
            
            // Эффект линзы
            let filter = CIFilter(name: "CIBumpDistortion")!
            filter.setValue(ciImage, forKey: kCIInputImageKey)
            filter.setValue(CIVector(x: width/2, y: height/2), forKey: kCIInputCenterKey)
            filter.setValue(min(width, height) * 0.6, forKey: kCIInputRadiusKey)
            filter.setValue(0.4, forKey: kCIInputScaleKey)
            
            guard let outputImage = filter.outputImage,
                  let pool = adaptor.pixelBufferPool else { return }
            
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
            
            guard let buffer = pixelBuffer else { return }
            ciContext.render(outputImage, to: buffer)
            
            let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            adaptor.append(buffer, withPresentationTime: time)
        }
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

    // --- ЗАПИСЬ ВИДЕО 60 FPS ---
    func startRecording() {
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        recordingURL = tempURL
        
        do {
            assetWriter = try AVAssetWriter(outputURL: tempURL, fileType: .mp4)
            
            // Настройки для 1080p 60fps
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 1080,
                AVVideoHeightKey: 1920,
                AVVideoExpectedSourceFrameRateKey: 60, // Указываем 60 FPS
                AVVideoMaxKeyFrameIntervalKey: 60
            ]
            
            videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            videoInput?.expectsMediaDataInRealTime = true
            
            let sourceAttributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 1080,
                kCVPixelBufferHeightKey as String: 1920
            ]
            
            pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoInput!,
                sourcePixelBufferAttributes: sourceAttributes
            )
            
            if let input = videoInput, assetWriter!.canAdd(input) {
                assetWriter!.add(input)
            }
            
            let transform = CGAffineTransform(rotationAngle: .pi / 2)
            videoInput?.transform = transform
            
            assetWriter?.startWriting()
            assetWriter?.startSession(atSourceTime: CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 600))
            
            isRecording = true
        } catch {
            print("Ошибка записи: \(error)")
        }
    }

    func stopRecording() {
        isRecording = false
        videoInput?.markAsFinished()
        
        assetWriter?.finishWriting { [weak self] in
            guard let self = self, let url = self.recordingURL else { return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { saved, error in
                if saved { print("Видео с эффектом сохранено!") }
            }
        }
    }
    
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {}
    
    deinit {
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.removeObserver(self)
    }
}
