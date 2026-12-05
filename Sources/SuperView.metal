#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

static float2 superview(float2 uv) {
    uv.x *= 1.0 - 0.48 * fabs(uv.x);
    uv.x *= 0.943396 * (1.0 + 0.157895 * fabs(uv.x));
    uv.y *= 0.943396 * (1.0 + 0.060000 * fabs(uv.y * 2.0));
    return uv;
}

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
    float2 p = in.uv - 0.5;
    p.x *= aspect;

    float2 pp = p;
    for (int i = 0; i < 12; i++) {
        float2 dp = superview(pp);
        float2 diff = dp - p;
        if (length(diff) < 1e-6) break;
        pp -= diff;
    }

    float2 srcUV = pp + 0.5;
    srcUV.x /= aspect;

    if (srcUV.x < 0 || srcUV.x > 1 || srcUV.y < 0 || srcUV.y > 1)
        return float4(0, 0, 0, 1);

    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return src.sample(s, srcUV);
}
