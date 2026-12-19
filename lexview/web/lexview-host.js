/* LexView Stage 1 WebGL2 SDF + Text Atlas Host
 * Loads lexview.wasm, renders SDF quads zero-copy from linear memory,
 * composites on-demand WebGL2 text-atlas runs, and positions recursive SlotRects. */

const QUAD_VERT = `#version 300 es
precision highp float;
precision highp int;
layout(location = 0) in vec4 in_rect;
layout(location = 1) in vec4 in_bg;
layout(location = 2) in vec4 in_border;
layout(location = 3) in vec2 in_rad_bw;
layout(location = 4) in vec4 in_clip;
layout(location = 5) in uint in_flags;

out vec2 v_local;
out vec2 v_size;
out vec4 v_bg;
out vec4 v_border;
out vec2 v_rad_bw;
out vec4 v_clip;
flat out uint v_flags;

uniform vec2 u_res;
uniform float u_dpr;

const vec2 C[6] = vec2[6](
  vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0),
  vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
  vec2 c = C[gl_VertexID];
  bool isShadow = (in_flags & 1u) != 0u;
  float pad = isShadow ? 10.0 : 1.0;
  vec2 p0 = in_rect.xy - vec2(pad);
  vec2 sz = in_rect.zw + vec2(pad * 2.0);
  vec2 p = p0 + c * sz;

  v_local = p - in_rect.xy;
  v_size = in_rect.zw;
  v_bg = in_bg;
  v_border = in_border;
  v_rad_bw = in_rad_bw;
  v_clip = in_clip;
  v_flags = in_flags;

  vec2 px = p * u_dpr;
  vec2 ndc = vec2(px.x / u_res.x * 2.0 - 1.0, 1.0 - px.y / u_res.y * 2.0);
  gl_Position = vec4(ndc, 0.0, 1.0);
}
`;

const QUAD_FRAG = `#version 300 es
precision highp float;
precision highp int;
in vec2 v_local;
in vec2 v_size;
in vec4 v_bg;
in vec4 v_border;
in vec2 v_rad_bw;
in vec4 v_clip;
flat in uint v_flags;

out vec4 out_col;

uniform vec2 u_res;
uniform float u_dpr;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
  vec2 fp = vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y) / u_dpr;
  vec2 cMin = v_clip.xy;
  vec2 cMax = v_clip.xy + v_clip.zw;
  vec2 cd = min(fp - cMin, cMax - fp) * u_dpr;
  float clipCov = clamp(min(cd.x, cd.y) + 0.5, 0.0, 1.0);
  if (clipCov <= 0.0) discard;

  vec2 halfSz = v_size * 0.5;
  vec2 p = v_local - halfSz;
  float r = clamp(v_rad_bw.x, 0.0, min(halfSz.x, halfSz.y));
  float dOuter = sdRoundedBox(p, halfSz, r);

  if ((v_flags & 1u) != 0u) {
    float sa = 1.0 - smoothstep(-2.0, 10.0, dOuter);
    float a = v_bg.a * sa * sa * clipCov;
    if (a <= 0.002) discard;
    out_col = vec4(v_bg.rgb * a, a);
    return;
  }

  float aa = 0.75 / u_dpr;
  float outerA = clamp(0.5 - dOuter / max(aa, 0.25), 0.0, 1.0);
  if (outerA <= 0.0) discard;

  vec4 col = v_bg;
  if ((v_flags & 2u) != 0u) {
    float ty = clamp(v_local.y / max(v_size.y, 1.0), 0.0, 1.0);
    col.rgb = mix(col.rgb, vec3(1.0), (1.0 - ty) * 0.09);
  }
  if ((v_flags & 4u) != 0u) {
    float topShade = 1.0 - smoothstep(0.0, 4.0, v_local.y);
    col.rgb = mix(col.rgb, vec3(0.0), topShade * 0.14);
  }

  float bw = v_rad_bw.y;
  if (bw > 0.0 && v_border.a > 0.0) {
    vec2 innerHalf = max(halfSz - vec2(bw), vec2(0.0));
    float dInner = sdRoundedBox(p, innerHalf, max(r - bw, 0.0));
    float innerCov = clamp(0.5 - dInner / max(aa, 0.25), 0.0, 1.0);
    col = mix(v_border, col, innerCov);
  }

  float a = col.a * outerA * clipCov;
  if (a <= 0.001) discard;
  out_col = vec4(col.rgb * a, a);
}
`;

