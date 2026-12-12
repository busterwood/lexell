#!/usr/bin/env python3
"""Compile LEXUI SDF instanced quad GLSL shaders to validated SPIR-V -> lexui/host/vk_shaders.lxl."""

import os
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_LXL = os.path.join(ROOT, "host", "vk_shaders.lxl")

QUAD_VS = """#version 450
layout(location = 0) in vec2 in_pos;
layout(location = 1) in vec2 in_size;
layout(location = 2) in vec4 in_uv;
layout(location = 3) in vec4 in_bg;
layout(location = 4) in vec4 in_border;
layout(location = 5) in vec2 in_rad_bw;
layout(location = 6) in uvec2 in_clip_tex_flags;
layout(location = 7) in vec4 in_bg2;

layout(location = 0) out vec2 v_local;
layout(location = 1) out vec2 v_size;
layout(location = 2) out vec2 v_uv;
layout(location = 3) out vec4 v_bg;
layout(location = 4) out vec4 v_border;
layout(location = 5) out vec2 v_rad_bw;
layout(location = 6) flat out uint v_clip_tex;
layout(location = 7) flat out uint v_flags;
layout(location = 8) flat out vec4 v_box;
layout(location = 9) out vec4 v_bg2;

layout(set = 1, binding = 0) uniform UBO {
    vec2 res;
};

const vec2 CORNERS[6] = vec2[6](
    vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0),
    vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
    vec2 c = CORNERS[gl_VertexIndex];
    uint texSlot = (in_clip_tex_flags.x >> 16) & 0xFFFFu;
    uint flags = in_clip_tex_flags.y;
    bool isShadow = (texSlot == 0u) && ((flags & 4u) != 0u);
    bool isSeg = (texSlot == 0u) && ((flags & 256u) != 0u);
    bool isTri = (texSlot == 0u) && ((flags & 1024u) != 0u);
    bool isRoundedImg = (texSlot >= 2u) && (((flags & 8u) != 0u) || (in_rad_bw.x > 0.0));
    float aaPad = ((texSlot == 0u && !isShadow && !isSeg && !isTri) || isRoundedImg) ? 1.0 : 0.0;

    vec2 p0;
    vec2 sz;
    if (isSeg) {
        // One capsule-bounding quad per segment. A and B arrive in uv_rect.xy/zw,
        // the stroke width in rad_bw.x; one pixel of AA margin on each side.
        vec2 A = in_uv.xy;
        vec2 B = in_uv.zw;
        float w = max(in_rad_bw.x, 1.0);
        p0 = min(A, B) - vec2(w * 0.5 + 1.0);
        sz = abs(B - A) + vec2(w + 2.0);
    } else if (isTri) {
        // A filled triangle: A and B in uv_rect.xy/zw, C in rad_bw.xy.
        vec2 A = in_uv.xy;
        vec2 B = in_uv.zw;
        vec2 C = in_rad_bw;
        p0 = min(A, min(B, C)) - vec2(1.0);
        sz = max(A, max(B, C)) - p0 + vec2(1.0);
    } else {
        p0 = in_pos - vec2(aaPad);
        sz = in_size + vec2(aaPad * 2.0);
    }
    vec2 p = p0 + c * sz;

    v_local = p - in_pos;
    v_size = in_size;
    vec2 uvT = (p - in_pos) / max(in_size, vec2(1e-4));
    v_uv = mix(in_uv.xy, in_uv.zw, uvT);
    v_bg = in_bg;
    v_border = in_border;
    v_rad_bw = in_rad_bw;
    v_clip_tex = in_clip_tex_flags.x;
    v_flags = flags;
    v_box = in_uv;
    v_bg2 = in_bg2;

    vec2 ndc = vec2(p.x / res.x * 2.0 - 1.0, 1.0 - p.y / res.y * 2.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
}
"""

