import AVFoundation
import Metal
import CoreVideo
import UIKit
import Photos
import BBMetalImage

final class CameraSessionManager: NSObject {
    // Камера из библиотеки BBMetalImage
    private var camera: BBMetalCamera?
    // Фильтр (нам нужен эффект линзы)
    private var filter: BBMetalBaseFilter?
    // Запись видео
    private var videoWriter: BBMetalVideoWriter?
    
    var videoDevice: AVCaptureDevice?
    private var isRecording = false
    
    // Функция для инициализации
    func setup(metalView: BBMetalView, onSampleBuffer: @escaping (CMSampleBuffer) -> Void) {
        do {
            // 1. Создаем камеру (можно указать 720p или 1080p)
            camera = try BBMetalCamera(sessionPreset: .hd1280x720)
            
            // 2. Создаем фильтр искажения (Barrel Distortion / Bulge)
            // В BBMetalImage есть фильтр BBMetalBulgeFilter
            filter = BBMetalBulgeFilter(center: .zero, radius: 0.5, scale: 0.5)
            
            // 3. Строим цепочку: Камера -> Фильтр -> Экран
            if let camera = camera, let filter = filter {
                camera.add(consumer: filter)
                filter.add(consumer: metalView)
                
                // Включаем камеру
                camera.start()
            }
        } catch {
            print("Ошибка инициализации BBMetalImage: \(error)")
        }
    }
    
    func startRecording() {
        guard let filter = filter else { return }
        
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        
        do {
            // Создаем писатель видео (720p 30fps или 60fps)
            videoWriter = try BBMetalVideoWriter(url: tempURL, frameSize: BBMetalIntSize(width: 720, height: 1280))
            videoWriter?.fps = 60
            
            // ПОДКЛЮЧАЕМ ФИЛЬТР К ЗАПИСИ
            // Теперь все, что проходит через фильтр, пишется в файл
            filter.add(consumer: videoWriter!)
            
            videoWriter?.start()
            isRecording = true
        } catch {
            print("Ошибка записи: \(error)")
        }
    }
    
    func stopRecording() {
        guard isRecording, let writer = videoWriter else { return }
        writer.finish {
            // Сохраняем видео в галерею
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: writer.url)
            }) { saved, error in
                if saved { print("Видео с эффектом сохранено!") }
            }
        }
        isRecording = false
        videoWriter = nil
    }
    
    // ... методы зума и фокуса (оставляем как были, они не зависят от библиотеки)
}
