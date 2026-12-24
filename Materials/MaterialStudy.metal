#include <metal_stdlib>
using namespace metal;

struct PanelVertex {
    float3 position;
    float3 normal;
    uint surface;
    uint part;
};

struct RibbonVertex {
    float3 position;
    float3 normal;
};

struct StudyUniforms {
    float4 screen;
    float4 view;
    float4x4 envRotation;
    // x: shadingMode (0 = directional roughness, 1 = anisotropic GGX)
    // y: doorAngle (radians)
    // z: cassetteOffsetY (mm)
    // w: ledState (0=off, 1=ready, 2=playing, 3=jammed)
    float4 params;
    // x: supplyRadiusScale, y: takeUpRadiusScale, z: supplyAngle, w: takeUpAngle
    float4 reelState;
    // Key depression [0..1] for keys 0..3
    float4 keyTravelA;
    // x: key4, y: key5, z: cassetteVisible (0 or 1), w: exposure
    float4 keyTravelB;
    // x: themeID (0=T01 Silver, 1=B02 Blue-Silver, 2=C03 Transparent)
    // y: headEngage [0..1] (magnetic head & pinch roller travel)
    // z: hasCoverArt (0 or 1)
    // w: cassettePitchRad (V04 6DoF tilt during insertion/ejection)
    float4 extra;
    // V04/V05: x: cassetteOffsetZ (mm), y: pitchSin, z: pitchCos, w: reserved
    float4 cameraPose;
    // V05: Meshing drive train angles: x=leftGear, y=idlerGear, z=rightGear, w=flywheel
    float4 driveAngles;
    // V06: Custom cassette shell linear RGB (xyz) + active flag (w)
    float4 shellColor;
};

struct PanelVarying {
    float4 clip [[position]];
    float3 world;
    float3 localPos;
    float3 normal;
    uint surface [[flat]];
    uint part [[flat]];
};

struct RibbonVarying {
    float4 clip [[position]];
    float3 world;
    float3 normal;
};

static float keyTravelForPart(uint part, constant StudyUniforms &u) {
    switch (part) {
    case 7:  return u.keyTravelA.x;
    case 8:  return u.keyTravelA.y;
    case 9:  return u.keyTravelA.z;
    case 10: return u.keyTravelA.w;
    case 11: return u.keyTravelB.x;
    case 12: return u.keyTravelB.y;
    default: return 0.0;
    }
}

static float3 rotateX(float3 v, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return float3(v.x, c * v.y - s * v.z, s * v.y + c * v.z);
}

static float3 rotateY(float3 v, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return float3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}

static float3 rotateZ(float3 v, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return float3(c * v.x - s * v.y, s * v.x + c * v.y, v.z);
}

static float4 projectPoint(float3 pos, constant StudyUniforms &u) {
    float sinY = u.view.x;
    float cosY = u.view.z;
    float sinP = u.cameraPose.y;
    float cosP = u.cameraPose.z > 0.001 ? u.cameraPose.z : 1.0;

    float3 shifted = pos - float3(0.0, 0.0, 3.0);
    // Apply yaw then gentle pitch orbit for 3D inspection
    float rx = cosY * shifted.x - sinY * shifted.z;
    float rz1 = sinY * shifted.x + cosY * shifted.z;
    float ry = cosP * shifted.y - sinP * rz1;
    float depth = sinP * shifted.y + cosP * rz1;

    // V01/V02 subtle perspective foreshortening (~24 deg studio lens) so open doors & 6DoF cassettes have true depth!
    float persp = 1.0 / max(0.55, 1.0 - depth / 480.0);
    return float4(rx * u.screen.x * persp, ry * u.screen.y * persp, 0.5 - depth / 170.0, 1.0);
}

