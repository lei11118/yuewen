#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// MARK: - Pure MSL Deterministic Hash & Smooth Surface Tension Helpers

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return fract(p.x * p.y);
}

static inline float2 hash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.xx + p3.yz) * p3.zy);
}

static inline float smoothMin(float a, float b, float k) {
    float h = clamp(0.5f + 0.5f * (b - a) / max(k, 0.0001f), 0.0f, 1.0f);
    return mix(b, a, h) - k * h * (1.0f - h);
}

// Evaluates a single procedural layer of gravity-driven stick-slip raindrops with wet fog-clearing trails.
// Returns float4(normal.x, normal.y, dropMask, trailMask).
static inline float4 rainDropLayer(
    float2 uvAspect,
    float time,
    float2 gridScale,
    float dropScale,
    float seedOffset
) {
    float2 st = uvAspect * gridScale;
    float2 id = floor(st);
    float2 gv = fract(st) - 0.5f;

    float cellRand = hash21(id + seedOffset);
    float2 jitter = hash22(id * 1.73f + seedOffset);

    // Stick-slip gravity timing: pause under surface tension, then accelerate smoothly
    float phase = time * (0.28f + cellRand * 0.24f) + cellRand * 6.2831f;
    float cycle = floor(phase);
    float fracT = fract(phase);
    float stickSlip = smoothstep(0.12f, 0.92f, fracT);
    float dropY = mix(0.42f, -0.44f, stickSlip);

    // Organic lateral meander clamped inside cell bounds
    float meander = (sin(uvAspect.y * 14.0f + cellRand * 12.0f) + 0.5f * sin(uvAspect.y * 29.0f + jitter.x * 6.28f)) * 0.11f;
    float dropX = (jitter.x - 0.5f) * 0.42f + meander;
    dropX = clamp(dropX, -0.32f, 0.32f);

    float2 dropCenter = float2(dropX, dropY);
    float2 d = gv - dropCenter;

    // Slight teardrop vertical elongation while sliding
    float slideSpeed = smoothstep(0.08f, 0.35f, fracT) * (1.0f - smoothstep(0.78f, 0.98f, fracT));
    float2 stretched = float2(d.x, d.y / (1.0f + slideSpeed * 0.36f));
    float dist = length(stretched);

    float radius = (0.14f + 0.09f * jitter.y) * dropScale;
    float dropMask = smoothstep(radius, radius * 0.42f, dist);

    // Dome surface normal inside drop
    float2 dropNormal = float2(0.0f);
    if (dist < radius) {
        float normFactor = sqrt(max(0.0f, 1.0f - (dist * dist) / max(radius * radius, 0.0001f)));
        dropNormal = (stretched / max(radius, 0.0001f)) * (1.15f - 0.35f * normFactor);
    }

    // Wake trailing micro-beads left behind above the sliding drop
    float trailMask = 0.0f;
    float2 trailNormal = float2(0.0f);
    if (gv.y > dropY) {
        float trailXDist = abs(gv.x - dropX);
        float trailWidth = radius * 0.68f * (1.0f - smoothstep(dropY, 0.48f, gv.y) * 0.55f);
        float wake = smoothstep(trailWidth, trailWidth * 0.15f, trailXDist) * smoothstep(0.48f, dropY + 0.03f, gv.y);
        trailMask = wake;

        // Discrete micro-beads pinned along the wet trail
        float beadGridY = fract(gv.y * 7.5f + cellRand * 3.0f) - 0.5f;
        float beadID = floor(gv.y * 7.5f + cellRand * 3.0f);
        float beadRand = hash21(float2(id.x + seedOffset, beadID + cycle * 13.0f));
        if (beadRand > 0.35f) {
            float2 beadVec = float2(gv.x - dropX + (beadRand - 0.65f) * 0.04f, beadGridY * 0.13f);
            float beadR = radius * (0.20f + 0.14f * beadRand);
            float beadDist = length(beadVec);
            float beadMask = smoothstep(beadR, beadR * 0.3f, beadDist) * smoothstep(dropY + 0.02f, dropY + 0.12f, gv.y);
            dropMask = max(dropMask, beadMask * 0.88f);
            if (beadDist < beadR && beadMask > 0.01f) {
                trailNormal = (beadVec / max(beadR, 0.0001f)) * 0.75f * beadMask;
            }
        }
    }

    float2 finalNormal = (dropNormal * dropMask) + trailNormal;
    return float4(finalNormal, dropMask, trailMask);
}

