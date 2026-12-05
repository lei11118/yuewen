#ifndef StrokeShaderTypes_h
#define StrokeShaderTypes_h

#include <simd/simd.h>

typedef struct {
    simd_float2 position;
    simd_float4 color;
    float edgeSignedDistance;
} StrokeMetalVertex;

#endif /* StrokeShaderTypes_h */
