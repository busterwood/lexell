/* LexUI web renderer. Draws the native host's exact SDF quad list with WebGL2
 * and forwards keyboard/pointer input to the host. Read-only monitoring UI. */
(() => {
  'use strict';

  const canvas = document.getElementById('surface');
  const statusEl = document.getElementById('status');
  const gl = canvas.getContext('webgl2', {
    alpha: false, antialias: false, premultipliedAlpha: true,
    preserveDrawingBuffer: false, powerPreference: 'high-performance'
  });
  if (!gl) {
    statusEl.textContent = 'WebGL2 is required for theLexUI web renderer.';
    return;
  }

  const VERT = `#version 300 es
precision highp float;
precision highp int;
layout(location = 0) in vec2 in_pos;
layout(location = 1) in vec2 in_size;
layout(location = 2) in vec4 in_uv;
layout(location = 3) in vec4 in_bg;
layout(location = 4) in vec4 in_border;
layout(location = 5) in vec2 in_rad_bw;
layout(location = 6) in uvec2 in_clip_tex_flags;
layout(location = 7) in vec4 in_bg2;

out vec2 v_local;
out vec2 v_size;
out vec2 v_uv;
out vec4 v_bg;
out vec4 v_border;
out vec2 v_rad_bw;
flat out uint v_clip_tex;
flat out uint v_flags;
flat out vec4 v_box;
out vec4 v_bg2;

uniform vec2 u_res;

const vec2 CORNERS[6] = vec2[6](
    vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0),
    vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
    vec2 c = CORNERS[gl_VertexID];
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
        vec2 A = in_uv.xy;
        vec2 B = in_uv.zw;
        float w = max(in_rad_bw.x, 1.0);
        p0 = min(A, B) - vec2(w * 0.5 + 1.0);
        sz = abs(B - A) + vec2(w + 2.0);
    } else if (isTri) {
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

    vec2 ndc = vec2(p.x / u_res.x * 2.0 - 1.0, 1.0 - p.y / u_res.y * 2.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
}
`;

  const FRAG = `#version 300 es
precision highp float;
precision highp int;
in vec2 v_local;
in vec2 v_size;
in vec2 v_uv;
in vec4 v_bg;
in vec4 v_border;
in vec2 v_rad_bw;
flat in uint v_clip_tex;
flat in uint v_flags;
flat in vec4 v_box;
in vec4 v_bg2;

out vec4 out_col;

uniform sampler2D u_tex0;
uniform sampler2D u_tex1;
uniform sampler2D u_tex2;
uniform sampler2D u_tex3;
uniform sampler2D u_tex4;
uniform sampler2D u_tex5;
uniform sampler2D u_tex6;
uniform sampler2D u_tex7;
uniform highp sampler2D u_clips;
uniform vec2 u_res;

vec2 fragPos() {
    return vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y);
}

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

    vec4 cr = texelFetch(u_clips, ivec2(int(clipIdx), 0), 0);
    vec2 fp = fragPos();
    vec2 clipD = min(fp - cr.xy, cr.zw - fp);
    float clipCov = clamp(min(clipD.x, clipD.y) + 0.5, 0.0, 1.0);
    if (clipCov <= 0.0) {
        discard;
    }

    if (texSlot == 0u) {
        if ((v_flags & 1024u) != 0u) {
            vec2 A = v_box.xy;
            vec2 B = v_box.zw;
            vec2 C = v_rad_bw;
            vec2 P = fragPos();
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
            vec2 A = v_box.xy;
            vec2 B = v_box.zw;
            vec2 P = fragPos();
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
            float sa = boxShadowAlpha(fragPos(), v_box.xy, v_box.zw, v_rad_bw.x, v_rad_bw.y);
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
`;

  function compile(type, src) {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, src);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
      const log = gl.getShaderInfoLog(sh);
      console.error('shader compile failed:', log);
      throw new Error('shader compile failed: ' + log);
    }
    return sh;
  }

  const vert = compile(gl.VERTEX_SHADER, VERT);
  const frag = compile(gl.FRAGMENT_SHADER, FRAG);
  const prog = gl.createProgram();
  gl.attachShader(prog, vert);
  gl.attachShader(prog, frag);
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
    throw new Error('program link failed: ' + gl.getProgramInfoLog(prog));
  }
  gl.useProgram(prog);

  const uRes = gl.getUniformLocation(prog, 'u_res');
  for (let i = 0; i < 8; i++) {
    gl.uniform1i(gl.getUniformLocation(prog, 'u_tex' + i), i);
  }
  gl.uniform1i(gl.getUniformLocation(prog, 'u_clips'), 8);

  const vao = gl.createVertexArray();
  gl.bindVertexArray(vao);
  const quadBuf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
  const stride = 64;
  function attrFloat(loc, size, off) {
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, size, gl.FLOAT, false, stride, off);
    gl.vertexAttribDivisor(loc, 1);
  }
  function attrNorm(loc, off) {
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 4, gl.UNSIGNED_BYTE, true, stride, off);
    gl.vertexAttribDivisor(loc, 1);
  }
  attrFloat(0, 2, 0);
  attrFloat(1, 2, 8);
  attrFloat(2, 4, 16);
  attrNorm(3, 32);
  attrNorm(4, 36);
  attrFloat(5, 2, 40);
  gl.enableVertexAttribArray(6);
  gl.vertexAttribIPointer(6, 2, gl.UNSIGNED_INT, stride, 48);
  gl.vertexAttribDivisor(6, 1);
  attrNorm(7, 56);

  function makeTex(unit, w, h, internal, fmt, type) {
    const t = gl.createTexture();
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, fmt, type, null);
    return t;
  }

  // unit 0: dummy, unit 1: glyph atlas, units 2..7: image slots, unit 8: clips.
  const atlasTex = gl.createTexture();
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_2D, atlasTex);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, 2048, 2048);

  const imageTex = [];
  for (let i = 0; i < 6; i++) {
    imageTex.push(makeTex(2 + i, 1, 1, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE));
  }
  const clipTex = gl.createTexture();
  gl.activeTexture(gl.TEXTURE8);
  gl.bindTexture(gl.TEXTURE_2D, clipTex);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 1, 1, 0, gl.RGBA, gl.FLOAT,
                new Float32Array([0, 0, 1, 1]));

  gl.disable(gl.DEPTH_TEST);
  gl.disable(gl.CULL_FACE);
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);

  const MAGIC = 0x4657584c; // "LXWF" little-endian
  const HEADER = 48;

  // The host lays out and renders at the browser viewport size. The canvas
  // backing store is viewport CSS pixels times devicePixelRatio, so it maps
  // 1:1 to device pixels and fills the window without letterboxing.
  function viewportParams() {
    const w = Math.max(320, Math.floor(window.innerWidth || 1280));
    const h = Math.max(240, Math.floor(window.innerHeight || 720));
    const dpr = Math.max(0.5, Math.min(4, window.devicePixelRatio || 1));
    return {w, h, dpr};
  }

  let lastViewportKey = "";
  function syncViewport(force) {
    const vp = viewportParams();
    const key = vp.w + "x" + vp.h + "@" + vp.dpr.toFixed(2);
    if (!force && key === lastViewportKey) return;
    lastViewportKey = key;
    sendInput({t: 'resize', w: vp.w, h: vp.h,
               scale: Math.round(vp.dpr * 1000)});
  }

  let viewportTimer = 0;
  window.addEventListener('resize', () => {
    if (viewportTimer) clearTimeout(viewportTimer);
    viewportTimer = window.setTimeout(() => {
      viewportTimer = 0;
      syncViewport(false);
    }, 70);
  });

  let acc = new Uint8Array(0);
  let haveFrame = false;

  function appendAcc(chunk) {
    const next = new Uint8Array(acc.length + chunk.length);
    next.set(acc, 0);
    next.set(chunk, acc.length);
    acc = next;
  }

  function applyMessage(buf, off, header, payloadLen) {
    const dv = new DataView(buf.buffer, buf.byteOffset + off, header + payloadLen);
    const kind = dv.getUint8(6);
    const width = dv.getUint32(16, true);
    const height = dv.getUint32(20, true);
    const bg = dv.getUint32(24, true);
    const nInst = dv.getUint32(28, true);
    const nClips = dv.getUint32(32, true);
    const nAtlas = dv.getUint32(36, true);
    const nImages = dv.getUint32(40, true);
    let p = HEADER;

    if (width !== canvas.width || height !== canvas.height) {
      canvas.width = width;
      canvas.height = height;
    }

    if (nInst > 0) {
      const bytes = new Uint8Array(buf.buffer, buf.byteOffset + off + p, nInst * 64);
      gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
      gl.bufferData(gl.ARRAY_BUFFER, bytes, gl.DYNAMIC_DRAW);
    }
    p += nInst * 64;

    const clipCount = nClips > 0 ? nClips : 1;
    const clipData = new Float32Array(clipCount * 4);
    if (nClips > 0) {
      for (let i = 0; i < nClips * 4; i++) {
        clipData[i] = dv.getFloat32(p + i * 4, true);
      }
    } else {
      clipData.set([0, 0, width, height]);
    }
    p += nClips * 16;
    gl.activeTexture(gl.TEXTURE8);
    gl.bindTexture(gl.TEXTURE_2D, clipTex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, clipCount, 1, 0,
                  gl.RGBA, gl.FLOAT, clipData);

    gl.activeTexture(gl.TEXTURE1);
    gl.bindTexture(gl.TEXTURE_2D, atlasTex);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    for (let i = 0; i < nAtlas; i++) {
      const ax = dv.getUint32(p, true);
      const ay = dv.getUint32(p + 4, true);
      const aw = dv.getUint32(p + 8, true);
      const ah = dv.getUint32(p + 12, true);
      p += 16;
      const len = aw * ah * 4;
      if (ax + aw <= 2048 && ay + ah <= 2048) {
        const data = new Uint8Array(buf.buffer, buf.byteOffset + off + p, len);
        gl.texSubImage2D(gl.TEXTURE_2D, 0, ax, ay, aw, ah,
                         gl.RGBA, gl.UNSIGNED_BYTE, data);
      }
      p += len;
    }

    for (let i = 0; i < nImages; i++) {
      const idx = dv.getUint32(p, true);
      const iw = dv.getUint32(p + 4, true);
      const ih = dv.getUint32(p + 8, true);
      const len = dv.getUint32(p + 12, true);
      p += 16;
      if (idx < 6) {
        const data = new Uint8Array(buf.buffer, buf.byteOffset + off + p, len);
        gl.activeTexture(gl.TEXTURE0 + 2 + idx);
        gl.bindTexture(gl.TEXTURE_2D, imageTex[idx]);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, iw, ih, 0,
                      gl.RGBA, gl.UNSIGNED_BYTE, data);
      }
      p += len;
    }

    gl.viewport(0, 0, width, height);
    gl.clearColor(((bg & 0xff) / 255), (((bg >> 8) & 0xff) / 255),
                  (((bg >> 16) & 0xff) / 255), 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    if (nInst > 0) {
      gl.useProgram(prog);
      gl.bindVertexArray(vao);
      gl.uniform2f(uRes, width, height);
      gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
      // Rebind all texture units so the sampler state cannot drift.
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, dummyTex);
      gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, atlasTex);
      for (let i = 0; i < 6; i++) {
        gl.activeTexture(gl.TEXTURE0 + 2 + i);
        gl.bindTexture(gl.TEXTURE_2D, imageTex[i]);
      }
      gl.activeTexture(gl.TEXTURE8);
      gl.bindTexture(gl.TEXTURE_2D, clipTex);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, nInst);
    }
    if (!haveFrame) {
      haveFrame = true;
      canvas.classList.add('ready');
      statusEl.classList.add('hidden');
    }
  }

  // Baseline unit-0 dummy texture; keep it so the render pass can rebind all
  // units deterministically every frame.
  let dummyTex = null;
  gl.activeTexture(gl.TEXTURE0);
  dummyTex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, dummyTex);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE,
                new Uint8Array([0, 0, 0, 0]));
  function drainAcc() {
    while (acc.length >= HEADER) {
      const dv = new DataView(acc.buffer, acc.byteOffset, HEADER);
      if (dv.getUint32(0, true) !== MAGIC) {
        throw new Error('invalid LexUI web frame stream');
      }
      const payloadLen = dv.getUint32(44, true);
      const total = HEADER + payloadLen;
      if (acc.length < total) return;
      applyMessage(acc, 0, HEADER, payloadLen);
      acc = acc.slice(total);
    }
  }

  async function streamLoop() {
    while (true) {
      try {
        const res = await fetch('/stream', {cache: 'no-store'});
        if (!res.ok || !res.body) throw new Error('stream HTTP ' + res.status);
        syncViewport(true);
        if (!haveFrame) {
          statusEl.textContent = 'Connected — waiting for first frame…';
          statusEl.classList.remove('hidden');
        }
        const reader = res.body.getReader();
        acc = new Uint8Array(0);
        while (true) {
          const {value, done} = await reader.read();
          if (done) break;
          appendAcc(value);
          drainAcc();
        }
      } catch (e) {
        console.warn('LexUI web stream:', e);
      }
      if (!haveFrame) {
        statusEl.textContent = 'Waiting for Taskman over HTTP/3 (HTTP/2 fallback)…';
        statusEl.classList.remove('hidden');
      }
      await new Promise((r) => setTimeout(r, 1000));
    }
  }

  let inputChain = Promise.resolve();
  function sendInput(params) {
    const body = new URLSearchParams(params).toString();
    inputChain = inputChain.then(() => fetch('/api/input', {
      method: 'POST',
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body,
      cache: 'no-store'
    })).catch(() => {});
  }

  function modsOf(e) {
    let m = 0;
    if (e.shiftKey) m |= 0x1;
    if (e.ctrlKey) m |= 0x40;
    if (e.altKey) m |= 0x100;
    if (e.metaKey) m |= 0x400;
    return m;
  }

  function canvasPoint(e) {
    const r = canvas.getBoundingClientRect();
    const x = Math.max(0, Math.min(canvas.width - 1,
      Math.round((e.clientX - r.left) * canvas.width / Math.max(1, r.width))));
    const y = Math.max(0, Math.min(canvas.height - 1,
      Math.round((e.clientY - r.top) * canvas.height / Math.max(1, r.height))));
    return {x, y};
  }

  let pendingMove = null;
  let moveTimer = 0;
  function queueMove(pt, mods) {
    pendingMove = {x: pt.x, y: pt.y, mods};
    if (moveTimer) return;
    moveTimer = window.setTimeout(() => {
      moveTimer = 0;
      if (!pendingMove) return;
      const m = pendingMove;
      pendingMove = null;
      sendInput({t: 'move', x: m.x, y: m.y, mods: m.mods});
    }, 12);
  }

  canvas.addEventListener('pointermove', (e) => {
    queueMove(canvasPoint(e), modsOf(e));
  });
  canvas.addEventListener('pointerdown', (e) => {
    canvas.focus();
    const pt = canvasPoint(e);
    const btn = e.button === 0 ? 1 : (e.button === 1 ? 2 : 3);
    sendInput({t: 'btn', x: pt.x, y: pt.y, btn, down: 1,
               clicks: e.detail > 0 ? e.detail : 1, mods: modsOf(e)});
    e.preventDefault();
  });
  canvas.addEventListener('pointerup', (e) => {
    const pt = canvasPoint(e);
    const btn = e.button === 0 ? 1 : (e.button === 1 ? 2 : 3);
    sendInput({t: 'btn', x: pt.x, y: pt.y, btn, down: 0, clicks: 1,
               mods: modsOf(e)});
    e.preventDefault();
  });
  canvas.addEventListener('wheel', (e) => {
    const pt = canvasPoint(e);
    // Browser wheel deltaY is positive down; SDL wheel y is positive up.
    const lines = -e.deltaY / 100;
    sendInput({t: 'wheel', x: pt.x, y: pt.y,
               dy: Math.round(lines * 1000), mods: modsOf(e)});
    e.preventDefault();
  }, {passive: false});
  canvas.addEventListener('contextmenu', (e) => e.preventDefault());

  function sdlKey(e) {
    const k = e.key;
    if (e.code && e.code.startsWith('Key') && e.code.length === 4) {
      return e.code.charCodeAt(3) + 32;
    }
    if (e.code && e.code.startsWith('Digit') && e.code.length === 6) {
      return e.code.charCodeAt(5);
    }
    switch (k) {
      case 'ArrowLeft': return 0x40000050;
      case 'ArrowRight': return 0x4000004f;
      case 'ArrowUp': return 0x40000052;
      case 'ArrowDown': return 0x40000051;
      case 'Home': return 0x4000004a;
      case 'End': return 0x4000004d;
      case 'PageUp': return 0x4000004b;
      case 'PageDown': return 0x4000004e;
      case 'Delete': return 0x4000004c;
      case 'Escape': return 27;
      case 'Enter': return 13;
      case 'Backspace': return 8;
      case 'Tab': return 9;
      case ' ': return 32;
      case 'F1': return 0x4000003a;
      case 'F2': return 0x4000003b;
      case 'F3': return 0x4000003c;
      case 'F4': return 0x4000003d;
      case 'F5': return 0x4000003e;
      case 'F6': return 0x4000003f;
      case 'F7': return 0x40000040;
      case 'F8': return 0x40000041;
      case 'F9': return 0x40000042;
      case 'F10': return 0x40000043;
      case 'F11': return 0x40000044;
      case 'F12': return 0x40000045;
      default: break;
    }
    if (k.length === 1) return k.toUpperCase().charCodeAt(0);
    return 0;
  }

  function sendKeyEvent(e, action) {
    const key = sdlKey(e);
    if (!key) return false;
    sendInput({t: 'key', key, action, mods: modsOf(e)});
    return true;
  }

  canvas.addEventListener('keydown', (e) => {
    const key = sdlKey(e);
    if (key) {
      const action = e.repeat ? 2 : 1;
      sendInput({t: 'key', key, action, mods: modsOf(e)});
      if (e.key.length === 1 && !e.ctrlKey && !e.altKey && !e.metaKey) {
        sendInput({t: 'text', text: e.key});
      }
      e.preventDefault();
    }
  });
  canvas.addEventListener('keyup', (e) => {
    if (sendKeyEvent(e, 3)) e.preventDefault();
  });
  canvas.addEventListener('focus', () => {
    statusEl.classList.add('hidden');
  });

  syncViewport(true);
  streamLoop();
})();