// Evaluates fine static condensation beads across the glass pane.
static inline float3 staticCondensationLayer(float2 uvAspect, float time, float2 gridScale, float seed) {
    float2 st = uvAspect * gridScale;
    float2 id = floor(st);
    float2 gv = fract(st) - 0.5f;

    float2 rnd = hash22(id + seed);
    if (rnd.x < 0.22f) {
        return float3(0.0f);
    }

    float2 offset = (rnd - 0.5f) * 0.46f;
    float2 d = gv - offset;
    // Slight gravity sag on micro-beads
    d.y *= 0.88f;
    float dist = length(d);

    float breathe = 0.82f + 0.18f * sin(time * 0.35f + rnd.y * 6.2831f);
    float r = (0.11f + 0.12f * rnd.y) * breathe;
    float mask = smoothstep(r, r * 0.35f, dist);
    float2 norm = (dist < r) ? (d / max(r, 0.0001f)) * mask : float2(0.0f);
    return float3(norm, mask);
}

// MARK: - 1. Full-Pane Rainy Window Backdrop Shader

[[ stitchable ]] half4 rainWindowBackdropShader(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float frostDensity,
    float rainIntensity,
    float moodKind
) {
    float2 safeSize = max(size, float2(1.0f));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 uvAspect = float2(uv.x * aspect, uv.y);

    float intensity = clamp(rainIntensity, 0.0f, 1.0f);

    // Three depth layers of water on the window glass
    float3 microCondensation = staticCondensationLayer(uvAspect, time, float2(34.0f, 34.0f), 11.3f);
    float3 midCondensation = staticCondensationLayer(uvAspect, time * 0.7f, float2(18.0f, 18.0f), 47.9f);

    float4 midDrops = rainDropLayer(uvAspect, time, float2(9.5f, 4.2f), 0.92f, 5.17f);
    float4 heavyDrops = rainDropLayer(uvAspect, time * 1.15f + 2.4f, float2(5.2f, 2.5f), 1.08f, 19.41f);

    float slidePresence = smoothstep(0.04f, 0.25f, intensity);
    float heavyPresence = smoothstep(0.28f, 0.75f, intensity);

    float trailMask = clamp(midDrops.w * slidePresence + heavyDrops.w * heavyPresence, 0.0f, 1.0f);
    float condMask = max(microCondensation.z, midCondensation.z * 0.9f) * (0.28f + 0.72f * intensity) * (1.0f - trailMask * 0.85f);

    float dropMask = clamp(
        max(
            condMask * 0.65f,
            max(midDrops.z * slidePresence, heavyDrops.z * heavyPresence)
        ),
        0.0f,
        1.0f
    );

    float2 normal = (microCondensation.xy * 0.45f + midCondensation.xy * 0.55f) * (0.28f + 0.72f * intensity) * (1.0f - trailMask * 0.85f)
        + midDrops.xy * slidePresence * 1.05f
        + heavyDrops.xy * heavyPresence * 1.35f;

    // Effective condensation frost cleared inside wet trails and inside refracting raindrops
    float effectiveFrost = clamp(frostDensity * (1.0f - trailMask * 0.82f) * (1.0f - dropMask * 0.92f), 0.0f, 1.0f);

    // Base frosted world sampling (all offsets strictly within maxSampleOffset = 28)
    float blurRadius = mix(1.5f, 12.0f, effectiveFrost);
    half4 c0 = layer.sample(position);
    half4 c1 = layer.sample(position + clamp(float2(blurRadius, blurRadius * 0.45f), float2(-14.0f), float2(14.0f)));
    half4 c2 = layer.sample(position + clamp(float2(-blurRadius, blurRadius * 0.45f), float2(-14.0f), float2(14.0f)));
    half4 c3 = layer.sample(position + clamp(float2(blurRadius * 0.45f, -blurRadius), float2(-14.0f), float2(14.0f)));
    half4 c4 = layer.sample(position + clamp(float2(-blurRadius * 0.45f, -blurRadius), float2(-14.0f), float2(14.0f)));
    half4 frostedWorld = (c0 * 0.32h + (c1 + c2 + c3 + c4) * 0.17h);

    // Inside raindrops: convex lens UV inversion + chromatic edge dispersion
    float2 refractShift = clamp(-normal * (12.0f + 12.0f * intensity), float2(-24.0f), float2(24.0f));
    float2 shiftR = clamp(refractShift * 0.90f, float2(-26.0f), float2(26.0f));
    float2 shiftG = clamp(refractShift * 1.00f, float2(-26.0f), float2(26.0f));
    float2 shiftB = clamp(refractShift * 1.12f, float2(-26.0f), float2(26.0f));

    half rSample = layer.sample(position + shiftR).r;
    half gSample = layer.sample(position + shiftG).g;
    half bSample = layer.sample(position + shiftB).b;
    half3 refractedRGB = half3(rSample, gSample, bSample);

    // Blend frosted world and crisp refracted world inside drops/trails
    float clarityFactor = clamp(max(dropMask, trailMask * 0.65f), 0.0f, 1.0f);
    half3 baseRGB = mix(frostedWorld.rgb, refractedRGB, half(clarityFactor));

    // Subtle wet trail brightening / optical clarity boost
    baseRGB = mix(baseRGB, baseRGB * 1.035h + half3(0.012h), half(trailMask * 0.35f * (1.0f - dropMask)));

    // Photorealistic droplet lighting: upper-left specular glint + lower-rim focused caustic + contact shadow
    float normalMag = length(normal);
    float3 n3 = normalize(float3(normal.x, normal.y, sqrt(max(0.05f, 1.0f - min(0.95f, normalMag * normalMag)))));
    float3 lightDir = normalize(float3(-0.55f, -0.70f, 0.45f));
    float3 viewDir = float3(0.0f, 0.0f, 1.0f);
    float3 halfVec = normalize(lightDir + viewDir);

    float specular = pow(max(0.0f, dot(n3, halfVec)), 36.0f) * dropMask * 0.85f;
    float fresnelRim = pow(clamp(normalMag, 0.0f, 1.0f), 2.1f) * dropMask;

    // Lower-rim focused caustic arc (real water drop acts as a converging lens on downward-traveling sky light)
    float lowerCaustic = smoothstep(0.15f, 0.85f, normal.y) * fresnelRim * 0.48f;

    // Contact shadow immediately beneath the bottom rim of each drop
    float2 shadowSample = normal;
    float lowerRimShadow = smoothstep(0.35f, 0.95f, shadowSample.y) * smoothstep(0.05f, 0.45f, dropMask) * (1.0f - smoothstep(0.55f, 0.95f, dropMask));

    // Atmospheric window light shaft & gentle depth vignette
    float lightShaft = smoothstep(0.0f, 1.0f, 1.0f - (uv.x * 0.55f + uv.y * 0.65f));
    float nightFactor = (moodKind > 2.5f && moodKind < 3.5f) ? 1.0f : 0.0f;

    half3 specularTint = mix(half3(1.0h, 0.995h, 0.985h), half3(0.88h, 0.95h, 1.0h), half(nightFactor));
    half3 causticTint = mix(half3(1.0h, 0.98h, 0.93h), half3(0.75h, 0.90h, 1.0h), half(nightFactor));

    baseRGB *= half(1.0f - lowerRimShadow * 0.16f);
    baseRGB += specularTint * half(specular * (0.65f + 0.35f * nightFactor));
    baseRGB += causticTint * half(lowerCaustic);
    baseRGB += half3(0.92h, 0.96h, 1.0h) * half(fresnelRim * 0.14f);
    baseRGB += half3(0.025h, 0.032h, 0.045h) * half(lightShaft * (1.0f - nightFactor * 0.55f));

    // Subtle glass edge depth
    float2 edgeDist = abs(uv - 0.5f) * 2.0f;
    float vignette = smoothstep(0.72f, 1.35f, length(edgeDist));
    baseRGB *= half(1.0f - vignette * mix(0.04f, 0.14f, nightFactor));

    return half4(clamp(baseRGB, half3(0.0h), half3(1.0h)), frostedWorld.a);
}

