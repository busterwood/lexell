/* LexView WebGL2 SDF + Text Atlas + Interactive Compositor Host */
import { LexWWidgetSurface, buildMediaSlotEl, buildImageSlotEl, resolveImageUri, isRealImageUrl, ImageTexPool, createNativeLink, FindController, SelectionController, parseThemeLine, loadDeclaredFonts } from './lexw-runner.js';

const QUAD_VERT = `#version 300 es
precision highp float; precision highp int;
layout(location=0) in vec4 in_rect;
layout(location=1) in vec4 in_bg;
layout(location=2) in vec4 in_border;
layout(location=3) in vec2 in_rad_bw;
layout(location=4) in vec4 in_clip;
layout(location=5) in uint in_flags;
out vec2 v_local, v_size, v_rad_bw; out vec4 v_bg, v_border, v_clip; flat out uint v_flags;
uniform vec2 u_res; uniform float u_dpr;
const vec2 C[6] = vec2[6](vec2(0,0),vec2(1,0),vec2(0,1),vec2(1,0),vec2(1,1),vec2(0,1));
void main() {
  vec2 c = C[gl_VertexID];
  float pad = ((in_flags & 1u) != 0u) ? 10.0 : 1.0;
  vec2 p = (in_rect.xy - vec2(pad)) + c * (in_rect.zw + vec2(pad * 2.0));
  v_local = p - in_rect.xy; v_size = in_rect.zw; v_bg = in_bg;
  v_border = in_border; v_rad_bw = in_rad_bw; v_clip = in_clip; v_flags = in_flags;
  vec2 px = p * u_dpr;
  gl_Position = vec4(px.x / u_res.x * 2.0 - 1.0, 1.0 - px.y / u_res.y * 2.0, 0.0, 1.0);
}`;

const QUAD_FRAG = `#version 300 es
precision highp float; precision highp int;
in vec2 v_local, v_size, v_rad_bw; in vec4 v_bg, v_border, v_clip; flat in uint v_flags;
out vec4 out_col;
uniform vec2 u_res; uniform float u_dpr;
float sdBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main() {
  vec2 fp = vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y) / u_dpr;
  vec2 cd = min(fp - v_clip.xy, v_clip.xy + v_clip.zw - fp) * u_dpr;
  float clipCov = clamp(min(cd.x, cd.y) + 0.5, 0.0, 1.0);
  if (clipCov <= 0.0) discard;
  vec2 hs = v_size * 0.5, p = v_local - hs;
  float r = clamp(v_rad_bw.x, 0.0, min(hs.x, hs.y));
  float dO = sdBox(p, hs, r);
  if ((v_flags & 1u) != 0u) {
    float sa = 1.0 - smoothstep(-2.0, 10.0, dO);
    float a = v_bg.a * sa * sa * clipCov;
    if (a <= 0.002) discard;
    out_col = vec4(v_bg.rgb * a, a); return;
  }
  float aa = max(0.75 / u_dpr, 0.25);
  float oA = clamp(0.5 - dO / aa, 0.0, 1.0);
  if (oA <= 0.0) discard;
  vec4 col = v_bg;
  if ((v_flags & 2u) != 0u) col.rgb = mix(col.rgb, vec3(1.0), (1.0 - clamp(v_local.y / max(v_size.y, 1.0), 0.0, 1.0)) * 0.09);
  if ((v_flags & 4u) != 0u) col.rgb = mix(col.rgb, vec3(0.0), (1.0 - smoothstep(0.0, 4.0, v_local.y)) * 0.14);
  float bw = v_rad_bw.y;
  if (bw > 0.0 && v_border.a > 0.0) {
    float iC = clamp(0.5 - sdBox(p, max(hs - vec2(bw), vec2(0.0)), max(r - bw, 0.0)) / aa, 0.0, 1.0);
    col = mix(v_border, col, iC);
  }
  float a = col.a * oA * clipCov;
  if (a <= 0.001) discard;
  out_col = vec4(col.rgb * a, a);
}`;

const TEXT_VERT = `#version 300 es
precision highp float;
layout(location=0) in vec4 in_rect; layout(location=1) in vec4 in_uv;
layout(location=2) in vec4 in_col;  layout(location=3) in vec4 in_clip;
out vec2 v_uv; out vec4 v_col, v_clip;
uniform vec2 u_res; uniform float u_dpr;
const vec2 C[6] = vec2[6](vec2(0,0),vec2(1,0),vec2(0,1),vec2(1,0),vec2(1,1),vec2(0,1));
void main() {
  vec2 c = C[gl_VertexID], p = in_rect.xy + c * in_rect.zw;
  v_uv = mix(in_uv.xy, in_uv.zw, c); v_col = in_col; v_clip = in_clip;
  vec2 px = p * u_dpr;
  gl_Position = vec4(px.x / u_res.x * 2.0 - 1.0, 1.0 - px.y / u_res.y * 2.0, 0.0, 1.0);
}`;

const TEXT_FRAG = `#version 300 es
precision highp float;
in vec2 v_uv; in vec4 v_col, v_clip; out vec4 out_col;
uniform sampler2D u_atlas; uniform vec2 u_res; uniform float u_dpr;
void main() {
  vec2 fp = vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y) / u_dpr;
  vec2 cd = min(fp - v_clip.xy, v_clip.xy + v_clip.zw - fp) * u_dpr;
  float c = clamp(min(cd.x, cd.y) + 0.5, 0.0, 1.0);
  if (c <= 0.0) discard;
  float ta = texture(u_atlas, v_uv).r;
  if (ta <= 0.004) discard;
  float luma = dot(v_col.rgb, vec3(0.299, 0.587, 0.114));
  float g = mix(1.04, 0.84, smoothstep(0.25, 0.75, luma));
  float a = v_col.a * pow(ta, g) * c;
  out_col = vec4(v_col.rgb * a, a);
}`;

const CURSORS = ['default', 'pointer', 'text', 'col-resize'];

const DEFAULT_FONTS = {
  body: 'Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif',
  display: 'Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif',
  serif: 'Georgia, "Times New Roman", serif',
  mono: 'ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace',
};

