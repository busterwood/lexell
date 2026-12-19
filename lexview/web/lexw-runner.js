/* Zero-Network .lexw Compute Widget Sandbox Runner (Red Line #5)
 * Instantiates .lexw WASM modules with ONLY env.wasm_trap and env.host_measure_text —
 * zero network, DOM, cookie, or sibling-memory authority! */

const THEMES_ABGR = {
  slate:    [0xff1c140f, 0xff261b14, 0xff644b3a, 0xfff7ede6, 0xffbea89a, 0xfff6823b, 0xff5ec522, 0xff0b9ef5, 0xff4444ef],
  obsidian: [0xff141010, 0xff1e1818, 0xff4e3f3f, 0xfffafafa, 0xffaaa1a1, 0xfff88c81, 0xff81b910, 0xff0b9ef5, 0xff5e3ff4],
  nordic:   [0xffffffff, 0xfff9f5f1, 0xffe1d5cb, 0xff2a170f, 0xff695547, 0xffeb6325, 0xff4aa316, 0xff0977d9, 0xff2626dc],
  sepia:    [0xffecf6fb, 0xffd1e5ef, 0xff93b4c8, 0xff1b242c, 0xff3e4f5c, 0xff1e4d9a, 0xff3d8015, 0xff0b73b4, 0xff1c1cb9],
};

function abgrToCss(u) {
  const r = u & 255;
  const g = (u >>> 8) & 255;
  const b = (u >>> 16) & 255;
  const a = ((u >>> 24) & 255) / 255;
  return `rgba(${r},${g},${b},${a.toFixed(3)})`;
}

function widgetFont(sz, st) {
  const wt = (st & 1) ? '700 ' : ((st & 16) ? '600 ' : '400 ');
  const fam = (st & 4) ? 'ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace' : 'Inter, system-ui, sans-serif';
  return `${wt}${sz}px ${fam}`;
}

let cachedModulePromise = null;

export class LexWWidgetSurface {
  constructor(wasmUrl, themeName = 'slate') {
    this.wasmUrl = wasmUrl;
    this.themeName = themeName;
    this.canvas = document.createElement('canvas');
    this.canvas.className = 'lv-lexw-canvas';
    this.canvas.style.cssText = 'display:block;width:100%;height:100%;cursor:pointer;border-radius:10px;';
    this.ctx = this.canvas.getContext('2d');
    this.decoder = new TextDecoder('utf-8');
    this.ex = null;
    this.memory = null;
    this.w = 660;
    this.h = 206;
    this.ready = this.boot();

    let wTouch = null;
    this.canvas.addEventListener('pointerdown', (e) => {
      if (!this.ex) return;
      if (e.pointerType === 'touch') {
        wTouch = { id: e.pointerId, x: e.clientX, y: e.clientY, moved: 0 };
        return;
      }
      e.stopPropagation();
      const rect = this.canvas.getBoundingClientRect();
      const x = Math.round(e.clientX - rect.left);
      const y = Math.round(e.clientY - rect.top);
      if (this.ex.lexw_pointer_down(x, y)) this.render();
    });
    this.canvas.addEventListener('pointermove', (e) => {
      if (!wTouch || wTouch.id !== e.pointerId) return;
      wTouch.moved += Math.abs(e.clientX - wTouch.x) + Math.abs(e.clientY - wTouch.y);
      wTouch.x = e.clientX; wTouch.y = e.clientY;
    });
    this.canvas.addEventListener('pointerup', (e) => {
      if (!this.ex || !wTouch || wTouch.id !== e.pointerId) return;
      const moved = wTouch.moved;
      wTouch = null;
      if (moved > 8) return; // Dragged to scroll page — do not accidentally tap widget button!
      e.stopPropagation();
      const rect = this.canvas.getBoundingClientRect();
      const x = Math.round(e.clientX - rect.left);
      const y = Math.round(e.clientY - rect.top);
      if (this.ex.lexw_pointer_down(x, y)) this.render();
    });
  }

