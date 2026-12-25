#include <metal_stdlib>
using namespace metal;

struct FiberFrameData {
    float4 geom;  // lineFront (px), born (0..1), headY (px), radiusScale (thinning * 1.45)
    float4 phase; // laneScale, waveSpeed1, waveSpeed2, headMerge
};

struct StarRayData {
    float4 dirLen; // cos(a), sin(a), length, gain
};

struct AnimationUniforms {
    float4 viewport;   // width, height, elapsed, headX (px)
    float4 phase;      // opening, finish, fogTime, dark (0 or 1)
    float4 reveal;     // origin x/y, eased reveal amount, reveal age (-1 before hover)
    float4 cursor;     // lagged cursor x/y, previous cursor x/y
    float4 options;    // reduceMotion, entranceOpacity, seed, pixelScale
    float4 fogParams;  // advance, edgeStrength, breathAmount, breathPhase
    float4 starParams; // pulse, mergedScale, headFade, joined
    float4 headGeom;   // headX (px), headY (px), mergedSize, expansion
    FiberFrameData fibers[6];
    StarRayData rays[7];
};

struct AnimationVertex {
    float4 position [[position]];
    float2 uv;
};

vertex AnimationVertex compressionVertex(uint id [[vertex_id]]) {
    const float2 vertices[] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    float2 p = vertices[id];
    return {float4(p, 0, 1), float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5)};
}

inline float ease(float x) {
    x = saturate(x);
    return x * x * (3.0 - 2.0 * x);
}

inline float gaussian(float x) {
    return exp(-x * x);
}

// Fast trig-free hash for noise and dithering across Apple and Intel GPUs.
inline float hash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

inline float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

inline float2 rotateOctave(float2 p) {
    return float2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y);
}

// Mirror of CompressionAnimationView.swift fiber tables.
constant float kOrigins[6]     = {-104.0, 78.0, -55.0, 108.0, -24.0, 2.0};
constant float kWavelengths[6] = {49.0, 67.0, 43.0, 76.0, 54.0, 71.0};
constant float kInvWaves2[6]   = {1.0/97.0, 1.0/104.0, 1.0/111.0, 1.0/118.0, 1.0/146.0, 1.0/153.0};
constant float kPhases[6]      = {0.3, 2.2, 4.4, 1.3, 4.9, 0.9};
constant float kAmplitudes[6]  = {14.0, 22.0, 17.0, 25.0, 23.0, 18.0};
constant float kThicknesses[6] = {8.0, 3.5, 5.8, 9.0, 4.8, 3.3};
constant float kBraidOffset[6] = {-2.5, 1.5, -1.5, 2.5, -0.5, 0.5};

constant half3 kDarkColors[6] = {
    half3(10, 154, 255) / 255.0h,
    half3(171, 221, 250) / 255.0h,
    half3(61, 183, 249) / 255.0h,
    half3(0, 201, 240) / 255.0h,
    half3(46, 151, 244) / 255.0h,
    half3(10, 216, 235) / 255.0h
};

// Saturated pigment absorption values for bright frosted paper (Beer-Lambert).
constant half3 kLightAbsorption[6] = {
    half3(1.18h, 0.34h, 0.04h), // electric sky
    half3(0.72h, 0.24h, 0.06h), // ice cyan
    half3(1.06h, 0.28h, 0.08h), // cerulean
    half3(1.12h, 0.16h, 0.05h), // bright aqua
    half3(1.08h, 0.42h, 0.05h), // cobalt azure
    half3(1.02h, 0.18h, 0.09h)  // teal-cyan
};

inline half3 darkSmallSun(float2 delta, float invSize, float strength) {
    float2 p = delta * invSize;
    float r2 = dot(p, p);
    if (r2 > 8200.0) {
        return half3(0.0h);
    }
    float px2 = p.x * p.x;
    float py2 = p.y * p.y;
    float core = 24.0 * exp(-(px2 * (1.0 / 7.0) + py2 * (1.0 / 3.0)))
        + 2.4 * exp(-(px2 * (1.0 / 44.0) + py2 * (1.0 / 22.0)));
    float nearGlow = 0.30 * exp(-(px2 * (1.0 / 460.0) + py2 * (1.0 / 190.0)));
    float farGlow = 0.07 * pow(1.0 + r2 * (1.0 / 480.0), -1.6) * exp(-r2 * (1.0 / 4200.0));
    float3 energy = core
        + nearGlow * float3(0.57, 0.76, 1.0)
        + farGlow * float3(0.52, 0.65, 1.0);
    float edge = 1.0 - ease((length(p / float2(122.0, 90.0)) - 0.1) * (1.0 / 0.9));
    return half3(pow(1.0 - exp(-energy), float3(1.0 / 2.2)) * (edge * strength));
}