function fontSpec(sizePx, styleFlags, fontMap = DEFAULT_FONTS) {
  const it = (styleFlags & 2) ? 'italic ' : '';
  const wt = (styleFlags & 1) ? '700 ' : ((styleFlags & 16) ? '600 ' : '400 ');
  const fam = (styleFlags & 4) ? fontMap.mono
    : ((styleFlags & 32) ? fontMap.display
      : ((styleFlags & 64) ? fontMap.serif : fontMap.body));
  return `${it}${wt}${sizePx}px ${fam}`;
}

function compileProgram(gl, vsSrc, fsSrc) {
  const mk = (type, src) => {
    const sh = gl.createShader(type);
    gl.shaderSource(sh, src);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh));
    return sh;
  };
  const prog = gl.createProgram();
  gl.attachShader(prog, mk(gl.VERTEX_SHADER, vsSrc));
  gl.attachShader(prog, mk(gl.FRAGMENT_SHADER, fsSrc));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog));
  return prog;
}

class TextAtlas {
  constructor(gl, measureFn, fontFn) {
    this.gl = gl; this.dpr = 1; this.measureFn = measureFn; this.fontFn = fontFn;
    const maxTex = gl.getParameter(gl.MAX_TEXTURE_SIZE) || 2048;
    this.w = Math.min(maxTex, 4096);
    this.h = Math.min(maxTex, 2048);
    this.tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, this.tex);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, this.w, this.h, 0, gl.RED, gl.UNSIGNED_BYTE, null);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    this.scratch = document.createElement('canvas');
    this.ctx = this.scratch.getContext('2d');
    this.reset(1);
  }
  reset(dpr) { this.dpr = dpr; this.shelfX = 1; this.shelfY = 1; this.shelfH = 0; this.entries = new Map(); }
  get(text, sizePx, styleFlags, onBeforeReset = null) {
    const q = Math.round(sizePx * 4) / 4;
    const key = `${q}|${styleFlags}|${text}`;
    let e = this.entries.get(key);
    if (e) return e;
    const dpr = this.dpr, font = this.fontFn(q, styleFlags), pad = 2;
    const textW = Math.ceil(this.measureFn(text, q, styleFlags)) + 4;
    const pxW = Math.min(this.w - 2, Math.max(2, Math.ceil((textW + pad * 2) * dpr)));
    const pxH = Math.min(this.h - 2, Math.max(2, Math.ceil((Math.ceil(q * 1.42) + pad * 2) * dpr)));
    if (this.shelfX + pxW + 1 >= this.w) { this.shelfX = 1; this.shelfY += this.shelfH + 1; this.shelfH = 0; }
    if (this.shelfY + pxH + 1 >= this.h) {
      if (onBeforeReset) onBeforeReset();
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
    ctx.font = font; ctx.fillStyle = '#fff'; ctx.textBaseline = 'top'; ctx.textAlign = 'left';
    ctx.fillText(text, pad, pad);
    const ax = this.shelfX, ay = this.shelfY;
    this.shelfX += pxW + 1;
    if (pxH > this.shelfH) this.shelfH = pxH;
    const gl = this.gl;
    gl.bindTexture(gl.TEXTURE_2D, this.tex);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
    gl.pixelStorei(gl.UNPACK_ROW_LENGTH, this.scratch.width);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, ax, ay, pxW, pxH, gl.RED, gl.UNSIGNED_BYTE, this.scratch);
    gl.pixelStorei(gl.UNPACK_ROW_LENGTH, 0);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    e = { u0: ax / this.w, v0: ay / this.h, u1: (ax + pxW) / this.w, v1: (ay + pxH) / this.h, w: pxW / dpr, h: pxH / dpr, pad };
    this.entries.set(key, e);
    return e;
  }
}