  async boot() {
    if (!cachedModulePromise) {
      cachedModulePromise = fetch(this.wasmUrl)
        .then((r) => r.arrayBuffer())
        .then((buf) => {
          this.wasmBytesLen = buf.byteLength;
          return WebAssembly.compile(buf);
        });
    }
    const mod = await cachedModulePromise;
    // Strict Red Line #5 Sandbox: ZERO network/DOM/cookie/sibling imports!
    const imports = {
      env: {
        wasm_trap: (ptr, len) => {
          const msg = this.memory ? this.readStr(ptr, len) : `trap@${ptr}`;
          throw new Error(`.lexw sandbox trap: ${msg}`);
        },
        host_measure_text: (ptr, len, sizePx, styleFlags) => {
          if (!this.memory || len <= 0) return 0;
          this.ctx.font = widgetFont(sizePx, styleFlags);
          return Math.max(1, Math.round(this.ctx.measureText(this.readStr(ptr, len)).width * 16));
        },
      },
    };
    const inst = await WebAssembly.instantiate(mod, imports);
    this.ex = inst.exports;
    this.memory = this.ex.memory;
    this.ex.lexw_init(Math.round(this.w), Math.round(this.h));
    this.setTheme(this.themeName);
    this.render();
  }

  readStr(ptr, len) {
    return this.decoder.decode(new Uint8Array(this.memory.buffer, ptr >>> 0, len >>> 0));
  }

  setTheme(name) {
    this.themeName = name;
    if (!this.ex) return;
    const t = THEMES_ABGR[name] || THEMES_ABGR.slate;
    this.ex.lexw_set_theme(t[0] | 0, t[1] | 0, t[2] | 0, t[3] | 0, t[4] | 0, t[5] | 0, t[6] | 0, t[7] | 0, t[8] | 0);
    this.render();
  }

  setPalette(p) {
    if (!p || !this.ex) return;
    const hx = (s, fb) => {
      if (!s || s[0] !== '#' || s.length < 7) return fb;
      const r = parseInt(s.slice(1, 3), 16), g = parseInt(s.slice(3, 5), 16), b = parseInt(s.slice(5, 7), 16);
      return ((255 << 24) | (b << 16) | (g << 8) | r) | 0;
    };
    this.ex.lexw_set_theme(
      hx(p.bg, 0xff1c140f), hx(p.surface, 0xff261b14), hx(p.border, 0xff644b3a),
      hx(p.text, 0xfff7ede6), hx(p.textMuted, 0xffbea89a), hx(p.accent, 0xfff6823b),
      hx(p.success, 0xff5ec522), 0xff0b9ef5, hx(p.danger, 0xff4444ef)
    );
    this.render();
  }

  resize(w, h) {
    if (Math.abs(w - this.w) < 0.5 && Math.abs(h - this.h) < 0.5) return;
    this.w = w;
    this.h = h;
    if (this.ex) {
      this.ex.lexw_init(Math.max(1, Math.round(w)), Math.max(1, Math.round(h)));
      this.render();
    }
  }

  clickAt(x, y) {
    if (!this.ex) return 0;
    const changed = this.ex.lexw_pointer_down(Math.round(x), Math.round(y));
    if (changed) this.render();
    return changed;
  }

  destroy() {
    this.ex = null;
    this.memory = null;
    this.canvas.width = 0;
    this.canvas.height = 0;
  }

  render() {
    if (!this.ex) return;
    const dpr = window.devicePixelRatio || 1;
    const pw = Math.max(1, Math.round(this.w * dpr));
    const ph = Math.max(1, Math.round(this.h * dpr));
    if (this.canvas.width !== pw || this.canvas.height !== ph) {
      this.canvas.width = pw;
      this.canvas.height = ph;
    }

    this.ex.lexw_render();
    const ctx = this.ctx;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, this.w, this.h);

    const qCount = this.ex.lexw_quads_count();
    const qPtr = this.ex.lexw_quads_ptr() >>> 0;
    const qStride = this.ex.lexw_quad_stride();
    if (qCount > 0 && qPtr > 0) {
      const f32 = new Float32Array(this.memory.buffer, qPtr, qCount * qStride);
      const u32 = new Uint32Array(this.memory.buffer, qPtr, qCount * qStride);
      for (let i = 0; i < qCount; i++) {
        const b = i * qStride;
        const x = f32[b + 0], y = f32[b + 1], w = f32[b + 2], h = f32[b + 3];
        const bg = u32[b + 4], brd = u32[b + 5];
        const rad = Math.min(f32[b + 6], w * 0.5, h * 0.5);
        const bw = f32[b + 7];
        ctx.beginPath();
        ctx.roundRect(x, y, w, h, rad);
        if (bg !== 0) { ctx.fillStyle = abgrToCss(bg); ctx.fill(); }
        if (bw > 0 && brd !== 0) { ctx.strokeStyle = abgrToCss(brd); ctx.lineWidth = bw; ctx.stroke(); }
      }
    }