// Multi-layered luminous head for light backgrounds referencing darkSmallSun:
// compact incandescent white orb nestled inside a soft Lithe azure-cyan optical glow.
inline void applyLightSmallSun(thread half3 &rgb, float2 delta, float invSize, float strength) {
    float2 p = delta * invSize;
    float r2 = dot(p, p);
    if (r2 > 7600.0) {
        return;
    }
    float edge = 1.0 - ease((length(p / float2(118.0, 86.0)) - 0.1) * (1.0 / 0.9));
    float w = edge * strength;
    if (w <= 0.001) {
        return;
    }
    float px2 = p.x * p.x;
    float py2 = p.y * p.y;
    float nearGlow = 0.30 * exp(-(px2 * (1.0 / 360.0) + py2 * (1.0 / 160.0)));
    float farGlow = 0.065 * pow(1.0 + r2 * (1.0 / 480.0), -1.6) * exp(-r2 * (1.0 / 4000.0));
    float auraL = pow(1.0 - exp(-(nearGlow + farGlow) * 2.1), 1.0 / 2.2);

    float nearShare = saturate(nearGlow / max(nearGlow + farGlow, 0.0001));
    half3 auraColor = mix(half3(0.42h, 0.72h, 1.00h), half3(0.02h, 0.62h, 0.96h), half(nearShare));
    rgb = mix(rgb, auraColor, half(saturate(auraL * 0.50 * w)));

    // Silky compact white core (pure smooth Gaussians, no hard edge).
    float core = (0.95 * exp(-(px2 * (1.0 / 16.0) + py2 * (1.0 / 8.0)))
        + 0.48 * exp(-(px2 * (1.0 / 64.0) + py2 * (1.0 / 32.0)))) * w;
    rgb = mix(rgb, half3(1.0h, 0.996h, 0.990h), half(saturate(core)));
}

inline half3 darkMergedSun(float2 delta, float invSize, constant AnimationUniforms &u) {
    float2 p = delta * invSize;
    float r2 = dot(p, p);
    float2 ep = p / float2(122.0, 90.0);
    float epLen2 = dot(ep, ep);
    if (epLen2 >= 1.0) {
        return half3(0.0h);
    }
    float edge = 1.0 - ease((sqrt(epLen2) - 0.1) * (1.0 / 0.9));
    float strength = u.starParams.z * u.starParams.w * edge;
    if (strength <= 0.001) {
        return half3(0.0h);
    }
    float angle = atan2(p.y, p.x);
    float shape = 1.0 + 0.22 * sin(angle * 3.0 + 0.7) + 0.13 * sin(angle * 7.0 - 1.3);
    float invShape2 = 1.0 / (shape * shape);
    float px2 = p.x * p.x;
    float py2 = p.y * p.y;
    float core = 24.0 * exp(-(px2 * (1.0 / 7.0) + py2 * (1.0 / 3.0)) * invShape2)
        + 2.4 * exp(-(px2 * (1.0 / 44.0) + py2 * (1.0 / 22.0)) * invShape2);
    float nearGlow = 0.30 * exp(-(px2 * (1.0 / 460.0) + py2 * (1.0 / 190.0)) * invShape2);
    float farGlow = 0.07 * pow(1.0 + r2 * (1.0 / 480.0), -1.6) * exp(-r2 * (1.0 / 4200.0));
    float3 energy = core
        + nearGlow * float3(0.57, 0.76, 1.0)
        + farGlow * float3(0.52, 0.65, 1.0);
    float raySum = 0.0;
    for (int i = 0; i < 7; i++) {
        float4 ray = u.rays[i].dirLen;
        float forward = p.x * ray.x + p.y * ray.y;
        if (forward <= 0.0 || forward >= ray.z) {
            continue;
        }
        float side = -p.x * ray.y + p.y * ray.x;
        float width = 1.2 + forward * 0.035;
        if (abs(side) > width * 3.2) {
            continue;
        }
        float t = saturate(1.0 - forward / ray.z);
        float r = exp(-forward / max(1.0, ray.z * 0.55))
            * gaussian(side / width)
            * ease(forward * 0.5)
            * (t * t);
        raySum += r * ray.w;
    }
    energy += raySum * u.starParams.x * float3(1.0, 0.97, 0.87);
    energy *= u.starParams.y;
    return half3(pow(1.0 - exp(-energy), float3(1.0 / 2.2)) * strength);
}

