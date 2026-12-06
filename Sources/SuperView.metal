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
    
    // 2. Убираем растяжение! Делаем пиксели квадратными.
    // Если экран вытянутый, мы берем центральную часть кадра, чтобы пропорции объектов не ломались.
    p.x *= 1.0; // Больше не умножаем на aspect, чтобы не было сплющивания
    p.y *= 1.0;

    // 3. Радиальная дисторсия (эффект линзы GoPro)
    float r2 = dot(p, p);
    float distortion = 1.0 + 0.5 * r2; // 0.5 - сила эффекта
    p *= distortion;

    // 4. Легкий зум, чтобы убрать черные края
    p *= 0.75;

    // 5. Возвращаем обратно
    float2 srcUV = p + 0.5;

    constexpr sampler s(address::clamp_to_edge, filter: linear);
    return src.sample(s, srcUV);
}
