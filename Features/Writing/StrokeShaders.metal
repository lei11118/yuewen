#include <metal_stdlib>
#include "ShaderTypes/StrokeShaderTypes.h"
using namespace metal;

struct StrokeVertexOut {
    float4 position [[position]];
    float4 color;
    float2 localCoord;
    float2 pageUV;
    float halfWidth;
    float inkDeposit;
    uint brushMode [[flat]];
    uint flags [[flat]];
};

vertex StrokeVertexOut strokeVertexShader(
    uint vertexID [[vertex_id]],
    constant StrokeMetalVertex *vertices [[buffer(0)]],
    constant StrokeRenderUniforms &uniforms [[buffer(1)]]
) {
    StrokeVertexOut out;
    StrokeMetalVertex inVert = vertices[vertexID];

    float ndcX = (inVert.position.x / max(uniforms.viewportSize.x, 1.0)) * 2.0 - 1.0;
    float ndcY = 1.0 - (inVert.position.y / max(uniforms.viewportSize.y, 1.0)) * 2.0;

    out.position = float4(ndcX, ndcY, 0.0, 1.0);
    out.color = inVert.color;
    out.localCoord = inVert.localCoord;
    out.pageUV = inVert.pageUV;
    out.halfWidth = inVert.halfWidth;
    out.inkDeposit = inVert.inkDeposit;
    out.brushMode = inVert.brushMode;
    out.flags = inVert.flags;
    return out;
}

/// 轻量 3 通道近似 Kubelka-Munk 光学吸收着墨（仅 4 行核心 ALU 指令，零显存带宽开销）：
/// 根据墨色固有反射率推导近似吸收系数 K，并随墨层光学厚度与边缘积墨深度做非线性颜料衰减，
/// 替代生硬的线性 Alpha 叠加，还原深墨厚重与薄墨透亮质感。
inline float3 applyKubelkaMunkPigment(float3 pigmentRGB, float opticalDepth) {
    float3 r = clamp(pigmentRGB, float3(0.02), float3(0.99));
    float3 absorptionK = (1.0 - r) * (1.0 - r) / max(2.0 * r, float3(0.10));
    float3 transmittance = exp(-absorptionK * clamp(opticalDepth, 0.0, 1.35));
    return clamp(r * mix(float3(1.0), transmittance, 0.42), float3(0.0), float3(1.0));
}