vertex PanelVarying materialStudyVertex(
    uint id [[vertex_id]],
    constant PanelVertex *mesh [[buffer(0)]],
    constant StudyUniforms &u [[buffer(1)]]
) {
    PanelVertex item = mesh[id];
    float3 pos = item.position;
    float3 nrm = item.normal;
    uint part = item.part;
    uint themeID = uint(u.extra.x + 0.5);

    // In C-03 Transparent Edition, hide opaque frontShell (rendered via translucentShell pass instead)
    if (part == 17 && item.surface == 0 && themeID == 2) {
        return {float4(2.0, 2.0, 2.0, 1.0), pos, pos, nrm, item.surface, part};
    }

    // Hide cassette parts cleanly when empty
    bool isCassette = (part >= 2 && part <= 6);
    if (isCassette && u.keyTravelB.z < 0.5) {
        return {float4(2.0, 2.0, 2.0, 1.0), pos, pos, nrm, item.surface, part};
    }

    // Reel pack dynamic radius (squared-radius area conserved on CPU) & hub rotation
    if (part == 3 || part == 5) {
        float2 center = float2(-15.0, 13.0);
        float2 rel = pos.xy - center;
        if (part == 3) rel *= u.reelState.x;
        float3 rot = rotateZ(float3(rel, pos.z), -u.reelState.z);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, -u.reelState.z);
    } else if (part == 4 || part == 6) {
        float2 center = float2(15.0, 13.0);
        float2 rel = pos.xy - center;
        if (part == 4) rel *= u.reelState.y;
        float3 rot = rotateZ(float3(rel, pos.z), -u.reelState.w);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, -u.reelState.w);
    }

    // V05: Physically meshing internal drive train (14T : 11T : 14T + flywheel)
    if (part == 14) {
        float2 center = float2(-15.0, -9.5);
        float3 rot = rotateZ(float3(pos.xy - center, pos.z), u.driveAngles.x);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, u.driveAngles.x);
    } else if (part == 18) {
        float2 center = float2(0.0, -9.5);
        float3 rot = rotateZ(float3(pos.xy - center, pos.z), u.driveAngles.y);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, u.driveAngles.y);
    } else if (part == 15) {
        float2 center = float2(15.0, -9.5);
        float3 rot = rotateZ(float3(pos.xy - center, pos.z), u.driveAngles.z);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, u.driveAngles.z);
    } else if (part == 19) {
        float2 center = float2(31.0, -9.5);
        float3 rot = rotateZ(float3(pos.xy - center, pos.z), u.driveAngles.w);
        pos = float3(center + rot.xy, rot.z);
        nrm = rotateZ(nrm, u.driveAngles.w);
    }

    // Magnetic head + pinch roller slide up toward tape strip when engaged
    if (part == 16) {
        pos.y += u.extra.y * 2.6;
    }

    // V04 / G02: Full 6DoF cassette insertion/ejection + 180-deg Y-axis Side A/B flip!
    if (isCassette) {
        float flipYaw = u.cameraPose.w;
        float pitch = u.extra.w;
        float3 pivot = float3(0.0, 15.2, 6.0);
        if (abs(flipYaw) > 0.0001) {
            pos = pivot + rotateY(pos - pivot, flipYaw);
            nrm = rotateY(nrm, flipYaw);
        }
        if (abs(pitch) > 0.0001) {
            pos = pivot + rotateX(pos - pivot, pitch);
            nrm = rotateX(nrm, pitch);
        }
        pos.y += u.params.z;
        pos.z += u.cameraPose.x;
    }

    // Door hinge rotation around (0, 42, 4.4): negative X-rotation swings bottom OUTWARD (+Z) toward viewer!
    if (part == 1 && abs(u.params.y) > 0.0001) {
        float3 hinge = float3(0.0, 42.0, 4.4);
        pos = hinge + rotateX(pos - hinge, -u.params.y);
        nrm = rotateX(nrm, -u.params.y);
    }

    // Mechanical key depression (bounded travel so keycap always stays cleanly in front of recess well at z=4.8mm!)
    if (part >= 7 && part <= 12) {
        float t = clamp(keyTravelForPart(part, u), 0.0, 1.0);
        if (t > 0.0001) {
            float3 pivot = float3(pos.x, -21.6, 6.5);
            float3 rel = pos - pivot;
            rel = rotateX(rel, 0.020 * t);
            pos = pivot + rel + float3(0.0, 0.0, -1.25 * t);
            nrm = rotateX(nrm, 0.020 * t);
        }
    }

    return {projectPoint(pos, u), pos, item.position, nrm, item.surface, part};
}