const TEXT_VERT = `#version 300 es
precision highp float;
layout(location = 0) in vec4 in_rect;
layout(location = 1) in vec4 in_uv;
layout(location = 2) in vec4 in_col;
layout(location = 3) in vec4 in_clip;

out vec2 v_uv;
out vec4 v_col;
out vec4 v_clip;

uniform vec2 u_res;
uniform float u_dpr;

const vec2 C[6] = vec2[6](
  vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0),
  vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)
);

void main() {
  vec2 c = C[gl_VertexID];
  vec2 p = in_rect.xy + c * in_rect.zw;
  v_uv = mix(in_uv.xy, in_uv.zw, c);
  v_col = in_col;
  v_clip = in_clip;
  vec2 px = p * u_dpr;
  vec2 ndc = vec2(px.x / u_res.x * 2.0 - 1.0, 1.0 - px.y / u_res.y * 2.0);
  gl_Position = vec4(ndc, 0.0, 1.0);
}
`;

const TEXT_FRAG = `#version 300 es
precision highp float;
in vec2 v_uv;
in vec4 v_col;
in vec4 v_clip;

out vec4 out_col;

uniform sampler2D u_atlas;
uniform vec2 u_res;
uniform float u_dpr;

void main() {
  vec2 fp = vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y) / u_dpr;
  vec2 cd = min(fp - v_clip.xy, v_clip.xy + v_clip.zw - fp) * u_dpr;
  float clipCov = clamp(min(cd.x, cd.y) + 0.5, 0.0, 1.0);
  if (clipCov <= 0.0) discard;

  float ta = texture(u_atlas, v_uv).a;
  float a = v_col.a * ta * clipCov;
  if (a <= 0.004) discard;
  out_col = vec4(v_col.rgb * a, a);
}
`;

function fontSpec(sizePx, styleFlags) {
  const italic = (styleFlags & 2) ? 'italic ' : '';
  const weight = (styleFlags & 1) ? '700 ' : ((styleFlags & 16) ? '600 ' : '400 ');
  const family = (styleFlags & 4)
    ? 'ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace'
    : 'Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif';
  return `${italic}${weight}${sizePx}px ${family}`;
}

function compileProgram(gl, vsSrc, fsSrc) {
  const mk = (type, src) => {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, src);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) {
      throw new Error('Shader error: ' + gl.getShaderInfoLog(sh));
    }
    return sh;
  };
  const prog = gl.createProgram();
  gl.attachShader(prog, mk(gl.VERTEX_SHADER, vsSrc));
  gl.attachShader(prog, mk(gl.FRAGMENT_SHADER, fsSrc));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
    throw new Error('Link error: ' + gl.getProgramInfoLog(prog));
  }
  return prog;
}

class TextAtlas {
  constructor(gl, size = 2048) {
    this.gl = gl;
    this.size = size;
    this.dpr = 1;
    this.tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, this.tex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, size, size, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

    this.scratch = document.createElement('canvas');
    this.ctx = this.scratch.getContext('2d', { willReadFrequently: false });
    this.reset(1);
  }

  reset(dpr) {
    this.dpr = dpr;
    this.shelfX = 1;
    this.shelfY = 1;
    this.shelfH = 0;
    this.entries = new Map();
  }

  get(text, sizePx, styleFlags) {
    const qSize = Math.round(sizePx * 4) / 4;
    const key = `${qSize}|${styleFlags}|${text}`;
    let entry = this.entries.get(key);
    if (entry) return entry;

    const dpr = this.dpr;
    const font = fontSpec(qSize, styleFlags);
    this.ctx.font = font;
    const m = this.ctx.measureText(text);
    const pad = 2;
    const logW = Math.ceil(m.width) + pad * 2;
    const logH = Math.ceil(qSize * 1.42) + pad * 2;
    const pxW = Math.min(this.size - 2, Math.max(2, Math.ceil(logW * dpr)));
    const pxH = Math.min(this.size - 2, Math.max(2, Math.ceil(logH * dpr)));

    if (this.shelfX + pxW + 1 >= this.size) {
      this.shelfX = 1;
      this.shelfY += this.shelfH + 1;
      this.shelfH = 0;
    }
    if (this.shelfY + pxH + 1 >= this.size) {
      this.reset(dpr);
    }

    if (this.scratch.width < pxW || this.scratch.height < pxH) {
      this.scratch.width = Math.max(this.scratch.width, pxW);
      this.scratch.height = Math.max(this.scratch.height, pxH);
    }
    const ctx = this.ctx;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, pxW, pxH);
    ctx.scale(dpr, dpr);
    ctx.font = font;
    ctx.fillStyle = '#ffffff';
    ctx.textBaseline = 'top';
    ctx.textAlign = 'left';
    ctx.fillText(text, pad, pad);

