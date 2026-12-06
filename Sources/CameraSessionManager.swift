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

        if let connection = output.connection(with: .video) {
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
            // Для записи ставим 4K (или максимально доступное)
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

    @objc private func orientationChanged() {
        guard let connection = output.connection(with: .video) else { return }
        let deviceOrientation = UIDevice.current.orientation
        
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
    
    // --- БЕЗОПАСНАЯ ПОСТ-ОБРАБОТКА ВИДЕО ---
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        guard error == nil else {
            print("Ошибка записи: \(String(describing: error))")
            return
        }
        
        print("Запись завершена. Начинаем наложение эффекта...")
        
        // Создаем папку для временного обработанного видео
        let processedURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("processed.mp4")
        try? FileManager.default.removeItem(at: processedURL)
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.applyEffectToVideo(inputURL: outputFileURL, outputURL: processedURL) { success in
                if success {
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: processedURL)
                    }) { saved, error in
                        if saved { print("Видео с эффектом сохранено!") }
                        else { print("Ошибка галереи: \(String(describing: error))") }
                    }
                }
            }
        }
    }
    
    private func applyEffectToVideo(inputURL: URL, outputURL: URL, completion: @escaping (Bool) -> Void) {
        let asset = AVAsset(url: inputURL)
        
        guard let reader = try? AVAssetReader(asset: asset),
              let videoTrack = asset.tracks(withMediaType: .video).first else {
            completion(false)
            return
        }
        
        // УМЕНЬШАЕМ РАЗРЕШЕНИЕ ДО 1080p ДЛЯ СТАБИЛЬНОСТИ
        let targetWidth: CGFloat = 1080
        let targetHeight: CGFloat = 1920
        
        let readerSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: readerSettings)
        reader.add(readerOutput)
        
        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
            completion(false)
            return
        }
        
        let writerSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: targetWidth,
            AVVideoHeightKey: targetHeight
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerSettings)
        writerInput.expectsMediaDataInRealTime = false
        
        // ИСПОЛЬЗУЕМ АДАПТЕР ДЛЯ БЕЗОПАСНОЙ РАБОТЫ С ПАМЯТЬЮ
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: targetWidth,
                kCVPixelBufferHeightKey as String: targetHeight
            ]
        )
        
        writer.add(writerInput)
        
        // Аудио
        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioWriterInput: AVAssetWriterInput?
        
        if let audioTrack = asset.tracks(withMediaType: .audio).first,
           let aReader = try? AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil) {
            audioReaderOutput = aReader
            reader.add(aReader)
            
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: 44100
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            if writer.canAdd(aInput) {
                writer.add(aInput)
                audioWriterInput = aInput
            }
        }
        
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        reader.startReading()
        
        let videoQueue = DispatchQueue(label: "videoProcessing")
        writerInput.requestMediaDataWhenReady(on: videoQueue) {
            while writerInput.isReadyForMoreMediaData {
                guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else {
                    writerInput.markAsFinished()
                    audioWriterInput?.markAsFinished()
                    writer.finishWriting {
                        DispatchQueue.main.async {
                            completion(writer.status == .completed)
                        }
                    }
                    return
                }
                
                if let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                    var ciImage = CIImage(cvPixelBuffer: imageBuffer)
                    
                    // Масштабируем под 1080p
                    let scale = targetWidth / ciImage.extent.width
                    ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                    
                    let width = ciImage.extent.width
                    let height = ciImage.extent.height
                    
                    // Применяем эффект
                    let filter = CIFilter(name: "CIBumpDistortion")!
                    filter.setValue(ciImage, forKey: kCIInputImageKey)
                    filter.setValue(CIVector(x: width/2, y: height/2), forKey: kCIInputCenterKey)
                    filter.setValue(min(width, height) * 0.6, forKey: kCIInputRadiusKey)
                    filter.setValue(0.4, forKey: kCIInputScaleKey)
                    
                    if let outputImage = filter.outputImage {
                        // Берем буфер из адаптера (он сам управляет памятью)
                        if let pixelBufferPool = adaptor.pixelBufferPool {
                            var pixelBuffer: CVPixelBuffer?
                            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pixelBufferPool, &pixelBuffer)
                            
                            if let buffer = pixelBuffer {
                                self.ciContext.render(outputImage, to: buffer)
                                
                                // Получаем время текущего кадра
                                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                                adaptor.append(buffer, withPresentationTime: time)
                            }
                        }
                    }
                }
            }
            
            // Аудио
            if let aInput = audioWriterInput, let aOutput = audioReaderOutput {
                while aInput.isReadyForMoreMediaData {
                    if let sample = aOutput.copyNextSampleBuffer() {
                        aInput.append(sample)
                    } else {
                        break
                    }
                }
            }
        }
    }
    
    deinit {
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.removeObserver(self)
    }
}
