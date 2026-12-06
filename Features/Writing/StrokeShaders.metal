#include <metal_stdlib>
#include "ShaderTypes/StrokeShaderTypes.h"
using namespace metal;

struct StrokeUniforms {
    float2 viewportSize;
};

struct StrokeVertexOut {
    float4 position [[position]];
    float4 color;
    float2 localCoord;
    float halfWidth;
};

vertex StrokeVertexOut strokeVertexShader(
    uint vertexID [[vertex_id]],
    constant StrokeMetalVertex *vertices [[buffer(0)]],
    constant StrokeUniforms &uniforms [[buffer(1)]]
) {
    StrokeVertexOut out;
    StrokeMetalVertex inVert = vertices[vertexID];

    float ndcX = (inVert.position.x / max(uniforms.viewportSize.x, 1.0)) * 2.0 - 1.0;
    float ndcY = 1.0 - (inVert.position.y / max(uniforms.viewportSize.y, 1.0)) * 2.0;

    out.position = float4(ndcX, ndcY, 0.0, 1.0);
    out.color = inVert.color;
    out.localCoord = inVert.localCoord;
    out.halfWidth = inVert.halfWidth;
    return out;
}

fragment float4 strokeFragmentShader(StrokeVertexOut in [[stage_in]]) {
    // 屏幕空间像素导数抗锯齿：在任意缩放与线宽下稳定提供 1px+ 亚像素平滑羽化，消除锯齿与过虚光晕
    float radialDist = length(in.localCoord);
    float signedDist = radialDist - max(in.halfWidth, 0.25);
    float aaWidth = max(fwidth(signedDist), 0.35);
    float edgeAlpha = 1.0 - smoothstep(-aaWidth * 0.55, aaWidth * 0.65, signedDist);
    float outAlpha = in.color.a * edgeAlpha;
    return float4(in.color.rgb * outAlpha, outAlpha);
}

struct QuadVertexOut {
    float4 position [[position]];
    float2 texCoord;
};

vertex QuadVertexOut blitQuadVertexShader(uint vertexID [[vertex_id]]) {
    constexpr float2 positions[6] = {
        float2(-1.0, -1.0), float2( 1.0, -1.0), float2(-1.0,  1.0),
        float2( 1.0, -1.0), float2( 1.0,  1.0), float2(-1.0,  1.0)
    };
    constexpr float2 texCoords[6] = {
        float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0),
        float2(1.0, 1.0), float2(1.0, 0.0), float2(0.0, 0.0)
    };
    QuadVertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.texCoord = texCoords[vertexID];
    return out;
}

fragment float4 blitQuadFragmentShader(
    QuadVertexOut in [[stage_in]],
    texture2d<float> cachedLayer [[texture(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear);
    return cachedLayer.sample(s, in.texCoord);
}