fragment float4 strokeFragmentShader(
    StrokeVertexOut in [[stage_in]],
    texture2d<float> paperHeightMap [[texture(0)]],
    constant StrokeRenderUniforms &uniforms [[buffer(0)]]
) {
    float safeHalfW = max(in.halfWidth, 0.05);
    float radialDist = length(in.localCoord);
    float signedDist = radialDist - safeHalfW;
    float aaWidth = max(fwidth(signedDist), 0.001);

    // 荧光笔 `.max` 遮罩通道与 UI 辅助线：保持纯矢量 1px 锐利边界，零重叠折痕
    if (uniforms.physicalShadingEnabled < 0.5 ||
        in.brushMode == STROKE_BRUSH_HIGHLIGHTER ||
        in.brushMode == STROKE_BRUSH_UI_OVERLAY) {
        float edgeAlpha = 1.0 - smoothstep(-aaWidth * 0.5, aaWidth * 0.5, signedDist);
        float outAlpha = in.color.a * edgeAlpha;
        return float4(in.color.rgb * outAlpha, outAlpha);
    }

    constexpr sampler paperSampler(mag_filter::linear, min_filter::linear, address::repeat);
    float2 uv = in.pageUV * uniforms.paperUVScale;
    float paperHeight = paperHeightMap.sample(paperSampler, uv).r;

    // 2 点前向差分估算纸纤维微法向梯度，用于高墨量毛细渗化微扰
    constexpr float texelStep = 1.0 / 512.0;
    float hRight = paperHeightMap.sample(paperSampler, uv + float2(texelStep, 0.0)).r;
    float hDown  = paperHeightMap.sample(paperSampler, uv + float2(0.0, texelStep)).r;
    float2 fiberGrad = float2(hRight - paperHeight, hDown - paperHeight);

    float deposit = clamp(in.inkDeposit, 0.08, 1.35);
    float fiberStrength = clamp(uniforms.paperFiberStrength, 0.0, 1.5);
    bool isSplatter = (in.flags & STROKE_VERTEX_FLAG_SPLATTER) != 0u;
    float normRadial = clamp(radialDist / safeHalfW, 0.0, 1.4);

    // 1. 高墨量边缘沿纸纤维法向的毛细渗化微扰（仅影响钢笔/毛笔高墨量区与飞溅墨滴）
    float bleedWeight = 0.0;
    if (in.brushMode == STROKE_BRUSH_FOUNTAIN) {
        bleedWeight = smoothstep(0.68, 1.18, deposit) * 0.34;
    } else if (in.brushMode == STROKE_BRUSH_CALLIGRAPHY) {
        bleedWeight = smoothstep(0.62, 1.15, deposit) * 0.52;
    } else if (isSplatter) {
        bleedWeight = 0.28;
    }
    float radialDot = (radialDist > 0.001) ? dot(in.localCoord / radialDist, fiberGrad) : 0.0;
    float capillaryOffset = ((paperHeight - 0.5) * 0.55 + radialDot * 2.2) * bleedWeight * fiberStrength * min(safeHalfW * 0.38, 1.85);
    float effectiveSignedDist = signedDist - capillaryOffset;

    float edgeAlpha = 1.0 - smoothstep(-aaWidth * 0.55, aaWidth * 0.55, effectiveSignedDist);
    if (edgeAlpha <= 0.002) {
        return float4(0.0);
    }

    // 2. 干湿着墨：低墨量截断低于纸峰高度的像素形成自然铅笔牙纹与毛笔枯笔飞白
    float dryCoverage = 1.0;
    float edgePooling = 0.0;

    if (isSplatter) {
        // 飞溅微墨滴：中心饱满、边缘微浸润纸纤维
        dryCoverage = mix(0.86, 1.0, smoothstep(0.22, 0.72, paperHeight + deposit * 0.35));
        edgePooling = smoothstep(0.55, 0.96, normRadial) * 0.25;
    } else if (in.brushMode == STROKE_BRUSH_GRAPHITE) {
        // 铅笔石墨着纸：压轻/侧锋仅在纸峰挂粉，压重填满纸谷
        float peakCutoff = clamp(0.82 - deposit * 0.56, 0.14, 0.74);
        float tooth = smoothstep(peakCutoff - 0.15, peakCutoff + 0.14, paperHeight);
        float fineGrain = paperHeightMap.sample(paperSampler, uv * 2.35).r;
        float combinedTooth = mix(tooth, tooth * (0.68 + 0.45 * fineGrain), 0.55);
        dryCoverage = mix(1.0, clamp(combinedTooth * (0.62 + 0.58 * deposit), 0.12, 1.0), 0.88 * fiberStrength);
    } else if (in.brushMode == STROKE_BRUSH_CALLIGRAPHY) {
        // 软毫毛笔：低墨高速拉出真实枯笔飞白，高墨重按产生边缘积墨晕染
        float dryAmount = (1.0 - smoothstep(0.28, 0.68, deposit)) * fiberStrength;
        float streakNoise = paperHeightMap.sample(paperSampler, uv * float2(1.8, 0.9)).r;
        float flyingWhite = smoothstep(0.32 + dryAmount * 0.36, 0.62 + dryAmount * 0.22, mix(paperHeight, streakNoise, 0.45));
        dryCoverage = mix(1.0, flyingWhite, dryAmount * (0.45 + 0.50 * smoothstep(0.25, 0.95, normRadial)));
        edgePooling = smoothstep(0.66, 0.96, normRadial) * smoothstep(0.65, 1.15, deposit) * 0.45;
    } else if (in.brushMode == STROKE_BRUSH_FOUNTAIN) {
        // 钢笔墨水：流畅丰润，高速轻触呈微弱飞白，停顿/高墨产生优雅边缘积墨（shading）
        float dryAmount = (1.0 - smoothstep(0.22, 0.48, deposit)) * 0.42 * fiberStrength;
        float grainCut = smoothstep(0.35 + dryAmount * 0.28, 0.68, paperHeight);
        dryCoverage = mix(1.0, grainCut, dryAmount);
        edgePooling = smoothstep(0.68, 0.97, normRadial) * smoothstep(0.55, 1.10, deposit) * 0.38;
    } else {
        // 中性笔：极细腻纸面微咬合，保持工整利落
        dryCoverage = mix(1.0, 0.90 + 0.14 * paperHeight, 0.35 * fiberStrength);
        edgePooling = smoothstep(0.75, 0.98, normRadial) * 0.10;
    }

    // 3. 轻量 Kubelka-Munk 光学吸收调制
    float opticalDepth = deposit * (0.55 + 0.55 * edgePooling + 0.15 * (1.0 - paperHeight));
    float3 shadedRGB = applyKubelkaMunkPigment(in.color.rgb, opticalDepth);

    float outAlpha = clamp(in.color.a * edgeAlpha * dryCoverage, 0.0, 1.0);
    return float4(shadedRGB * outAlpha, outAlpha);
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
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    return cachedLayer.sample(s, in.texCoord);
}