// MARK: - 2. Hard Tempered Rain Glass Shader (For Stationary UI Cards/Panels)

[[ stitchable ]] half4 hardRainGlassShader(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float seed,
    float rainIntensity
) {
    float2 safeSize = max(size, float2(1.0f));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 uvAspect = float2(uv.x * aspect, uv.y);
    float intensity = clamp(rainIntensity, 0.0f, 1.0f);

    // Bias droplets toward perimeter/corners so panel interior text stays calm and crisp
    float edgeX = smoothstep(0.18f, 0.49f, abs(uv.x - 0.5f));
    float edgeY = smoothstep(0.18f, 0.49f, abs(uv.y - 0.5f));
    float edgeWeight = clamp(max(edgeX, edgeY) * 0.92f + 0.12f, 0.0f, 1.0f);

    float3 microBeads = staticCondensationLayer(uvAspect, time * 0.45f, float2(22.0f, 22.0f), seed * 0.013f + 3.1f);
    float4 rimDrops = rainDropLayer(uvAspect, time * 0.55f, float2(6.5f, 3.4f), 0.78f, seed * 0.027f + 7.7f);

    float activeScale = (0.25f + 0.75f * intensity) * edgeWeight;
    float dropMask = clamp(max(microBeads.z * 0.72f, rimDrops.z * 0.95f) * activeScale, 0.0f, 1.0f);
    float2 normal = (microBeads.xy * 0.6f + rimDrops.xy * 1.15f) * activeScale;

    float2 refractShift = clamp(-normal * 9.5f, float2(-12.0f), float2(12.0f));
    half4 base = layer.sample(position);
    half4 sR = layer.sample(position + clamp(refractShift * 0.90f, float2(-13.0f), float2(13.0f)));
    half4 sG = layer.sample(position + clamp(refractShift * 1.00f, float2(-13.0f), float2(13.0f)));
    half4 sB = layer.sample(position + clamp(refractShift * 1.12f, float2(-13.0f), float2(13.0f)));
    half rC = (sR.a > 0.05h) ? (sR.r / sR.a) * base.a : base.r;
    half gC = (sG.a > 0.05h) ? (sG.g / sG.a) * base.a : base.g;
    half bC = (sB.a > 0.05h) ? (sB.b / sB.a) * base.a : base.b;

    half3 rgb = mix(base.rgb, half3(rC, gC, bC), half(dropMask * 0.85f));

    // Crisp 45-degree tempered glass bevel sheen
    float bevelCoord = (uv.x * 0.72f + uv.y * 0.28f);
    float sheenBand = exp(-pow((bevelCoord - (0.34f + 0.04f * sin(time * 0.35f + seed))) * 5.2f, 2.0f)) * 0.045f;

    float nMag = length(normal);
    float3 n3 = normalize(float3(normal.x, normal.y, sqrt(max(0.08f, 1.0f - min(0.92f, nMag * nMag)))));
    float3 lightDir = normalize(float3(-0.55f, -0.70f, 0.45f));
    float spec = pow(max(0.0f, dot(n3, normalize(lightDir + float3(0.0f, 0.0f, 1.0f)))), 32.0f) * dropMask * 0.65f;
    float lowerCaustic = smoothstep(0.18f, 0.85f, normal.y) * pow(clamp(nMag, 0.0f, 1.0f), 1.8f) * dropMask * 0.38f;
    float contactShadow = smoothstep(0.32f, 0.92f, normal.y) * dropMask * 0.10f;

    rgb *= half(1.0f - contactShadow);
    rgb += half3(1.0h, 0.995h, 0.985h) * half((spec + lowerCaustic + sheenBand) * float(base.a));

    return half4(clamp(rgb, half3(0.0h), half3(1.0h)), base.a);
}