QUAD_FS = """#version 450
layout(location = 0) in vec2 v_local;
layout(location = 1) in vec2 v_size;
layout(location = 2) in vec2 v_uv;
layout(location = 3) in vec4 v_bg;
layout(location = 4) in vec4 v_border;
layout(location = 5) in vec2 v_rad_bw;
layout(location = 6) flat in uint v_clip_tex;
layout(location = 7) flat in uint v_flags;
layout(location = 8) flat in vec4 v_box;
layout(location = 9) in vec4 v_bg2;

layout(location = 0) out vec4 out_col;

layout(set = 2, binding = 0) uniform sampler2D u_tex0;
layout(set = 2, binding = 1) uniform sampler2D u_tex1;
layout(set = 2, binding = 2) uniform sampler2D u_tex2;
layout(set = 2, binding = 3) uniform sampler2D u_tex3;
layout(set = 2, binding = 4) uniform sampler2D u_tex4;
layout(set = 2, binding = 5) uniform sampler2D u_tex5;
layout(set = 2, binding = 6) uniform sampler2D u_tex6;
layout(set = 2, binding = 7) uniform sampler2D u_tex7;
layout(std430, set = 2, binding = 8) readonly buffer ClipBuf {
    vec4 clips[];
};

float toLin(float x) {
    return (x <= 0.04045) ? (x / 12.92) : pow((x + 0.055) / 1.055, 2.4);
}
float toSrgb(float x) {
    return (x <= 0.0031308) ? (x * 12.92) : (1.055 * pow(max(x, 0.0), 1.0 / 2.4) - 0.055);
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec2 sdRoundedBoxNormal(vec2 p, vec2 b, float r) {
    vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    vec2 q = abs(p) - b + vec2(r);
    vec2 w = max(q, vec2(0.0));
    float wl = length(w);
    vec2 g = (wl > 1e-5) ? (w / wl) : ((q.x > q.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    return s * g;
}

vec2 erfApprox(vec2 x) {
    vec2 s = sign(x);
    vec2 a = abs(x);
    vec2 t = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
    t *= t;
    return s - s / (t * t);
}

float boxShadowAlpha(vec2 pPx, vec2 boxPos, vec2 boxSize, float radius, float sigma) {
    float s = max(sigma, 0.5);
    vec2 b0 = boxPos + vec2(radius * 0.25);
    vec2 b1 = boxPos + boxSize - vec2(radius * 0.25);
    vec4 q = vec4(pPx - b0, b1 - pPx) / (s * 1.41421356);
    vec2 integral = 0.5 + 0.5 * erfApprox(q.xy) - (0.5 - 0.5 * erfApprox(q.zw));
    return clamp(integral.x * integral.y, 0.0, 1.0);
}

vec4 sampleImg(uint slot, vec2 uv) {
    switch (slot) {
        case 2u: return texture(u_tex2, uv);
        case 3u: return texture(u_tex3, uv);
        case 4u: return texture(u_tex4, uv);
        case 5u: return texture(u_tex5, uv);
        case 6u: return texture(u_tex6, uv);
        case 7u: return texture(u_tex7, uv);
        default: return texture(u_tex0, uv);
    }
}

void main() {
    uint clipIdx = v_clip_tex & 0xFFFFu;
    uint texSlot = (v_clip_tex >> 16) & 0xFFFFu;

    vec4 cr = clips[clipIdx];
    vec2 clipD = min(gl_FragCoord.xy - cr.xy, cr.zw - gl_FragCoord.xy);
    float clipCov = clamp(min(clipD.x, clipD.y) + 0.5, 0.0, 1.0);
    if (clipCov <= 0.0) {
        discard;
    }

    if (texSlot == 0u) {
        if ((v_flags & 1024u) != 0u) {
            // Filled triangle: signed distance to the three edges, one-pixel AA.
            vec2 A = v_box.xy;
            vec2 B = v_box.zw;
            vec2 C = v_rad_bw;
            vec2 P = gl_FragCoord.xy;
            float area = (B.x - A.x) * (C.y - A.y) - (B.y - A.y) * (C.x - A.x);
            float sgn = area >= 0.0 ? 1.0 : -1.0;
            float d0 = sgn * ((B.x - A.x) * (P.y - A.y) - (B.y - A.y) * (P.x - A.x)) / max(length(B - A), 1e-5);
            float d1 = sgn * ((C.x - B.x) * (P.y - B.y) - (C.y - B.y) * (P.x - B.x)) / max(length(C - B), 1e-5);
            float d2 = sgn * ((A.x - C.x) * (P.y - C.y) - (A.y - C.y) * (P.x - C.x)) / max(length(A - C), 1e-5);
            float dt = min(d0, min(d1, d2));
            float covT = clamp(0.5 + dt, 0.0, 1.0);
            float aT = v_bg.a * covT * clipCov;
            if (aT <= 0.001) { discard; }
            out_col = vec4(v_bg.rgb * aT, aT);
        } else if ((v_flags & 256u) != 0u) {
            // Oriented capsule: distance to segment A-B minus half the width.
            vec2 A = v_box.xy;
            vec2 B = v_box.zw;
            vec2 P = gl_FragCoord.xy;
            float w = max(v_rad_bw.x, 1.0);
            vec2 v = B - A;
            float d;
            if (dot(v, v) < 1e-8) {
                d = length(P - A) - w * 0.5;
            } else {
                float t = clamp(dot(P - A, v) / dot(v, v), 0.0, 1.0);
                d = length(P - A - v * t) - w * 0.5;
            }
            float covS = clamp(0.5 - d, 0.0, 1.0);
            float aS = v_bg.a * covS * clipCov;
            if (aS <= 0.001) { discard; }
            out_col = vec4(v_bg.rgb * aS, aS);
        } else if ((v_flags & 4u) != 0u) {
            float sa = boxShadowAlpha(gl_FragCoord.xy, v_box.xy, v_box.zw, v_rad_bw.x, v_rad_bw.y);
            float a = v_bg.a * sa * clipCov;
            if (a <= 0.001) { discard; }
            out_col = vec4(v_bg.rgb * a, a);
        } else {
            vec2 halfSize = v_size * 0.5;
            vec2 p = v_local - halfSize;
            float r = clamp(v_rad_bw.x, 0.0, min(halfSize.x, halfSize.y));
            float bw = v_rad_bw.y;
            float dOuter = sdRoundedBox(p, halfSize, r);
            float outerA = clamp(0.5 - dOuter, 0.0, 1.0);
            if (outerA <= 0.0) { discard; }
            vec4 col = v_bg;
            if ((v_flags & 16u) != 0u) {
                float gt = clamp(v_local.y / max(v_size.y, 1.0), 0.0, 1.0);
                col = mix(v_bg, v_bg2, gt);
            }
            vec2 innerHalf = halfSize;
            float rInner = r;
            float dInner = dOuter;
            if (bw > 0.0) {
                innerHalf = max(halfSize - vec2(bw), vec2(0.0));
                rInner = max(r - bw, 0.0);
                dInner = sdRoundedBox(p, innerHalf, rInner);
            }
            if ((v_flags & 32u) != 0u && innerHalf.x > 0.0 && innerHalf.y > 0.0) {
                float rimProx = 1.0 - smoothstep(0.0, 1.4, max(-dInner, 0.0));
                vec2 nInner = sdRoundedBoxNormal(p, innerHalf, rInner);
                float rimUp = smoothstep(0.0, 1.0, -nInner.y);
                col.rgb = mix(col.rgb, vec3(1.0), 0.075 * rimProx * rimUp);
            }
            if ((v_flags & 64u) != 0u && innerHalf.x > 0.0 && innerHalf.y > 0.0) {
                float ty = clamp(v_local.y / max(v_size.y, 1.0), 0.0, 1.0);
                float inDist = max(-dInner, 0.0);
                vec2 nInner = sdRoundedBoxNormal(p, innerHalf, rInner);
                float luma = dot(col.rgb, vec3(0.2126, 0.7152, 0.0722));
                float lightMix = smoothstep(0.15, 0.80, luma);
                float depth = clamp(v_size.y * 0.30, 1.6, 5.0);
                float topShadow = smoothstep(-0.15, 0.95, -nInner.y) * (1.0 - smoothstep(0.0, depth, inDist));
                float sideShadow = (1.0 - abs(nInner.y)) * (1.0 - smoothstep(0.0, depth * 0.55, inDist));
                float cavityShade = (1.0 - ty) * 0.16;
                float darkFactor = clamp(topShadow + 0.35 * sideShadow + cavityShade, 0.0, 1.0);
                col.rgb = mix(col.rgb, vec3(0.0), darkFactor * mix(0.48, 0.20, lightMix));
                float botRim = smoothstep(0.15, 1.0, nInner.y) * (1.0 - smoothstep(0.0, max(1.2, v_size.y * 0.14), inDist));
                col.rgb = mix(col.rgb, vec3(1.0), botRim * mix(0.12, 0.55, lightMix));
            }
            if ((v_flags & 128u) != 0u && innerHalf.x > 0.0 && innerHalf.y > 0.0) {
                float ty = clamp(v_local.y / max(v_size.y, 1.0), 0.0, 1.0);
                float inDist = max(-dInner, 0.0);
                vec2 nInner = sdRoundedBoxNormal(p, innerHalf, rInner);
                float luma = dot(col.rgb, vec3(0.2126, 0.7152, 0.0722));
                float hiScale = mix(1.0, 0.65, smoothstep(0.35, 0.85, luma));
                float sy = ty * 2.0 - 1.0;
                float nz = sqrt(max(0.0, 1.0 - sy * sy));
                float ndotl = clamp(sy * (-0.55) + nz * 0.835, 0.0, 1.0);
                float nd2 = ndotl * ndotl;
                float crown = nd2 * nd2;
                float botShade = smoothstep(0.35, 1.0, ty) * (1.0 - ndotl);
                col.rgb = mix(col.rgb, col.rgb * 0.64, botShade);
                col.rgb = mix(col.rgb, vec3(1.0), crown * 0.22 * hiScale);
                float topRim = smoothstep(0.10, 1.0, -nInner.y) * (1.0 - smoothstep(0.0, max(1.2, v_size.y * 0.22), inDist));
                col.rgb = mix(col.rgb, vec3(1.0), topRim * 0.24 * hiScale);
                float botRim = smoothstep(0.20, 1.0, nInner.y) * (1.0 - smoothstep(0.0, max(1.0, v_size.y * 0.18), inDist));
                col.rgb = mix(col.rgb, vec3(0.0), botRim * 0.20);
                float endCurve = (1.0 - abs(nInner.y)) * (1.0 - smoothstep(0.0, max(1.2, v_size.y * 0.20), inDist));
                col.rgb = mix(col.rgb, col.rgb * 0.85, endCurve * 0.55);
            }
            if (bw > 0.0) {
                float innerCov = clamp(0.5 - dInner, 0.0, 1.0);
                col = mix(v_border, col, innerCov);
            }
            float a = col.a * outerA * clipCov;
            if (a <= 0.0) { discard; }
            out_col = vec4(col.rgb * a, a);
        }
    } else if (texSlot == 1u) {
        vec4 smp = texture(u_tex1, v_uv);
        if ((v_flags & 1u) != 0u) {
            if (smp.a <= 0.0) { discard; }
            out_col = smp * clipCov;
        } else {
            float a = smp.a;
            if (a <= 0.0) { discard; }
            float effA = a;
            if (v_border.a > 0.5) {
                vec3 fgLin = vec3(toLin(v_bg.r), toLin(v_bg.g), toLin(v_bg.b));
                vec3 bgLin = vec3(toLin(v_border.r), toLin(v_border.g), toLin(v_border.b));
                float yFg = dot(fgLin, vec3(0.2126, 0.7152, 0.0722));
                float yBg = dot(bgLin, vec3(0.2126, 0.7152, 0.0722));
                float sFg = toSrgb(yFg);
                float sBg = toSrgb(yBg);
                float denom = sFg - sBg;
                if (abs(denom) > 0.02) {
                    float sMix = toSrgb(mix(yBg, yFg, a));
                    effA = clamp((sMix - sBg) / denom, 0.0, 1.0);
                }
            }
            float outA = v_bg.a * effA * clipCov;
            out_col = vec4(v_bg.rgb * outA, outA);
        }
    } else {
        vec4 smp = sampleImg(texSlot, v_uv);
        if (smp.a <= 0.0) { discard; }
        if ((v_flags & 2u) == 0u) {
            smp.rgb *= smp.a;
        }
        float outerCov = 1.0;
        if ((v_flags & 8u) != 0u || v_rad_bw.x > 0.0) {
            vec2 halfSize = v_size * 0.5;
            vec2 p = v_local - halfSize;
            float r = clamp(v_rad_bw.x, 0.0, min(halfSize.x, halfSize.y));
            float dOuter = sdRoundedBox(p, halfSize, r);
            outerCov = clamp(0.5 - dOuter, 0.0, 1.0);
            if (outerCov <= 0.0) { discard; }
        }
        vec4 tint = vec4(v_bg.rgb * v_bg.a, v_bg.a);
        out_col = (smp * tint) * (outerCov * clipCov);
    }
}
"""