    const ax = this.shelfX;
    const ay = this.shelfY;
    this.shelfX += pxW + 1;
    if (pxH > this.shelfH) this.shelfH = pxH;

    const gl = this.gl;
    gl.bindTexture(gl.TEXTURE_2D, this.tex);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    gl.pixelStorei(gl.UNPACK_ROW_LENGTH, this.scratch.width);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, ax, ay, pxW, pxH, gl.RGBA, gl.UNSIGNED_BYTE, this.scratch);
    gl.pixelStorei(gl.UNPACK_ROW_LENGTH, 0);

    entry = {
      u0: ax / this.size,
      v0: ay / this.size,
      u1: (ax + pxW) / this.size,
      v1: (ay + pxH) / this.size,
      w: pxW / dpr,
      h: pxH / dpr,
      pad,
    };
    this.entries.set(key, entry);
    return entry;
  }
}

export class LexViewHost {
  constructor(canvas, slotLayer) {
    this.canvas = canvas;
    this.slotLayer = slotLayer;
    this.encoder = new TextEncoder();
    this.decoder = new TextDecoder('utf-8');
    this.measureCache = new Map();
    this.measureCanvas = document.createElement('canvas');
    this.measureCtx = this.measureCanvas.getContext('2d');
    this.slotEls = new Map();
    this.scrollY = 0;
    this.themeName = 'slate';
    this.wasmBytesLen = 0;
    this.telemetry = { quadCount: 0, textCount: 0, slotCount: 0, layoutMs: 0, renderMs: 0, docHeight: 0 };

    const gl = canvas.getContext('webgl2', {
      alpha: false,
      antialias: false,
      premultipliedAlpha: true,
      preserveDrawingBuffer: true,
      powerPreference: 'high-performance',
    });
    if (!gl) throw new Error('WebGL2 is required for LexView');
    this.gl = gl;

    // Pass 1: Instanced SDF Quads
    this.quadProg = compileProgram(gl, QUAD_VERT, QUAD_FRAG);
    this.quadVao = gl.createVertexArray();
    this.quadVbo = gl.createBuffer();
    gl.bindVertexArray(this.quadVao);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.quadVbo);
    const qStride = 52;
    const fAttr = (loc, sz, off) => {
      gl.enableVertexAttribArray(loc);
      gl.vertexAttribPointer(loc, sz, gl.FLOAT, false, qStride, off);
      gl.vertexAttribDivisor(loc, 1);
    };
    const u8Attr = (loc, off) => {
      gl.enableVertexAttribArray(loc);
      gl.vertexAttribPointer(loc, 4, gl.UNSIGNED_BYTE, true, qStride, off);
      gl.vertexAttribDivisor(loc, 1);
    };
    fAttr(0, 4, 0);
    u8Attr(1, 16);
    u8Attr(2, 20);
    fAttr(3, 2, 24);
    fAttr(4, 4, 32);
    gl.enableVertexAttribArray(5);
    gl.vertexAttribIPointer(5, 1, gl.UNSIGNED_INT, qStride, 48);
    gl.vertexAttribDivisor(5, 1);