    const tCount = this.ex.lexw_texts_count();
    const tPtr = this.ex.lexw_texts_ptr() >>> 0;
    const tStride = this.ex.lexw_text_stride();
    if (tCount > 0 && tPtr > 0) {
      const f32 = new Float32Array(this.memory.buffer, tPtr, tCount * tStride);
      const u32 = new Uint32Array(this.memory.buffer, tPtr, tCount * tStride);
      ctx.textBaseline = 'top';
      ctx.textAlign = 'left';
      for (let i = 0; i < tCount; i++) {
        const b = i * tStride;
        ctx.font = widgetFont(f32[b + 2], u32[b + 3]);
        ctx.fillStyle = abgrToCss(u32[b + 4]);
        ctx.fillText(this.readStr(u32[b + 5], u32[b + 6]), Math.round(f32[b + 0] * dpr) / dpr, Math.round(f32[b + 1] * dpr) / dpr);
      }
    }
  }
}

function esc(s) { return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }

export function buildMediaSlotEl(id, uri, state, onActivate, meta = '', onWheel = null) {
  const el = document.createElement('div');
  el.className = 'lv-slot lv-slot-video';
  const barIdx = meta.indexOf('|');
  const title = (barIdx >= 0 ? meta.slice(0, barIdx) : meta)
    || (uri.includes('cap-demo') ? 'CAP Theorem — Partition Tolerance & LexView defer=click' : (uri.split('/').pop() || 'Video Stream'));
  const poster = barIdx >= 0 ? meta.slice(barIdx + 1) : '';
  const active = state >= 1;
  if (active) {
    el.style.cssText = 'padding:0;background:#000;border-color:#2b3c56;';
    const vid = document.createElement('video');
    vid.src = uri;
    vid.controls = true;
    vid.autoplay = true;
    vid.playsInline = true;
    if (poster) vid.poster = poster;
    vid.style.cssText = 'display:block;width:100%;height:100%;object-fit:contain;background:#000;border-radius:9px;';
    el.appendChild(vid);
    el.addEventListener('pointerdown', (e) => e.stopPropagation());
    if (onWheel) {
      el.addEventListener('wheel', (e) => {
        if (document.fullscreenElement) return;
        e.preventDefault();
        onWheel(e);
      }, { passive: false });
    }
    return el;
  }
  el.style.cursor = 'pointer';
  const posterHtml = poster
    ? `<img src="${esc(poster)}" alt="" draggable="false" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover;opacity:0.42;pointer-events:none;border-radius:9px;" />
       <div style="position:absolute;inset:0;background:linear-gradient(180deg,rgba(11,18,32,0.62) 0%,rgba(11,18,32,0.45) 50%,rgba(11,18,32,0.78) 100%);pointer-events:none;"></div>`
    : '';
  el.innerHTML = `${posterHtml}
     <div class="lv-slot-top" style="position:relative;z-index:1;"><span class="lv-pill">DEFER="CLICK" · 0 VIDEO BYTES</span><span class="lv-uri">${esc(uri)}</span></div>
     <div class="lv-video-center" style="position:relative;z-index:1;"><div class="lv-play-btn">▶</div><div class="lv-video-title">${esc(title)}</div><div class="lv-video-sub">Click poster frame to mount real &lt;video&gt; stream (Zero-CLS 16:9)</div></div>
     <div class="lv-video-bar" style="position:relative;z-index:1;"><span>00:00</span><div class="lv-scrub"><div class="lv-scrub-fill" style="width:0%"></div></div><span>MP4 · H.264</span></div>`;
  el.addEventListener('pointerdown', (e) => {
    if (e.button !== 0) return;
    e.stopPropagation();
    onActivate(id);
  });
  if (onWheel) {
    el.addEventListener('wheel', (e) => { e.preventDefault(); onWheel(e); }, { passive: false });
  }
  return el;
}

const _loadedFonts = new Set();

export function parseThemeLine(raw) {
  if (!raw) return null;
  const p = raw.split('|');
  if (p.length < 14) return null;
  return {
    name: p[0], label: p[1], scheme: p[2], isLight: p[2] === 'light',
    bg: p[3], surface: p[4], surfaceRaised: p[5], border: p[6],
    text: p[7], textMuted: p[8], accent: p[9], accentText: p[10],
    codeBg: p[11], danger: p[12], success: p[13],
  };
}