def compile_spv(stage: str, src: str) -> bytes:
    with tempfile.TemporaryDirectory() as tmp:
        in_path = os.path.join(tmp, f"shader.{stage}")
        out_path = os.path.join(tmp, f"shader.{stage}.spv")
        with open(in_path, "w") as f:
            f.write(src)
        subprocess.run(["glslc", f"-fshader-stage={stage}", in_path, "-o", out_path], check=True)
        subprocess.run(["spirv-val", out_path], check=True)
        with open(out_path, "rb") as f:
            return f.read()

def fmt_bytes(name: str, data: bytes) -> str:
    lines = [f"pub const {name}: []byte = ["]
    for i in range(0, len(data), 16):
        chunk = ", ".join(f"0x{b:02x}" for b in data[i:i+16])
        comma = "," if i + 16 < len(data) else ""
        lines.append(f"    {chunk}{comma}")
    lines.append("]")
    return "\n".join(lines)

def main():
    vs = compile_spv("vert", QUAD_VS)
    fs = compile_spv("frag", QUAD_FS)
    out = [
        "// Generated by lexui/tools/gen_vk_shaders.py. Do not edit by hand.",
        "// Validated SPIR-V 1.0 shaders for LEXUI single-pass instanced SDF + clip SSBO renderer.",
        "",
        fmt_bytes("QUAD_VS", vs),
        "",
        fmt_bytes("QUAD_FS", fs),
        "",
    ]
    with open(OUT_LXL, "w") as f:
        f.write("\n".join(out))
    print(f"wrote {OUT_LXL}: QUAD_VS={len(vs)}B QUAD_FS={len(fs)}B")

if __name__ == "__main__":
    main()