// Khronos PBR Neutral Tone Mapping (Apache-2.0, adapted from KhronosGroup/ToneMapping pbrNeutral.glsl; see ThirdPartyNotices.md)
static float3 pbrNeutralToneMapping(float3 color) {
    const float startCompression = 0.8 - 0.04;
    const float desaturation = 0.15;
    float x = min(color.r, min(color.g, color.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    color -= offset;
    float peak = max(color.r, max(color.g, color.b));
    if (peak < startCompression) return color;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    color *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(color, float3(newPeak), g);
}

static float2 dirToEquirectUV(float3 d) {
    float u = atan2(d.x, d.z) / (2.0 * M_PI_F) + 0.5;
    float v = acos(clamp(d.y, -1.0, 1.0)) / M_PI_F;
    return float2(u, v);
}

static float3 sampleStudioIBL(
    float3 ray,
    float roughness,
    texture2d<float> envSpec,
    texture2d<float> envDiff
) {
    constexpr sampler envSampler(filter::linear, mip_filter::linear, address::repeat);
    float2 uv = dirToEquirectUV(normalize(ray));
    float maxLod = float(max(int(envSpec.get_num_mip_levels()) - 1, 0));
    float lod = clamp(roughness, 0.0, 1.0) * maxLod;
    float3 spec = envSpec.sample(envSampler, uv, level(lod)).rgb;
    float3 diff = envDiff.sample(envSampler, uv).rgb;
    return mix(spec, diff, smoothstep(0.65, 1.0, roughness));
}

static float D_GGX_Aniso(float NoH, float ToH, float BoH, float at, float ab) {
    float a2 = at * ab;
    float3 v = float3(ab * ToH, at * BoH, a2 * NoH);
    float v2 = dot(v, v);
    float w2 = a2 / max(v2, 1e-5);
    return a2 * w2 * w2 * (1.0 / M_PI_F);
}

static float V_SmithGGXCorrelatedAniso(float at, float ab, float ToV, float BoV, float ToL, float BoL, float NoV, float NoL) {
    float lambdaV = NoL * length(float3(at * ToV, ab * BoV, NoV));
    float lambdaL = NoV * length(float3(at * ToL, ab * BoL, NoL));
    return 0.5 / max(lambdaV + lambdaL, 1e-5);
}

static float3 F_Schlick(float3 f0, float VoH) {
    return f0 + (1.0 - f0) * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
}

static float edgeShadow(float2 point, float2 halfSize, float radius) {
    float2 corner = abs(point) - halfSize + radius;
    float distance = length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - radius;
    return 1.0 - 0.34 * exp(-0.24 * max(distance, 0.0));
}

static float screwAO(float2 p) {
    float2 c1 = p - float2(-45.5, 49.0);
    float2 c2 = p - float2(45.5, 49.0);
    float2 c3 = p - float2(-45.5, -49.0);
    float2 c4 = p - float2(45.5, -49.0);
    float d = min(min(length(c1), length(c2)), min(length(c3), length(c4)));
    return 1.0 - 0.28 * exp(-0.65 * max(d - 2.2, 0.0));
}

fragment float4 materialStudyFragment(
    PanelVarying input [[stage_in]],
    constant StudyUniforms &u [[buffer(1)]],
    texture2d<float> markings [[texture(0)]],
    texture2d<float> envSpec [[texture(1)]],
    texture2d<float> envDiff [[texture(2)]],
    texture2d<float> brdfLUT [[texture(3)]],
    texture2d<float> labelTex [[texture(4)]]
) {
    constexpr sampler inkSampler(filter::linear, address::clamp_to_zero);
    constexpr sampler lutSampler(filter::linear, address::clamp_to_edge);

    float3 n = normalize(input.normal);
    float3 v = normalize(u.view.xyz);
    float NoV = max(dot(n, v), 0.001);
    uint themeID = uint(u.extra.x + 0.5);

    float3x3 envRot = float3x3(u.envRotation[0].xyz, u.envRotation[1].xyz, u.envRotation[2].xyz);
    float3 r = reflect(-v, n);
    float3 rEnv = normalize(envRot * r);
    float3 nEnv = normalize(envRot * n);

    float3 keyDir = normalize(envRot * normalize(float3(-0.34, 0.48, 1.0)));
    float3 fillDir = normalize(envRot * normalize(float3(0.82, -0.34, 1.0)));

    float3 irradiance = sampleStudioIBL(nEnv, 1.0, envSpec, envDiff);
    float3 light = 0.14 + irradiance * 0.25
                 + max(dot(n, keyDir), 0.0) * float3(0.70, 0.66, 0.60)
                 + max(dot(n, fillDir), 0.0) * float3(0.20, 0.25, 0.34);

    float3 color = 0.0;
    float2 position = input.localPos.xy;
    float exposure = u.keyTravelB.w > 0.01 ? u.keyTravelB.w : 1.0;

    switch (input.surface) {
    case 0: {
        // Front metal chassis (T-01 Silver or B-02 Retro Blue-Silver)
        float grainMask = 1.0 - smoothstep(0.22, 0.60, fwidth(position.y));
        float grain = sin(position.y * 35.0 + sin(position.y * 17.6 + position.x * 0.07))
                    + 0.5 * sin(position.y * 57.0 + position.x * 0.18);
        float broad = sin(position.y * 4.6 + sin(position.x * 0.063)) * 0.012;
        float shadow = edgeShadow(position - float2(0.0, 18.5), float2(45.0, 27.5), 6.0)
                     * edgeShadow(position - float2(0.0, -31.3), float2(45.5, 11.5), 5.0)
                     * screwAO(position);
        // Subtle outer bevel vignette for tangible 3D machined chassis thickness
        float edgeVignette = 1.0 - 0.14 * smoothstep(42.0, 53.0, max(abs(position.x), abs(position.y) * 0.90));
        shadow *= edgeVignette;

        // Theme color palette: T-01 Silver vs B-02 Retro Blue-Silver (silver top trim band)
        bool isBlueBody = (themeID == 1) && (position.y < 43.0);
        float3 baseF0 = isBlueBody ? float3(0.14, 0.30, 0.58) : float3(0.76, 0.78, 0.82);
        float3 diffuseTint = isBlueBody ? float3(0.04, 0.11, 0.24) : float3(0.16, 0.17, 0.19);

        float3 T = normalize(cross(float3(0.0, 1.0, 0.0), n));
        if (length(cross(float3(0.0, 1.0, 0.0), n)) < 0.01) T = float3(1.0, 0.0, 0.0);
        float3 B = normalize(cross(n, T));

        if (u.params.x < 0.5) {
            float rough = clamp(0.32 + grainMask * grain * 0.045 + broad * 0.8, 0.16, 0.55);
            float2 lut = brdfLUT.sample(lutSampler, float2(NoV, rough)).rg;
            float3 envRefl = sampleStudioIBL(rEnv, rough, envSpec, envDiff) * (baseF0 * lut.x + lut.y);
            float3 h = normalize(v + keyDir);
            float NoL = max(dot(n, keyDir), 0.0);
            float a = rough * rough;
            float D = D_GGX_Aniso(max(dot(n, h), 0.0), dot(T, h), dot(B, h), a, a);
            float V = V_SmithGGXCorrelatedAniso(a, a, dot(T, v), dot(B, v), dot(T, keyDir), dot(B, keyDir), NoV, NoL);
            float3 F = F_Schlick(baseF0, max(dot(v, h), 0.0));
            color = (diffuseTint * light + envRefl * 0.92 + D * V * F * NoL * float3(1.15, 1.09, 1.00))
                  * shadow * (1.0 + broad + grainMask * grain * 0.032);
        } else {
            float at = clamp(0.14 + grainMask * grain * 0.018, 0.08, 0.26);
            float ab = clamp(0.56 + grainMask * grain * 0.055, 0.38, 0.74);
            float3 anisoDir = cross(B, v);
            float3 anisoTangent = cross(anisoDir, B);
            float3 bentNormal = normalize(mix(n, anisoTangent, 0.36));
            float3 rAniso = normalize(envRot * reflect(-v, bentNormal));
            float2 lut = brdfLUT.sample(lutSampler, float2(NoV, 0.26)).rg;
            float3 envRefl = sampleStudioIBL(rAniso, 0.26, envSpec, envDiff) * (baseF0 * lut.x + lut.y);

            float3 specDirect = 0.0;
            float3 dirs[2] = {keyDir, fillDir};
            float3 cols[2] = {float3(1.22, 1.15, 1.05), float3(0.38, 0.46, 0.58)};
            for (int i = 0; i < 2; ++i) {
                float3 L = dirs[i];
                float NoL = max(dot(n, L), 0.0);
                if (NoL > 0.0) {
                    float3 H = normalize(v + L);
                    float D = D_GGX_Aniso(max(dot(n, H), 0.0), dot(T, H), dot(B, H), at, ab);
                    float V = V_SmithGGXCorrelatedAniso(at, ab, dot(T, v), dot(B, v), dot(T, L), dot(B, L), NoV, NoL);
                    float3 F = F_Schlick(baseF0, max(dot(v, H), 0.0));
                    specDirect += D * V * F * NoL * cols[i];
                }
            }
            color = (diffuseTint * light + envRefl * 0.96 + specDirect)
                  * shadow * (1.0 + broad + grainMask * grain * 0.030);
        }
        break;
    }
    case 1: {
        // Matte black ABS plastic with dielectric Fresnel
        float3 envRefl = sampleStudioIBL(rEnv, 0.42, envSpec, envDiff);
        float fresnel = 0.04 + 0.14 * pow(1.0 - NoV, 4.0);
        color = float3(0.015, 0.018, 0.022) * light + envRefl * fresnel;
        break;
    }
    case 2: {
        // Play key / cassette label strip (59x10.6mm at y=24.4 -> exact 1:1 album cover art!)
        bool isCassetteLabel = (input.part == 2 && position.y > 19.0 && position.y < 29.8);
        if (isCassetteLabel && u.extra.z > 0.5) {
            float2 luv = float2((position.x + 29.5) / 59.0, 1.0 - (position.y - 19.1) / 10.6);
            float3 texCol = labelTex.sample(lutSampler, luv).rgb;
            color = texCol * (0.48 + 0.52 * light) + sampleStudioIBL(rEnv, 0.35, envSpec, envDiff) * 0.04;
            color = pbrNeutralToneMapping(color * exposure);
            return float4(color, 1.0);
        }
        float3 envRefl = sampleStudioIBL(rEnv, 0.30, envSpec, envDiff);
        float fresnel = 0.04 + 0.12 * pow(1.0 - NoV, 4.0);
        float3 keyTint = (themeID == 1) ? float3(0.92, 0.62, 0.08) : float3(0.84, 0.155, 0.032);
        color = keyTint * light + envRefl * fresnel;
        break;
    }
    case 3: {
        // G01: Dark-tinted acrylic window with studio diagonal glass glare + etched 100·50·0 tape gauge ticks
        float rim = pow(1.0 - NoV, 3.6);
        float3 envRefl = sampleStudioIBL(rEnv, 0.05, envSpec, envDiff);
        float diagonal = rEnv.x * 0.85 - rEnv.y * 0.53 + position.x * 0.012 + position.y * 0.009;
        float streak = 1.15 * exp(-pow((diagonal + 0.14) * 5.2, 4.0))
                     + 0.48 * exp(-pow((diagonal - 0.26) * 9.0, 4.0));
        // Subtle acrylic bezel rim highlight around outer window frame
        float frameDist = max(abs(position.x) - 41.5, abs(position.y - 18.5) - 24.0);
        float edgeBevel = smoothstep(-2.2, 0.8, frameDist) * 0.22;
        // Etched tape-gauge micro-ticks between left & right reels (y in [12.0, 14.2], x in [-7, +7])
        float inGauge = step(-7.2, position.x) * step(position.x, 7.2) * step(12.2, position.y) * step(position.y, 13.8);
        float tickLine = smoothstep(0.88, 0.97, cos(position.x * 1.32)) * inGauge * 0.24;
        float3 glassColor = float3(0.010, 0.020, 0.030)
                          + (envRefl * 0.38 + streak * 0.22 + edgeBevel) * (0.52 + rim * 1.15)
                          + float3(0.75, 0.82, 0.90) * tickLine;
        glassColor = pbrNeutralToneMapping(glassColor * exposure);
        return float4(glassColor, clamp(0.22 + rim * 0.54 + edgeBevel * 0.4 + tickLine * 0.6, 0.20, 0.86));
    }
    case 4: {
        // V06/G01: Custom cassette shell material + dynamic door-bezel cavity shadow (lightens when door opens!)
        float3 baseCol = (input.part == 2 && u.shellColor.w > 0.5) ? u.shellColor.rgb : float3(0.17, 0.095, 0.052);
        float doorOpenFactor = clamp(u.params.y / 0.52, 0.0, 1.0);
        float cavityAO = mix(1.0 - 0.26 * smoothstep(18.0, 34.0, position.y), 1.0, doorOpenFactor);
        float fresnel = 0.04 + 0.11 * pow(1.0 - NoV, 3.5);
        color = (baseCol * light * cavityAO) + sampleStudioIBL(rEnv, 0.40, envSpec, envDiff) * fresnel;
        break;
    }
    case 5:
        color = float3(0.74, 0.66, 0.52) * light + sampleStudioIBL(rEnv, 0.35, envSpec, envDiff) * 0.08;
        break;
    case 6:
        color = float3(0.010, 0.012, 0.015) * light + sampleStudioIBL(rEnv, 0.50, envSpec, envDiff) * 0.025;
        break;
    case 8: {
        // Status LED: 0=off, 1=ready, 2=playing, 3=jammed (red)
        float mode = u.params.w;
        if (mode > 2.5) {
            color = float3(1.45, 0.08, 0.08);
        } else if (mode > 1.5) {
            color = float3(1.35, 0.28, 0.05);
        } else if (mode > 0.5) {
            color = float3(0.32, 0.35, 0.38) * light + float3(0.08, 0.10, 0.11);
        } else {
            color = float3(0.04, 0.045, 0.05) * light;
        }
        break;
    }
    case 9: {
        // Polished chrome (gears, screws, capstan, magnetic head)
        float3 envRefl = sampleStudioIBL(rEnv, 0.12, envSpec, envDiff);
        color = float3(0.18, 0.19, 0.21) * light + envRefl * float3(0.90, 0.92, 0.95);
        break;
    }
    case 10: {
        // Internal dark matte studio PCB with subtle copper bus traces (exposed in C-03 Transparent Edition)
        float busX = smoothstep(0.96, 0.995, abs(sin(position.x * 0.55))) * step(-38.0, position.y) * step(position.y, -4.0);
        float busY = smoothstep(0.965, 0.995, abs(sin(position.y * 0.50))) * step(-36.0, position.x) * step(position.x, 36.0);
        float trace = max(busX, busY) * 0.32;
        float3 pcbBase = mix(float3(0.015, 0.032, 0.028), float3(0.38, 0.26, 0.12), trace);
        color = pcbBase * light + sampleStudioIBL(rEnv, 0.38, envSpec, envDiff) * (0.03 + trace * 0.10);
        break;
    }
    case 11: {
        // C-03 Transparent polycarbonate front shell (depth test ON, depth write OFF)
        float rim = pow(1.0 - NoV, 3.2);
        float3 envRefl = sampleStudioIBL(rEnv, 0.14, envSpec, envDiff);
        float3 tint = float3(0.08, 0.11, 0.14) + envRefl * (0.30 + rim * 0.65);
        // Keep printed top markings visible on translucent shell too
        float2 uv = float2((position.x + 54.0) / 108.0, 1.0 - (position.y + 58.5) / 117.0);
        float inkAlpha = (position.y > 42.0) ? (markings.sample(inkSampler, uv).r * smoothstep(0.7, 0.99, n.z)) : 0.0;
        tint = mix(tint, float3(0.88, 0.92, 0.96), inkAlpha);
        tint = pbrNeutralToneMapping(tint * exposure);
        return float4(tint, clamp(0.28 + rim * 0.48 + inkAlpha * 0.6, 0.26, 0.88));
    }
    case 12: {
        // Matte black rubber pinch roller
        color = float3(0.012, 0.012, 0.014) * light + sampleStudioIBL(rEnv, 0.78, envSpec, envDiff) * 0.02;
        break;
    }
    default: {
        // Dark metallic control keys (lighter chrome tint on B-02)
        float3 envRefl = sampleStudioIBL(rEnv, 0.26, envSpec, envDiff);
        float3 base = (themeID == 1) ? float3(0.24, 0.26, 0.30) : float3(0.085, 0.092, 0.105);
        color = base * light + envRefl * (0.10 + 0.12 * pow(1.0 - NoV, 4.0));
        break;
    }
    }

    bool keyTop = (input.part >= 7 && input.part <= 12) && input.localPos.z > 8.0;
    if (input.part >= 7 && input.part <= 12) {
        float t = clamp(keyTravelForPart(input.part, u), 0.0, 1.0);
        color *= (1.0 - 0.16 * t);
    }
    bool tapeLabel = (input.part == 2 && input.surface == 2 && position.y > 20.0 && position.y < 29.0);
    if (input.surface == 0 || keyTop || tapeLabel) {
        float2 uv = float2((position.x + 54.0) / 108.0, 1.0 - (position.y + 58.5) / 117.0);
        float alpha = markings.sample(inkSampler, uv).r * smoothstep(0.7, 0.99, n.z);
        float3 ink = (keyTop && input.surface != 2) ? float3(0.88, 0.90, 0.94) : float3(0.015, 0.018, 0.022);
        if (input.surface == 0 && themeID == 1 && position.y < 43.0) {
            ink = float3(0.92, 0.94, 0.98);
        }
        color = mix(color, ink, alpha);
    }

    color = pbrNeutralToneMapping(color * exposure);
    return float4(color, 1.0);
}

// MARK: - Dynamic XPBD Loose Tape Ribbon Shader (P05)

vertex RibbonVarying ribbonVertex(
    uint id [[vertex_id]],
    constant RibbonVertex *mesh [[buffer(0)]],
    constant StudyUniforms &u [[buffer(1)]]
) {
    RibbonVertex v = mesh[id];
    return {projectPoint(v.position, u), v.position, v.normal};
}

fragment float4 ribbonFragment(
    RibbonVarying input [[stage_in]],
    constant StudyUniforms &u [[buffer(1)]],
    texture2d<float> envSpec [[texture(1)]],
    texture2d<float> envDiff [[texture(2)]]
) {
    float3 n = normalize(input.normal);
    float3 v = normalize(u.view.xyz);
    float3x3 envRot = float3x3(u.envRotation[0].xyz, u.envRotation[1].xyz, u.envRotation[2].xyz);
    float3 rEnv = normalize(envRot * reflect(-v, n));
    float3 keyDir = normalize(envRot * normalize(float3(-0.34, 0.48, 1.0)));
    float NoL = abs(dot(n, keyDir));
    float3 h = normalize(v + keyDir);
    float spec = pow(max(abs(dot(n, h)), 0.0), 36.0);
    float3 envRefl = sampleStudioIBL(rEnv, 0.25, envSpec, envDiff);
    float3 tapeBrown = float3(0.14, 0.072, 0.038);
    float3 color = tapeBrown * (0.35 + 0.65 * NoL) + envRefl * 0.14 + float3(0.45, 0.34, 0.24) * spec * 0.55;
    float exposure = u.keyTravelB.w > 0.01 ? u.keyTravelB.w : 1.0;
    return float4(pbrNeutralToneMapping(color * exposure), 1.0);
}
