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
    
    // 1. Центрируем
    float2 p = in.uv - 0.5;
    
    // 2. ЭФФЕКТ SUPERVIEW (как у GoPro)
    // Растягиваем края сильнее, чем центр. 
    // 1.3 и 1.1 - это коэффициенты агрессивности.
    p.x *= 1.0 + 1.3 * abs(p.x);
    p.y *= 1.0 + 1.1 * abs(p.y);
    
    // 3. Заполняем экран (зум)
    p *= 0.65;

    // 4. Возвращаем в UV координаты
    float2 srcUV = p + 0.5;

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    
    // Просто возвращаем пиксель (без черных полос, так как зум 0.65 обрезает всё лишнее)
    return src.sample(s, srcUV);
}