// Multi-spectral Lithe theme light palette for light-mode rays (electric sky, glacier
// cyan, sapphire-azure, luminous aqua, cobalt-sky) anchored to AppIcon & SwissOptics.
constant half3 kLightRayPalette[7] = {
    half3(0.02h, 0.58h, 0.98h), // Lithe primary azure
    half3(0.00h, 0.80h, 0.96h), // glacier cyan
    half3(0.12h, 0.52h, 0.99h), // luminous sapphire-azure
    half3(0.06h, 0.82h, 0.94h), // bright aqua
    half3(0.04h, 0.66h, 0.99h), // electric sky
    half3(0.20h, 0.58h, 0.99h), // soft cobalt-sky
    half3(0.00h, 0.74h, 0.98h)  // cerulean-cyan
};

// Multi-layered optical starburst for light mode referencing darkMergedSun:
// 1) wide atmospheric ice-sky lens scatter (farGlow)
// 2) rich multi-toned Lithe azure/cyan/sapphire inner corona (nearGlow + iridescent lobes)
// 3) long, velvety solid-Gaussian theme-colored light rays (zero hollow double lines)
// 4) subtle horizontal optical flare & warm sunlit champagne inner glint
// 5) silky, radiant incandescent white core orb that blooms smoothly into the corona.
inline void applyLightMergedSun(thread half3 &rgb, float2 delta, float invSize, constant AnimationUniforms &u) {
    float2 p = delta * invSize;
    float2 ep = p / float2(126.0, 94.0);
    float epLen2 = dot(ep, ep);
    if (epLen2 >= 1.0) {
        return;
    }
    float edge = 1.0 - ease((sqrt(epLen2) - 0.1) * (1.0 / 0.9));
    float strength = u.starParams.z * u.starParams.w * edge;
    if (strength <= 0.001) {
        return;
    }
    float r2 = dot(p, p);
    float angle = atan2(p.y, p.x);
    float haloShape = 1.0 + 0.18 * sin(angle * 3.0 + 0.7) + 0.09 * sin(angle * 7.0 - 1.3);
    float invHaloShape2 = 1.0 / (haloShape * haloShape);
    float px2 = p.x * p.x;
    float py2 = p.y * p.y;
    float pulse = u.starParams.x;
    float mergedScale = u.starParams.y;
    float easedExpansion = ease(u.headGeom.w);

    // Layer 1 & 2: Wide atmospheric scatter + elliptical Lithe theme corona + subtle anamorphic flare.
    float farGlow = 0.068 * pow(1.0 + r2 * (1.0 / 520.0), -1.55) * exp(-r2 * (1.0 / 4800.0));
    float nearGlow = 0.23 * exp(-(px2 * (1.0 / 500.0) + py2 * (1.0 / 220.0)) * invHaloShape2);
    float innerRing = 0.30 * exp(-(px2 * (1.0 / 135.0) + py2 * (1.0 / 68.0)) * invHaloShape2);
    float anamorphic = 0.16 * exp(-(px2 * (1.0 / 1300.0) + py2 * (1.0 / 26.0)));

    // Layer 3: Seven long, graceful, velvety solid-Gaussian light rays (no hollow double borders).
    float raySum = 0.0;
    float rayRootGlow = 0.0;
    half3 rayColorSum = half3(0.0h);
    float rootReach = mix(2.55, 1.05, easedExpansion);
    float rootWidthBase = mix(1.05, 1.65, easedExpansion);
    float rootWidthSlope = mix(0.024, 0.044, easedExpansion);
    float rootDecayScale = mix(0.28, 0.62, easedExpansion);
    for (int i = 0; i < 7; i++) {
        float4 ray = u.rays[i].dirLen;
        float forward = p.x * ray.x + p.y * ray.y;
        if (forward <= 0.0 || forward >= ray.z) {
            continue;
        }
        float side = -p.x * ray.y + p.y * ray.x;
        // Graceful slender optical flare tapering softly outward, matching darkMergedSun reach.
        float width = 1.48 + forward * 0.042;
        if (abs(side) > width * 3.2) {
            continue;
        }
        float progress = forward / ray.z;
        float t = saturate(1.0 - progress);
        float r = exp(-forward / max(1.0, ray.z * 0.70))
            * gaussian(side / width)
            * ease(forward * 0.45)
            * (t * t)
            * ray.w;
        raySum += r;
        rayColorSum += kLightRayPalette[i] * half(r);

        // Luminous white-pearl inner shaft: during flight stays nestled inside the colored
        // corona (inner ~38% of ray) for Dark-Mode brilliance; during fog expansion extends
        // softly across the blue morning mist just like dark mode's volumetric god-rays.
        float rootT = saturate(1.0 - progress * rootReach);
        if (rootT > 0.001) {
            float rootW = rootWidthBase + forward * rootWidthSlope;
            rayRootGlow += exp(-forward / max(1.0, ray.z * rootDecayScale))
                * gaussian(side / rootW)
                * ease(forward * 0.50)
                * (rootT * rootT)
                * ray.w;
        }
    }

    // Fuse atmospheric scatter, corona, anamorphic streak, and volumetric rays via darkMergedSun's
    // exact perceptual radiance compression curve (monotonic -> impossible to double-line).
    float rayEnergy = raySum * pulse * 1.42;
    float auraEnergy = (farGlow + nearGlow + innerRing + anamorphic + rayEnergy) * mergedScale;
    float auraL = pow(1.0 - exp(-auraEnergy), 1.0 / 2.2);

    // Multi-layered optical spectrum:
    // - farGlow: airy periwinkle-sky mist
    // - nearGlow: smooth angular shimmer between deep Lithe azure & glowing glacier cyan
    // - innerRing: bright luminous electric-aqua / sky-blue pocket that frames the white sun
    // - anamorphic: crisp luminous aqua lens streak
    // - rays: individual theme-colored volumetric beams
    float prismA = 0.5 + 0.5 * sin(angle * 2.0 - 0.55);
    float prismB = 0.5 + 0.5 * sin(angle * 3.0 + 1.4);
    half3 farTint = half3(0.36h, 0.65h, 0.99h);
    half3 nearTint = mix(half3(0.02h, 0.50h, 0.95h), half3(0.00h, 0.77h, 0.96h), half(prismA));
    half3 innerTint = mix(half3(0.04h, 0.68h, 0.99h), half3(0.18h, 0.86h, 0.98h), half(prismB));
    half3 anaTint = half3(0.12h, 0.82h, 0.99h);
    half3 meanRayTint = raySum > 0.0001 ? (rayColorSum / half(raySum)) : nearTint;

    float wFar = farGlow * 0.95;
    float wNear = nearGlow * 1.10;
    float wInner = innerRing * 1.25;
    float wAna = anamorphic * 1.25;
    float wRay = rayEnergy * 2.85;
    float wTotal = max(wFar + wNear + wInner + wAna + wRay, 0.0001);
    half3 auraColor = (farTint * half(wFar)
        + nearTint * half(wNear)
        + innerTint * half(wInner)
        + anaTint * half(wAna)
        + meanRayTint * half(wRay)) / half(wTotal);

    // Subtle sunlit warm-gold refraction whisper on one shoulder of the inner halo.
    float warmLobe = exp(-(px2 * (1.0 / 260.0) + py2 * (1.0 / 140.0)))
        * (0.35 + 0.65 * saturate(sin(angle - 0.9))) * 0.24;
    auraColor = mix(auraColor, half3(0.98h, 0.89h, 0.74h), half(saturate(warmLobe)));

    // Blend the multi-layered colored light field smoothly over the background.
    // Ease aura slightly as frosted blue fog fills in so white volumetric rays shine cleanly.
    float fogSoften = 1.0 - 0.38 * easedExpansion;
    float auraAlpha = saturate(pow(auraL, 1.22) * 0.72 * fogSoften) * strength;
    rgb = mix(rgb, auraColor, half(auraAlpha));

    // Layer 4: Silky, radiant incandescent white core + luminous inner ray shafts (pure smooth
    // Gaussians — zero hard cartoon cutout, glowing effortlessly into the theme-blue corona).
    float coreSoft = exp(-(px2 * (1.0 / 185.0) + py2 * (1.0 / 96.0)));
    float coreMid  = exp(-(px2 * (1.0 / 58.0)  + py2 * (1.0 / 30.0)));
    float coreHot  = exp(-(px2 * (1.0 / 16.0)  + py2 * (1.0 / 8.0)));
    float rootL = pow(1.0 - exp(-rayRootGlow * pulse * mix(1.35, 2.6, easedExpansion)), 1.0 / 2.2);

    // Luminous pale aqua-white inner bloom bridging theme cyan-blue -> blazing white.
    float bridge = saturate(coreSoft * 0.56 + rootL * mix(0.42, 0.76, easedExpansion)) * strength;
    rgb = mix(rgb, half3(0.88h, 0.975h, 1.00h), half(bridge));

    // Blazing sunlit pearl-white heart (matching darkMergedSun's luminous brilliance).
    float coreWhite = saturate(1.0 - exp(-(coreHot * 4.2 + coreMid * 1.45 + rootL * mix(0.65, 1.10, easedExpansion)))) * strength;
    half3 sunHeart = mix(half3(0.985h, 0.996h, 1.00h), half3(1.00h, 0.994h, 0.980h), half(coreHot));
    rgb = mix(rgb, sunHeart, half(coreWhite));
}