export function loadDeclaredFonts(fonts, onLoaded) {
  if (typeof FontFace === 'undefined' || !fonts?.length) return;
  let pending = 0, loadedAny = false;
  const done = () => { if (--pending === 0 && loadedAny && onLoaded) onLoaded(); };
  for (const f of fonts) {
    if (!f.src || !f.name) continue;
    const key = `${f.name}|${f.weight}|${f.style}|${f.src}`;
    if (_loadedFonts.has(key)) continue;
    _loadedFonts.add(key);
    pending++;
    (async () => {
      try {
        const resp = await fetch(f.src, { credentials: 'omit' });
        if (!resp.ok) return;
        const buf = await resp.arrayBuffer();
        if (f.integrity && f.integrity.startsWith('sha256-') && typeof crypto !== 'undefined' && crypto.subtle) {
          const dig = await crypto.subtle.digest('SHA-256', buf);
          const hex = Array.from(new Uint8Array(dig)).map((b) => b.toString(16).padStart(2, '0')).join('');
          const b64 = btoa(String.fromCharCode(...new Uint8Array(dig)));
          const want = f.integrity.slice(7);
          if (want !== hex && want !== b64) return;
        }
        const face = new FontFace(f.name, buf, { weight: String(f.weight || 400), style: f.style || 'normal' });
        await face.load();
        document.fonts.add(face);
        loadedAny = true;
      } catch {
        // Fallback system font remains active cleanly
      } finally {
        done();
      }
    })();
  }
}

export function resolveImageUri(uri, themeName = 'slate') {
  const bar = uri.indexOf('|');
  if (bar < 0) return uri;
  const darkUrl = uri.slice(0, bar);
  const lightUrl = uri.slice(bar + 1);
  const isLight = themeName === 'nordic' || themeName === 'sepia' || themeName === 'light';
  return (isLight ? lightUrl : darkUrl) || darkUrl || lightUrl;
}

export function isRealImageUrl(url) {
  const clean = url.split('?')[0].toLowerCase();
  return clean.startsWith('./media/') || clean.startsWith('media/')
    || clean.endsWith('.png') || clean.endsWith('.svg')
    || clean.endsWith('.jpg') || clean.endsWith('.jpeg') || clean.endsWith('.webp');
}

const IMG_VERT = `#version 300 es
precision highp float;
uniform vec2 u_res; uniform float u_dpr; uniform vec4 u_rect;
out vec2 v_uv, v_local;
const vec2 C[6] = vec2[6](vec2(0,0),vec2(1,0),vec2(0,1),vec2(1,0),vec2(1,1),vec2(0,1));
void main() {
  vec2 c = C[gl_VertexID];
  v_uv = c; v_local = c * u_rect.zw;
  vec2 px = (u_rect.xy + v_local) * u_dpr;
  gl_Position = vec4(px.x / u_res.x * 2.0 - 1.0, 1.0 - px.y / u_res.y * 2.0, 0.0, 1.0);
}`;

const IMG_FRAG = `#version 300 es
precision highp float;
in vec2 v_uv, v_local; out vec4 out_col;
uniform sampler2D u_tex; uniform vec2 u_res; uniform float u_dpr;
uniform vec2 u_size; uniform float u_rad; uniform vec4 u_clip;
float sdBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main() {
  vec2 fp = vec2(gl_FragCoord.x, u_res.y - gl_FragCoord.y) / u_dpr;
  vec2 cd = min(fp - u_clip.xy, u_clip.xy + u_clip.zw - fp) * u_dpr;
  float clipCov = clamp(min(cd.x, cd.y) + 0.5, 0.0, 1.0);
  if (clipCov <= 0.0) discard;
  vec2 hs = u_size * 0.5;
  float r = clamp(u_rad, 0.0, min(hs.x, hs.y));
  float aa = max(0.75 / u_dpr, 0.25);
  float oA = clamp(0.5 - sdBox(v_local - hs, hs, r) / aa, 0.0, 1.0);
  if (oA <= 0.0) discard;
  vec4 tex = texture(u_tex, v_uv);
  float m = oA * clipCov;
  out_col = vec4(tex.rgb * m, tex.a * m);
}`;

