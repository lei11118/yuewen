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
    // 真实屏幕像素导数抗锯齿：移除旧版 0.35pt 下限导致的放大模糊晕边，在任意缩放倍率下恒定 1px 锐利矢量边缘
    float radialDist = length(in.localCoord);
    float signedDist = radialDist - max(in.halfWidth, 0.05);
    float aaWidth = max(fwidth(signedDist), 0.001);
    float edgeAlpha = 1.0 - smoothstep(-aaWidth * 0.5, aaWidth * 0.5, signedDist);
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

struct LayerBlitUniforms {
    float4 tintColor;
};

/// 荧光笔孤立通道合成片元着色器：读取 `.max` 最大覆盖度遮罩纹素并用单笔统一透明色着墨，彻底消除折叠/往返叠加暗块。
fragment float4 blitTintedLayerFragmentShader(
    QuadVertexOut in [[stage_in]],
    texture2d<float> maskLayer [[texture(0)]],
    constant LayerBlitUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float coverage = maskLayer.sample(s, in.texCoord).a;
    float finalAlpha = clamp(coverage * u.tintColor.a, 0.0, 1.0);
    return float4(u.tintColor.rgb * finalAlpha, finalAlpha);
}

struct RulerUniforms {
    float2 viewportSize;
    float2 rulerCenter;
    float2 rulerTangent;
    float2 rulerNormal;
    float rulerHalfThickness;
    float hasBackdropTexture;
    float pad0;
    float pad1;
};

/// 物理光学折射直尺片元着色器：
/// 计算尺身内外斜切棱镜剖面的 Snell 光学折射与 R/G/B 微色散，实时弯折下方阅读文档画面，搭配高光边棱与刻蚀雾面玻璃。
fragment float4 rulerRefractionFragmentShader(
    QuadVertexOut in [[stage_in]],
    texture2d<float> backdropTex [[texture(0)]],
    constant RulerUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float2 screenPt = in.texCoord * max(u.viewportSize, float2(1.0));
    float2 rel = screenPt - u.rulerCenter;
    float signedNormal = dot(rel, u.rulerNormal);
    float halfH = max(u.rulerHalfThickness, 4.0);

    float distOutside = abs(signedNormal) - halfH;
    float edgeMask = 1.0 - smoothstep(-1.2, 0.8, distOutside);
    if (edgeMask <= 0.005) {
        return float4(0.0);
    }

    float normPos = clamp(signedNormal / halfH, -1.0, 1.0);
    float absNorm = abs(normPos);
    float bevel = smoothstep(0.68, 1.0, absNorm);
    float nSign = sign(normPos);

    // Snell 棱镜偏移：斜切倒角区呈现显著法向折射，中部呈微凸透镜倍率弯曲
    float shiftMagnitude = nSign * (bevel * bevel * 14.5 + absNorm * 2.2);
    float2 offsetPx = u.rulerNormal * shiftMagnitude;

    float2 uvBase = clamp(in.texCoord, float2(0.0), float2(1.0));
    float2 uvR = clamp((screenPt + offsetPx * 0.84) / max(u.viewportSize, float2(1.0)), float2(0.0), float2(1.0));
    float2 uvG = clamp((screenPt + offsetPx * 1.00) / max(u.viewportSize, float2(1.0)), float2(0.0), float2(1.0));
    float2 uvB = clamp((screenPt + offsetPx * 1.18) / max(u.viewportSize, float2(1.0)), float2(0.0), float2(1.0));

    float3 refractedColor = float3(0.92, 0.97, 0.94);
    if (u.hasBackdropTexture > 0.5) {
        float r = backdropTex.sample(s, uvR).r;
        float g = backdropTex.sample(s, uvG).g;
        float b = backdropTex.sample(s, uvB).b;
        refractedColor = float3(r, g, b);
        // 与邻域温和采样融合模拟光学磨砂玻璃扩散
        float3 neighborA = backdropTex.sample(s, clamp(uvG + u.rulerTangent * 0.003, float2(0.0), float2(1.0))).rgb;
        float3 neighborB = backdropTex.sample(s, clamp(uvG - u.rulerTangent * 0.003, float2(0.0), float2(1.0))).rgb;
        refractedColor = mix(refractedColor, (neighborA + neighborB) * 0.5, 0.22);
    } else {
        float4 baseFallback = backdropTex.sample(s, uvBase);
        refractedColor = mix(float3(0.91, 0.97, 0.93), baseFallback.rgb, 0.25);
    }

    // 植物青瓷水晶玻璃体色与斜切棱线 Fresnel 反光
    float3 crownGlassTint = float3(0.86, 0.96, 0.90);
    float3 bodyColor = mix(refractedColor, crownGlassTint, 0.26 + 0.16 * bevel);

    // 棱镜斜边焦散色散与高光条纹
    float fresnelRim = pow(bevel, 2.2) * 0.42;
    float edgeHighlight = smoothstep(0.90, 0.985, absNorm) * (normPos < 0.0 ? 0.58 : 0.36);
    float edgeBoundary = 1.0 - smoothstep(0.0, 2.0, abs(halfH - abs(signedNormal)));
    float3 rimRGB = mix(float3(1.0), float3(0.56, 0.90, 0.72), bevel * 0.35);

    float3 finalRGB = bodyColor + rimRGB * (fresnelRim + edgeHighlight) + float3(0.94, 0.99, 0.96) * edgeBoundary * 0.38;
    float outAlpha = edgeMask * (0.90 + 0.08 * bevel);
    return float4(clamp(finalRGB, 0.0, 1.0) * outAlpha, outAlpha);
}
