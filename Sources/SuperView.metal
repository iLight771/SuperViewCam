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
    
    // Центрируем координаты
    float2 p = in.uv - 0.5;
    
    // Корректируем пропорции, чтобы искажение было равномерным
    p.x *= aspect;
    
    // Радиальная дисторсия (эффект объектива GoPro)
    float r2 = dot(p, p);
    float distortion = 1.0 + 0.35 * r2; // 0.35 - сила эффекта
    p *= distortion;
    
    // Легкий зум, чтобы не было черных полей по краям
    p *= 0.85;
    
    // Возвращаем обратно
    p.x /= aspect;
    float2 srcUV = p + 0.5;

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
