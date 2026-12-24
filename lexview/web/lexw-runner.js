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

const cachedModulePromises = new Map();

export function resolveLexWUrl(uri) {
  if (!uri) return '';
  if (uri.includes('cap-partition')) return './widgets/cap-partition.lexw.wasm';
  if (uri.endsWith('.lexw.wasm')) return uri;
  if (uri.endsWith('.lexw')) return `${uri}.wasm`;
  return uri;
}

function drawArrowHead(ctx, x0, y0, x1, y1, size, color) {
  const ang = Math.atan2(y1 - y0, x1 - x0);
  ctx.save();
  ctx.fillStyle = color;
  ctx.beginPath();
  ctx.moveTo(x1, y1);
  ctx.lineTo(x1 - size * Math.cos(ang - 0.42), y1 - size * Math.sin(ang - 0.42));
  ctx.lineTo(x1 - size * Math.cos(ang + 0.42), y1 - size * Math.sin(ang + 0.42));
  ctx.closePath();
  ctx.fill();
  ctx.restore();
}

function drawVecCmd(ctx, kind, x0, y0, x1, y1, x2, y2, strokeCol, fillCol, param, f32Param) {
  ctx.save();
  if (kind === 1) { // LINE: (x0,y0)->(x1,y1), x2=sw, y2=dash, param=arrowFlags
    const col = abgrToCss(strokeCol);
    ctx.strokeStyle = col;
    ctx.lineWidth = Math.max(1, x2 || 1.5);
    ctx.lineCap = 'round';
    if (y2 > 0.5) ctx.setLineDash([y2, Math.max(2, y2 * 0.7)]);
    ctx.beginPath();
    ctx.moveTo(x0, y0);
    ctx.lineTo(x1, y1);
    ctx.stroke();
    ctx.setLineDash([]);
    const aSz = Math.max(6.5, (x2 || 1.5) * 4.6);
    if (param & 1) drawArrowHead(ctx, x0, y0, x1, y1, aSz, col);
    if (param & 2) drawArrowHead(ctx, x1, y1, x0, y0, aSz, col);
  } else if (kind === 2) { // QUAD_CURVE: (x0,y0)->ctrl(x1,y1)->(x2,y2), fillCol=flags|(dash<<8), f32Param=sw
    const col = abgrToCss(strokeCol);
    const dash = (fillCol >>> 8) & 255;
    const sw = Math.max(1, f32Param || 1.5);
    ctx.strokeStyle = col;
    ctx.lineWidth = sw;
    ctx.lineCap = 'round';
    if (dash > 0) ctx.setLineDash([dash, Math.max(2, dash * 0.7)]);
    ctx.beginPath();
    ctx.moveTo(x0, y0);
    ctx.quadraticCurveTo(x1, y1, x2, y2);
    ctx.stroke();
    ctx.setLineDash([]);
    const aSz = Math.max(6.5, sw * 4.6);
    if (fillCol & 1) drawArrowHead(ctx, x1, y1, x2, y2, aSz, col);
    if (fillCol & 2) drawArrowHead(ctx, x1, y1, x0, y0, aSz, col);
  } else if (kind === 3) { // CIRCLE / ELLIPSE: center(x0,y0), radii(x1,y1), x2=sw, param&1=doubleRing
    ctx.beginPath();
    ctx.ellipse(x0, y0, Math.max(1, x1), Math.max(1, y1), 0, 0, Math.PI * 2);
    if (fillCol !== 0) { ctx.fillStyle = abgrToCss(fillCol); ctx.fill(); }
    if (x2 > 0 && strokeCol !== 0) {
      ctx.strokeStyle = abgrToCss(strokeCol);
      ctx.lineWidth = x2;
      ctx.stroke();
      if (param & 1) {
        ctx.beginPath();
        ctx.ellipse(x0, y0, Math.max(1, x1 - Math.max(3, x2 * 2.2)), Math.max(1, y1 - Math.max(3, x2 * 2.2)), 0, 0, Math.PI * 2);
        ctx.stroke();
      }
    }
  } else if (kind === 4) { // DIAMOND: center(x0,y0), half(x1,y1), x2=sw
    ctx.beginPath();
    ctx.moveTo(x0, y0 - y1);
    ctx.lineTo(x0 + x1, y0);
    ctx.lineTo(x0, y0 + y1);
    ctx.lineTo(x0 - x1, y0);
    ctx.closePath();
    if (fillCol !== 0) { ctx.fillStyle = abgrToCss(fillCol); ctx.fill(); }
    if (x2 > 0 && strokeCol !== 0) { ctx.strokeStyle = abgrToCss(strokeCol); ctx.lineWidth = x2; ctx.stroke(); }
  } else if (kind === 5) { // CYLINDER: rect(x0,y0,w=x1,h=y1), x2=sw
    const rx = Math.max(2, x1 * 0.5);
    const ry = Math.min(8, Math.max(4, y1 * 0.16));
    const cx = x0 + rx;
    ctx.beginPath();
    ctx.moveTo(x0, y0 + ry);
    ctx.ellipse(cx, y0 + ry, rx, ry, 0, Math.PI, 0, false);
    ctx.lineTo(x0 + x1, y0 + y1 - ry);
    ctx.ellipse(cx, y0 + y1 - ry, rx, ry, 0, 0, Math.PI, false);
    ctx.closePath();
    if (fillCol !== 0) { ctx.fillStyle = abgrToCss(fillCol); ctx.fill(); }
    if (x2 > 0 && strokeCol !== 0) {
      ctx.strokeStyle = abgrToCss(strokeCol);
      ctx.lineWidth = x2;
      ctx.stroke();
      ctx.beginPath();
      ctx.ellipse(cx, y0 + ry, rx, ry, 0, 0, Math.PI, false);
      ctx.stroke();
    }
  } else if (kind === 6) { // DASHED_RECT: (x0,y0,w=x1,h=y1), x2=rad, y2=sw, param=dash
    const rad = Math.min(x2, x1 * 0.5, y1 * 0.5);
    ctx.beginPath();
    ctx.roundRect(x0, y0, x1, y1, rad);
    if (fillCol !== 0) { ctx.fillStyle = abgrToCss(fillCol); ctx.fill(); }
    if (y2 > 0 && strokeCol !== 0) {
      const d = Math.max(3, param || 5);
      ctx.setLineDash([d, Math.max(2, d * 0.6)]);
      ctx.strokeStyle = abgrToCss(strokeCol);
      ctx.lineWidth = y2;
      ctx.stroke();
      ctx.setLineDash([]);
    }
  }
  ctx.restore();
}

