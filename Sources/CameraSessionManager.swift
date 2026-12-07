import AVFoundation
import Metal
import CoreVideo
import UIKit
import Photos
import BBMetalImage

final class CameraSessionManager: NSObject {
    private var camera: BBMetalCamera?
    private var filter: BBMetalBaseFilter?
    private var videoWriter: BBMetalVideoWriter?
    
    var videoDevice: AVCaptureDevice?
    private var isRecording = false
    
    // Инициализация камеры и фильтра
    func setup(metalView: BBMetalView) {
        do {
            // Ставим 720p для стабильности
            camera = try BBMetalCamera(sessionPreset: .hd1280x720)
            
            // Находим устройство для управления фокусом
            videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            
            // Фильтр искажения
            filter = BBMetalBulgeFilter(center: .zero, radius: 0.5, scale: 0.5)
            
            if let camera = camera, let filter = filter {
                camera.add(consumer: filter)
                filter.add(consumer: metalView)
                camera.start()
            }
            
            // Включаем автофокус при старте
            do {
                if let device = videoDevice {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    device.unlockForConfiguration()
                }
            } catch { print("Ошибка автофокуса: \(error)") }
            
        } catch {
            print("Ошибка камеры: \(error)")
        }
    }
    
    // Управление записью
    func startRecording() {
        guard let filter = filter, let camera = camera else { return }
        
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        
        do {
            videoWriter = try BBMetalVideoWriter(url: tempURL, frameSize: BBMetalIntSize(width: 720, height: 1280))
            videoWriter?.fps = 60
            
            filter.add(consumer: videoWriter!)
            camera.audioConsumer = videoWriter!
            
            videoWriter?.start()
            isRecording = true
        } catch {
            print("Ошибка записи: \(error)")
        }
    }
    
    func stopRecording() {
        guard isRecording, let writer = videoWriter else { return }
        
        writer.finish {
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: writer.url)
            }) { saved, error in
                if saved { print("Видео с эффектом сохранено!") }
            }
        }
        isRecording = false
        videoWriter = nil
    }
    
    // --- ФОКУС, ЗУМ, ЭКСПОЗИЦИЯ ---
    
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
    
    func start() { camera?.start() }
    func stop() { camera?.stop() }
    func setVideoMode(isVideo: Bool) { /* Режим всегда один */ }
}