    // Pass 2: Instanced WebGL2 Text Atlas
    this.textProg = compileProgram(gl, TEXT_VERT, TEXT_FRAG);
    this.textVao = gl.createVertexArray();
    this.textVbo = gl.createBuffer();
    gl.bindVertexArray(this.textVao);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.textVbo);
    const tStride = 52;
    const tfAttr = (loc, sz, off) => {
      gl.enableVertexAttribArray(loc);
      gl.vertexAttribPointer(loc, sz, gl.FLOAT, false, tStride, off);
      gl.vertexAttribDivisor(loc, 1);
    };
    tfAttr(0, 4, 0);
    tfAttr(1, 4, 16);
    gl.enableVertexAttribArray(2);
    gl.vertexAttribPointer(2, 4, gl.UNSIGNED_BYTE, true, tStride, 32);
    gl.vertexAttribDivisor(2, 1);
    tfAttr(3, 4, 36);

    gl.bindVertexArray(null);
    this.atlas = new TextAtlas(gl, 2048);
    this.textInstBuf = new ArrayBuffer(52 * 512);
    this.textInstF32 = new Float32Array(this.textInstBuf);
    this.textInstU32 = new Uint32Array(this.textInstBuf);
  }

  async init(wasmUrl = './lexview.wasm') {
    const resp = await fetch(wasmUrl);
    if (!resp.ok) throw new Error(`Failed to fetch ${wasmUrl}: ${resp.status}`);
    const bytes = await resp.arrayBuffer();
    this.wasmBytesLen = bytes.byteLength;

    const imports = {
      env: {
        host_measure_text: (ptr, len, sizePx, styleFlags) => {
          if (!this.memory || len <= 0) return 0;
          const str = this.readStr(ptr, len);
          const key = `${sizePx}|${styleFlags}|${str}`;
          let cached = this.measureCache.get(key);
          if (cached !== undefined) return cached;
          this.measureCtx.font = fontSpec(sizePx, styleFlags);
          cached = Math.max(1, Math.round(this.measureCtx.measureText(str).width * 16));
          if (this.measureCache.size > 4096) this.measureCache.clear();
          this.measureCache.set(key, cached);
          return cached;
        },
        wasm_trap: (ptr, len) => {
          const msg = this.memory ? this.readStr(ptr, len) : `trap@${ptr}`;
          throw new Error(`LexView WASM trap: ${msg}`);
        },
      },
    };

    const { instance } = await WebAssembly.instantiate(bytes, imports);
    this.ex = instance.exports;
    this.memory = this.ex.memory;
    const rect = this.canvas.getBoundingClientRect();
    this.ex.lv_init(Math.max(1, Math.round(rect.width)), Math.max(1, Math.round(rect.height)));
  }

  readStr(ptr, len) {
    return this.decoder.decode(new Uint8Array(this.memory.buffer, ptr >>> 0, len >>> 0));
  }

  withWasmStr(str, fn) {
    const enc = this.encoder.encode(str);
    const ptr = this.ex.wasm_alloc(Math.max(1, enc.length));
    if (enc.length > 0) {
      new Uint8Array(this.memory.buffer, ptr >>> 0, enc.length).set(enc);
    }
    try {
      return fn(ptr, enc.length);
    } finally {
      this.ex.wasm_free(ptr);
    }
  }

  loadShell(src) {
    this.scrollY = 0;
    return this.withWasmStr(src, (p, n) => this.ex.lv_load_shell(p, n));
  }

  loadDoc(src) {
    this.scrollY = 0;
    return this.withWasmStr(src, (p, n) => this.ex.lv_load_doc(p, n));
  }

  mountStream(key, kind, src) {
    return this.withWasmStr(key, (kp, kn) =>
      this.withWasmStr(src, (dp, dn) => this.ex.lv_mount_stream(kp, kn, kind, dp, dn))
    );
  }

  setTheme(name) {
    this.themeName = name;
    this.withWasmStr(name, (p, n) => this.ex.lv_set_theme(p, n));
  }

  setReaderScale(pct) {
    this.ex.lv_set_reader_scale(pct);
  }

  setParam(k, v) {
    this.withWasmStr(k, (kp, kn) => this.withWasmStr(v, (vp, vn) => this.ex.lv_set_param(kp, kn, vp, vn)));
  }

  scrollBy(deltaY) {
    const maxScroll = Math.max(0, this.telemetry.docHeight - this.viewH);
    this.scrollY = Math.max(0, Math.min(maxScroll, this.scrollY + deltaY));
    this.ex.lv_set_doc_scroll(Math.round(this.scrollY));
    this.render();
  }

  resize() {
    const dpr = window.devicePixelRatio || 1;
    const rect = this.canvas.getBoundingClientRect();
    const w = Math.max(1, Math.round(rect.width));
    const h = Math.max(1, Math.round(rect.height));
    this.viewW = w;
    this.viewH = h;
    const pw = Math.round(w * dpr);
    const ph = Math.round(h * dpr);
    if (this.canvas.width !== pw || this.canvas.height !== ph) {
      this.canvas.width = pw;
      this.canvas.height = ph;
    }
    if (this.atlas.dpr !== dpr) {
      this.atlas.reset(dpr);
    }
    this.ex.lv_resize(w, h);
  }

  ensureTextInstCap(count) {
    const needed = count * 52;
    if (this.textInstBuf.byteLength < needed) {
      const nextCap = Math.max(needed, this.textInstBuf.byteLength * 2);
      this.textInstBuf = new ArrayBuffer(nextCap);
      this.textInstF32 = new Float32Array(this.textInstBuf);
      this.textInstU32 = new Uint32Array(this.textInstBuf);
    }
  }

  render() {
    this.resize();
    const dpr = window.devicePixelRatio || 1;
    const t0 = performance.now();
    this.ex.lv_render();
    const t1 = performance.now();

    const gl = this.gl;
    const pw = this.canvas.width;
    const ph = this.canvas.height;
    gl.viewport(0, 0, pw, ph);
    gl.disable(gl.DEPTH_TEST);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.clearColor(0.06, 0.08, 0.11, 1.0);
    gl.clear(gl.COLOR_BUFFER_BIT);

    // 1. Draw SDF Quads directly from WASM linear memory (zero-copy!)
    const qCount = this.ex.lv_quads_count();
    const qPtr = this.ex.lv_quads_ptr() >>> 0;
    const qStride = this.ex.lv_quad_stride();
    if (qCount > 0 && qPtr > 0) {
      const quadBytes = new Uint8Array(this.memory.buffer, qPtr, qCount * qStride * 4);
      gl.useProgram(this.quadProg);
      gl.uniform2f(gl.getUniformLocation(this.quadProg, 'u_res'), pw, ph);
      gl.uniform1f(gl.getUniformLocation(this.quadProg, 'u_dpr'), dpr);
      gl.bindVertexArray(this.quadVao);
      gl.bindBuffer(gl.ARRAY_BUFFER, this.quadVbo);
      gl.bufferData(gl.ARRAY_BUFFER, quadBytes, gl.STREAM_DRAW);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, qCount);
    }

    // 2. Draw Text Runs via WebGL2 glyph/run texture atlas
    const tCount = this.ex.lv_texts_count();
    const tPtr = this.ex.lv_texts_ptr() >>> 0;
    const tStride = this.ex.lv_text_stride();
    if (tCount > 0 && tPtr > 0) {
      const tf32 = new Float32Array(this.memory.buffer, tPtr, tCount * tStride);
      const tu32 = new Uint32Array(this.memory.buffer, tPtr, tCount * tStride);
      this.ensureTextInstCap(tCount);
      const outF = this.textInstF32;
      const outU = this.textInstU32;
      let drawn = 0;

      for (let i = 0; i < tCount; i++) {
        const base = i * tStride;
        const x = tf32[base + 0];
        const y = tf32[base + 1];
        const sizePx = tf32[base + 2];
        const styleFlags = tu32[base + 3];
        const rgba = tu32[base + 4];
        const cx = tf32[base + 5];
        const cy = tf32[base + 6];
        const cw = tf32[base + 7];
        const ch = tf32[base + 8];
        const ptr = tu32[base + 9];
        const len = tu32[base + 10];
        if (len === 0 || cw <= 0 || ch <= 0) continue;
        // Skip runs fully outside clip vertically
        if (y + sizePx * 1.5 < cy || y > cy + ch) continue;

        const txt = this.readStr(ptr, len);
        const e = this.atlas.get(txt, sizePx, styleFlags);
        const o = drawn * 13;
        outF[o + 0] = x - e.pad;
        outF[o + 1] = y - e.pad;
        outF[o + 2] = e.w;
        outF[o + 3] = e.h;
        outF[o + 4] = e.u0;
        outF[o + 5] = e.v0;
        outF[o + 6] = e.u1;
        outF[o + 7] = e.v1;
        outU[o + 8] = rgba;
        outF[o + 9] = cx;
        outF[o + 10] = cy;
        outF[o + 11] = cw;
        outF[o + 12] = ch;
        drawn++;
      }

      if (drawn > 0) {
        gl.useProgram(this.textProg);
        gl.uniform2f(gl.getUniformLocation(this.textProg, 'u_res'), pw, ph);
        gl.uniform1f(gl.getUniformLocation(this.textProg, 'u_dpr'), dpr);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, this.atlas.tex);
        gl.uniform1i(gl.getUniformLocation(this.textProg, 'u_atlas'), 0);
        gl.bindVertexArray(this.textVao);
        gl.bindBuffer(gl.ARRAY_BUFFER, this.textVbo);
        gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(this.textInstBuf, 0, drawn * 52), gl.STREAM_DRAW);
        gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, drawn);
      }
    }

    gl.bindVertexArray(null);

    // 3. Sync recursive SlotRect overlay cards
    const sCount = this.syncSlots();
    const t2 = performance.now();

    this.telemetry = {
      quadCount: qCount,
      textCount: tCount,
      slotCount: sCount,
      layoutMs: +(t1 - t0).toFixed(2),
      renderMs: +(t2 - t1).toFixed(2),
      docHeight: this.ex.lv_doc_content_height(),
    };
    return this.telemetry;
  }

  syncSlots() {
    if (!this.slotLayer) return 0;
    const sCount = this.ex.lv_slots_count();
    const sPtr = this.ex.lv_slots_ptr() >>> 0;
    const sStride = this.ex.lv_slot_stride();
    const seen = new Set();

    if (sCount > 0 && sPtr > 0) {
      const sf32 = new Float32Array(this.memory.buffer, sPtr, sCount * sStride);
      const si32 = new Int32Array(this.memory.buffer, sPtr, sCount * sStride);
      const su32 = new Uint32Array(this.memory.buffer, sPtr, sCount * sStride);

      for (let i = 0; i < sCount; i++) {
        const b = i * sStride;
        const id = si32[b + 0];
        const kind = si32[b + 1];
        const x = sf32[b + 2];
        const y = sf32[b + 3];
        const w = sf32[b + 4];
        const h = sf32[b + 5];
        const cx = sf32[b + 6];
        const cy = sf32[b + 7];
        const cw = sf32[b + 8];
        const ch = sf32[b + 9];
        const uri = this.readStr(su32[b + 10], su32[b + 11]);
        seen.add(id);

        let el = this.slotEls.get(id);
        if (!el || el.dataset.uri !== uri || Number(el.dataset.kind) !== kind) {
          if (el) el.remove();
          el = this.buildSlotCard(kind, uri);
          el.dataset.uri = uri;
          el.dataset.kind = String(kind);
          this.slotLayer.appendChild(el);
          this.slotEls.set(id, el);
        }

        const topClip = Math.max(0, cy - y);
        const leftClip = Math.max(0, cx - x);
        const rightClip = Math.max(0, (x + w) - (cx + cw));
        const botClip = Math.max(0, (y + h) - (cy + ch));
        el.style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px)`;
        el.style.width = `${w.toFixed(1)}px`;
        el.style.height = `${h.toFixed(1)}px`;
        el.style.clipPath = `inset(${topClip.toFixed(1)}px ${rightClip.toFixed(1)}px ${botClip.toFixed(1)}px ${leftClip.toFixed(1)}px round 10px)`;
      }
    }

    for (const [id, el] of this.slotEls) {
      if (!seen.has(id)) {
        el.remove();
        this.slotEls.delete(id);
      }
    }
    return sCount;
  }

  buildSlotCard(kind, uri) {
    const el = document.createElement('div');
    el.className = kind === 2 ? 'lv-slot lv-slot-video' : 'lv-slot lv-slot-embed';
    if (kind === 2) {
      el.innerHTML = `
        <div class="lv-slot-top">
          <span class="lv-pill">MEDIA SLOT · 16:9</span>
          <span class="lv-uri">${escapeHtml(uri)}</span>
        </div>
        <div class="lv-video-center">
          <div class="lv-play-btn">▶</div>
          <div class="lv-video-title">PODC 2000 Keynote — Brewer's CAP Conjecture</div>
          <div class="lv-video-sub">Hardware-decoded media:// track · Zero layout shift</div>
        </div>
        <div class="lv-video-bar"><span>00:00</span><div class="lv-scrub"><div class="lv-scrub-fill"></div></div><span>42:18</span></div>
      `;
    } else {
      el.innerHTML = `
        <div class="lv-slot-top">
          <span class="lv-pill lv-pill-accent">.lexw SANDBOX · 16:5</span>
          <span class="lv-uri">${escapeHtml(uri)}</span>
        </div>
        <div class="lv-cap-sim">
          <div class="lv-node">
            <div class="lv-node-head"><span class="lv-dot lv-dot-ok"></span>Node A · us-east</div>
            <div class="lv-node-kv">key: x = 42 · epoch 7</div>
          </div>
          <div class="lv-link">
            <div class="lv-link-line"></div>
            <span class="lv-link-tag">QUIC Link Healthy · C + A</span>
          </div>
          <div class="lv-node">
            <div class="lv-node-head"><span class="lv-dot lv-dot-ok"></span>Node B · eu-west</div>
            <div class="lv-node-kv">key: x = 42 · epoch 7</div>
          </div>
        </div>
      `;
    }
    return el;
  }
}

function escapeHtml(s) {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
