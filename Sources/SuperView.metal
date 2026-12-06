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
                              constant float &aspect [[buffer(0)]],
                              constant int &orientation [[buffer(1)]]) {
    
    float2 uv = in.uv;
    
    // Поворот UV-координат в зависимости от ориентации телефона
    if (orientation == 1) { // Landscape Left
        uv = float2(uv.y, 1.0 - uv.x);
    } else if (orientation == 2) { // Landscape Right
        uv = float2(1.0 - uv.y, uv.x);
    }
    
    float2 p = uv - 0.5;
    
    // Эффект линзы (GoPro)
    float r2 = dot(p, p);
    float distortion = 1.0 + 0.5 * r2;
    p *= distortion;
    
    p *= 0.75;

    float2 srcUV = p + 0.5;

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