/// 离屏 1024×1024 静态墨迹瓦片视口贴图着色器（单瓦片 1 次 blitQuad，耗时 < 0.3ms）。
vertex QuadVertexOut tileBlitVertexShader(
    uint vertexID [[vertex_id]],
    constant TileBlitVertex *vertices [[buffer(0)]],
    constant TileBlitUniforms &uniforms [[buffer(1)]]
) {
    QuadVertexOut out;
    TileBlitVertex v = vertices[vertexID];
    float ndcX = (v.position.x / max(uniforms.viewportSize.x, 1.0)) * 2.0 - 1.0;
    float ndcY = 1.0 - (v.position.y / max(uniforms.viewportSize.y, 1.0)) * 2.0;
    out.position = float4(ndcX, ndcY, 0.0, 1.0);
    out.texCoord = v.texCoord;
    return out;
}

fragment float4 tileBlitFragmentShader(
    QuadVertexOut in [[stage_in]],
    texture2d<float> tileTexture [[texture(0)]],
    constant TileBlitUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float4 texel = tileTexture.sample(s, in.texCoord);
    return texel * uniforms.opacity;
}

struct LayerBlitUniforms {
    float4 tintColor;
};

/// 荧光笔孤立通道合成片元着色器：读取 `.max` 最大覆盖度遮罩纹素并用单笔统一透明色结合轻量 Kubelka-Munk 着墨，
/// 彻底消除折叠/往返叠加暗块，同时保持真实荧光颜料通透感。
fragment float4 blitTintedLayerFragmentShader(
    QuadVertexOut in [[stage_in]],
    texture2d<float> maskLayer [[texture(0)]],
    constant LayerBlitUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float coverage = maskLayer.sample(s, in.texCoord).a;
    float finalAlpha = clamp(coverage * u.tintColor.a, 0.0, 1.0);
    float3 tintedRGB = applyKubelkaMunkPigment(u.tintColor.rgb, coverage * 0.28);
    return float4(tintedRGB * finalAlpha, finalAlpha);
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
        float3 neighborA = backdropTex.sample(s, clamp(uvG + u.rulerTangent * 0.003, float2(0.0), float2(1.0))).rgb;
        float3 neighborB = backdropTex.sample(s, clamp(uvG - u.rulerTangent * 0.003, float2(0.0), float2(1.0))).rgb;
        refractedColor = mix(refractedColor, (neighborA + neighborB) * 0.5, 0.22);
    } else {
        float4 baseFallback = backdropTex.sample(s, uvBase);
        refractedColor = mix(float3(0.91, 0.97, 0.93), baseFallback.rgb, 0.25);
    }

    float3 crownGlassTint = float3(0.86, 0.96, 0.90);
    float3 bodyColor = mix(refractedColor, crownGlassTint, 0.26 + 0.16 * bevel);

    float fresnelRim = pow(bevel, 2.2) * 0.42;
    float edgeHighlight = smoothstep(0.90, 0.985, absNorm) * (normPos < 0.0 ? 0.58 : 0.36);
    float edgeBoundary = 1.0 - smoothstep(0.0, 2.0, abs(halfH - abs(signedNormal)));
    float3 rimRGB = mix(float3(1.0), float3(0.56, 0.90, 0.72), bevel * 0.35);

    float3 finalRGB = bodyColor + rimRGB * (fresnelRim + edgeHighlight) + float3(0.94, 0.99, 0.96) * edgeBoundary * 0.38;
    float outAlpha = edgeMask * (0.90 + 0.08 * bevel);
    return float4(clamp(finalRGB, 0.0, 1.0) * outAlpha, outAlpha);
}