export class ImageTexPool {
  constructor(gl, onReady) {
    this.gl = gl;
    this.onReady = onReady;
    this.entries = new Map();
    this.svgCanvas = document.createElement('canvas');
    this.svgCtx = this.svgCanvas.getContext('2d');
    const mk = (t, s) => {
      const sh = gl.createShader(t); gl.shaderSource(sh, s); gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh));
      return sh;
    };
    const p = gl.createProgram();
    gl.attachShader(p, mk(gl.VERTEX_SHADER, IMG_VERT));
    gl.attachShader(p, mk(gl.FRAGMENT_SHADER, IMG_FRAG));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    this.prog = p;
    this.vao = gl.createVertexArray();
    this.locRes = gl.getUniformLocation(p, 'u_res');
    this.locDpr = gl.getUniformLocation(p, 'u_dpr');
    this.locRect = gl.getUniformLocation(p, 'u_rect');
    this.locSize = gl.getUniformLocation(p, 'u_size');
    this.locRad = gl.getUniformLocation(p, 'u_rad');
    this.locClip = gl.getUniformLocation(p, 'u_clip');
    this.locTex = gl.getUniformLocation(p, 'u_tex');
  }

  ensure(slotId, url, reqW, reqH) {
    const cur = this.entries.get(slotId);
    if (cur) {
      if (cur.url === url) return cur;
      this.release(slotId);
    }
    const entry = { url, tex: null, natW: 0, natH: 0, dead: false, ctrl: new AbortController() };
    this.entries.set(slotId, entry);
    this._load(slotId, entry, reqW, reqH);
    return entry;
  }

  async _load(slotId, entry, reqW, reqH) {
    const clean = entry.url.split('?')[0].toLowerCase();
    const maxW = Math.min(2048, Math.max(2, Math.round(reqW)));
    const maxH = Math.min(2048, Math.max(2, Math.round(reqH)));
    try {
      const resp = await fetch(entry.url, { signal: entry.ctrl.signal });
      if (!resp.ok || entry.dead) return;
      const blob = await resp.blob();
      if (entry.dead) return;
      const gl = this.gl;
      let tex = null, natW = maxW, natH = maxH;
      if (clean.endsWith('.svg')) {
        const bu = URL.createObjectURL(blob);
        try {
          const im = await new Promise((resolve, reject) => {
            const img = new Image();
            img.onload = () => resolve(img);
            img.onerror = reject;
            img.src = bu;
          });
          if (entry.dead) { im.src = ''; return; }
          const nw = im.naturalWidth || maxW, nh = im.naturalHeight || maxH;
          const sc = Math.min(maxW / Math.max(1, nw), maxH / Math.max(1, nh), 2);
          const cw = Math.max(2, Math.min(2048, Math.round(nw * sc)));
          const ch = Math.max(2, Math.min(2048, Math.round(nh * sc)));
          this.svgCanvas.width = cw; this.svgCanvas.height = ch;
          this.svgCtx.clearRect(0, 0, cw, ch);
          this.svgCtx.drawImage(im, 0, 0, cw, ch);
          im.src = '';
          tex = this._uploadTex(this.svgCanvas);
          natW = cw; natH = ch;
          this.svgCanvas.width = 1; this.svgCanvas.height = 1;
        } finally {
          URL.revokeObjectURL(bu);
        }
      } else {
        const bm = await createImageBitmap(blob, { resizeWidth: maxW, resizeQuality: 'high' });
        if (entry.dead) { bm.close(); return; }
        tex = this._uploadTex(bm);
        natW = bm.width; natH = bm.height;
        bm.close();
      }
      if (entry.dead) { if (tex) gl.deleteTexture(tex); return; }
      entry.tex = tex; entry.natW = natW; entry.natH = natH;
      if (this.onReady) this.onReady(slotId);
    } catch {
      // Aborted by frustum cancel / doc switch or offline asset
    }
  }

  _uploadTex(src) {
    const gl = this.gl;
    const tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    return tex;
  }

  release(slotId) {
    const e = this.entries.get(slotId);
    if (!e) return;
    e.dead = true;
    try { e.ctrl.abort(); } catch {}
    if (e.tex) { this.gl.deleteTexture(e.tex); e.tex = null; }
    this.entries.delete(slotId);
  }

  prune(activeIds) {
    for (const id of [...this.entries.keys()]) {
      if (!activeIds.has(id)) this.release(id);
    }
  }

  clear() {
    for (const id of [...this.entries.keys()]) this.release(id);
  }

  draw(items, pw, ph, dpr) {
    if (!items.length) return;
    const gl = this.gl;
    gl.useProgram(this.prog);
    gl.uniform2f(this.locRes, pw, ph);
    gl.uniform1f(this.locDpr, dpr);
    gl.uniform1i(this.locTex, 0);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindVertexArray(this.vao);
    for (let i = 0; i < items.length; i++) {
      const it = items[i];
      const e = this.entries.get(it.id);
      if (!e || !e.tex) continue;
      // Preserve exact object-fit: contain aspect inside (x, y, w, h)
      let dx = it.x, dy = it.y, dw = it.w, dh = it.h;
      if (e.natW > 0 && e.natH > 0) {
        const sc = Math.min(it.w / e.natW, it.h / e.natH);
        dw = e.natW * sc; dh = e.natH * sc;
        dx = it.x + (it.w - dw) * 0.5;
        dy = it.y + (it.h - dh) * 0.5;
      }
      gl.bindTexture(gl.TEXTURE_2D, e.tex);
      gl.uniform4f(this.locRect, dx, dy, dw, dh);
      gl.uniform2f(this.locSize, dw, dh);
      gl.uniform1f(this.locRad, 8.0);
      gl.uniform4f(this.locClip, it.cx, it.cy, it.cw, it.ch);
      gl.drawArrays(gl.TRIANGLES, 0, 6);
    }
    gl.bindVertexArray(null);
  }
}