export class LexWWidgetSurface {
  constructor(wasmUrl, themeName = 'slate', opts = {}) {
    this.wasmUrl = resolveLexWUrl(wasmUrl);
    this.themeName = themeName;
    this.palette = opts.palette || null;
    this.inputText = opts.inputText || '';
    this.onWheel = opts.onWheel || null;
    this.canvas = document.createElement('canvas');
    this.canvas.className = 'lv-lexw-canvas';
    this.canvas.style.cssText = 'display:block;width:100%;height:100%;cursor:pointer;border-radius:10px;';
    this.ctx = this.canvas.getContext('2d');
    this.encoder = new TextEncoder();
    this.decoder = new TextDecoder('utf-8');
    this.ex = null;
    this.memory = null;
    this.dead = false;
    this.w = opts.w || 660;
    this.h = opts.h || 206;
    this.ready = this.boot();

    if (this.onWheel) {
      this.canvas.addEventListener('wheel', (e) => {
        e.preventDefault();
        this.onWheel(e);
      }, { passive: false });
    }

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
      if (this.ex.lexw_pointer_down && this.ex.lexw_pointer_down(x, y)) this.render();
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
      if (this.ex.lexw_pointer_down && this.ex.lexw_pointer_down(x, y)) this.render();
    });
  }

  async boot() {
    let modPromise = cachedModulePromises.get(this.wasmUrl);
    if (!modPromise) {
      modPromise = fetch(this.wasmUrl)
        .then((r) => {
          if (!r.ok) throw new Error(`.lexw fetch ${r.status}: ${this.wasmUrl}`);
          return r.arrayBuffer();
        })
        .then(async (buf) => ({ mod: await WebAssembly.compile(buf), bytesLen: buf.byteLength }));
      cachedModulePromises.set(this.wasmUrl, modPromise);
    }
    const { mod, bytesLen } = await modPromise;
    if (this.dead) return;
    this.wasmBytesLen = bytesLen;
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
    if (this.dead) return;
    this.ex = inst.exports;
    this.memory = this.ex.memory;
    this.ex.lexw_init(Math.max(1, Math.round(this.w)), Math.max(1, Math.round(this.h)));
    if (this.inputText) this._applyInput(this.inputText);
    if (this.palette) this.setPalette(this.palette);
    else this.setTheme(this.themeName);
  }

  _applyInput(text) {
    if (!this.ex || !this.ex.lexw_set_input || !this.ex.wasm_alloc) return;
    const enc = this.encoder.encode(text || '');
    const p = this.ex.wasm_alloc(Math.max(1, enc.length));
    if (enc.length > 0) new Uint8Array(this.memory.buffer, p >>> 0, enc.length).set(enc);
    try {
      this.ex.lexw_set_input(p, enc.length);
    } finally {
      this.ex.wasm_free(p);
    }
  }

  setInput(text) {
    const next = text || '';
    if (next === this.inputText) return;
    this.inputText = next;
    if (this.ex && this.ex.lexw_set_input) {
      this._applyInput(next);
      this.render();
    }
  }

  readStr(ptr, len) {
    return this.decoder.decode(new Uint8Array(this.memory.buffer, ptr >>> 0, len >>> 0));
  }

  setTheme(name) {
    this.themeName = name;
    this.palette = null;
    if (!this.ex) return;
    const t = THEMES_ABGR[name] || THEMES_ABGR.slate;
    this.ex.lexw_set_theme(t[0] | 0, t[1] | 0, t[2] | 0, t[3] | 0, t[4] | 0, t[5] | 0, t[6] | 0, t[7] | 0, t[8] | 0);
    this.render();
  }

  setPalette(p) {
    this.palette = p;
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
    if (!this.ex || !this.ex.lexw_pointer_down) return 0;
    const changed = this.ex.lexw_pointer_down(Math.round(x), Math.round(y));
    if (changed) this.render();
    return changed;
  }

  destroy() {
    this.dead = true;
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
    ctx.setTransform(pw / Math.max(1, this.w), 0, 0, ph / Math.max(1, this.h), 0, 0);
    ctx.clearRect(0, 0, this.w, this.h);

    const qCount = this.ex.lexw_quads_count();
    const qPtr = this.ex.lexw_quads_ptr() >>> 0;
    const qStride = this.ex.lexw_quad_stride();
    const qF32 = (qCount > 0 && qPtr > 0) ? new Float32Array(this.memory.buffer, qPtr, qCount * qStride) : null;
    const qU32 = (qCount > 0 && qPtr > 0) ? new Uint32Array(this.memory.buffer, qPtr, qCount * qStride) : null;

    const vCount = this.ex.lexw_vecs_count ? this.ex.lexw_vecs_count() : 0;
    const vPtr = (vCount > 0 && this.ex.lexw_vecs_ptr) ? (this.ex.lexw_vecs_ptr() >>> 0) : 0;
    const vStride = (vCount > 0 && this.ex.lexw_vec_stride) ? this.ex.lexw_vec_stride() : 10;
    const vF32 = (vCount > 0 && vPtr > 0) ? new Float32Array(this.memory.buffer, vPtr, vCount * vStride) : null;
    const vU32 = (vCount > 0 && vPtr > 0) ? new Uint32Array(this.memory.buffer, vPtr, vCount * vStride) : null;

    const drawQuads = (fgOnly) => {
      if (!qF32) return;
      for (let i = 0; i < qCount; i++) {
        const b = i * qStride;
        const isFg = (qU32[b + 8] & 1) !== 0;
        if (isFg !== fgOnly) continue;
        const x = qF32[b + 0], y = qF32[b + 1], w = qF32[b + 2], h = qF32[b + 3];
        const bg = qU32[b + 4], brd = qU32[b + 5];
        const rad = Math.min(qF32[b + 6], w * 0.5, h * 0.5);
        const bw = qF32[b + 7];
        ctx.beginPath();
        ctx.roundRect(x, y, w, h, rad);
        if (bg !== 0) { ctx.fillStyle = abgrToCss(bg); ctx.fill(); }
        if (bw > 0 && brd !== 0) { ctx.strokeStyle = abgrToCss(brd); ctx.lineWidth = bw; ctx.stroke(); }
      }
    };

    const drawVecs = (fgOnly) => {
      if (!vF32) return;
      for (let i = 0; i < vCount; i++) {
        const b = i * vStride;
        const rawKind = vU32[b + 0];
        const isFg = (rawKind & 128) !== 0;
        if (isFg !== fgOnly) continue;
        drawVecCmd(ctx, rawKind & 127, vF32[b + 1], vF32[b + 2], vF32[b + 3], vF32[b + 4], vF32[b + 5], vF32[b + 6], vU32[b + 7], vU32[b + 8], vU32[b + 9], vF32[b + 9]);
      }
    };

    // 5-layer order: bg quads -> edges/lines -> fg node quads/pills -> fg vector node shapes -> crisp text
    drawQuads(false);
    drawVecs(false);
    drawQuads(true);
    drawVecs(true);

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
    || clean.startsWith('/mail/attachments/') || clean.startsWith('/mail/proxy-img')
    || clean.endsWith('/api/img')
    || clean.endsWith('.png') || clean.endsWith('.svg') || clean.endsWith('.gif')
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

function prepareCrispSvg(svgText, maxW, maxH) {
  const mTag = svgText.match(/<svg\b[^>]*>/i);
  if (!mTag) return { svgText, cw: maxW, ch: maxH };
  const tag = mTag[0];
  let nw = 0, nh = 0;
  const mVb = tag.match(/\bviewBox\s*=\s*["']\s*[-0-9.]+\s+[-0-9.]+\s+([0-9.]+)\s+([0-9.]+)\s*["']/i);
  if (mVb) { nw = parseFloat(mVb[1]) || 0; nh = parseFloat(mVb[2]) || 0; }
  const mW = tag.match(/\bwidth\s*=\s*["']\s*([0-9.]+)(?:px)?\s*["']/i);
  const mH = tag.match(/\bheight\s*=\s*["']\s*([0-9.]+)(?:px)?\s*["']/i);
  if ((!nw || !nh) && mW && mH) { nw = parseFloat(mW[1]) || 0; nh = parseFloat(mH[1]) || 0; }
  if (!nw || !nh) { nw = maxW; nh = maxH; }

  const sc = Math.min(maxW / Math.max(1, nw), maxH / Math.max(1, nh));
  const cw = Math.max(2, Math.round(nw * sc));
  const ch = Math.max(2, Math.round(nh * sc));

  // Rewrite root <svg width/height> to exact physical device pixels (cw, ch) so Blink/Skia
  // rasterizes vector paths & TrueType text glyphs natively at 1:1 physical resolution!
  let newTag = tag
    .replace(/\s+\bwidth\s*=\s*["'][^"']*["']/gi, '')
    .replace(/\s+\bheight\s*=\s*["'][^"']*["']/gi, '');
  const extraVb = mVb ? '' : ` viewBox="0 0 ${nw} ${nh}"`;
  newTag = newTag.replace(/^<svg\b/i, `<svg width="${cw}" height="${ch}"${extraVb}`);
  const out = svgText.slice(0, mTag.index) + newTag + svgText.slice(mTag.index + tag.length);
  return { svgText: out, cw, ch };
}

export class ImageTexPool {
  constructor(gl, onReady) {
    this.gl = gl;
    this.onReady = onReady;
    this.entries = new Map();
    this.maxTexDim = Math.min(gl.getParameter(gl.MAX_TEXTURE_SIZE) || 4096, 4096);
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
    const targetW = Math.min(this.maxTexDim, Math.max(2, Math.round(reqW)));
    const targetH = Math.min(this.maxTexDim, Math.max(2, Math.round(reqH)));
    const clean = url.split('?')[0].toLowerCase();
    const isSvg = clean.endsWith('.svg');
    const cur = this.entries.get(slotId);
    if (cur) {
      if (cur.url === url) {
        // Re-rasterize SVGs seamlessly when display pixel size changes (resize / browser zoom / DPR change)
        if (cur.isSvg && (Math.abs(cur.reqW - targetW) > 2 || Math.abs(cur.reqH - targetH) > 2)) {
          cur.reqW = targetW;
          cur.reqH = targetH;
          if (cur.ctrl) { try { cur.ctrl.abort(); } catch {} }
          cur.ctrl = new AbortController();
          this._load(slotId, cur, targetW, targetH);
        }
        return cur;
      }
      this.release(slotId);
    }
    const entry = { url, isSvg, svgText: null, reqW: targetW, reqH: targetH, tex: null, natW: 0, natH: 0, dead: false, ctrl: new AbortController() };
    this.entries.set(slotId, entry);
    this._load(slotId, entry, targetW, targetH);
    return entry;
  }

  async _load(slotId, entry, reqW, reqH) {
    const clean = entry.url.split('?')[0].toLowerCase();
    const maxW = Math.min(this.maxTexDim, Math.max(2, Math.round(reqW)));
    const maxH = Math.min(this.maxTexDim, Math.max(2, Math.round(reqH)));
    const myCtrl = entry.ctrl;
    try {
      let blob = null;
      let isSvg = entry.isSvg;
      if (entry.svgText === null) {
        const resp = await fetch(entry.url, { signal: myCtrl.signal });
        if (!resp.ok || entry.dead || entry.ctrl !== myCtrl) return;
        blob = await resp.blob();
        if (entry.dead || entry.ctrl !== myCtrl) return;
        isSvg = clean.endsWith('.svg') || Boolean(blob.type && blob.type.toLowerCase().includes('svg'));
        entry.isSvg = isSvg;
        if (isSvg) entry.svgText = await blob.text();
        if (entry.dead || entry.ctrl !== myCtrl) return;
      }

      const gl = this.gl;
      let tex = null, natW = maxW, natH = maxH;
      if (isSvg && entry.svgText) {
        const { svgText, cw, ch } = prepareCrispSvg(entry.svgText, maxW, maxH);
        const sizedBlob = new Blob([svgText], { type: 'image/svg+xml;charset=utf-8' });
        const bu = URL.createObjectURL(sizedBlob);
        try {
          const im = new Image();
          im.width = cw;
          im.height = ch;
          im.src = bu;
          await (im.decode ? im.decode() : new Promise((resolve, reject) => { im.onload = resolve; im.onerror = reject; }));
          if (entry.dead || entry.ctrl !== myCtrl) { im.src = ''; return; }
          this.svgCanvas.width = cw; this.svgCanvas.height = ch;
          this.svgCtx.setTransform(1, 0, 0, 1, 0, 0);
          this.svgCtx.clearRect(0, 0, cw, ch);
          this.svgCtx.imageSmoothingEnabled = false;
          this.svgCtx.drawImage(im, 0, 0, cw, ch);
          im.src = '';
          tex = this._uploadTex(this.svgCanvas, true);
          natW = cw; natH = ch;
          this.svgCanvas.width = 1; this.svgCanvas.height = 1;
        } finally {
          URL.revokeObjectURL(bu);
        }
      } else if (blob) {
        const bm = await createImageBitmap(blob, { resizeWidth: maxW, resizeQuality: 'high' });
        if (entry.dead || entry.ctrl !== myCtrl) { bm.close(); return; }
        tex = this._uploadTex(bm, false);
        natW = bm.width; natH = bm.height;
        bm.close();
      }
      if (entry.dead || entry.ctrl !== myCtrl) { if (tex) gl.deleteTexture(tex); return; }
      if (entry.tex) gl.deleteTexture(entry.tex);
      entry.tex = tex; entry.natW = natW; entry.natH = natH;
      if (this.onReady) this.onReady(slotId);
    } catch {
      // Aborted by frustum cancel / resize re-raster / doc switch or offline asset
    }
  }

  _uploadTex(src, nearest = false) {
    const gl = this.gl;
    const tex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    const filt = nearest ? gl.NEAREST : gl.LINEAR;
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filt);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filt);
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
      let isExactPx = false;
      if (e.natW > 0 && e.natH > 0) {
        const sc = Math.min(it.w / e.natW, it.h / e.natH);
        dw = e.natW * sc; dh = e.natH * sc;
        dx = it.x + (it.w - dw) * 0.5;
        dy = it.y + (it.h - dh) * 0.5;
        // Snap 1:1 physical pixel match for zero bilinear blur (exact same trick as TextAtlas!)
        if (Math.abs(dw * dpr - e.natW) <= 1.5 && Math.abs(dh * dpr - e.natH) <= 1.5) {
          dw = e.natW / dpr;
          dh = e.natH / dpr;
          dx = Math.round((it.x + (it.w - dw) * 0.5) * dpr) / dpr;
          dy = Math.round((it.y + (it.h - dh) * 0.5) * dpr) / dpr;
          isExactPx = true;
        } else {
          dx = Math.round(dx * dpr) / dpr;
          dy = Math.round(dy * dpr) / dpr;
        }
      }
      gl.bindTexture(gl.TEXTURE_2D, e.tex);
      const filt = isExactPx ? gl.NEAREST : gl.LINEAR;
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filt);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filt);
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
  a.draggable = false;
  a.style.cssText = 'display:none;position:absolute;top:0;left:0;pointer-events:auto;background:transparent;z-index:15;cursor:pointer;text-decoration:none;user-select:none;-webkit-user-drag:none;';
  slotLayer.appendChild(a);
  a.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || e.pointerType === 'touch' || e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
    if (host.selection) host.selection.onPointerDown(e, { fromLink: true });
  });
  a.addEventListener('pointermove', (e) => host._onPointerMove(e));
  a.addEventListener('pointerleave', (e) => {
    if (!host.ex || e.relatedTarget === host.canvas) return;
    if (host.selection?.dragging) return;
    const ret = host.ex.lv_pointer_move(-1, -1);
    a.style.display = 'none';
    if (ret & 16) host.scheduleRender();
  });
  a.addEventListener('wheel', (e) => host._onWheel(e), { passive: false });
  a.addEventListener('click', (e) => {
    if (host.selection?.consumeSuppressedLinkClick()) { e.preventDefault(); return; }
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
      if (host.selection?.dragging) { a.style.display = 'none'; return; }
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

const WORD_CHAR_RE = /[\p{L}\p{N}_'-]/u;

function hexToAbgrAlpha(hex, alphaByte, fallback) {
  if (!hex || hex[0] !== '#' || hex.length < 7) return fallback;
  const r = parseInt(hex.slice(1, 3), 16), g = parseInt(hex.slice(3, 5), 16), b = parseInt(hex.slice(5, 7), 16);
  return (((alphaByte & 255) << 24) | (b << 16) | (g << 8) | r) >>> 0;
}

export class SelectionController {
  constructor(container, host) {
    this.container = container;
    this.host = host;
    this.anchor = null;
    this.focus = null;
    this.paneKey = null;
    this.paneClip = null;
    this.dragging = false;
    this.dragMode = 'char'; // 'char' | 'word' | 'para'
    this.originRange = null;
    this.touchUI = false;
    this.handleDrag = null; // null | { side, pointerId }
    this.pending = null;
    this.suppressLinkClick = false;
    this.lastClick = { ts: 0, x: -999, y: -999, count: 0 };
    this.lastDragPt = [0, 0];
    this.autoScrollRaf = 0;
    this._cacheGen = -1;
    this._cacheData = null;
    this._toastTimer = 0;
    this.quadBuf = new ArrayBuffer(52 * 128);

    const mirror = document.createElement('div');
    mirror.id = 'lv-sel-mirror';
    mirror.setAttribute('aria-hidden', 'true');
    mirror.style.cssText = 'position:fixed;left:-9999px;top:0;width:1px;height:1px;overflow:hidden;opacity:0;pointer-events:none;white-space:pre-wrap;user-select:text;';
    document.body.appendChild(mirror);
    this.mirrorEl = mirror;

    const menu = document.createElement('div');
    menu.id = 'lv-sel-menu';
    menu.style.cssText = 'display:none;position:fixed;z-index:80;min-width:168px;padding:4px;border-radius:8px;background:var(--panel-bg,#0f1520);border:1px solid var(--bar-border,#334561);box-shadow:0 10px 28px rgba(0,0,0,0.42);color:var(--bar-text,#e2e8f0);font:13px/1.35 Inter,system-ui,sans-serif;pointer-events:auto;';
    const mkItem = (id, label, hint, fn) => {
      const b = document.createElement('button');
      b.id = id; b.type = 'button';
      b.style.cssText = 'display:flex;align-items:center;justify-content:space-between;gap:14px;width:100%;border:none;background:transparent;color:inherit;padding:6px 10px;border-radius:5px;font:inherit;cursor:pointer;text-align:left;';
      b.innerHTML = `<span>${label}</span>${hint ? `<span style="opacity:0.55;font-size:11px;font-family:ui-monospace,monospace;">${hint}</span>` : ''}`;
      b.addEventListener('pointerenter', () => { b.style.background = 'rgba(128,128,128,0.18)'; });
      b.addEventListener('pointerleave', () => { b.style.background = 'transparent'; });
      b.addEventListener('click', (e) => { e.stopPropagation(); this.hideMenu(); fn(); });
      return b;
    };
    const isMac = typeof navigator !== 'undefined' && /mac|iphone|ipad/i.test(navigator.platform || navigator.userAgent || '');
    const mod = isMac ? '⌘' : 'Ctrl+';
    menu.append(
      mkItem('lv-ctx-copy', 'Copy', `${mod}C`, () => this.copySelection(true)),
      mkItem('lv-ctx-select-all', 'Select All', `${mod}A`, () => this.selectAll()),
      mkItem('lv-ctx-clear', 'Clear Selection', 'Esc', () => this.clear()),
    );
    menu.addEventListener('pointerdown', (e) => e.stopPropagation());
    document.body.appendChild(menu);
    this.menuEl = menu;

    const pill = document.createElement('div');
    pill.id = 'lv-sel-copy-pill';
    pill.style.cssText = 'display:none;position:absolute;z-index:44;align-items:center;gap:2px;padding:3px;border-radius:999px;border:1px solid var(--bar-border,#334561);background:var(--panel-bg,#0f1520);color:var(--bar-text,#e2e8f0);box-shadow:0 8px 24px rgba(0,0,0,0.42);font:600 12px/1.2 Inter,system-ui,sans-serif;pointer-events:auto;touch-action:none;';
    const mkPillBtn = (id, label, fn) => {
      const b = document.createElement('button');
      b.id = id; b.type = 'button'; b.textContent = label;
      b.style.cssText = 'border:none;background:transparent;color:inherit;padding:5px 11px;border-radius:999px;font:inherit;cursor:pointer;white-space:nowrap;';
      b.addEventListener('pointerdown', (e) => e.stopPropagation());
      b.addEventListener('click', (e) => { e.stopPropagation(); fn(); });
      return b;
    };
    pill.append(
      mkPillBtn('lv-pill-copy', 'Copy', () => { this.copySelection(true); this.clear(); }),
      mkPillBtn('lv-pill-all', 'Select All', () => { this.touchUI = true; this.selectAll(); }),
      mkPillBtn('lv-pill-close', '✕', () => this.clear()),
    );
    pill.addEventListener('pointerdown', (e) => e.stopPropagation());
    container.appendChild(pill);
    this.pillEl = pill;

    const mkHandle = (side) => {
      const h = document.createElement('div');
      h.id = side === 'start' ? 'lv-sel-h-start' : 'lv-sel-h-end';
      h.style.cssText = 'display:none;position:absolute;z-index:42;width:36px;height:36px;margin-left:-18px;margin-top:-4px;pointer-events:auto;touch-action:none;cursor:grab;';
      const drop = document.createElement('div');
      const rad = side === 'start' ? '50% 0 50% 50%' : '0 50% 50% 50%';
      const offX = side === 'start' ? '-7px' : '7px';
      drop.style.cssText = `width:15px;height:15px;margin:4px auto 0;background:var(--accent,#3b82f6);border:2px solid #fff;box-shadow:0 2px 8px rgba(0,0,0,0.38);border-radius:${rad};transform:translateX(${offX});pointer-events:none;`;
      h.appendChild(drop);
      h.dropEl = drop;
      h.addEventListener('pointerdown', (e) => {
        e.stopPropagation();
        e.preventDefault();
        this._beginHandleDrag(side, e);
      });
      h.addEventListener('pointermove', (e) => {
        if (!this.handleDrag || this.handleDrag.pointerId !== e.pointerId) return;
        e.stopPropagation();
        e.preventDefault();
        this._moveHandleDrag(e);
      });
      const endH = (e) => {
        if (!this.handleDrag || this.handleDrag.pointerId !== e.pointerId) return;
        e.stopPropagation();
        this._endHandleDrag();
      };
      h.addEventListener('pointerup', endH);
      h.addEventListener('pointercancel', endH);
      container.appendChild(h);
      return h;
    };
    this.handleStartEl = mkHandle('start');
    this.handleEndEl = mkHandle('end');

    const toast = document.createElement('div');
    toast.id = 'lv-sel-toast';
    toast.textContent = 'Copied to clipboard';
    toast.style.cssText = 'display:none;position:absolute;bottom:14px;right:16px;z-index:45;padding:6px 12px;border-radius:7px;background:var(--panel-bg,#0f1520);border:1px solid var(--bar-border,#334561);color:var(--bar-text,#e2e8f0);box-shadow:0 8px 22px rgba(0,0,0,0.34);font:500 12px/1.2 Inter,system-ui,sans-serif;pointer-events:none;';
    container.appendChild(toast);
    this.toastEl = toast;

    window.addEventListener('copy', (e) => {
      if (this._isEditableFocused() || !this.hasSelection()) return;
      const txt = this.getSelectedText();
      if (!txt) return;
      e.preventDefault();
      e.clipboardData?.setData('text/plain', txt);
    });
    window.addEventListener('pointerdown', (e) => {
      if (this.menuEl.style.display !== 'none' && !this.menuEl.contains(e.target)) this.hideMenu();
    });
    window.addEventListener('blur', () => this.hideMenu());
  }

  _isEditableFocused() {
    const el = document.activeElement;
    if (!el) return false;
    const tag = el.tagName;
    return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || el.isContentEditable;
  }

  hasSelection() {
    return !!(this.anchor && this.focus && (this.anchor.id !== this.focus.id || this.anchor.off !== this.focus.off));
  }

  consumeSuppressedLinkClick() {
    if (!this.suppressLinkClick) return false;
    this.suppressLinkClick = false;
    return true;
  }

  hideMenu() {
    this.menuEl.style.display = 'none';
    this.pillEl.style.display = 'none';
  }

  _hideHandles() {
    this.handleStartEl.style.display = 'none';
    this.handleEndEl.style.display = 'none';
  }

  _flashToast(msg = 'Copied to clipboard') {
    this.toastEl.textContent = msg;
    this.toastEl.style.display = 'block';
    clearTimeout(this._toastTimer);
    this._toastTimer = setTimeout(() => { this.toastEl.style.display = 'none'; }, 1200);
  }

  clear(render = true) {
    const had = this.hasSelection() || this.dragging || !!this.pending || this.touchUI;
    this.anchor = null;
    this.focus = null;
    this.paneKey = null;
    this.paneClip = null;
    this.dragging = false;
    this.dragMode = 'char';
    this.originRange = null;
    this.touchUI = false;
    this.handleDrag = null;
    this.pending = null;
    this._stopAutoScroll();
    this.hideMenu();
    this._hideHandles();
    this._clearMirror();
    if (had && render) this.host.scheduleRender();
  }

  invalidateCache() { this._cacheGen = -1; this._cacheData = null; }

  _clearMirror() {
    if (!this.mirrorEl.textContent) return;
    this.mirrorEl.textContent = '';
    const sel = window.getSelection?.();
    if (sel && sel.anchorNode && (sel.anchorNode === this.mirrorEl || this.mirrorEl.contains(sel.anchorNode))) {
      try { sel.removeAllRanges(); } catch {}
    }
  }

  _syncMirror() {
    if (this._isEditableFocused()) return;
    const txt = this.getSelectedText();
    if (!txt) { this._clearMirror(); return; }
    this.mirrorEl.textContent = txt;
    const sel = window.getSelection?.();
    if (!sel) return;
    try {
      const range = document.createRange();
      range.selectNodeContents(this.mirrorEl);
      sel.removeAllRanges();
      sel.addRange(range);
    } catch {}
  }

  _baseTextLimit() {
    const h = this.host;
    if (!h.ex) return 0;
    const tCount = h.ex.lv_texts_count();
    const pTS = h.ex.lv_stat(8, 0);
    return (pTS >= 0 && pTS < tCount) ? pTS : tCount;
  }

  isOverText(px, py) {
    const h = this.host;
    if (!h.ex) return false;
    const tLimit = this._baseTextLimit(), tPtr = h.ex.lv_texts_ptr() >>> 0, tStride = h.ex.lv_text_stride();
    if (!tLimit || !tPtr) return false;
    const tf32 = new Float32Array(h.memory.buffer, tPtr, tLimit * tStride);
    const tu32 = new Uint32Array(h.memory.buffer, tPtr, tLimit * tStride);
    for (let i = 0; i < tLimit; i++) {
      const b = i * tStride, len = tu32[b + 10], cw = tf32[b + 7], ch = tf32[b + 8];
      if (!len || cw <= 0 || ch <= 0) continue;
      const cx = tf32[b + 5], cy = tf32[b + 6];
      if (px < cx || px > cx + cw || py < cy || py > cy + ch) continue;
      const y = tf32[b + 1], sz = tf32[b + 2];
      if (py < y - 2 || py > y + sz * 1.44) continue;
      const x = tf32[b];
      if (px < x - 3) continue;
      const w = h._measureWasmBytes(tu32[b + 9], len, sz, tu32[b + 3]);
      if (px <= x + w + 3) return true;
    }
    return false;
  }

  _buildIndex() {
    const h = this.host;
    if (this._cacheData && this._cacheGen === h._frameGen) return this._cacheData;
    const empty = { runs: [], panes: [], byId: new Map() };
    if (!h.ex) return empty;
    const tLimit = this._baseTextLimit(), tPtr = h.ex.lv_texts_ptr() >>> 0, tStride = h.ex.lv_text_stride();
    if (!tLimit || !tPtr) return empty;
    const tf32 = new Float32Array(h.memory.buffer, tPtr, tLimit * tStride);
    const tu32 = new Uint32Array(h.memory.buffer, tPtr, tLimit * tStride);

    const raw = [];
    const byId = new Map();
    const clipMap = new Map();
    for (let i = 0; i < tLimit; i++) {
      const b = i * tStride, len = tu32[b + 10], cw = tf32[b + 7], ch = tf32[b + 8];
      if (!len || cw <= 0 || ch <= 0) continue;
      const x = tf32[b], y = tf32[b + 1], sz = tf32[b + 2], st = tu32[b + 3];
      const cx = tf32[b + 5], cy = tf32[b + 6];
      const r = { id: i, x, y, sz, st, h: sz * 1.36, cx, cy, cw, ch, ptr: tu32[b + 9], len, text: null, w: -1, paneIdx: -1, order: -1, isRail: false };
      raw.push(r);
      byId.set(i, r);
      const ck = `${Math.round(cx)}|${Math.round(cy)}|${Math.round(cw)}|${Math.round(ch)}`;
      const ce = clipMap.get(ck);
      if (ce) ce.count++;
      else clipMap.set(ck, { x: cx, y: cy, w: cw, h: ch, area: cw * ch, count: 1 });
    }

    // 1. Identify root large panes via strict clip containment (ignore stray root-viewport clips from single badges)
    const allLarge = [...clipMap.values()].filter((c) => c.w >= 140 && c.h >= 100);
    const uniqClips = allLarge.filter((c) => {
      if (c.count > 2) return true;
      return !allLarge.some((s) => s !== c && s.count > 2 && s.area < c.area
        && s.x >= c.x - 2 && s.y >= c.y - 2 && s.x + s.w <= c.x + c.w + 2 && s.y + s.h <= c.y + c.h + 2);
    }).sort((a, b) => b.area - a.area);
    const largePanes = [];
    for (const c of uniqClips) {
      const inside = largePanes.some((p) => {
        const pc = p.clip;
        return c.x >= pc.x - 2 && c.y >= pc.y - 2 && c.x + c.w <= pc.x + pc.w + 2 && c.y + c.h <= pc.y + pc.h + 2;
      });
      if (!inside) largePanes.push({ key: `L:${Math.round(c.x)},${Math.round(c.y)}`, clip: { x: c.x, y: c.y, w: c.w, h: c.h }, runs: [], railStart: 0, isLarge: true });
    }

    // 2. Assign runs to large panes or shell column buckets
    const loose = [];
    for (const r of raw) {
      let placed = -1;
      for (let pi = 0; pi < largePanes.length; pi++) {
        const p = largePanes[pi].clip;
        if (r.cx >= p.x - 2 && r.cy >= p.y - 2 && r.cx + r.cw <= p.x + p.w + 2 && r.cy + r.ch <= p.y + p.h + 2) {
          placed = pi;
          break;
        }
      }
      if (placed >= 0) { r.paneIdx = placed; largePanes[placed].runs.push(r); }
      else loose.push(r);
    }

    // Group loose LexShell runs by vertical region (top bar vs body) + overlapping X columns
    const shellPanes = [];
    for (const r of loose) {
      const band = (r.y + r.h <= 56) ? 'top' : 'body';
      const x0 = r.cx, x1 = r.cx + r.cw;
      let match = -1;
      for (let si = 0; si < shellPanes.length; si++) {
        const sp = shellPanes[si];
        if (sp.band !== band) continue;
        if (x0 <= sp.x1 + 6 && x1 >= sp.x0 - 6) { match = si; break; }
      }
      if (match < 0) {
        match = shellPanes.length;
        shellPanes.push({ band, x0, x1, y0: r.cy, y1: r.cy + r.ch, runs: [] });
      } else {
        const sp = shellPanes[match];
        if (x0 < sp.x0) sp.x0 = x0;
        if (x1 > sp.x1) sp.x1 = x1;
        if (r.cy < sp.y0) sp.y0 = r.cy;
        if (r.cy + r.ch > sp.y1) sp.y1 = r.cy + r.ch;
      }
      shellPanes[match].runs.push(r);
    }

    const panes = [...largePanes];
    for (let si = 0; si < shellPanes.length; si++) {
      const sp = shellPanes[si];
      const pi = panes.length;
      const clip = { x: sp.x0, y: sp.y0, w: Math.max(1, sp.x1 - sp.x0), h: Math.max(1, sp.y1 - sp.y0) };
      for (const r of sp.runs) r.paneIdx = pi;
      panes.push({ key: `S:${sp.band}:${Math.round(sp.x0)}`, clip, runs: sp.runs, railStart: sp.runs.length, isLarge: false });
    }

    // 3. Reorder right-rail asides to the end of each LexDoc pane so vertical prose drag never crosses the infobox
    for (const p of panes) {
      if (!p.isLarge || p.runs.length < 4) {
        p.railStart = p.runs.length;
      } else {
        const main = [], rail = [];
        const src = p.runs;
        let i = 0;
        while (i < src.length) {
          main.push(src[i]);
          if (i + 1 < src.length) {
            const cur = src[i], nxt = src[i + 1];
            if (nxt.y + nxt.sz < cur.y - 16 && cur.x > nxt.x + 120) {
              const railMinX = nxt.x + 100;
              let cut = main.length;
              while (cut > 0 && main[cut - 1].x > railMinX) cut--;
              if (cut < main.length) {
                const moved = main.splice(cut);
                for (const mr of moved) { mr.isRail = true; rail.push(mr); }
              }
            }
          }
          i++;
        }
        p.railStart = main.length;
        p.runs = main.concat(rail);
      }
      for (let oi = 0; oi < p.runs.length; oi++) p.runs[oi].order = oi;
    }

    this._cacheGen = h._frameGen;
    this._cacheData = { runs: raw, panes, byId };
    return this._cacheData;
  }

  _ensureRunMetrics(r) {
    if (r.text === null) {
      r.text = this.host.readStr(r.ptr, r.len);
      r.w = this.host._measureStrWidth(r.text, r.sz, r.st);
    }
    return r;
  }

  _charOffsetAtX(r, px) {
    this._ensureRunMetrics(r);
    const txt = r.text;
    if (!txt.length || px <= r.x) return 0;
    if (px >= r.x + r.w) return txt.length;
    const target = px - r.x;
    const h = this.host;
    const tbl = h._getFontTable(r.sz, r.st), a = tbl.ascii;
    let acc = 0, i = 0;
    while (i < txt.length) {
      const c = txt.charCodeAt(i);
      let step = 1, cw = 0;
      if (c < 128) {
        cw = a[c];
      } else {
        const cp = txt.codePointAt(i);
        if (cp > 0xffff) step = 2;
        cw = h._measureStrWidth(txt.slice(i, i + step), r.sz, r.st);
      }
      if (acc + cw * 0.5 >= target) return i;
      acc += cw;
      i += step;
    }
    return txt.length;
  }

  _measurePrefix(r, off) {
    this._ensureRunMetrics(r);
    if (off <= 0) return 0;
    if (off >= r.text.length) return r.w;
    return this.host._measureStrWidth(r.text.slice(0, off), r.sz, r.st);
  }

  _findPaneForPoint(idx, px, py) {
    // Prefer direct run hit first
    for (let pi = 0; pi < idx.panes.length; pi++) {
      const p = idx.panes[pi];
      for (const r of p.runs) {
        if (px < r.cx || px > r.cx + r.cw || py < r.cy || py > r.cy + r.ch) continue;
        if (py < r.y - 3 || py > r.y + r.h + 3) continue;
        if (px < r.x - 4) continue;
        this._ensureRunMetrics(r);
        if (px <= r.x + r.w + 4) return p;
      }
    }
    // Otherwise containing pane clip (prefer smallest area containing point)
    let best = null;
    for (const p of idx.panes) {
      const c = p.clip;
      if (px >= c.x && px <= c.x + c.w && py >= c.y && py <= c.y + c.h) {
        if (!best || (c.w * c.h) < (best.clip.w * best.clip.h)) best = p;
      }
    }
    return best;
  }

  _hitTestPane(pane, px, py, preferRail = null) {
    if (!pane || !pane.runs.length) return null;
    let cands = pane.runs;
    if (preferRail !== null && pane.railStart < pane.runs.length) {
      const filtered = pane.runs.filter((r) => r.isRail === preferRail);
      if (filtered.length) cands = filtered;
    }

    // 1. Direct visible box hit
    for (const r of cands) {
      if (r.y + r.h < r.cy || r.y > r.cy + r.ch) continue;
      if (py >= r.y - 2 && py <= r.y + r.h + 2 && px >= r.x - 3) {
        this._ensureRunMetrics(r);
        if (px <= r.x + r.w + 3) return { run: r, off: this._charOffsetAtX(r, px) };
      }
    }

    // 2. Nearest run on overlapping visual line
    let bestLine = null, bestDx = Infinity;
    for (const r of cands) {
      if (r.y + r.h < r.cy - 24 || r.y > r.cy + r.ch + 24) continue;
      if (py >= r.y - r.sz * 0.45 && py <= r.y + r.h + r.sz * 0.45) {
        this._ensureRunMetrics(r);
        const dx = px < r.x ? (r.x - px) : (px > r.x + r.w ? (px - (r.x + r.w)) : 0);
        if (dx < bestDx) { bestDx = dx; bestLine = r; }
      }
    }
    if (bestLine) return { run: bestLine, off: this._charOffsetAtX(bestLine, px) };

    // 3. Nearest vertical line across all runs in pane (supports dragged auto-scroll)
    let minY = Infinity, maxY = -Infinity, firstR = cands[0], lastR = cands[cands.length - 1];
    for (const r of cands) {
      if (r.y < minY) { minY = r.y; firstR = r; }
      if (r.y + r.h > maxY) { maxY = r.y + r.h; lastR = r; }
    }
    if (py <= minY) return { run: firstR, off: 0 };
    if (py >= maxY) { this._ensureRunMetrics(lastR); return { run: lastR, off: lastR.text.length }; }

    let bestR = null, bestScore = Infinity;
    for (const r of cands) {
      const midY = r.y + r.h * 0.5;
      const dy = Math.abs(py - midY);
      this._ensureRunMetrics(r);
      const dx = px < r.x ? (r.x - px) : (px > r.x + r.w ? (px - (r.x + r.w)) : 0);
      const score = dy * 4 + dx * 0.25;
      if (score < bestScore) { bestScore = score; bestR = r; }
    }
    return bestR ? { run: bestR, off: this._charOffsetAtX(bestR, px) } : null;
  }

  _wordBounds(text, off) {
    if (!text.length) return [0, 0];
    let i = Math.min(Math.max(0, off), text.length - 1);
    const isWord = (ch) => WORD_CHAR_RE.test(ch);
    const isSpace = (ch) => /\s/.test(ch);
    const cls = (ch) => (isWord(ch) ? 1 : (isSpace(ch) ? 2 : 3));
    // When double-tapping a space/gap between words, snap cleanly to the adjacent word
    if (cls(text[i]) === 2) {
      if (i + 1 < text.length && isWord(text[i + 1])) i++;
      else if (i > 0 && isWord(text[i - 1])) i--;
    }
    const target = cls(text[i]);
    let s = i, e = i + 1;
    while (s > 0 && cls(text[s - 1]) === target) s--;
    while (e < text.length && cls(text[e]) === target) e++;
    return [s, e];
  }

  _paragraphBounds(pane, run) {
    const runs = pane.runs;
    let s = run.order, e = run.order;
    while (s > 0) {
      const prev = runs[s - 1], cur = runs[s];
      if (prev.isRail !== cur.isRail) break;
      const dy = cur.y - prev.y;
      if (dy > prev.sz * 1.92 || dy < -prev.sz) break;
      s--;
    }
    while (e + 1 < runs.length) {
      const cur = runs[e], nxt = runs[e + 1];
      if (nxt.isRail !== cur.isRail) break;
      const dy = nxt.y - cur.y;
      if (dy > cur.sz * 1.92 || dy < -cur.sz) break;
      e++;
    }
    this._ensureRunMetrics(runs[e]);
    return { start: { id: runs[s].id, off: 0 }, end: { id: runs[e].id, off: runs[e].text.length } };
  }

  selectWordAt(px, py, showTouchUI = false) {
    const idx = this._buildIndex();
    const pane = this._findPaneForPoint(idx, px, py);
    if (!pane) return false;
    const hit = this._hitTestPane(pane, px, py, null);
    if (!hit) return false;
    this._ensureRunMetrics(hit.run);
    const [s, e] = this._wordBounds(hit.run.text, hit.off);
    if (s === e) return false;
    this.paneKey = pane.key;
    this.paneClip = { ...pane.clip };
    this.anchor = { id: hit.run.id, off: s };
    this.focus = { id: hit.run.id, off: e };
    this.originRange = { start: { id: hit.run.id, off: s }, end: { id: hit.run.id, off: e } };
    this.touchUI = !!showTouchUI;
    this._syncMirror();
    this.host.scheduleRender();
    return true;
  }

  beginTouchWordDrag(px, py) {
    if (!this.selectWordAt(px, py, true)) return false;
    this.dragging = true;
    this.dragMode = 'word';
    this.lastDragPt = [px, py];
    this.pillEl.style.display = 'none';
    return true;
  }

  updateTouchDrag(px, py) {
    if (!this.dragging) return false;
    this.lastDragPt = [px, py];
    this._updateDragFocus(px, py);
    this._checkAutoScroll(px, py);
    return true;
  }

  endTouchDrag() {
    if (!this.dragging) return false;
    this.dragging = false;
    this.dragMode = 'char';
    this._stopAutoScroll();
    this._syncMirror();
    setTimeout(() => { if (this.hasSelection() && !this.dragging) this._syncMirror(); }, 0);
    this.host.scheduleRender();
    return true;
  }

  _beginHandleDrag(side, e) {
    const rng = this._orderedRange();
    if (!rng) return;
    const { sRun, eRun, sOff, eOff } = rng;
    // Lock anchor to the opposite endpoint so dragging this handle smoothly moves focus (even crossing over!)
    if (side === 'start') {
      this.anchor = { id: eRun.id, off: eOff };
      this.focus = { id: sRun.id, off: sOff };
    } else {
      this.anchor = { id: sRun.id, off: sOff };
      this.focus = { id: eRun.id, off: eOff };
    }
    this.dragMode = 'char';
    this.originRange = null;
    this.dragging = true;
    this.touchUI = true;
    this.handleDrag = { side, pointerId: e.pointerId };
    this.pillEl.style.display = 'none';
    const el = side === 'start' ? this.handleStartEl : this.handleEndEl;
    try { el.setPointerCapture(e.pointerId); } catch {}
    this._moveHandleDrag(e);
  }

  _moveHandleDrag(e) {
    const [px, py] = this.host._pt(e);
    // Offset vertically above the teardrop so the user's thumb never hides the target line
    const aimY = py - 18;
    this.lastDragPt = [px, aimY];
    this._updateDragFocus(px, aimY);
    this._checkAutoScroll(px, aimY);
  }

  _endHandleDrag() {
    if (this.handleDrag) {
      const el = this.handleDrag.side === 'start' ? this.handleStartEl : this.handleEndEl;
      try { el.releasePointerCapture(this.handleDrag.pointerId); } catch {}
    }
    this.handleDrag = null;
    this.dragging = false;
    this.dragMode = 'char';
    this._stopAutoScroll();
    this._syncMirror();
    setTimeout(() => { if (this.hasSelection() && !this.dragging) this._syncMirror(); }, 0);
    this.host.scheduleRender();
  }

  _cmpPos(idx, a, b) {
    const ra = idx.byId.get(a.id), rb = idx.byId.get(b.id);
    if (!ra || !rb) return 0;
    if (ra.order !== rb.order) return ra.order - rb.order;
    return a.off - b.off;
  }

  onPointerDown(e, opts = {}) {
    if (e.button !== 0) return false;
    this.suppressLinkClick = false;
    this.touchUI = false;
    this._hideHandles();
    this.hideMenu();
    const [px, py] = this.host._pt(e);
    const idx = this._buildIndex();
    const pane = this._findPaneForPoint(idx, px, py);
    if (!pane || !pane.runs.length) {
      if (!e.shiftKey) this.clear();
      return false;
    }

    const hit = this._hitTestPane(pane, px, py, null);
    if (!hit) {
      if (!e.shiftKey) this.clear();
      return false;
    }

    // Shift+Click extends existing selection in same pane
    if (e.shiftKey && this.anchor && this.paneKey === pane.key) {
      this.focus = { id: hit.run.id, off: hit.off };
      this._syncMirror();
      this.host.scheduleRender();
      return true;
    }

    const now = performance.now();
    const sameSpot = (now - this.lastClick.ts) < 420 && Math.hypot(px - this.lastClick.x, py - this.lastClick.y) < 8;
    const count = (!opts.fromLink && sameSpot) ? ((this.lastClick.count % 3) + 1) : 1;
    this.lastClick = { ts: now, x: px, y: py, count };

    if (count === 2) {
      this._ensureRunMetrics(hit.run);
      const [s, en] = this._wordBounds(hit.run.text, hit.off);
      this.paneKey = pane.key;
      this.paneClip = { ...pane.clip };
      this.anchor = { id: hit.run.id, off: s };
      this.focus = { id: hit.run.id, off: en };
      this.originRange = { start: { id: hit.run.id, off: s }, end: { id: hit.run.id, off: en } };
      this.dragMode = 'word';
      this.dragging = true;
      this.pending = null;
      this.lastDragPt = [px, py];
      this._syncMirror();
      this.host.scheduleRender();
      return true;
    }
    if (count === 3) {
      const pb = this._paragraphBounds(pane, hit.run);
      this.paneKey = pane.key;
      this.paneClip = { ...pane.clip };
      this.anchor = pb.start;
      this.focus = pb.end;
      this.originRange = { start: { ...pb.start }, end: { ...pb.end } };
      this.dragMode = 'para';
      this.dragging = true;
      this.pending = null;
      this.lastDragPt = [px, py];
      this._syncMirror();
      this.host.scheduleRender();
      return true;
    }

    // Single press: arm pending drag (do not clear yet if fromLink until drag or click resolves)
    if (!opts.fromLink && this.hasSelection()) this.clear();
    this.dragMode = 'char';
    this.originRange = null;
    this.pending = {
      x: px, y: py, clientX: e.clientX, clientY: e.clientY,
      fromLink: !!opts.fromLink, paneKey: pane.key, paneClip: { ...pane.clip },
      anchor: { id: hit.run.id, off: hit.off }, anchorRail: hit.run.isRail,
    };
    this.lastDragPt = [px, py];
    return !opts.fromLink;
  }

  onPointerMove(e) {
    if (!this.pending && !this.dragging) return false;
    if (this.handleDrag) return true;
    const [px, py] = this.host._pt(e);
    this.lastDragPt = [px, py];
    if (this.pending && !this.dragging) {
      if (Math.hypot(e.clientX - this.pending.clientX, e.clientY - this.pending.clientY) < 4) return false;
      this.dragging = true;
      this.dragMode = 'char';
      this.originRange = null;
      this.paneKey = this.pending.paneKey;
      this.paneClip = this.pending.paneClip;
      this.anchor = this.pending.anchor;
      this.focus = { ...this.pending.anchor };
      if (this.pending.fromLink) this.suppressLinkClick = true;
      if (this.host.linkBridge) this.host.linkBridge.hide();
      this.host.canvas.style.cursor = 'text';
    }
    this._updateDragFocus(px, py);
    this._checkAutoScroll(px, py);
    return true;
  }

  onPointerUp() {
    if (this.handleDrag) { this._endHandleDrag(); return true; }
    const wasDragging = this.dragging;
    this.pending = null;
    this.dragging = false;
    this.dragMode = 'char';
    this.originRange = null;
    this._stopAutoScroll();
    if (this.suppressLinkClick) setTimeout(() => { this.suppressLinkClick = false; }, 0);
    if (wasDragging) {
      this._syncMirror();
      this.host.scheduleRender();
      return true;
    }
    return false;
  }

  _updateDragFocus(px, py) {
    const idx = this._buildIndex();
    const pane = idx.panes.find((p) => p.key === this.paneKey) || this._findPaneForPoint(idx, px, py);
    if (!pane) return;
    const anchorRun = this.anchor ? idx.byId.get(this.anchor.id) : null;
    const hit = this._hitTestPane(pane, px, py, anchorRun ? anchorRun.isRail : null);
    if (!hit) return;

    if (this.dragMode === 'word' && this.originRange) {
      this._ensureRunMetrics(hit.run);
      const [ws, we] = this._wordBounds(hit.run.text, hit.off);
      const curS = { id: hit.run.id, off: ws }, curE = { id: hit.run.id, off: we };
      let nextA, nextF;
      if (this._cmpPos(idx, curE, this.originRange.end) >= 0) {
        nextA = this.originRange.start;
        nextF = curE;
      } else if (this._cmpPos(idx, curS, this.originRange.start) <= 0) {
        nextA = this.originRange.end;
        nextF = curS;
      } else {
        nextA = this.originRange.start;
        nextF = this.originRange.end;
      }
      if (!this.anchor || !this.focus || this.anchor.id !== nextA.id || this.anchor.off !== nextA.off || this.focus.id !== nextF.id || this.focus.off !== nextF.off) {
        this.anchor = nextA;
        this.focus = nextF;
        this.host.scheduleRender();
      }
      return;
    }

    if (this.dragMode === 'para' && this.originRange) {
      const pb = this._paragraphBounds(pane, hit.run);
      let nextA, nextF;
      if (this._cmpPos(idx, pb.end, this.originRange.end) >= 0) {
        nextA = this.originRange.start;
        nextF = pb.end;
      } else {
        nextA = this.originRange.end;
        nextF = pb.start;
      }
      if (!this.anchor || !this.focus || this.anchor.id !== nextA.id || this.anchor.off !== nextA.off || this.focus.id !== nextF.id || this.focus.off !== nextF.off) {
        this.anchor = nextA;
        this.focus = nextF;
        this.host.scheduleRender();
      }
      return;
    }

    if (!this.focus || this.focus.id !== hit.run.id || this.focus.off !== hit.off) {
      this.focus = { id: hit.run.id, off: hit.off };
      this.host.scheduleRender();
    }
  }

  _checkAutoScroll(px, py) {
    if (!this.dragging || !this.paneClip) { this._stopAutoScroll(); return; }
    const c = this.paneClip;
    const margin = 24;
    const dy = py < c.y + margin ? Math.max(-28, Math.round((py - (c.y + margin)) * 0.45) - 4)
      : (py > c.y + c.h - margin ? Math.min(28, Math.round((py - (c.y + c.h - margin)) * 0.45) + 4) : 0);
    if (!dy) { this._stopAutoScroll(); return; }
    if (this.autoScrollRaf) return;
    const step = () => {
      this.autoScrollRaf = 0;
      if (!this.dragging || !this.paneClip || !this.host.ex) return;
      const [lx, ly] = this.lastDragPt, pc = this.paneClip;
      const d = ly < pc.y + margin ? Math.max(-28, Math.round((ly - (pc.y + margin)) * 0.45) - 4)
        : (ly > pc.y + pc.h - margin ? Math.min(28, Math.round((ly - (pc.y + pc.h - margin)) * 0.45) + 4) : 0);
      if (!d) return;
      const sx = Math.round(pc.x + pc.w * 0.5), sy = Math.round(pc.y + pc.h * 0.5);
      if (this.host.ex.lv_wheel(sx, sy, 0, d)) {
        this.host.render();
        this._updateDragFocus(lx, ly);
        this.autoScrollRaf = requestAnimationFrame(step);
      }
    };
    this.autoScrollRaf = requestAnimationFrame(step);
  }

  _stopAutoScroll() {
    if (this.autoScrollRaf) { cancelAnimationFrame(this.autoScrollRaf); this.autoScrollRaf = 0; }
  }

  selectAll() {
    const idx = this._buildIndex();
    if (!idx.panes.length) return false;
    let pane = this.paneKey ? idx.panes.find((p) => p.key === this.paneKey) : null;
    if (!pane || !pane.runs.length) {
      // Pick the largest pane by area (always the LexDoc article or primary reading pane)
      pane = [...idx.panes].filter((p) => p.runs.length > 0)
        .sort((a, b) => (b.clip.w * b.clip.h) - (a.clip.w * a.clip.h))[0];
    }
    if (!pane || !pane.runs.length) return false;
    const first = pane.runs[0], last = pane.runs[pane.runs.length - 1];
    this._ensureRunMetrics(last);
    this.paneKey = pane.key;
    this.paneClip = { ...pane.clip };
    this.anchor = { id: first.id, off: 0 };
    this.focus = { id: last.id, off: last.text.length };
    this._syncMirror();
    this.host.scheduleRender();
    return true;
  }

  _orderedRange() {
    if (!this.hasSelection()) return null;
    const idx = this._buildIndex();
    const aRun = idx.byId.get(this.anchor.id), fRun = idx.byId.get(this.focus.id);
    if (!aRun || !fRun || aRun.paneIdx !== fRun.paneIdx) return null;
    const pane = idx.panes[aRun.paneIdx];
    if (!pane) return null;
    const forward = aRun.order < fRun.order || (aRun.order === fRun.order && this.anchor.off <= this.focus.off);
    const sRun = forward ? aRun : fRun, eRun = forward ? fRun : aRun;
    const sOff = forward ? this.anchor.off : this.focus.off;
    const eOff = forward ? this.focus.off : this.anchor.off;
    return { pane, sRun, eRun, sOff, eOff };
  }

  getSelectedText() {
    const rng = this._orderedRange();
    if (!rng) return '';
    const { pane, sRun, eRun, sOff, eOff } = rng;
    let out = '', prev = null, lineStartX = sRun.x;
    for (let oi = sRun.order; oi <= eRun.order; oi++) {
      const r = pane.runs[oi];
      this._ensureRunMetrics(r);
      const c0 = oi === sRun.order ? Math.min(sOff, r.text.length) : 0;
      const c1 = oi === eRun.order ? Math.min(eOff, r.text.length) : r.text.length;
      if (c1 <= c0) continue;
      const slice = r.text.slice(c0, c1);
      if (prev) {
        const dy = r.y - prev.y;
        const maxSz = Math.max(r.sz, prev.sz);
        if (r.isRail !== prev.isRail) {
          out += '\n\n';
          lineStartX = r.x;
        } else if (Math.abs(dy) <= maxSz * 0.48) {
          const gx = r.x - (prev.x + prev.w);
          const endsSp = /\s$/.test(out), startsSp = /^\s/.test(slice);
          if (gx > maxSz * 1.25 && prev.text !== '•' && prev.text !== '-') out += '\t';
          else if (gx > r.sz * 0.16 && !endsSp && !startsSp) out += ' ';
        } else {
          const isMono = ((r.st & 4) !== 0) && ((prev.st & 4) !== 0);
          const isBullet = r.text === '•' || r.text === '-' || /^\d+\.$/.test(r.text);
          if (isMono) out += '\n';
          else if (dy > prev.sz * 2.05 || dy < -prev.sz) out += '\n\n';
          else if (isBullet || dy > prev.sz * 1.72 || Math.abs(r.x - lineStartX) > 14) out += '\n';
          else if (!/\s$/.test(out) && !/^\s/.test(slice)) out += ' ';
          lineStartX = r.x;
        }
      }
      out += slice;
      prev = r;
    }
    return out;
  }

  copySelection(showToast = false) {
    const txt = this.getSelectedText();
    if (!txt) return false;
    this._syncMirror();
    if (navigator.clipboard?.writeText) {
      navigator.clipboard.writeText(txt).catch(() => this._execCopyFallback(txt));
    } else {
      this._execCopyFallback(txt);
    }
    if (showToast) this._flashToast('Copied to clipboard');
    return true;
  }

  _execCopyFallback(txt) {
    try {
      const ta = document.createElement('textarea');
      ta.value = txt;
      ta.style.cssText = 'position:fixed;left:-9999px;top:0;opacity:0;';
      document.body.appendChild(ta);
      ta.focus(); ta.select();
      document.execCommand('copy');
      ta.remove();
    } catch {}
  }

  onContextMenu(e) {
    if (!this.hasSelection()) return false;
    e.preventDefault();
    const mw = 176, mh = 104;
    const x = Math.min(window.innerWidth - mw - 8, Math.max(8, e.clientX));
    const y = Math.min(window.innerHeight - mh - 8, Math.max(8, e.clientY));
    this.menuEl.style.left = `${x}px`;
    this.menuEl.style.top = `${y}px`;
    this.menuEl.style.display = 'block';
    return true;
  }

  _syncTouchUI(rng, active) {
    if (!this.touchUI || !rng) {
      this._hideHandles();
      if (!this.touchUI) this.pillEl.style.display = 'none';
      return;
    }
    const { sRun, eRun, sOff, eOff } = rng;
    this._ensureRunMetrics(sRun);
    this._ensureRunMetrics(eRun);
    const accent = active?.accent || '#3b82f6';
    const sx = sRun.x + this._measurePrefix(sRun, Math.min(sOff, sRun.text.length));
    const sy = sRun.y + sRun.sz * 1.32;
    const sVis = sRun.y + sRun.h >= sRun.cy && sRun.y <= sRun.cy + sRun.ch;
    if (sVis) {
      this.handleStartEl.style.left = `${Math.round(sx)}px`;
      this.handleStartEl.style.top = `${Math.round(sy)}px`;
      this.handleStartEl.dropEl.style.background = accent;
      this.handleStartEl.style.display = 'block';
    } else {
      this.handleStartEl.style.display = 'none';
    }

    const ex = eRun.x + this._measurePrefix(eRun, Math.min(eOff, eRun.text.length));
    const ey = eRun.y + eRun.sz * 1.32;
    const eVis = eRun.y + eRun.h >= eRun.cy && eRun.y <= eRun.cy + eRun.ch;
    if (eVis) {
      this.handleEndEl.style.left = `${Math.round(ex)}px`;
      this.handleEndEl.style.top = `${Math.round(ey)}px`;
      this.handleEndEl.dropEl.style.background = accent;
      this.handleEndEl.style.display = 'block';
    } else {
      this.handleEndEl.style.display = 'none';
    }

    if (this.dragging) {
      this.pillEl.style.display = 'none';
      return;
    }
    if (sVis || eVis) {
      const vw = this.host.viewW || 360;
      const anchorX = sVis && eVis ? (sx + ex) * 0.5 : (sVis ? sx : ex);
      const topY = sVis ? sRun.y : eRun.y;
      const botY = eVis ? ey : sy;
      const pillW = 176;
      const left = Math.max(8, Math.min(vw - pillW - 8, anchorX - pillW * 0.5));
      const top = topY > 46 ? (topY - 40) : Math.min((this.host.viewH || 640) - 44, botY + 26);
      this.pillEl.style.left = `${Math.round(left)}px`;
      this.pillEl.style.top = `${Math.round(top)}px`;
      this.pillEl.style.display = 'flex';
    } else {
      this.pillEl.style.display = 'none';
    }
  }

  draw(gl, prog, vao, vbo, locRes, locDpr, pw, ph, dpr) {
    const rng = this._orderedRange();
    if (!rng) { this._hideHandles(); return; }
    const { pane, sRun, eRun, sOff, eOff } = rng;
    const active = this.host.getActiveTheme();
    this._syncTouchUI(rng, active);
    const isLight = active ? active.isLight : (this.host.themeName === 'nordic' || this.host.themeName === 'sepia');
    const fillCol = hexToAbgrAlpha(active?.accent, isLight ? 0x42 : 0x5c, isLight ? 0x42cc6633 : 0x5cf6823b);

    const rawRects = [];
    for (let oi = sRun.order; oi <= eRun.order; oi++) {
      const r = pane.runs[oi];
      if (r.y + r.h < r.cy || r.y > r.cy + r.ch) continue;
      this._ensureRunMetrics(r);
      const c0 = oi === sRun.order ? Math.min(sOff, r.text.length) : 0;
      const c1 = oi === eRun.order ? Math.min(eOff, r.text.length) : r.text.length;
      if (c1 <= c0) continue;
      const x0 = r.x + this._measurePrefix(r, c0);
      const x1 = r.x + this._measurePrefix(r, c1);
      if (x1 <= x0) continue;
      rawRects.push({ x: x0, y: r.y - 1, w: x1 - x0, h: r.sz * 1.34, cx: r.cx, cy: r.cy, cw: r.cw, ch: r.ch });
    }
    if (!rawRects.length) return;
    // Merge adjacent inline runs on the same visual line into seamless highlight bars
    const rects = [rawRects[0]];
    for (let i = 1; i < rawRects.length; i++) {
      const cur = rawRects[i], prev = rects[rects.length - 1];
      if (Math.abs(cur.y - prev.y) <= 2.5 && Math.abs(cur.h - prev.h) <= 3.5
          && cur.x >= prev.x - 1 && cur.x <= prev.x + prev.w + 5
          && cur.cx === prev.cx && cur.cy === prev.cy && cur.cw === prev.cw && cur.ch === prev.ch) {
        const right = Math.max(prev.x + prev.w, cur.x + cur.w);
        prev.x = Math.min(prev.x, cur.x);
        prev.w = right - prev.x;
        prev.y = Math.min(prev.y, cur.y);
        prev.h = Math.max(prev.h, cur.h);
      } else {
        rects.push(cur);
      }
    }
    if (this.quadBuf.byteLength < rects.length * 52) this.quadBuf = new ArrayBuffer(rects.length * 52);
    const f32 = new Float32Array(this.quadBuf), u32 = new Uint32Array(this.quadBuf);
    for (let i = 0; i < rects.length; i++) {
      const m = rects[i], o = i * 13;
      f32[o] = m.x - 0.5; f32[o + 1] = m.y; f32[o + 2] = m.w + 1; f32[o + 3] = m.h;
      u32[o + 4] = fillCol; u32[o + 5] = 0;
      f32[o + 6] = 2.5; f32[o + 7] = 0;
      f32[o + 8] = m.cx; f32[o + 9] = m.cy; f32[o + 10] = m.cw; f32[o + 11] = m.ch;
      u32[o + 12] = 0;
    }
    gl.useProgram(prog);
    gl.uniform2f(locRes, pw, ph);
    gl.uniform1f(locDpr, dpr);
    gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, vbo);
    gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(this.quadBuf, 0, rects.length * 52), gl.STREAM_DRAW);
    gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, rects.length);
  }
}

