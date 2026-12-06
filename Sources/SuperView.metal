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
    
    // Центрируем координаты в диапазон [-0.5, 0.5]
    float2 p = in.uv - 0.5;

    // --- ПРИМЕНЯЕМ ЭФФЕКТ SUPERVIEW ---
    // Коэффициенты подобраны так, чтобы центр увеличивался, а края сжимались.
    // Это программная эмуляция широкоугольной линзы GoPro.
    
    // Искажение по X (горизонталь)
    p.x *= 1.0 - 0.35 * fabs(p.x);
    // Искажение по Y (вертикаль)
    p.y *= 1.0 - 0.20 * fabs(p.y);

    // Возвращаем координаты в диапазон [0, 1]
    float2 srcUV = p + 0.5;

    // Отсекаем то, что вышло за края (чтобы не было черных полос)
    if (srcUV.x < 0.0 || srcUV.x > 1.0 || srcUV.y < 0.0 || srcUV.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0); // Черный цвет по краям
    }

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