// MARK: - 3. Coalescing Liquid Droplet Window Shader (Metaball Fusion + Meniscus Refraction + Capillary Ripples)

static inline float liquidDropField(
    float2 p,
    float2 halfExt,
    float cornerR,
    float time,
    float morphProgress,
    float2 velocity,
    float seed
) {
    // Superellipse-rounded box SDF for main droplet body
    float r = min(cornerR, min(halfExt.x, halfExt.y));
    float2 q = abs(p) - (halfExt - float2(r));
    float boxSDF = length(max(q, float2(0.0f))) + min(max(q.x, q.y), 0.0f) - r;

    // Gentle living surface-tension capillary breathing along the meniscus
    float angle = atan2(p.y, p.x);
    float breathe = (sin(angle * 3.0f + time * 1.15f + seed) * 0.55f
        + cos(angle * 2.0f - time * 0.85f + seed * 0.7f) * 0.30f
        + sin(angle * 5.0f + time * 1.65f) * 0.15f) * (1.8f * morphProgress);
    float d = boxSDF + breathe;

    // 8 coalescing satellite micro-droplets converging into the main drop via smoothMin
    float satVisibility = smoothstep(0.05f, 0.45f, morphProgress);
    if (satVisibility > 0.01f) {
        float2 clampedVel = clamp(velocity, float2(-28.0f), float2(28.0f));
        float minDim = min(halfExt.x, halfExt.y);
        float blendK = clamp(minDim * 0.24f, 6.0f, 18.0f) * morphProgress;

        for (int i = 0; i < 8; i++) {
            float fi = float(i);
            float orbitA = (fi / 8.0f) * 6.28318f + seed * 0.37f + sin(time * 0.35f + fi) * 0.08f;
            float2 dir = float2(cos(orbitA), sin(orbitA));

            // Point on main perimeter along dir
            float2 rimPt = dir * halfExt;
            // As morphProgress increases, satellites pull inward and fuse into the meniscus
            float pullIn = mix(1.24f, 0.92f, smoothstep(0.0f, 1.0f, morphProgress));
            float2 satCenter = rimPt * pullIn - clampedVel * (0.28f + 0.08f * (fi - 3.5f));
            float satRadius = (3.5f + 2.8f * hash21(float2(fi, seed))) * satVisibility;
            float satSDF = length(p - satCenter) - satRadius;

            d = smoothMin(d, satSDF, blendK);
        }
    }

    return d;
}

