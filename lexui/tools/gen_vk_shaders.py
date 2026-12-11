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

layout(location = 0) out vec2 v_local;
layout(location = 1) out vec2 v_size;
layout(location = 2) out vec2 v_uv;
layout(location = 3) out vec4 v_bg;
layout(location = 4) out vec4 v_border;
layout(location = 5) out vec2 v_rad_bw;
layout(location = 6) flat out uint v_clip_tex;
layout(location = 7) flat out uint v_flags;

layout(set = 1, binding = 0) uniform UBO {
    vec2 res;
};

const vec2 CORNERS[6] = vec2[6](
    vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0),
    vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
    vec2 c = CORNERS[gl_VertexIndex];
    vec2 p = in_pos + c * in_size;
    v_local = c * in_size;
    v_size = in_size;
    v_uv = mix(in_uv.xy, in_uv.zw, c);
    v_bg = in_bg;
    v_border = in_border;
    v_rad_bw = in_rad_bw;
    v_clip_tex = in_clip_tex_flags.x;
    v_flags = in_clip_tex_flags.y;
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
    if (gl_FragCoord.x < cr.x || gl_FragCoord.y < cr.y || gl_FragCoord.x >= cr.z || gl_FragCoord.y >= cr.w) {
        discard;
    }

    if (texSlot == 0u) {
        vec2 halfSize = v_size * 0.5;
        vec2 p = v_local - halfSize;
        float r = clamp(v_rad_bw.x, 0.0, min(halfSize.x, halfSize.y));
        float bw = v_rad_bw.y;
        vec2 q = abs(p) - halfSize + vec2(r);
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        float outerA = (r <= 0.0) ? 1.0 : (1.0 - smoothstep(-0.5, 0.5, d));
        if (outerA <= 0.0) { discard; }
        vec4 col = v_bg;
        if (bw > 0.0) {
            float borderF = (r <= 0.0)
                ? ((d > -bw - 0.001) ? 1.0 : 0.0)
                : smoothstep(-bw - 0.5, -bw + 0.5, d);
            col = mix(v_bg, v_border, borderF);
        }
        float a = col.a * outerA;
        if (a <= 0.0) { discard; }
        out_col = vec4(col.rgb * a, a);
    } else if (texSlot == 1u) {
        vec4 smp = texture(u_tex1, v_uv);
        if ((v_flags & 1u) != 0u) {
            if (smp.a <= 0.0) { discard; }
            out_col = smp;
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
            float outA = v_bg.a * effA;
            out_col = vec4(v_bg.rgb * outA, outA);
        }
    } else {
        vec4 smp = sampleImg(texSlot, v_uv);
        if (smp.a <= 0.0) { discard; }
        if ((v_flags & 2u) != 0u) {
            out_col = smp;
        } else {
            out_col = vec4(smp.rgb * smp.a, smp.a);
        }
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