export class LexViewHost {
  constructor(canvas, slotLayer, opts = {}) {
    this.canvas = canvas;
    this.slotLayer = slotLayer;
    this.nativeInput = opts.nativeInput || null;
    this.resolveHref = opts.resolveHref || ((h) => h);
    this.onToggleSource = opts.onToggleSource || null;
    this.onEvent = opts.onEvent || null;
    this.onTelemetry = opts.onTelemetry || null;
    this.encoder = new TextEncoder();
    this.decoder = new TextDecoder('utf-8');
    this.fontMap = { ...DEFAULT_FONTS };
    this.fontTables = new Map();
    this.measureCtx = document.createElement('canvas').getContext('2d');
    this.slotEls = new Map();
    this.lexwSurfaces = new Map();
    this.schedStats = { opens: 0, images: 0, prefetches: 0, cancels: 0 };
    this.scrollY = 0; this.themeName = 'slate'; this.rtl = false; this.metered = false;
    this.wasmBytesLen = 0; this.rafId = 0; this.lastTickTs = 0; this._renderRaf = 0; this._frameGen = 0;
    this._rectW = 0; this._rectH = 0; this._rectL = 0; this._rectT = 0; this._dpr = 1; this._sizeDirty = true;
    this.telemetry = { quadCount: 0, textCount: 0, slotCount: 0, layoutMs: 0, renderMs: 0, docHeight: 0, sched: this.schedStats };

    this.linkBridge = this.slotLayer ? createNativeLink(this.slotLayer, this) : null;
    this.find = canvas.parentElement ? new FindController(canvas.parentElement, this, fontSpec) : null;
    this.selection = canvas.parentElement ? new SelectionController(canvas.parentElement, this) : null;

    const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, premultipliedAlpha: true, preserveDrawingBuffer: true });
    if (!gl) throw new Error('WebGL2 required');
    this.gl = gl;

    this.quadProg = compileProgram(gl, QUAD_VERT, QUAD_FRAG);
    this.qLocRes = gl.getUniformLocation(this.quadProg, 'u_res');
    this.qLocDpr = gl.getUniformLocation(this.quadProg, 'u_dpr');
    this.quadVao = gl.createVertexArray(); this.quadVbo = gl.createBuffer();
    gl.bindVertexArray(this.quadVao); gl.bindBuffer(gl.ARRAY_BUFFER, this.quadVbo);
    const qA = (l, s, t, n, o) => { gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, s, t, n, 52, o); gl.vertexAttribDivisor(l, 1); };
    qA(0, 4, gl.FLOAT, false, 0); qA(1, 4, gl.UNSIGNED_BYTE, true, 16); qA(2, 4, gl.UNSIGNED_BYTE, true, 20);
    qA(3, 2, gl.FLOAT, false, 24); qA(4, 4, gl.FLOAT, false, 32);
    gl.enableVertexAttribArray(5); gl.vertexAttribIPointer(5, 1, gl.UNSIGNED_INT, 52, 48); gl.vertexAttribDivisor(5, 1);

    this.textProg = compileProgram(gl, TEXT_VERT, TEXT_FRAG);
    this.tLocRes = gl.getUniformLocation(this.textProg, 'u_res');
    this.tLocDpr = gl.getUniformLocation(this.textProg, 'u_dpr');
    this.tLocAtlas = gl.getUniformLocation(this.textProg, 'u_atlas');
    this.textVao = gl.createVertexArray(); this.textVbo = gl.createBuffer();
    gl.bindVertexArray(this.textVao); gl.bindBuffer(gl.ARRAY_BUFFER, this.textVbo);
    const tA = (l, s, t, n, o) => { gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, s, t, n, 52, o); gl.vertexAttribDivisor(l, 1); };
    tA(0, 4, gl.FLOAT, false, 0); tA(1, 4, gl.FLOAT, false, 16); tA(2, 4, gl.UNSIGNED_BYTE, true, 32); tA(3, 4, gl.FLOAT, false, 36);
    gl.bindVertexArray(null);

    this.atlas = new TextAtlas(gl, (txt, sz, st) => this._measureStrWidth(txt, sz, st), (sz, st) => fontSpec(sz, st, this.fontMap));
    this.imgPool = new ImageTexPool(gl, (sid) => {
      if (this.ex) this.ex.lv_set_slot_state(sid, 2);
      this.scheduleRender();
    });
    this._visibleImgRects = [];
    this.textInstBuf = new ArrayBuffer(52 * 512);
    this.textInstF32 = new Float32Array(this.textInstBuf);
    this.textInstU32 = new Uint32Array(this.textInstBuf);
    this._bindResizeObserver();
    this._bindInputHandlers();
  }

  _getFontTable(sz, st) {
    const key = (Math.round(sz * 4) << 7) | (st & 127);
    let tbl = this.fontTables.get(key);
    if (tbl) return tbl;
    const ctx = this.measureCtx;
    ctx.font = fontSpec(sz, st, this.fontMap);
    const ascii = new Float32Array(128);
    if (st & 4) {
      const mw = ctx.measureText('M').width || (sz * 0.6);
      ascii.fill(mw, 32, 127);
    } else {
      for (let c = 32; c < 127; c++) ascii[c] = ctx.measureText(String.fromCharCode(c)).width;
    }
    tbl = { ascii, uni: new Map(), fallback: ascii[110] || sz * 0.55, sz, st };
    this.fontTables.set(key, tbl);
    return tbl;
  }

  _measureStrWidth(str, sz, st) {
    const tbl = this._getFontTable(sz, st), a = tbl.ascii;
    let w = 0;
    for (let i = 0; i < str.length; i++) {
      const c = str.charCodeAt(i);
      if (c < 128) { w += a[c]; continue; }
      const cp = str.codePointAt(i);
      if (cp > 0xffff) i++;
      let uw = tbl.uni.get(cp);
      if (uw === undefined) {
        if (tbl.uni.size < 256) {
          this.measureCtx.font = fontSpec(sz, st, this.fontMap);
          uw = this.measureCtx.measureText(String.fromCodePoint(cp)).width || tbl.fallback;
          tbl.uni.set(cp, uw);
        } else {
          uw = tbl.fallback;
        }
      }
      w += uw;
    }
    return w;
  }

  _measureWasmBytes(ptr, len, sz, st) {
    const tbl = this._getFontTable(sz, st), a = tbl.ascii;
    const u8 = new Uint8Array(this.memory.buffer, ptr >>> 0, len >>> 0);
    let w = 0;
    for (let i = 0; i < len; i++) {
      const b = u8[i];
      if (b < 128) { w += a[b]; continue; }
      return this._measureStrWidth(this.readStr(ptr, len), sz, st);
    }
    return w;
  }

  async init(wasmUrl = './lexview.wasm') {
    const bytes = await (await fetch(wasmUrl)).arrayBuffer();
    this.wasmBytesLen = bytes.byteLength;
    const { instance } = await WebAssembly.instantiate(bytes, {
      env: {
        host_measure_text: (ptr, len, sz, st) => {
          if (!this.memory || len <= 0) return 0;
          return Math.max(1, Math.round(this._measureWasmBytes(ptr, len, sz, st) * 16));
        },
        wasm_trap: (ptr, len) => { throw new Error(`LexView WASM trap: ${this.memory ? this.readStr(ptr, len) : ptr}`); },
      },
    });
    this.ex = instance.exports;
    this.memory = this.ex.memory;
    this._refreshRect();
    this.ex.lv_init(Math.max(1, Math.round(this._rectW)), Math.max(1, Math.round(this._rectH)));
    this.ex.lv_set_dpr(Math.round((window.devicePixelRatio || 1) * 1000));
    if (typeof window !== 'undefined' && window.matchMedia && this.ex.lv_set_color_scheme) {
      const mq = window.matchMedia('(prefers-color-scheme: dark)');
      this.ex.lv_set_color_scheme(mq.matches ? 1 : 0);
      mq.addEventListener?.('change', (ev) => {
        if (!this.ex) return;
        this.ex.lv_set_color_scheme(ev.matches ? 1 : 0);
        this._syncWidgetTheme();
        this.scheduleRender();
      });
    }
    this.resize(true);
  }

  _readStatStr(kind, arg = 0) {
    const n = this.ex.lv_stat(kind, arg);
    return n > 0 ? this.readStr(this.ex.lv_stat(11, 0) >>> 0, n) : '';
  }

  getSiteThemes() {
    if (!this.ex) return [];
    const cnt = this.ex.lv_stat(12, 0), out = [];
    for (let i = 0; i < cnt; i++) {
      const t = parseThemeLine(this._readStatStr(13, i));
      if (t) out.push(t);
    }
    return out;
  }

  getActiveTheme() { return this.ex ? parseThemeLine(this._readStatStr(14, 0)) : null; }

  getSiteFonts() {
    if (!this.ex) return [];
    const cnt = this.ex.lv_stat(15, 0), out = [];
    for (let i = 0; i < cnt; i++) {
      const raw = this._readStatStr(16, i);
      if (!raw) continue;
      const p = raw.split('|');
      out.push({ role: p[0], name: p[1], src: p[2], weight: Number(p[3]) || 400, style: p[4] || 'normal', integrity: p[5] || '' });
    }
    return out;
  }

  _syncWidgetTheme() {
    const active = this.getActiveTheme();
    if (!active) return;
    this.themeName = active.name;
    this.activeIsLight = active.isLight;
    for (const w of this.lexwSurfaces.values()) w.setPalette(active);
  }

  _syncShellAssets() {
    const fonts = this.getSiteFonts();
    const nextMap = { ...DEFAULT_FONTS };
    for (const f of fonts) {
      if (f.role && f.name && nextMap[f.role]) nextMap[f.role] = `"${f.name}", ${DEFAULT_FONTS[f.role]}`;
    }
    this.fontMap = nextMap;
    this.fontTables.clear();
    this.atlas.reset(this._dpr);
    loadDeclaredFonts(fonts, () => {
      if (!this.ex) return;
      this.fontTables.clear();
      this.atlas.reset(this._dpr);
      if (this.ex.lv_invalidate_layout) this.ex.lv_invalidate_layout();
      this.scheduleRender();
    });
    this._syncWidgetTheme();
  }

  readStr(p, n) { return this.decoder.decode(new Uint8Array(this.memory.buffer, p >>> 0, n >>> 0)); }
  withWasmStr(s, fn) {
    const enc = this.encoder.encode(s);
    const p = this.ex.wasm_alloc(Math.max(1, enc.length));
    if (enc.length) new Uint8Array(this.memory.buffer, p >>> 0, enc.length).set(enc);
    try { return fn(p, enc.length); } finally { this.ex.wasm_free(p); }
  }

  loadShell(src) {
    this.scrollY = 0; this._clearSlots();
    const n = this.withWasmStr(src, (p, n2) => this.ex.lv_load_shell(p, n2));
    this._syncShellAssets();
    return n;
  }
  loadDoc(src) { this.scrollY = 0; this._clearSlots(); return this.withWasmStr(src, (p, n) => this.ex.lv_load_doc(p, n)); }
  mountStream(key, kind, src) {
    if (this.selection) this.selection.clear(false);
    return this.withWasmStr(key, (kp, kn) => this.withWasmStr(src, (dp, dn) => this.ex.lv_mount_stream(kp, kn, kind, dp, dn)));
  }
  swapTarget(scopeId, targetId, frag) {
    if (this.selection) this.selection.clear(false);
    return this.withWasmStr(targetId, (tp, tn) => this.withWasmStr(frag, (fp, fn) => this.ex.lv_swap_target(scopeId, tp, tn, fp, fn)));
  }
  setTheme(name) {
    this.themeName = name;
    this.withWasmStr(name, (p, n) => this.ex.lv_set_theme(p, n));
    this._syncWidgetTheme();
  }
  setColorScheme(isDark) {
    if (this.ex?.lv_set_color_scheme) this.ex.lv_set_color_scheme(isDark ? 1 : 0);
    this._syncWidgetTheme();
  }
  setReaderScale(pct) { this.ex.lv_set_reader_scale(pct); }
  setParam(k, v) { this.withWasmStr(k, (kp, kn) => this.withWasmStr(v, (vp, vn) => this.ex.lv_set_param(kp, kn, vp, vn))); }
  setRtl(rtl) { this.rtl = !!rtl; this.ex.lv_set_rtl(this.rtl ? 1 : 0); }
  setMetered(m) { this.metered = !!m; this.ex.lv_set_metered(this.metered ? 1 : 0); }

  _releaseSlotEl(id, el) {
    if (el) {
      for (const v of el.querySelectorAll('video')) { try { v.pause(); v.removeAttribute('src'); v.load(); } catch {} }
      for (const im of el.querySelectorAll('img')) { im.src = ''; im.removeAttribute('src'); }
      el.remove();
    }
    this.slotEls.delete(id);
    const ws = this.lexwSurfaces.get(id);
    if (ws) { ws.destroy(); this.lexwSurfaces.delete(id); }
  }

  _clearSlots() {
    for (const [id, el] of [...this.slotEls]) this._releaseSlotEl(id, el);
    this.imgPool.clear();
    this._visibleImgRects = [];
    this._hideNativeInput();
    if (this.linkBridge) this.linkBridge.hide();
    if (this.selection) this.selection.clear(false);
  }

  _refreshRect() {
    const r = this.canvas.getBoundingClientRect();
    this._rectL = r.left; this._rectT = r.top;
    this._rectW = r.width; this._rectH = r.height;
    this._sizeDirty = true;
  }

  _bindResizeObserver() {
    if (typeof ResizeObserver !== 'undefined') {
      this._ro = new ResizeObserver(() => {
        this._refreshRect();
        if (this.ex) { this.resize(true); this.scheduleRender(); }
      });
      this._ro.observe(this.canvas);
    }
    window.addEventListener('resize', () => { this._refreshRect(); });
  }

  scheduleRender() {
    if (this._renderRaf || !this.ex) return;
    this._renderRaf = requestAnimationFrame(() => {
      this._renderRaf = 0;
      if (this.ex) this.render();
    });
  }

  _pt(e) {
    if (this._rectW <= 0) this._refreshRect();
    return [Math.round(e.clientX - this._rectL), Math.round(e.clientY - this._rectT)];
  }

  _onPointerMove(e) {
    if (!this.ex) return;
    if (this.selection && (this.selection.dragging || this.selection.pending)) {
      if (this.selection.onPointerMove(e)) return;
    }
    const [x, y] = this._pt(e);
    const ret = this.ex.lv_pointer_move(x, y);
    const curIdx = ret & 15;
    if (curIdx === 0 && this.selection && this.selection.isOverText(x, y)) {
      this.canvas.style.cursor = 'text';
    } else {
      this.canvas.style.cursor = CURSORS[curIdx] || 'default';
    }
    if (this.linkBridge) this.linkBridge.sync(x, y);
    if (ret & 16) this.scheduleRender();
    if (ret & 32) this._ensureTickLoop();
  }

  _onPointerDown(x, y) {
    if (!this.ex) return;
    if (this.ex.lv_pointer_down(x, y)) {
      this._drainEvents();
      this._drainScheduler();
      this.scheduleRender();
    }
  }

  _onWheel(e) {
    if (!this.ex) return;
    e.preventDefault();
    if (this.linkBridge) this.linkBridge.hide();
    const [x, y] = this._pt(e);
    if (this.ex.lv_wheel(x, y, Math.round(e.deltaX), Math.round(e.deltaY))) {
      this.scheduleRender();
      this._ensureTickLoop();
    }
  }

  _bindInputHandlers() {
    let touchDrag = null;
    let lastTouchTap = { ts: 0, x: -999, y: -999 };
    const clearTouchTimer = (td) => { if (td?.lpTimer) { clearTimeout(td.lpTimer); td.lpTimer = 0; } };
    window.addEventListener('pointermove', (e) => {
      if (!this.ex || e.pointerType === 'touch') return;
      if (this.selection && (this.selection.dragging || this.selection.pending)) {
        this.selection.onPointerMove(e);
      }
    });
    this.canvas.addEventListener('pointermove', (e) => {
      if (!this.ex) return;
      if (e.pointerType === 'touch') {
        if (!touchDrag || touchDrag.id !== e.pointerId) return;
        if (touchDrag.selecting) {
          const [px, py] = this._pt(e);
          this.selection?.updateTouchDrag(px, py);
          return;
        }
        const now = performance.now();
        const dy = touchDrag.lastY - e.clientY, dx = touchDrag.lastX - e.clientX;
        touchDrag.moved += Math.abs(dy) + Math.abs(dx);
        touchDrag.lastY = e.clientY; touchDrag.lastX = e.clientX;
        touchDrag.vy = (dy / Math.max(1, now - touchDrag.lastT)) * 16;
        touchDrag.lastT = now;
        if (touchDrag.moved > 8) {
          clearTouchTimer(touchDrag);
          touchDrag.scrolling = true;
          if (this.selection) this.selection.hideMenu();
          if (this.ex.lv_wheel(touchDrag.x, touchDrag.y, Math.round(dx), Math.round(dy))) {
            this.scheduleRender();
            this._ensureTickLoop();
          }
        }
        return;
      }
      this._onPointerMove(e);
    });
    this.canvas.addEventListener('pointerleave', (e) => {
      if (!this.ex || (this.linkBridge && e.relatedTarget === this.linkBridge.el)) return;
      if (this.selection?.dragging) return;
      const ret = this.ex.lv_pointer_move(-1, -1);
      if (this.linkBridge) this.linkBridge.hide();
      if (ret & 16) this.scheduleRender();
    });
    this.canvas.addEventListener('pointerdown', (e) => {
      if (!this.ex) return;
      const [x, y] = this._pt(e);
      if (e.pointerType === 'touch') {
        const now = performance.now();
        const td = { id: e.pointerId, x, y, lastX: e.clientX, lastY: e.clientY, moved: 0, scrolling: false, selecting: false, vy: 0, lastT: now, lpTimer: 0 };
        const isDoubleTap = (now - lastTouchTap.ts) < 380 && Math.hypot(x - lastTouchTap.x, y - lastTouchTap.y) < 26;
        if (isDoubleTap) {
          const curIdx = this.ex.lv_pointer_move(x, y) & 15;
          if (curIdx === 0 && this.selection?.beginTouchWordDrag(x, y)) {
            td.selecting = true;
            lastTouchTap.ts = 0;
          }
        }
        if (!td.selecting) {
          td.lpTimer = setTimeout(() => {
            td.lpTimer = 0;
            if (touchDrag !== td || td.scrolling || td.moved >= 8) return;
            const curIdx = this.ex.lv_pointer_move(td.x, td.y) & 15;
            if (curIdx === 0 && this.selection?.beginTouchWordDrag(td.x, td.y)) td.selecting = true;
          }, 420);
        }
        touchDrag = td;
        try { this.canvas.setPointerCapture(e.pointerId); } catch {}
        return;
      }
      if (e.button === 0) {
        const curIdx = this.ex.lv_pointer_move(x, y) & 15;
        if (curIdx === 0 && this.selection) {
          if (e.detail >= 2) e.preventDefault();
          this.selection.onPointerDown(e, { fromLink: false });
        } else if (this.selection && !e.shiftKey) {
          this.selection.clear();
        }
      }
      this._onPointerDown(x, y);
    });
    window.addEventListener('pointerup', (e) => {
      if (!this.ex) return;
      const [x, y] = this._pt(e);
      if (e.pointerType === 'touch' && touchDrag && touchDrag.id === e.pointerId) {
        const td = touchDrag;
        clearTouchTimer(td);
        touchDrag = null;
        if (td.selecting) {
          this.selection?.endTouchDrag();
          return;
        }
        if (!td.scrolling) {
          lastTouchTap = { ts: performance.now(), x: td.x, y: td.y };
          if (this.selection?.hasSelection()) this.selection.clear();
          this._onPointerDown(td.x, td.y);
          if (this.ex.lv_pointer_up(td.x, td.y)) this.scheduleRender();
        } else if (Math.abs(td.vy) > 1.5) {
          let vy = Math.max(-52, Math.min(52, td.vy));
          const coast = () => {
            if (!this.ex || Math.abs(vy) < 0.6 || touchDrag) return;
            if (this.ex.lv_wheel(td.x, td.y, 0, Math.round(vy))) {
              this.scheduleRender();
              this._ensureTickLoop();
            }
            vy *= 0.91;
            requestAnimationFrame(coast);
          };
          requestAnimationFrame(coast);
        }
        return;
      }
      if (this.selection?.onPointerUp()) return;
      if (this.ex.lv_pointer_up(x, y)) this.scheduleRender();
    });
    window.addEventListener('pointercancel', (e) => {
      if (touchDrag && touchDrag.id === e.pointerId) {
        clearTouchTimer(touchDrag);
        if (touchDrag.selecting) this.selection?.endTouchDrag();
        touchDrag = null;
      }
      if (this.selection) this.selection.onPointerUp();
    });
    this.canvas.addEventListener('contextmenu', (e) => {
      if (this.selection) this.selection.onContextMenu(e);
    });
    this.canvas.addEventListener('wheel', (e) => this._onWheel(e), { passive: false });
    const KEY_MAP = { Escape: 27, Enter: 13, Tab: 9, ' ': 32, PageUp: 33, PageDown: 34, End: 35, Home: 36, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, '/': 191 };
    window.addEventListener('keydown', (e) => {
      if (!this.ex) return;
      if ((e.ctrlKey || e.metaKey) && !e.altKey) {
        const k = e.key.toLowerCase();
        if (k === 'f' && this.find) { e.preventDefault(); this.find.open(); return; }
        if (k === 'u' && this.onToggleSource) { e.preventDefault(); this.onToggleSource(); return; }
        if (k === 'c' && this.selection && !this.selection._isEditableFocused() && this.selection.hasSelection()) {
          e.preventDefault(); this.selection.copySelection(false); return;
        }
        if (k === 'a' && this.selection && !this.selection._isEditableFocused()) {
          e.preventDefault(); this.selection.selectAll(); return;
        }
        return;
      }
      if (e.altKey) return;
      if (e.key === 'Escape' && this.find?.isOpen()) { e.preventDefault(); this.find.close(); return; }
      if (e.key === 'Escape' && this.selection?.hasSelection()) { e.preventDefault(); this.selection.clear(); return; }
      const tag = document.activeElement?.tagName;
      if (tag === 'TEXTAREA' || tag === 'SELECT' || (tag === 'INPUT' && document.activeElement !== this.nativeInput)) return;
      if (document.activeElement === this.nativeInput && e.key !== 'Escape' && e.key !== 'ArrowUp' && e.key !== 'ArrowDown' && e.key !== 'Enter') return;
      const code = KEY_MAP[e.key];
      if (!code) return;
      if (this.ex.lv_key(code, e.shiftKey ? 1 : 0)) {
        e.preventDefault();
        this._drainEvents();
        this.scheduleRender();
        this._ensureTickLoop();
      }
    });
    if (this.nativeInput) {
      this.nativeInput.addEventListener('input', () => {
        if (!this.ex) return;
        this.withWasmStr(this.nativeInput.value, (p, n) => this.ex.lv_input_text(p, n));
        this.scheduleRender();
        this._ensureTickLoop();
      });
    }
  }

  _ensureTickLoop() {
    if (this.rafId) return;
    this.lastTickTs = performance.now();
    const step = (ts) => {
      this.rafId = 0;
      if (!this.ex) return;
      const dt = Math.min(50, Math.max(4, Math.round(ts - this.lastTickTs)));
      this.lastTickTs = ts;
      const mask = this.ex.lv_tick(dt);
      if (mask & 2) this._drainEvents();
      if (mask & 4) this._drainScheduler();
      if (mask & 1) this.render();
      if (mask !== 0) {
        this.rafId = requestAnimationFrame(step);
      }
    };
    this.rafId = requestAnimationFrame(step);
  }

  _showNativeInput(x, y, w, h, val) {
    if (!this.nativeInput) return;
    const inp = this.nativeInput;
    inp.style.display = 'block';
    inp.style.left = `${x}px`; inp.style.top = `${y}px`;
    inp.style.width = `${w}px`; inp.style.height = `${h}px`;
    inp.style.direction = this.rtl ? 'rtl' : 'ltr';
    if (inp.value !== val) inp.value = val;
    inp.focus();
  }

  _hideNativeInput() {
    if (!this.nativeInput) return;
    this.nativeInput.style.display = 'none';
    this.nativeInput.blur();
  }

  readEvents() {
    const n = this.ex.lv_events_count(), s = this.ex.lv_event_stride(), ptr = this.ex.lv_events_ptr() >>> 0;
    if (!n || !ptr) return [];
    const u32 = new Uint32Array(this.memory.buffer, ptr, n * s);
    const f32 = new Float32Array(this.memory.buffer, ptr, n * s);
    const out = [];
    for (let i = 0; i < n; i++) {
      const b = i * s;
      out.push({
        kind: u32[b], a: u32[b + 2] ? this.readStr(u32[b + 1], u32[b + 2]) : '',
        b: u32[b + 4] ? this.readStr(u32[b + 3], u32[b + 4]) : '',
        x: f32[b + 5], y: f32[b + 6], w: f32[b + 7], h: f32[b + 8], flags: u32[b + 9],
      });
    }
    return out;
  }

  _drainEvents() {
    for (const ev of this.readEvents()) {
      if (ev.kind === 3) this._showNativeInput(ev.x, ev.y, ev.w, ev.h, ev.b);
      else if (ev.kind === 4) this._hideNativeInput();
      if (this.onEvent) this.onEvent(ev);
    }
  }

  readSchedulerCmds() {
    const n = this.ex.lv_scheduler_cmds_count(), s = this.ex.lv_scheduler_cmd_stride(), ptr = this.ex.lv_scheduler_cmds_ptr() >>> 0;
    if (!n || !ptr) return [];
    const u32 = new Uint32Array(this.memory.buffer, ptr, n * s);
    const out = [];
    for (let i = 0; i < n; i++) {
      const b = i * s;
      out.push({
        kind: u32[b], slotId: u32[b + 1], urgency: u32[b + 2], incremental: u32[b + 3],
        reqW: u32[b + 4], surfaceType: u32[b + 5], uri: u32[b + 7] ? this.readStr(u32[b + 6], u32[b + 7]) : '',
      });
    }
    return out;
  }

  _drainScheduler() {
    for (const c of this.readSchedulerCmds()) {
      if (c.kind === 1) this.schedStats.images++;
      else if (c.kind === 2) this.schedStats.opens++;
      else if (c.kind === 3) this.schedStats.cancels++;
      else if (c.kind === 4) this.schedStats.prefetches++;
    }
  }

  resize(force = false) {
    const dpr = window.devicePixelRatio || 1;
    if (!force && !this._sizeDirty && this._rectW > 0 && dpr === this._dpr) return;
    if (force || this._rectW <= 0) {
      const r = this.canvas.getBoundingClientRect();
      this._rectL = r.left; this._rectT = r.top; this._rectW = r.width; this._rectH = r.height;
    }
    this._dpr = dpr; this._sizeDirty = false;
    const prevW = this.viewW;
    const pw = Math.max(1, Math.round(this._rectW * dpr)), ph = Math.max(1, Math.round(this._rectH * dpr));
    const w = Math.max(1, Math.round(pw / dpr)), h = Math.max(1, Math.round(ph / dpr));
    this.viewW = w; this.viewH = h;
    if (prevW && prevW !== w && this.selection) this.selection.clear(false);
    if (this.canvas.width !== pw || this.canvas.height !== ph) { this.canvas.width = pw; this.canvas.height = ph; }
    if (this.atlas.dpr !== dpr) this.atlas.reset(dpr);
    this.ex.lv_resize(w, h);
    this.ex.lv_set_dpr(Math.round(dpr * 1000));
  }

  render() {
    if (this._renderRaf) { cancelAnimationFrame(this._renderRaf); this._renderRaf = 0; }
    this.resize(false);
    const dpr = this._dpr, t0 = performance.now();
    this.ex.lv_render();
    this._frameGen++;
    if (this.selection) this.selection.invalidateCache();
    const t1 = performance.now();
    this._drainScheduler();
    if (this.find?.query) this.find.collect();

    const gl = this.gl, pw = this.canvas.width, ph = this.canvas.height;
    gl.viewport(0, 0, pw, ph); gl.disable(gl.DEPTH_TEST); gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.clearColor(0.06, 0.08, 0.11, 1.0); gl.clear(gl.COLOR_BUFFER_BIT);

    const qCount = this.ex.lv_quads_count(), qPtr = this.ex.lv_quads_ptr() >>> 0, qStride = this.ex.lv_quad_stride();
    const tCount = this.ex.lv_texts_count(), tPtr = this.ex.lv_texts_ptr() >>> 0, tStride = this.ex.lv_text_stride();
    const pQS = this.ex.lv_stat(7, 0), pTS = this.ex.lv_stat(8, 0);
    const qSplit = (pQS >= 0 && pQS < qCount) ? pQS : qCount;
    const tSplit = (pTS >= 0 && pTS < tCount) ? pTS : tCount;

    const drawQuadRange = (start, end) => {
      const cnt = end - start;
      if (cnt <= 0 || !qPtr) return;
      gl.useProgram(this.quadProg);
      gl.uniform2f(this.qLocRes, pw, ph);
      gl.uniform1f(this.qLocDpr, dpr);
      gl.bindVertexArray(this.quadVao); gl.bindBuffer(gl.ARRAY_BUFFER, this.quadVbo);
      gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(this.memory.buffer, qPtr + start * qStride * 4, cnt * qStride * 4), gl.STREAM_DRAW);
      gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, cnt);
    };

    const drawTextRange = (start, end) => {
      const cnt = end - start;
      if (cnt <= 0 || !tPtr) return;
      const tf32 = new Float32Array(this.memory.buffer, tPtr, tCount * tStride);
      const tu32 = new Uint32Array(this.memory.buffer, tPtr, tCount * tStride);
      if (this.textInstBuf.byteLength < cnt * 52) {
        this.textInstBuf = new ArrayBuffer(Math.max(cnt * 52, this.textInstBuf.byteLength * 2));
        this.textInstF32 = new Float32Array(this.textInstBuf);
        this.textInstU32 = new Uint32Array(this.textInstBuf);
      }
      const oF = this.textInstF32, oU = this.textInstU32;
      let drawn = 0;
      const flushText = () => {
        if (drawn <= 0) return;
        gl.useProgram(this.textProg);
        gl.uniform2f(this.tLocRes, pw, ph);
        gl.uniform1f(this.tLocDpr, dpr);
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.atlas.tex);
        gl.uniform1i(this.tLocAtlas, 0);
        gl.bindVertexArray(this.textVao); gl.bindBuffer(gl.ARRAY_BUFFER, this.textVbo);
        gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(this.textInstBuf, 0, drawn * 52), gl.STREAM_DRAW);
        gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, drawn);
        drawn = 0;
      };
      for (let i = start; i < end; i++) {
        const b = i * tStride, y = tf32[b + 1], sz = tf32[b + 2], cy = tf32[b + 6], cw = tf32[b + 7], ch = tf32[b + 8], len = tu32[b + 10];
        if (!len || cw <= 0 || ch <= 0 || y + sz * 1.5 < cy || y > cy + ch) continue;
        const e = this.atlas.get(this.readStr(tu32[b + 9], len), sz, tu32[b + 3], flushText);
        const o = drawn * 13;
        oF[o] = Math.round((tf32[b] - e.pad) * dpr) / dpr;
        oF[o + 1] = Math.round((y - e.pad) * dpr) / dpr;
        oF[o + 2] = e.w; oF[o + 3] = e.h;
        oF[o + 4] = e.u0; oF[o + 5] = e.v0; oF[o + 6] = e.u1; oF[o + 7] = e.v1;
        oU[o + 8] = tu32[b + 4]; oF[o + 9] = tf32[b + 5]; oF[o + 10] = cy; oF[o + 11] = cw; oF[o + 12] = ch;
        drawn++;
      }
      flushText();
    };

    const { sCount, imgDraws } = this.syncSlots(dpr);
    // Layer 1: Base workspace quads + WebGL2 frustum-gated images + selection & find highlights + text; Layer 2: Popover quads + text
    drawQuadRange(0, qSplit);
    this.imgPool.draw(imgDraws, pw, ph, dpr);
    if (this.selection?.hasSelection()) this.selection.draw(gl, this.quadProg, this.quadVao, this.quadVbo, this.qLocRes, this.qLocDpr, pw, ph, dpr);
    if (this.find?.matches.length) this.find.draw(gl, this.quadProg, this.quadVao, this.quadVbo, this.qLocRes, this.qLocDpr, pw, ph, dpr);
    drawTextRange(0, tSplit);
    drawQuadRange(qSplit, qCount);
    drawTextRange(tSplit, tCount);
    gl.bindVertexArray(null);

    const t2 = performance.now();
    this.telemetry = {
      quadCount: qCount, textCount: tCount, slotCount: sCount,
      layoutMs: +(t1 - t0).toFixed(2), renderMs: +(t2 - t1).toFixed(2),
      docHeight: this.ex.lv_doc_content_height(), sched: { ...this.schedStats },
    };
    if (this.onTelemetry) this.onTelemetry(this.telemetry);
    return this.telemetry;
  }

  syncSlots(dpr = 1) {
    const imgDraws = [], visImgs = [];
    if (!this.slotLayer) { this.imgPool.clear(); this._visibleImgRects = visImgs; return { sCount: 0, imgDraws }; }
    const sCount = this.ex.lv_slots_count(), sPtr = this.ex.lv_slots_ptr() >>> 0, sStride = this.ex.lv_slot_stride();
    const seenDom = new Set(), activeTex = new Set();
    if (sCount > 0 && sPtr > 0) {
      const sf32 = new Float32Array(this.memory.buffer, sPtr, sCount * sStride);
      const si32 = new Int32Array(this.memory.buffer, sPtr, sCount * sStride);
      const su32 = new Uint32Array(this.memory.buffer, sPtr, sCount * sStride);
      for (let i = 0; i < sCount; i++) {
        const b = i * sStride, id = si32[b], kind = si32[b + 1];
        const x = sf32[b + 2], y = sf32[b + 3], w = sf32[b + 4], h = sf32[b + 5];
        const cx = sf32[b + 6], cy = sf32[b + 7], cw = sf32[b + 8], ch = sf32[b + 9];
        const uri = this.readStr(su32[b + 10], su32[b + 11]);
        const state = this.ex.lv_stat(1, id); // 0=UNMOUNTED, 1=CONNECTING, 2=ACTIVE
        const offscreen = (y + h <= cy || y >= cy + ch || x + w <= cx || x >= cx + cw);

        // Real images render directly via WebGL2 ImageTexPool — zero DOM <img>, zero Blink MemoryCache leak!
        if (kind === 3) {
          const resolved = resolveImageUri(uri, this.activeIsLight ? 'light' : this.themeName);
          if (isRealImageUrl(resolved)) {
            if (state >= 1) {
              activeTex.add(id);
              this.imgPool.ensure(id, resolved, Math.round(w * dpr), Math.round(h * dpr));
              if (!offscreen) {
                imgDraws.push({ id, x, y, w, h, cx, cy, cw, ch });
                const x1 = Math.max(x, cx), y1 = Math.max(y, cy);
                const x2 = Math.min(x + w, cx + cw), y2 = Math.min(y + h, cy + ch);
                if (x2 > x1 && y2 > y1) visImgs.push({ x: x1, y: y1, w: x2 - x1, h: y2 - y1, url: resolved });
              }
            }
            continue;
          }
        }

        // Frustum-gated .lexw widgets stay unmounted while state === 0 (defer="visible"/"click" far off-screen)
        if (kind === 1 && state === 0) continue;

        seenDom.add(id);
        let el = this.slotEls.get(id);
        if (!el || el.dataset.uri !== uri || Number(el.dataset.kind) !== kind || Number(el.dataset.state) !== state) {
          if (el && (kind === 1 || (kind === 2 && state >= 1 && Number(el.dataset.state) >= 1)) && el.dataset.uri === uri) {
            el.dataset.state = String(state);
          } else {
            if (el) this._releaseSlotEl(id, el);
            el = this.buildSlotCard(id, kind, uri, state, w, h);
            el.dataset.uri = uri; el.dataset.kind = String(kind); el.dataset.state = String(state);
            this.slotLayer.appendChild(el);
            this.slotEls.set(id, el);
          }
        }
        if (kind === 1 && this.lexwSurfaces.has(id)) {
          const surf = this.lexwSurfaces.get(id);
          surf.resize(w, h);
          const mLen = this.ex.lv_stat(10, id);
          if (mLen > 0) surf.setInput(this.readStr(this.ex.lv_stat(11, 0) >>> 0, mLen));
        }
        el.style.visibility = offscreen ? 'hidden' : 'visible';
        if (!offscreen) {
          const sx = Math.round(x * dpr) / dpr, sy = Math.round(y * dpr) / dpr;
          const sw = Math.round(w * dpr) / dpr, sh = Math.round(h * dpr) / dpr;
          const topC = Math.max(0, cy - sy), leftC = Math.max(0, cx - sx);
          const rightC = Math.max(0, (sx + sw) - (cx + cw)), botC = Math.max(0, (sy + sh) - (cy + ch));
          el.style.transform = `translate(${sx}px, ${sy}px)`;
          el.style.width = `${sw}px`; el.style.height = `${sh}px`;
          el.style.clipPath = `inset(${topC.toFixed(1)}px ${rightC.toFixed(1)}px ${botC.toFixed(1)}px ${leftC.toFixed(1)}px round 10px)`;
        }
      }
    }
    this.imgPool.prune(activeTex);
    this._visibleImgRects = visImgs;
    for (const [id, el] of [...this.slotEls]) {
      if (!seenDom.has(id)) this._releaseSlotEl(id, el);
    }
    return { sCount, imgDraws };
  }

  buildSlotCard(id, kind, uri, state, w, h) {
    if (kind === 1 && (uri.endsWith('.lexw') || uri.endsWith('.lexw.wasm') || uri.includes('cap-partition'))) {
      const el = document.createElement('div');
      el.className = 'lv-slot lv-slot-lexw';
      const mLen = this.ex.lv_stat(10, id);
      const meta = mLen > 0 ? this.readStr(this.ex.lv_stat(11, 0) >>> 0, mLen) : '';
      const activeTheme = this.getActiveTheme();
      const customPalette = (activeTheme && !['slate', 'obsidian', 'nordic', 'sepia'].includes(activeTheme.name)) ? activeTheme : null;
      const wSurf = new LexWWidgetSurface(uri, this.themeName, {
        w, h, inputText: meta, palette: customPalette, onWheel: (e) => this._onWheel(e),
      });
      this.lexwSurfaces.set(id, wSurf);
      this.ex.lv_set_slot_state(id, 2);
      el.appendChild(wSurf.canvas);
      return el;
    }
    if (kind === 2) {
      const mLen = this.ex.lv_stat(10, id);
      const meta = mLen > 0 ? this.readStr(this.ex.lv_stat(11, 0) >>> 0, mLen) : '';
      return buildMediaSlotEl(id, uri, state, (sid) => {
        this.ex.lv_set_slot_state(sid, 2);
        this.schedStats.opens++;
        this.render();
      }, meta, (e) => this._onWheel(e));
    }
    if (kind === 3) return buildImageSlotEl(uri, w, h, this.themeName, (e) => this._onWheel(e));
    const el = document.createElement('div');
    el.className = 'lv-slot lv-slot-embed';
    return el;
  }
}