[[ stitchable ]] half4 liquidDropletWindowShader(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float morphProgress,
    float2 velocity,
    float rippleTime,
    float2 rippleOrigin,
    float seed
) {
    float2 safeSize = max(size, float2(1.0f));
    float2 center = safeSize * 0.5f;
    float2 halfExt = max(safeSize * 0.5f - 2.0f, float2(4.0f));
    float m = clamp(morphProgress, 0.0f, 1.0f);
    float cornerR = mix(12.0f, min(halfExt.x, halfExt.y) * 0.52f, m);

    float2 p = position - center;
    float sdf = liquidDropField(p, halfExt, cornerR, time, m, velocity, seed);

    // Finite-difference gradient for smooth meniscus normal
    float eps = 1.5f;
    float sdfX = liquidDropField(p + float2(eps, 0.0f), halfExt, cornerR, time, m, velocity, seed);
    float sdfY = liquidDropField(p + float2(0.0f, eps), halfExt, cornerR, time, m, velocity, seed);
    float2 grad = normalize(float2(sdfX - sdf, sdfY - sdf) + float2(0.0001f));

    // Meniscus curvature concentrated in the outer 18pt band so interior text stays razor-sharp
    float meniscusBand = smoothstep(-20.0f, -1.0f, sdf) * (1.0f - smoothstep(0.0f, 2.5f, sdf));

    // Expanding damped capillary ripple from tap/coalesce origin
    float2 rippleDelta = (position / safeSize) - clamp(rippleOrigin, float2(0.0f), float2(1.0f));
    rippleDelta.x *= safeSize.x / safeSize.y;
    float rippleDist = length(rippleDelta);
    float rippleWave = 0.0f;
    float2 rippleSlope = float2(0.0f);
    if (rippleTime >= 0.0f && rippleTime < 1.8f && sdf < 1.0f) {
        float waveRadius = rippleTime * 0.95f;
        float distFromFront = rippleDist - waveRadius;
        float envelope = exp(-distFromFront * distFromFront * 65.0f) * exp(-rippleTime * 1.85f);
        rippleWave = sin(distFromFront * 38.0f) * envelope;
        rippleSlope = normalize(rippleDelta + float2(0.0001f)) * (rippleWave * 0.55f);
    }

    // Optical curved-meniscus refraction & chromatic edge dispersion (clamped within ±20, maxSampleOffset = 22)
    float2 refractDir = -grad * meniscusBand * (6.5f + 9.5f * m) - rippleSlope * 8.0f;
    float2 shiftR = clamp(refractDir * 0.86f, float2(-20.0f), float2(20.0f));
    float2 shiftG = clamp(refractDir * 1.00f, float2(-20.0f), float2(20.0f));
    float2 shiftB = clamp(refractDir * 1.16f, float2(-20.0f), float2(20.0f));

    half4 base = layer.sample(position);
    half4 sR = layer.sample(position + shiftR);
    half4 sG = layer.sample(position + shiftG);
    half4 sB = layer.sample(position + shiftB);
    half rSample = (sR.a > 0.05h) ? (sR.r / sR.a) * base.a : base.r;
    half gSample = (sG.a > 0.05h) ? (sG.g / sG.a) * base.a : base.g;
    half bSample = (sB.a > 0.05h) ? (sB.b / sB.a) * base.a : base.b;

    half3 rgb = mix(base.rgb, half3(rSample, gSample, bSample), half(clamp(meniscusBand * 0.90f + abs(rippleWave) * 0.5f, 0.0f, 1.0f)));

    // Fresnel grazing highlight along upper-left curve + focused caustic crescent on lower-right curve
    float2 lightDir2D = normalize(float2(-0.6f, -0.72f));
    float upperLeft = max(0.0f, dot(grad, lightDir2D));
    float lowerRight = max(0.0f, dot(grad, -lightDir2D));

    float rimLine = (1.0f - smoothstep(0.0f, 2.2f, abs(sdf + 1.0f))) * m;
    float fresnelSpec = pow(upperLeft, 2.2f) * meniscusBand * (0.28f + 0.28f * m) + rimLine * upperLeft * 0.35f;
    float lowerCaustic = pow(lowerRight, 2.0f) * meniscusBand * (0.22f + 0.30f * m);
    float rippleHighlight = max(0.0f, rippleWave) * 0.24f;

    // Preserve alpha boundary cleanly
    float alphaMask = base.a;
    rgb += half3(1.0h, 0.995h, 0.99h) * half((fresnelSpec + rippleHighlight) * float(alphaMask));
    rgb += half3(0.74h, 0.90h, 1.0h) * half(lowerCaustic * float(alphaMask));

    return half4(clamp(rgb, half3(0.0h), half3(1.0h)), alphaMask);
}