export function buildImageSlotEl(uri, w, h, themeName = 'slate', onWheel = null) {
  const resolved = resolveImageUri(uri, themeName);
  if (isRealImageUrl(resolved)) {
    const isDesktop = !(typeof window !== 'undefined' && window.matchMedia
      && window.matchMedia('(pointer: coarse)').matches && !window.matchMedia('(pointer: fine)').matches);
    const el = document.createElement('div');
    el.className = 'lv-slot lv-slot-real-img';
    el.dataset.realImg = '1';
    el.style.cssText = `pointer-events:${isDesktop ? 'auto' : 'none'};padding:0;border:none;background:transparent;`;
    const img = document.createElement('img');
    img.src = resolved;
    img.alt = '';
    img.draggable = false;
    img.style.cssText = `display:block;width:100%;height:100%;object-fit:contain;border-radius:8px;pointer-events:${isDesktop ? 'auto' : 'none'};user-select:none;`;
    el.appendChild(img);
    if (isDesktop && onWheel) {
      el.addEventListener('wheel', (e) => { e.preventDefault(); onWheel(e); }, { passive: false });
    }
    return el;
  }
  const el = document.createElement('div');
  el.className = 'lv-slot lv-slot-img';
  const reqW = Math.ceil(w * (window.devicePixelRatio || 1));
  el.innerHTML = `<div class="lv-slot-top"><span class="lv-pill lv-pill-ok">ZERO-CLS IMAGE · 16:9</span><span class="lv-uri">${esc(uri)}</span></div>
    <div class="lv-img-center"><strong>${Math.round(w)}×${Math.round(h)} CSS px</strong><span>Frustum pre-fetch target: req_w=${reqW} px (aspect locked in Pass 3A)</span></div>`;
  return el;
}

