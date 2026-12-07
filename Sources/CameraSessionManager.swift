import AVFoundation
import GPUImage
import UIKit
import Photos

final class CameraSessionManager: NSObject {
    // Камера GPUImage
    private var camera: Camera?
    // Наш фильтр (шейдер)
    private var filter: BasicOperation?
    // Вывод на экран (RenderView)
    private var renderView: RenderView?
    // Запись видео
    private var movieOutput: MovieOutput?
    
    var videoDevice: AVCaptureDevice? // Для зума и фокуса (доступ через GPUImage)
    private var isRecording = false

    // Инициализация (вызывается из ViewController)
    func setup(renderView: RenderView) {
        self.renderView = renderView
        
        do {
            // Создаем камеру (можно указать 1920x1080 или 3840x2160)
            camera = try Camera(sessionPreset: .hd1920x1080)
            
            // Создаем наш кастомный фильтр (используем шейдер из файла SuperView.metal)
            // GPUImage требует передать имя шейдера и количество входов
            filter = BasicOperation(fragmentShader: "fragment_main", numberOfInputs: 1)
            
            // СТРОИМ ЦЕПОЧКУ:
            // 1. Камера -> Фильтр -> Экран
            if let camera = camera, let filter = filter {
                camera --> filter --> renderView
                camera.startCapture()
            }
            
        } catch {
            print("Ошибка инициализации камеры: \(error)")
        }
    }
    
    // --- УПРАВЛЕНИЕ ЗАПИСЬЮ ---
    func startRecording() {
        guard let filter = filter else { return }
        
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("output.mp4")
        try? FileManager.default.removeItem(at: tempURL)
        
        do {
            // Создаем MovieOutput (пишет то, что приходит на него)
            // Важно: размер должен совпадать с размером видео с камеры
            movieOutput = try MovieOutput(URL: tempURL, size: Size(width: 1080, height: 1920))
            
            // ПОДКЛЮЧАЕМ ФИЛЬТР К ЗАПИСИ:
            // Теперь каждый кадр, прошедший через шейдер, будет уходить и на экран, и в файл
            filter --> movieOutput!
            
            movieOutput?.startRecording()
            isRecording = true
            print("Запись начата")
        } catch {
            print("Ошибка начала записи: \(error)")
        }
    }
    
    func stopRecording() {
        guard isRecording, let movieOutput = movieOutput else { return }
        
        movieOutput.finishRecording {
            // Сохраняем готовый файл в галерею
            let url = movieOutput.URL
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { saved, error in
                if saved {
                    print("Видео с эффектом сохранено!")
                } else {
                    print("Ошибка сохранения: \(String(describing: error))")
                }
            }
        }
        isRecording = false
        self.movieOutput = nil
    }
    
    // --- ЗУМ И ФОКУС (через AVCaptureDevice) ---
    func setZoom(level: CGFloat) {
        // GPUImage не предоставляет прямого доступа к зуму, но мы можем найти устройство через AVCaptureDevice
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return }
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = max(1.0, min(level, 15.0))
            device.unlockForConfiguration()
        } catch { print("Ошибка зума: \(error)") }
    }
    
    func focus(at point: CGPoint) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return }
        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            device.unlockForConfiguration()
        } catch { print("Ошибка фокуса: \(error)") }
    }
}
