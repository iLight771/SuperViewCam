# SuperViewCam

Камера с программным эффектом SuperView (как у GoPro) на UIKit + Metal.

## Сборка

Пуш в `main` запускает GitHub Actions, который собирает `.ipa` и кладёт его в артефакты.

## Установка на iPhone 8

1. Скачай артефакт `SuperViewCam-ipa` из Actions.
2. Распакуй `.ipa` (это zip).
3. Установи через AltStore / SideStore / Sideloadly с бесплатным Apple ID.
4. Бесплатная подпись живёт 7 дней — переподписывай.

## Структура

- `Sources/CameraSessionManager.swift` — захват с широкоугольной камеры (на iPhone 8 другой нет).
- `Sources/MetalRenderer.swift` — рендер кадров в MTKView.
- `Sources/SuperView.metal` — шейдер нелинейного растяжения.
