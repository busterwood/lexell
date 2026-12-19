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

export function buildMediaSlotEl(id, uri, state, onActivate) {
  const el = document.createElement('div');
  el.className = 'lv-slot lv-slot-video';
  const active = state >= 1;
  el.innerHTML = active
    ? `<div class="lv-slot-top"><span class="lv-pill lv-pill-ok">MEDIA ACTIVE · 16:9</span><span class="lv-uri">${esc(uri)}</span></div>
       <div class="lv-video-center"><div class="lv-play-btn lv-playing">❚❚</div><div class="lv-video-title">Playing: PODC 2000 Keynote — Eric Brewer</div><div class="lv-video-sub">Activated via click · Hardware-decoded video/mp4 track over https://</div></div>
       <div class="lv-video-bar"><span>11:42</span><div class="lv-scrub"><div class="lv-scrub-fill" style="width:44%"></div></div><span>42:18</span></div>`
    : `<div class="lv-slot-top"><span class="lv-pill">DEFER="CLICK" · UNMOUNTED</span><span class="lv-uri">${esc(uri)}</span></div>
       <div class="lv-video-center"><div class="lv-play-btn">▶</div><div class="lv-video-title">PODC 2000 Keynote — Brewer's CAP Conjecture</div><div class="lv-video-sub">Click poster frame to open video/mp4 stream (Zero-CLS 16:9)</div></div>
       <div class="lv-video-bar"><span>00:00</span><div class="lv-scrub"><div class="lv-scrub-fill" style="width:0%"></div></div><span>42:18</span></div>`;
  if (!active) {
    el.style.cursor = 'pointer';
    el.addEventListener('pointerdown', (e) => { e.stopPropagation(); onActivate(id); });
  }
  return el;
}

export function buildImageSlotEl(uri, w, h) {
  const el = document.createElement('div');
  el.className = 'lv-slot lv-slot-img';
  const reqW = Math.ceil(w * (window.devicePixelRatio || 1));
  el.innerHTML = `<div class="lv-slot-top"><span class="lv-pill lv-pill-ok">ZERO-CLS IMAGE · 16:9</span><span class="lv-uri">${esc(uri)}</span></div>
    <div class="lv-img-center"><strong>${Math.round(w)}×${Math.round(h)} CSS px</strong><span>Frustum pre-fetch target: req_w=${reqW} px (aspect locked in Pass 3A)</span></div>`;
  return el;
}

