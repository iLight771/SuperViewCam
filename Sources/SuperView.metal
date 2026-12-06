#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(uint vid [[vertex_id]]) {
    float2 positions[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) };
    float2 uvs[4] = { float2(0,1), float2(1,1), float2(0,0), float2(1,0) };
    VertexOut out;
    out.position = float4(positions[vid], 0, 1);
    out.uv = uvs[vid];
    return out;
}

fragment float4 fragment_main(VertexOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              constant float &aspect [[buffer(0)]]) {
    
    // 1. Центрируем координаты
    float2 p = in.uv - 0.5;
    
    // 2. Убираем жесткую привязку к пропорциям, чтобы не было сплющивания
    // Просто слегка корректируем по X и Y
    p.x *= 1.0;
    p.y *= 1.0;
    
    // 3. МОЩНОЕ ИСКАЖЕНИЕ (Эффект GoPro)
    // Коэффициенты 1.5 и 1.2 дают сильный "рыбий глаз"
    p.x *= 1.0 + 1.5 * (p.x * p.x);
    p.y *= 1.0 + 1.2 * (p.y * p.y);
    
    // 4. ЗУМ (Увеличение), чтобы заполнить экран и убить черные края
    // Чем меньше число, тем сильнее зум. 0.65 = увеличение примерно на 35%
    p *= 0.65; 

    // 5. Возвращаем координаты
    float2 srcUV = p + 0.5;

    // 6. Строгая проверка (если вдруг вылезли за пределы, красим в черный, но зум должен это скрыть)
    if (srcUV.x < 0.0 || srcUV.x > 1.0 || srcUV.y < 0.0 || srcUV.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