export function createNativeLink(slotLayer, host) {
  let cx = 0, cy = 0;
  const a = document.createElement('a');
  a.id = 'lv-native-link';
  a.style.cssText = 'display:none;position:absolute;top:0;left:0;pointer-events:auto;background:transparent;z-index:15;cursor:pointer;text-decoration:none;';
  slotLayer.appendChild(a);
  a.addEventListener('pointermove', (e) => host._onPointerMove(e));
  a.addEventListener('pointerleave', (e) => {
    if (!host.ex || e.relatedTarget === host.canvas) return;
    const ret = host.ex.lv_pointer_move(-1, -1);
    a.style.display = 'none';
    if (ret & 16) host.scheduleRender();
  });
  a.addEventListener('wheel', (e) => host._onWheel(e), { passive: false });
  a.addEventListener('click', (e) => {
    if (e.ctrlKey || e.metaKey || e.shiftKey || e.altKey || e.button !== 0) return;
    e.preventDefault();
    a.style.display = 'none';
    const [x, y] = (e.clientX || e.clientY) ? host._pt(e) : [cx, cy];
    host._onPointerDown(x, y);
  });
  return {
    el: a,
    hide() { a.style.display = 'none'; },
    showUrl(x, y, w, h, href, isImg = false) {
      if (!href || w <= 0 || h <= 0) { a.style.display = 'none'; return; }
      cx = Math.round(x + w * 0.5); cy = Math.round(y + h * 0.5);
      a.style.left = `${x}px`; a.style.top = `${y}px`;
      a.style.width = `${w}px`; a.style.height = `${h}px`;
      a.style.cursor = isImg ? 'default' : 'pointer';
      a.style.display = 'block';
      if (a.getAttribute('href') !== href) a.href = href;
      if (isImg || /^https?:\/\//i.test(href)) { a.target = '_blank'; a.rel = 'noopener noreferrer'; }
      else { a.removeAttribute('target'); a.removeAttribute('rel'); }
    },
    sync(px = -1, py = -1) {
      if (!host.ex || !host.ex.lv_hover_info) return;
      const ptr = host.ex.lv_hover_info() >>> 0;
      if (ptr) {
        const i32 = new Int32Array(host.memory.buffer, ptr, 7);
        const f32 = new Float32Array(host.memory.buffer, ptr, 7);
        const u32 = new Uint32Array(host.memory.buffer, ptr, 7);
        if (i32[0] && f32[3] > 0 && f32[4] > 0 && u32[6]) {
          const href = host.resolveHref(host.readStr(u32[5], u32[6]));
          if (href) { this.showUrl(f32[1], f32[2], f32[3], f32[4], href, false); return; }
        }
      }
      if (px >= 0 && py >= 0 && host._visibleImgRects) {
        for (const r of host._visibleImgRects) {
          if (px >= r.x && px <= r.x + r.w && py >= r.y && py <= r.y + r.h) {
            this.showUrl(r.x, r.y, r.w, r.h, r.url, true);
            return;
          }
        }
      }
      a.style.display = 'none';
    },
  };
}

export class FindController {
  constructor(container, host, fontSpecFn) {
    this.host = host;
    this.fontSpec = fontSpecFn;
    this.query = '';
    this.matches = [];
    this.idx = 0;
    this.quadBuf = new ArrayBuffer(52 * 64);

    const el = document.createElement('div');
    el.id = 'lv-find-bar';
    el.style.cssText = 'display:none;position:absolute;top:10px;right:14px;z-index:30;align-items:center;gap:4px;padding:5px 8px;border-radius:8px;background:var(--panel-bg,#0f1520);border:1px solid var(--bar-border,#334561);box-shadow:0 8px 24px rgba(0,0,0,0.42);color:var(--bar-text,#e2e8f0);font-size:12px;pointer-events:auto;';
    const inp = document.createElement('input');
    inp.id = 'lv-find-input';
    inp.type = 'text';
    inp.placeholder = 'Find in page…';
    inp.autocomplete = 'off';
    inp.spellcheck = false;
    inp.style.cssText = 'width:170px;background:var(--code-bg,#0a0f18);color:var(--bar-text,#e2e8f0);border:1px solid var(--bar-border,#334561);border-radius:5px;padding:3px 7px;font-size:12px;outline:none;';
    const cnt = document.createElement('span');
    cnt.id = 'lv-find-count';
    cnt.textContent = '0 / 0';
    cnt.style.cssText = 'min-width:46px;text-align:center;font-family:ui-monospace,monospace;font-size:11px;color:var(--bar-muted,#94a3b8);font-variant-numeric:tabular-nums;';
    const mkBtn = (id, label, title, fn) => {
      const b = document.createElement('button');
      b.id = id; b.type = 'button'; b.textContent = label; b.title = title;
      b.style.cssText = 'border:1px solid var(--bar-border,#334561);background:var(--btn-bg,#162030);color:var(--bar-text,#e2e8f0);border-radius:4px;padding:2px 6px;font-size:11px;cursor:pointer;line-height:1.2;';
      b.addEventListener('click', fn);
      return b;
    };
    el.append(
      inp, cnt,
      mkBtn('lv-find-prev', '▲', 'Previous match (Shift+Enter)', () => this.step(-1)),
      mkBtn('lv-find-next', '▼', 'Next match (Enter)', () => this.step(1)),
      mkBtn('lv-find-close', '✕', 'Close (Esc)', () => this.close()),
    );
    el.addEventListener('pointerdown', (e) => e.stopPropagation());
    el.addEventListener('wheel', (e) => e.stopPropagation(), { passive: true });
    inp.addEventListener('input', () => this.setQuery(inp.value, true));
    inp.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { e.preventDefault(); this.step(e.shiftKey ? -1 : 1); }
      else if (e.key === 'Escape') { e.preventDefault(); this.close(); }
    });
    container.appendChild(el);
    this.el = el; this.input = inp; this.countEl = cnt;
  }

  isOpen() { return this.el.style.display !== 'none'; }
  open() {
    this.el.style.display = 'flex';
    this.input.focus();
    this.input.select();
    if (this.input.value) this.setQuery(this.input.value, false);
  }
  close() {
    this.el.style.display = 'none';
    this.input.blur();
    this.query = '';
    this.matches = [];
    this.idx = 0;
    this.countEl.textContent = '0 / 0';
    this.host.scheduleRender();
  }
  setQuery(q, jump) {
    this.query = (q || '').trim().toLowerCase();
    this.idx = 0;
    this.collect();
    if (jump && this.matches.length > 0) this.scrollTo(0);
    this.host.scheduleRender();
  }
  step(dir) {
    if (!this.matches.length) return;
    this.idx = (this.idx + dir + this.matches.length) % this.matches.length;
    this.countEl.textContent = `${this.idx + 1} / ${this.matches.length}`;
    this.scrollTo(this.idx);
    this.host.scheduleRender();
  }
  scrollTo(i) {
    const m = this.matches[i], h = this.host;
    if (!m || !h.ex) return;
    if (m.y >= m.cy + 14 && m.y + m.h <= m.cy + m.ch - 14) return;
    const delta = Math.round(m.y - (m.cy + Math.min(180, m.ch * 0.28)));
    if (Math.abs(delta) <= 2) return;
    const curDoc = Math.max(
      h.withWasmStr('doc:reader', (p, n) => h.ex.lv_get_pane_scroll(p, n)),
      h.withWasmStr('doc:root', (p, n) => h.ex.lv_get_pane_scroll(p, n)),
    );
    if (curDoc >= 0) h.ex.lv_set_doc_scroll(curDoc);
    if (h.ex.lv_wheel(Math.round(m.cx + 12), Math.round(m.cy + 12), 0, delta)) h._ensureTickLoop();
  }
  collect() {
    const out = [], q = this.query, h = this.host;
    if (q && h.ex) {
      const tCount = h.ex.lv_texts_count(), tPtr = h.ex.lv_texts_ptr() >>> 0, tStride = h.ex.lv_text_stride();
      if (tCount > 0 && tPtr > 0) {
        const tf32 = new Float32Array(h.memory.buffer, tPtr, tCount * tStride);
        const tu32 = new Uint32Array(h.memory.buffer, tPtr, tCount * tStride);
        const qLen = q.length;
        for (let i = 0; i < tCount; i++) {
          const b = i * tStride, len = tu32[b + 10], cw = tf32[b + 7], ch = tf32[b + 8];
          if (!len || cw <= 0 || ch <= 0) continue;
          const txt = h.readStr(tu32[b + 9], len);
          const low = txt.toLowerCase();
          let pos = low.indexOf(q);
          if (pos < 0) continue;
          const sz = tf32[b + 2], st = tu32[b + 3];
          while (pos >= 0) {
            const x0 = tf32[b] + (pos > 0 ? h._measureStrWidth(txt.slice(0, pos), sz, st) : 0);
            const w0 = Math.max(4, h._measureStrWidth(txt.slice(pos, pos + qLen), sz, st));
            out.push({ x: x0 - 1, y: tf32[b + 1] - 1, w: w0 + 2, h: sz * 1.32, cx: tf32[b + 5], cy: tf32[b + 6], cw, ch });
            pos = low.indexOf(q, pos + qLen);
          }
        }
      }
    }
    this.matches = out;
    if (this.idx >= out.length) this.idx = 0;
    this.countEl.textContent = out.length > 0 ? `${this.idx + 1} / ${out.length}` : '0 / 0';
  }
  draw(gl, prog, vao, vbo, locRes, locDpr, pw, ph, dpr) {
    const ms = this.matches;
    if (!ms.length) return;
    if (this.quadBuf.byteLength < ms.length * 52) this.quadBuf = new ArrayBuffer(ms.length * 52);
    const f32 = new Float32Array(this.quadBuf), u32 = new Uint32Array(this.quadBuf);
    let n = 0;
    for (let i = 0; i < ms.length; i++) {
      const m = ms[i];
      if (m.y + m.h < m.cy || m.y > m.cy + m.ch) continue;
      const o = n * 13, active = i === this.idx;
      f32[o] = m.x; f32[o + 1] = m.y; f32[o + 2] = m.w; f32[o + 3] = m.h;
      u32[o + 4] = active ? 0x8c1673f9 : 0x570bb4f5;
      u32[o + 5] = active ? 0xf224bffb : 0x8c0bb4f5;
      f32[o + 6] = 3; f32[o + 7] = active ? 1.5 : 0.75;
      f32[o + 8] = m.cx; f32[o + 9] = m.cy; f32[o + 10] = m.cw; f32[o + 11] = m.ch;
      u32[o + 12] = 0;
      n++;
    }
    if (!n) return;
    gl.useProgram(prog);
    gl.uniform2f(locRes, pw, ph);
    gl.uniform1f(locDpr, dpr);
    gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(this.quadBuf, 0, n * 52), gl.STREAM_DRAW);
    gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, n);
  }
}

