#ifndef StrokeShaderTypes_h
#define StrokeShaderTypes_h

#ifndef __METAL_VERSION__
#include <stdint.h>
#endif
#include <simd/simd.h>

enum {
    STROKE_BRUSH_NEUTRAL = 0u,
    STROKE_BRUSH_FOUNTAIN = 1u,
    STROKE_BRUSH_CALLIGRAPHY = 2u,
    STROKE_BRUSH_GRAPHITE = 3u,
    STROKE_BRUSH_HIGHLIGHTER = 4u,
    STROKE_BRUSH_UI_OVERLAY = 5u
};

enum {
    STROKE_VERTEX_FLAG_NONE = 0u,
    STROKE_VERTEX_FLAG_SPLATTER = 1u
};

/// 64-byte 对齐物理墨迹顶点结构（Swift 与 Metal 共享 C ABI）。
typedef struct {
    simd_float2 position;     // 渲染目标空间坐标 (pt)
    simd_float4 color;        // RGBA 墨色
    simd_float2 localCoord;   // 局部法向/切向有符号坐标 (pt)，用于 fwidth 抗锯齿与边缘距
    simd_float2 pageUV;       // 72 DPI PDF 页面空间坐标 (pt)，用于锁定纸张纤维高度图采样
    float halfWidth;          // 笔画半宽 (pt)
    float inkDeposit;         // 物理着墨量 [0.08, 1.35]（由压力、速度、驻留时长共同决定）
    uint32_t brushMode;       // STROKE_BRUSH_*
    uint32_t flags;           // STROKE_VERTEX_FLAG_*
} StrokeMetalVertex;

/// 物理着纸统一参数（32 bytes, 16-byte 对齐）。
typedef struct {
    simd_float2 viewportSize;
    simd_float2 paperUVScale;     // PDF 页面坐标 -> 512x512 无缝纸纹 UV 比例（默认 1/128）
    float physicalShadingEnabled; // 1.0 启用纸纤维/飞白/渗化/Kubelka-Munk；0.0 纯几何（荧光笔遮罩与 UI 线）
    float paperFiberStrength;     // 纸张微表面高度图调制强度（默认 1.0）
    float pad0;
    float pad1;
} StrokeRenderUniforms;

/// 离屏瓦片贴图顶点（16 bytes）。
typedef struct {
    simd_float2 position; // 视口空间坐标 (pt)
    simd_float2 texCoord; // 瓦片 UV [0, 1]
} TileBlitVertex;

/// 离屏瓦片贴图参数（16 bytes）。
typedef struct {
    simd_float2 viewportSize;
    float opacity;
    float pad0;
} TileBlitUniforms;

#endif /* StrokeShaderTypes_h */