fragment half4 compressionFragment(AnimationVertex in [[stage_in]],
                                   constant AnimationUniforms &u [[buffer(0)]]) {
    float2 dimensions = u.viewport.xy;
    float2 p = in.uv * dimensions;
    float elapsed = u.viewport.z;
    float motion = u.options.x > 0.5 ? 0.0 : elapsed;
    float seed = u.options.z;
    float pixelScale = max(0.25, u.options.w);
    float fogTime = u.phase.z;
    float expansion = u.headGeom.w;
    bool dark = u.phase.w > 0.5;

    float cover = ease((fogTime - 0.34) * (1.0 / 0.28));
    float merge = 0.35 * ease(u.phase.x) + 0.65 * ease((u.phase.y - 0.64) * (1.0 / 0.32));
    float joined = u.starParams.w;
    float centerY = u.headGeom.y;

    // Background gradients tuned to AppIcon.icon (deep ocean navy / crisp ice paper).
    half3 rgb;
    if (dark) {
        float vGrad = saturate(in.uv.y);
        rgb = mix(half3(20, 27, 42) / 255.0h, half3(14, 18, 29) / 255.0h, half(vGrad));
    } else {
        float vGrad = saturate(in.uv.y);
        float2 corner = in.uv - float2(0.72, 0.44);
        float subtleGlow = exp(-dot(corner, corner) * 2.2) * 0.025;
        rgb = mix(half3(249, 251, 255) / 255.0h, half3(227, 236, 246) / 255.0h, half(vGrad));
        rgb = min(half3(1.0h), rgb + half(subtleGlow));
    }

    if (cover < 1.0 && u.fibers[0].geom.w > 0.001) {
        float seedPhase = seed * 6.2831853;
        float seedWave1 = seedPhase * 0.35;
        float seedWave2 = seedPhase * 0.25;
        float waveSpread = (1.0 - 0.965 * merge) * (0.035 + 0.52 * ease((elapsed * 1.2 - 1.5) * (1.0 / 3.5)));
        float mergeSway = sin(p.x * (1.0 / 110.0) - motion * 1.25 + seedPhase * 0.2) * 3.0;
        half3 fibersAccum = half3(0.0h);
        half3 lightAbsorb = half3(0.0h);
        half lightSpecular = 0.0h;
        half lightDispersion = 0.0h;
        half3 lightDispersionColor = half3(0.0h);
        half lightShadow = 0.0h;

        float smallSunInvSize = 1.0 / 0.58;

        for (int slot = 0; slot < 6; slot++) {
            float4 fg = u.fibers[slot].geom;
            float lineFront = fg.x;
            float born = fg.y;
            if (born <= 0.001) {
                continue;
            }

            if (p.x <= lineFront + 3.0) {
                float4 fp = u.fibers[slot].phase;
                float qFront = saturate(1.0 - (lineFront - p.x) / max(lineFront + 110.0, 100.0));
                float eqFront = ease(qFront);
                float q = saturate((p.x + 20.0) / max(1.0, lineFront + 20.0));
                float eq = ease(q);
                float pWave1 = p.x / kWavelengths[slot] - fp.y + kPhases[slot] + seedWave1;
                float pWave2 = p.x * kInvWaves2[slot] - fp.z + kPhases[slot] * 1.7 + seedWave2;
                float wave = sin(pWave1) * (kAmplitudes[slot] * 1.61) + sin(pWave2) * (7.0 * 1.61);
                float braid = kBraidOffset[slot] * 1.35 * (1.0 - 0.3 * eq)
                    + sin(p.x / (68.0 + float(slot) * 9.0) - motion * (1.6 + float(slot) * 0.14) + kPhases[slot])
                    * 2.2 * (1.0 - 0.45 * eq);
                float cy = centerY
                    + (fp.x + wave * waveSpread) * (1.0 - eqFront * fp.w)
                    + (mergeSway + braid) * merge * (1.0 - eqFront);

                // Smooth taper into the glowing head eliminates the blunt 2px cut in opening.
                float bodyProfile = 0.52 + 0.48 * sin(min(q, 0.85) * M_PI_F * 0.88);
                float tipTaper = 1.0 - 0.88 * ease((q - 0.68) * (1.0 / 0.32));
                float radius = kThicknesses[slot] * fg.w * bodyProfile * tipTaper;
                float dy = abs(p.y - cy);
                float haloExtent = 3.0 * (12.0 + kThicknesses[slot]);
                if (dy < max(radius * 2.8, haloExtent)) {
                    float safeRadius = max(0.02, radius);
                    float v = (p.y - cy) / safeRadius;
                    float ridge = -0.30 + 0.22 * sin(q * 4.8 + float(slot) * 0.9) + 0.08 * sin(motion * 0.65 + q * 3.0);
                    float d = v - ridge;
                    float endFeather = 1.0 - ease((p.x - lineFront + 1.5) * 0.25);
                    float coverage = born * endFeather * min(1.0, radius);
                    float footprint = max(0.005, (pixelScale / safeRadius) * 0.55);
                    float crestWidth = length(float2(0.12, footprint));
                    float blueWidth = length(float2(0.14, footprint));
                    float warmWidth = length(float2(0.17, footprint));
                    float packetBase = 0.5 + 0.5 * cos((p.x - motion * (106.0 + float(slot) * 7.0)) / (118.0 + float(slot) * 7.0) * (M_PI_F * 2.0) + float(slot) * 1.7 + seedPhase);
                    float packet2 = packetBase * packetBase;
                    float packet = packet2 * packet2 * packetBase;
                    float energy = (0.38 + 0.62 * eq) * (0.76 + packet * 0.62) * 1.4;
                    float reflection = (0.56 + 0.44 * sin(q * M_PI_F)) * 1.02;

                    if (dark) {
                        float3 light = 0.36 * gaussian((v + 0.04) * (1.0 / 0.58)) * (float3(kDarkColors[slot]) * 0.65 + 0.35)
                            + 0.52 * gaussian(d * (1.0 / 0.36)) * reflection * float3(0.65, 0.83, 1.0)
                            + 1.45 * (0.12 / crestWidth) * gaussian(d / crestWidth) * reflection * float3(1.0, 0.985, 0.94)
                            + 0.75 * (0.14 / blueWidth) * gaussian((d + 0.22) / blueWidth) * reflection * float3(0.10, 0.69, 1.0)
                            + 0.38 * (0.17 / warmWidth) * gaussian((d - 0.20) / warmWidth) * reflection * float3(1.0, 0.59, 0.22)
                            + 0.12 * gaussian((v - 0.60) * (1.0 / 0.15)) * float3(0.54, 0.80, 1.0);
                        float3 fiber = (1.0 - exp(-light * energy)) * coverage;
                        float nearHead = ease((p.x - lineFront + 90.0) * (1.0 / 90.0));
                        float nh2 = nearHead * nearHead;
                        float haloRatio = (p.y - cy) / (12.0 + kThicknesses[slot]);
                        fiber += exp(-haloRatio * haloRatio) * (nh2 * nh2) * float3(kDarkColors[slot]) * (0.12 * coverage);
                        fibersAccum = 1.0h - (1.0h - fibersAccum) * (1.0h - half3(saturate(fiber)));
                    } else {
                        // Light mode: Beer-Lambert translucent glass ribbon + caustic dispersion.
                        float body = gaussian((v + 0.02) * (1.0 / 0.62)) * coverage;
                        float density = body * (0.48 + 0.42 * eq) * (0.85 + packet * 0.45);
                        lightAbsorb += kLightAbsorption[slot] * half(density * 0.78);
                        float nearHead = ease((p.x - lineFront + 88.0) * (1.0 / 88.0));
                        float nh2 = nearHead * nearHead;
                        float haloRatio = (p.y - cy - 4.5) / (11.0 + kThicknesses[slot] * 0.9);
                        lightShadow += half(exp(-haloRatio * haloRatio) * (0.045 + 0.08 * nh2) * coverage);

                        // Subtle prism edge tints: bright aqua inner edge & warm apricot outer glint.
                        float crest = gaussian(d / max(0.11, crestWidth)) * reflection * (0.68 + 0.32 * packet) * coverage;
                        float cyanEdge = gaussian((d + 0.25) / max(0.14, blueWidth)) * reflection * coverage;
                        float warmEdge = gaussian((d - 0.26) / max(0.16, warmWidth)) * reflection * coverage;
                        lightSpecular = max(lightSpecular, half(saturate(crest * 0.88)));
                        half dispW = half(saturate((cyanEdge * 0.45 + warmEdge * 0.42) * (0.72 + 0.28 * packet)));
                        lightDispersionColor += half3(0.0h, 0.72h, 1.0h) * half(cyanEdge * 0.45)
                            + half3(1.0h, 0.56h, 0.18h) * half(warmEdge * 0.48);
                        lightDispersion = max(lightDispersion, dispW);
                    }
                }
            }

            if (joined < 1.0) {
                float headStrength = 0.78 * born * (1.0 - joined);
                float2 deltaHead = p - float2(lineFront, fg.z);
                if (dark) {
                    half3 lightHead = darkSmallSun(deltaHead, smallSunInvSize, headStrength);
                    rgb = 1.0h - (1.0h - rgb) * (1.0h - lightHead);
                } else {
                    applyLightSmallSun(rgb, deltaHead, smallSunInvSize, headStrength);
                }
            }
        }

        half fadeFibers = half(1.0 - cover);
        if (dark) {
            rgb = 1.0h - (1.0h - rgb) * (1.0h - fibersAccum * fadeFibers);
        } else {
            // Apply caustic shadow, Beer-Lambert blue transmission, prism dispersion, and pearl crest.
            half3 glassTint = rgb * exp(-lightAbsorb * fadeFibers * 0.92h);
            half shadowMix = saturate(lightShadow * fadeFibers);
            glassTint = mix(glassTint, glassTint * half3(0.76h, 0.87h, 0.98h), shadowMix);
            if (lightDispersion > 0.002h) {
                half3 normDisp = lightDispersionColor / max(lightDispersion, 0.01h);
                glassTint = mix(glassTint, saturate(normDisp), saturate(lightDispersion * 0.72h * fadeFibers));
            }
            half crestMix = saturate(lightSpecular * 0.78h * fadeFibers);
            rgb = mix(glassTint, half3(1.0h, 0.997h, 0.992h), crestMix);
        }
    }

    if (fogTime > 0.0) {
        float ft = u.options.x > 0.5 ? 0.0 : fogTime;
        float2 uv = in.uv;
        float2 seedOff = float2(seed * 3.7, -seed * 2.9);
        float2 delta = uv - float2(354.0 / 360.0, centerY / max(1.0, dimensions.y));
        float advance = u.fogParams.x;
        float edgeStrength = u.fogParams.y;
        float breathAmount = u.fogParams.z;
        float breathPhase = u.fogParams.w;

        // Cheap horizontal distance check before evaluating 3 rotated noise octaves.
        float approxDist = length(float2(delta.x * 0.96, delta.y * 0.50));
        if (approxDist < advance + 0.42 || cover > 0.001) {
            float warp = noise(uv * 3.0 + float2(ft * 0.11, -ft * 0.09) + seedOff);
            float2 billowUV = rotateOctave(uv * 4.0) + warp * float2(0.8, 0.6) + float2(-ft * 0.16, ft * 0.11) + seedOff * 1.3;
            float billow = noise(billowUV);
            float2 detailUV = rotateOctave(rotateOctave(uv * 8.5)) + float2(ft * 0.13, -ft * 0.07) - seedOff * 0.8;
            float detail = noise(detailUV);

            // Smooth elliptical wave front removes the Manhattan diamond crease.
            float2 scaledDelta = float2(delta.x * 0.96, delta.y * 0.50);
            float distance = sqrt(dot(scaledDelta, scaledDelta) + 0.0025)
                + (billow - 0.5) * 0.28
                + (detail - 0.5) * 0.055
                + sin(uv.y * 10.0 + uv.x * 3.5 + seed * 6.2831853) * 0.032;
            float density = ease((advance + 0.09 - distance) * (1.0 / 0.30)) * ease(fogTime * 10.0);
            if (density > 0.001 || cover > 0.001) {
                float cloud = 0.72 * billow + 0.28 * detail;
                float ridge = 1.0 - abs(cloud * 2.0 - 1.0);
                float breath = sin(breathPhase) * 0.065 * breathAmount;
                float sourceDistance = length(delta * float2(1.0488, 1.3038));
                float radiance = saturate(exp(-sourceDistance / (0.065 + (0.50 + breath) * expansion * expansion)) * (0.99 + breath * 0.4));
                float light = saturate(0.30 + ridge * 0.20 + radiance * 0.50 + breath + sin(breathPhase - sourceDistance * 1.6) * 0.05 * breathAmount);

                float edge = (distance - advance + 0.06) * (1.0 / 0.27);
                float scattering = (3.2 * gaussian(edge * 1.7677) + 1.1 * gaussian(edge * 0.7453)) * (0.55 + 0.45 * billow) * edgeStrength;
                float glow = (1.0 - exp(-scattering)) * ease(density * (1.0 / 0.24));

                half3 fog;
                if (dark) {
                    // Gently calmer twilight-silver ceiling so dark desktops don't flash harshly.
                    half3 base = half3(114, 136, 164) + half(light) * half3(48, 42, 34);
                    half3 warmWhite = half3(244.0 + 6.0 * radiance * radiance, 248.0, 253.0 - 12.0 * radiance * radiance);
                    fog = mix(base, warmWhite, half(radiance)) / 255.0h;
                    fog = mix(fog, half3(246, 250, 255) / 255.0h, half(glow));
                } else {
                    // Light mode: crisp frosted morning glass with iridescent cyan-to-apricot leading edge.
                    half3 base = half3(198, 217, 238) + half(light) * half3(36, 26, 14);
                    half3 sunlitPearl = half3(255.0, 250.0 + 3.0 * radiance, 242.0 + 9.0 * (1.0 - radiance));
                    fog = mix(base, sunlitPearl, half(saturate(radiance * 0.88))) / 255.0h;
                    float warmCrest = ease((edge + 0.12) * 2.5);
                    half3 rimTint = mix(half3(0.24h, 0.74h, 0.98h), half3(1.0h, 0.76h, 0.50h), half(warmCrest));
                    fog = mix(fog, mix(half3(0.99h, 0.995h, 1.0h), rimTint, 0.50h), half(saturate(glow * 0.90)));
                }
                rgb = mix(rgb, fog, half(max(cover, density * (0.84 + cloud * 0.12))));
            }
        }
    }

    if (joined > 0.0 && u.starParams.z > 0.0) {
        float2 deltaHead = p - u.headGeom.xy;
        float invMergedSize = 1.0 / max(0.1, u.headGeom.z);
        if (dark) {
            half3 highlight = darkMergedSun(deltaHead, invMergedSize, u);
            rgb = 1.0h - (1.0h - rgb) * (1.0h - highlight);
        } else {
            applyLightMergedSun(rgb, deltaHead, invMergedSize, u);
        }
    }

    float alpha = u.options.y;
    if (u.reveal.w >= 0.0) {
        float amount = u.reveal.z;
        float2 origin = u.reveal.xy * dimensions;
        float farthest = length(max(origin, dimensions - origin));
        float curl = (noise(rotateOctave(in.uv * 4.0) + float2(motion * 0.13, -motion * 0.09)) - 0.5) * 54.0;
        float reach = -80.0 + amount * (farthest + 170.0);
        float edge = (length(p - origin) + curl - reach) * (1.0 / 80.0);
        float mask = ease(edge + 0.5) * (1.0 - ease((amount - 0.94) * (1.0 / 0.06)));
        float age = u.reveal.w;
        float fade = ease((age - 0.0945) * (1.0 / 0.34425));
        float pulse = ease(age * (1.0 / 0.055)) * (1.0 - fade) / (1.0 + 0.9 * fade);
        float scattering = 3.2 * gaussian(edge * 1.7677) + 1.1 * gaussian(edge * 0.7453);
        float glow = 1.0 - exp(-scattering * pulse);
        float2 a = u.cursor.xy * dimensions;
        float2 b = u.cursor.zw * dimensions;
        float2 ab = b - a;
        float distCursor = length(p - a - ab * saturate(dot(p - a, ab) / max(0.001, dot(ab, ab))));
        glow = max(glow, 0.09 * exp(-distCursor * distCursor * (1.0 / 72.0)) * pulse);
        float combined = glow + mask * (1.0 - glow);
        half3 rimColor = dark
            ? half3(0.96h, 0.985h, 1.0h)
            : mix(half3(0.56h, 0.80h, 0.98h), half3(0.97h, 0.99h, 1.0h), half(saturate(glow * 1.15)));
        rgb = combined > 0.0
            ? (rgb * half(mask * (1.0 - glow)) + rimColor * half(glow)) / half(combined)
            : half3(0.0h);
        alpha *= combined;
    }

    // Subtle interleaved-gradient dither removes 8-bit banding in smooth fog gradients.
    float dither = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
    rgb = saturate(rgb + half(dither * (1.0 / 255.0)));

    return half4(rgb * half(alpha), half(alpha));
}
