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
    
    // 2. Сила эффекта "рыбий глаз" (чем больше, тем сильнее гнет)
    float strength = 0.75; 
    
    // 3. Формула бочкообразного искажения (GoPro SuperView)
    float r2 = dot(p, p); // Квадрат расстояния от центра
    p *= (1.0 + strength * r2);
    
    // 4. Возвращаем обратно
    float2 srcUV = p + 0.5;
    
    // 5. Если вышли за края — рисуем ЧЕРНЫЙ цвет (как объектив камеры)
    if (srcUV.x < 0.0 || srcUV.x > 1.0 || srcUV.y < 0.0 || srcUV.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }

    constexpr sampler s(address::clamp_to_zero, filter::linear);
    return src.sample(s, srcUV);
}
