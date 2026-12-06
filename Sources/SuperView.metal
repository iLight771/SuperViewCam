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
    
    float2 uv = in.uv;
    
    // 1. Автоматический поворот в зависимости от того, как держим телефон
    if (aspect < 1.0) {
        uv = float2(uv.y, 1.0 - uv.x); // Вертикально
    }

    // 2. Центрируем
    float2 p = uv - 0.5;

    // 3. Эффект линзы (дисторсия)
    float r2 = dot(p, p);
    float distortion = 1.0 + 0.4 * r2; // 0.4 - сила эффекта
    p *= distortion;

    // 4. Легкий зум (убирает черные края, не искажая пропорции объектов)
    p *= 0.8;

    float2 srcUV = p + 0.5;

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
