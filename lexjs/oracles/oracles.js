// LexJS v5 Unified Mechanical-Sympathy JS Oracle Suite (28 archetypes)
// Exact 1:1 counterparts to oracles.c, runnable identically in node (V8) and lexjs-cli.
//
// Filtering & run count:
//   lexjs-cli: ./lexweb/out/lexjs-cli -e 'var __ORACLE_FILTER__="A14,ORACLE1";var __ORACLE_RUNS__=3;' lexjs/oracles/oracles.js
//   node:      node lexjs/oracles/oracles.js [--runs N] [A14,ORACLE1]
//
// Output (machine-parseable, one line per oracle):
//   ORACLE <name> <median_ms> <checksum>

const _now = (typeof performance !== 'undefined' && performance.now)
    ? function() { return performance.now(); }
    : function() { return Date.now(); };
const _print = (typeof print === 'function') ? print : console.log;

function _getArgs() {
    let filter = '';
    let runs = 3;
    if (typeof __ORACLE_FILTER__ === 'string') filter = __ORACLE_FILTER__;
    if (typeof __ORACLE_RUNS__ === 'number' && __ORACLE_RUNS__ >= 1) runs = __ORACLE_RUNS__ | 0;
    if (typeof process !== 'undefined' && process.argv) {
        const argv = process.argv;
        for (let i = 2; i < argv.length; i++) {
            if (argv[i] === '--runs' && i + 1 < argv.length) {
                runs = parseInt(argv[++i], 10) || 3;
            } else {
                filter = argv[i];
            }
        }
    }
    return { filter: filter, runs: runs };
}

const _cfg = _getArgs();
const _filterParts = _cfg.filter ? _cfg.filter.split(',') : null;

function _shouldRun(name) {
    if (_filterParts === null) return true;
    for (let i = 0; i < _filterParts.length; i++) {
        if (_filterParts[i] === name) return true;
    }
    return false;
}

function _median(arr) {
    const a = arr.slice().sort(function(x, y) { return x - y; });
    const n = a.length;
    if (n & 1) return a[n >> 1];
    return 0.5 * (a[(n >> 1) - 1] + a[n >> 1]);
}

function _emit(name, times, chk) {
    _print('ORACLE ' + name + ' ' + _median(times).toFixed(4) + ' ' + (chk >>> 0));
}

function _u32Round(x) {
    return (Math.round(x) | 0) >>> 0;
}

let _somSeed = 74755;
function _somNext() {
    _somSeed = ((_somSeed * 1309) + 13849) & 65535;
    return _somSeed;
}

// ============================================================
// A1a: SHA-256 64-round compression core
// ============================================================
function sha256_compress(f, b, g) {
    let h = f[0], k = f[1], l = f[2], n = f[3];
    let m = f[4], p = f[5], r = f[6], q = f[7];
    for (let c = 0; c < 64; c++) {
        let d;
        if (c < 16) {
            d = b[c];
        } else {
            const w0 = b[(c + 1) & 15];
            const w1 = b[(c + 14) & 15];
            d = b[c & 15] = (w0 >>> 7 ^ w0 >>> 18 ^ w0 >>> 3 ^ w0 << 25 ^ w0 << 14)
                          + (w1 >>> 17 ^ w1 >>> 19 ^ w1 >>> 10 ^ w1 << 15 ^ w1 << 13)
                          + b[c & 15] + b[(c + 9) & 15] | 0;
        }
        d = d + q + (m >>> 6 ^ m >>> 11 ^ m >>> 25 ^ m << 26 ^ m << 21 ^ m << 7) + (r ^ m & (p ^ r)) + g[c];
        q = r; r = p; p = m; m = n + d | 0;
        n = l; l = k; k = h;
        h = d + (k & l ^ n & (k ^ l)) + (k >>> 2 ^ k >>> 13 ^ k >>> 22 ^ k << 30 ^ k << 19 ^ k << 10) | 0;
    }
    f[0] = f[0] + h | 0; f[1] = f[1] + k | 0; f[2] = f[2] + l | 0; f[3] = f[3] + n | 0;
    f[4] = f[4] + m | 0; f[5] = f[5] + p | 0; f[6] = f[6] + r | 0; f[7] = f[7] + q | 0;
}

function run_A1a() {
    const f = new Array(8), b = new Array(16), g = new Array(64);
    for (let i = 0; i < 64; i++) g[i] = (0x428a2f98 + Math.imul(i, 0x1010101)) | 0;
    const ITERS = 50000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        f[0] = 0x6a09e667|0; f[1] = 0xbb67ae85|0; f[2] = 0x3c6ef372|0; f[3] = 0xa54ff53a|0;
        f[4] = 0x510e527f|0; f[5] = 0x9b05688c|0; f[6] = 0x1f83d9ab|0; f[7] = 0x5be0cd19|0;
        for (let i = 0; i < 16; i++) b[i] = Math.imul(i, 2654435761 | 0) | 0; // |0 avoids v4 JIT Math.imul >0x7fffffff bug
        const n = (r < 0) ? 200 : ITERS;
        const t0 = _now();
        for (let it = 0; it < n; it++) sha256_compress(f, b, g);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = f[0] >>> 0; }
    }
    _emit('A1a', times, chk);
}

// ============================================================
// A1b: Crypto am3 BigInt mul-add
// ============================================================
function am3_kernel(self, i, x, w, j, c, n) {
    const xl = x & 0x3fff, xh = x >> 14;
    while (--n >= 0) {
        let l = self[i] & 0x3fff;
        const h = self[i++] >> 14;
        const m = xh * l + h * xl;
        l = xl * l + ((m & 0x3fff) << 14) + w[j] + c;
        c = (l >> 28) + (m >> 14) + xh * h;
        w[j++] = l & 0xfffffff;
    }
    return c;
}

function run_A1b() {
    const selfA = new Array(64), wA = new Array(128);
    for (let i = 0; i < 64; i++) selfA[i] = (i * 1234567) & 0xfffffff;
    const ITERS = 200000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < 128; i++) wA[i] = 0;
        let acc = 0;
        const n = (r < 0) ? 200 : ITERS;
        const t0 = _now();
        for (let it = 0; it < n; it++) acc ^= am3_kernel(selfA, 0, 0x1234567 + (it & 255), wA, 0, 0, 64);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = (acc ^ wA[32]) >>> 0; }
    }
    _emit('A1b', times, chk);
}

// ============================================================
// A2: Polymorphic 3-shape OOP dispatch
// ============================================================
function ObjA(a, b, c) { this.a = a; this.b = b; this.c = c; }
ObjA.prototype.step = function() { this.a += this.b * 0.5; return this.a; };
function ObjB(a, b, c) { this.b = b; this.c = c; this.a = a; }
ObjB.prototype.step = function() { this.b += this.c * 0.25; return this.b; };
function ObjC(a, b, c) { this.c = c; this.a = a; this.b = b; }
ObjC.prototype.step = function() { this.c += this.a * 0.125; return this.c; };

function poly_dispatch2(objs, n) {
    let sum = 0.0;
    for (let i = 0; i < n; i++) sum += objs[i].step();
    return sum;
}

function run_A2() {
    const N = 4096, ITERS = 4000;
    const objs = new Array(N);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N; i++) {
            const m = i % 3;
            objs[i] = (m === 0) ? new ObjA(1.0, 2.0, 3.0) : (m === 1) ? new ObjB(1.0, 2.0, 3.0) : new ObjC(1.0, 2.0, 3.0);
        }
        const iters = (r < 0) ? 10 : ITERS;
        let sum = 0.0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) sum += poly_dispatch2(objs, N);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = _u32Round(sum); }
    }
    _emit('A2', times, chk);
}

// ============================================================
// A3: 2D Gauss-Seidel Stencil (NavierStokes lin_solve)
// ============================================================
function set_bnd_dummy(x, W) {
    x[0] = x[1];
    x[W + 1] = x[W];
}

function stencil_kernel(x, x0, a, invC, W, H) {
    const rowSize = W + 2;
    for (let k = 0; k < 20; k++) {
        for (let j = 1; j <= H; j++) {
            const lastRow = (j - 1) * rowSize;
            const curRow = j * rowSize;
            const nextRow = (j + 1) * rowSize;
            let lastX = x[curRow];
            for (let i = 1; i <= W; i++) {
                lastX = x[curRow + i] = (x0[curRow + i] + a * (lastX + x[curRow + i + 1] + x[lastRow + i] + x[nextRow + i])) * invC;
            }
        }
        set_bnd_dummy(x, W);
    }
}

function run_A3() {
    const W = 128, H = 128, SZ = (W + 2) * (H + 2), ITERS = 20;
    const x = new Array(SZ), x0 = new Array(SZ);
    for (let i = 0; i < SZ; i++) x0[i] = (i & 15) * 0.1;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < SZ; i++) x[i] = 0.0;
        const iters = (r < 0) ? 1 : ITERS;
        const t0 = _now();
        for (let it = 0; it < iters; it++) stencil_kernel(x, x0, 0.25, 0.5, W, H);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = _u32Round(x[65 * 130 + 65] * 10000.0); }
    }
    _emit('A3', times, chk);
}

// ============================================================
// A4: Shuffled Binary Tree Pointer-Chasing
// ============================================================
function TreeNode(v) { this.left = null; this.right = null; this.val = v; }

function walk_tree(root, queries, nq) {
    let sum = 0;
    for (let i = 0; i < nq; i++) {
        let q = queries[i];
        let cur = root;
        for (let d = 0; d < 16; d++) {
            cur = (q & 1) ? cur.right : cur.left;
            q >>>= 1;
        }
        sum = (sum + cur.val) | 0;
    }
    return sum >>> 0;
}

function run_A4() {
    const N = (1 << 17) - 1;
    const NQ = 400000;
    const nodes = new Array(N), perm = new Array(N);
    for (let i = 0; i < N; i++) { nodes[i] = new TreeNode(i & 255); perm[i] = i; }
    let rng = 0x12345678 | 0;
    for (let i = N - 1; i > 0; i--) {
        rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
        const j = (rng >>> 0) % (i + 1);
        const tmp = perm[i]; perm[i] = perm[j]; perm[j] = tmp;
    }
    for (let i = 0; i < N; i++) {
        const pi = perm[i];
        nodes[pi].val = i & 255;
        const l = 2 * i + 1, r = 2 * i + 2;
        if (l < N) nodes[pi].left = nodes[perm[l]];
        if (r < N) nodes[pi].right = nodes[perm[r]];
    }
    const qs = new Array(NQ);
    for (let i = 0; i < NQ; i++) {
        rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
        qs[i] = rng & 0x7fffffff;
    }
    const root = nodes[perm[0]];
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const nq = (r < 0) ? 1000 : NQ;
        const t0 = _now();
        const s = walk_tree(root, qs, nq);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A4', times, chk);
}

// ============================================================
// A5: Flat ASCII Scanner / Tokenizer
// ============================================================
function scan_ascii(s) {
    let toks = 0;
    const n = s.length;
    for (let i = 0; i < n; i++) {
        const ch = s.charCodeAt(i);
        switch (ch) {
            case 123: toks = (toks + 1) | 0; break;
            case 125: toks = (toks + 2) | 0; break;
            case 91:  toks = (toks + 3) | 0; break;
            case 93:  toks = (toks + 4) | 0; break;
            case 58:  toks = (toks + 5) | 0; break;
            case 44:  toks = (toks + 6) | 0; break;
            case 34:  toks = (toks + 7) | 0; break;
            case 32: case 10: case 9: break;
            default: toks = (toks + (ch & 7)) | 0; break;
        }
    }
    return toks >>> 0;
}

function run_A5() {
    const pat = '{"id":12345,"name":"alpha","vals":[1,2,3,4,5],"ok":true}\n';
    const parts = [];
    for (let i = 0; i < 1800; i++) parts.push(pat);
    const sbuf = parts.join('').substring(0, 100000);
    const ITERS = 200;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 2 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) sum = (sum + scan_ascii(sbuf)) | 0;
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A5', times, chk);
}

// ============================================================
// A6: Sieve of Eratosthenes
// ============================================================
function a6_sieve(flags, size) {
    let primeCount = 0;
    for (let i = 2; i <= size; i += 1) {
        if (flags[i - 1]) {
            primeCount += 1;
            let k = i + i;
            while (k <= size) {
                flags[k - 1] = false;
                k += i;
            }
        }
    }
    return primeCount;
}

function run_A6() {
    const flags = new Array(5000);
    const ITERS = 2000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 10 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) {
            for (let i = 0; i < 5000; i++) flags[i] = true;
            sum = (sum + a6_sieve(flags, 5000)) | 0;
        }
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A6', times, chk);
}

// ============================================================
// A7: OOP Diamond Field Updates (Bounce)
// ============================================================
class SomRandom {
    constructor() { this.seed = 74755; }
    next() {
        this.seed = ((this.seed * 1309) + 13849) & 65535;
        return this.seed;
    }
}

class Ball {
    constructor(rnd) {
        this.x = rnd.next() % 500;
        this.y = rnd.next() % 500;
        this.xVel = (rnd.next() % 300) - 150;
        this.yVel = (rnd.next() % 300) - 150;
    }
    bounce() {
        let bounced = false;
        this.x += this.xVel;
        this.y += this.yVel;
        if (this.x > 500) { this.x = 500; this.xVel = -Math.abs(this.xVel); bounced = true; }
        if (this.x < 0)   { this.x = 0;   this.xVel =  Math.abs(this.xVel); bounced = true; }
        if (this.y > 500) { this.y = 500; this.yVel = -Math.abs(this.yVel); bounced = true; }
        if (this.y < 0)   { this.y = 0;   this.yVel =  Math.abs(this.yVel); bounced = true; }
        return bounced;
    }
}

function run_A7() {
    const balls = new Array(100);
    const ITERS = 1000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 10 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) {
            const rnd = new SomRandom();
            for (let i = 0; i < 100; i++) balls[i] = new Ball(rnd);
            for (let s = 0; s < 50; s++) {
                for (let i = 0; i < 100; i++) {
                    if (balls[i].bounce()) sum++;
                }
            }
        }
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A7', times, chk);
}

// ============================================================
// A8: Bump-Pointer Small Array Allocation Tree (Storage)
// ============================================================
class StorageBench {
    constructor() { this.count = 0; this.leafSum = 0; }
    buildTreeDepth(depth, rnd) {
        this.count += 1;
        if (depth === 1) {
            const leaf = new Array((rnd.next() % 10) + 1);
            this.leafSum += leaf.length;
            return leaf;
        }
        const arr = new Array(4);
        for (let i = 0; i < 4; i += 1) arr[i] = this.buildTreeDepth(depth - 1, rnd);
        return arr;
    }
}

function run_A8() {
    const st = new StorageBench();
    const ITERS = 200;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 2 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) {
            const rnd = new SomRandom();
            st.count = 0; st.leafSum = 0;
            st.buildTreeDepth(7, rnd);
            sum += st.leafSum;
        }
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A8', times, chk);
}

// ============================================================
// A9: 2D Closure-Captured Project Stencil (NavierStokes)
// ============================================================
function makeFluid(w, h) {
    const width = w, height = h, rowSize = w + 2;
    function projectPass(u, v, p, div) {
        const scale = -0.5 / 128.0;
        for (let j = 1; j <= height; j++) {
            const row = j * rowSize;
            let prevRow = (j - 1) * rowSize;
            let prevVal = row - 1;
            let curRow = row;
            let nextVal = row + 1;
            let nextRow = (j + 1) * rowSize;
            for (let i = 1; i <= width; i++) {
                div[++curRow] = scale * (u[++nextVal] - u[++prevVal] + v[++nextRow] - v[++prevRow]);
                p[curRow] = 0.0;
            }
        }
    }
    return projectPass;
}

function run_A9() {
    const N = 130 * 130, ITERS = 1200;
    const u = new Array(N), v = new Array(N), p = new Array(N), div = new Array(N);
    for (let i = 0; i < N; i++) { u[i] = (i & 7) * 0.1; v[i] = (i & 15) * 0.05; }
    const fn = makeFluid(128, 128);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N; i++) { p[i] = 0.0; div[i] = 0.0; }
        const iters = (r < 0) ? 10 : ITERS;
        const t0 = _now();
        for (let it = 0; it < iters; it++) fn(u, v, p, div);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = _u32Round(div[131] * 100000000.0); }
    }
    _emit('A9', times, chk);
}

// ============================================================
// A10: zlib adler32 (bh) 16-unrolled Uint8Array
// ============================================================
function makeAdler(d) {
    function bh(a, b, c) {
        a = a | 0; b = b | 0; c = c | 0;
        var e = 0, f = 0, g = 0, h = 0, i = 0, j = 0, k = 0, l = 0, m = 0, n = 0, o = 0, p = 0, q = 0, r = 0, s = 0, t = 0, u = 0, v = 0, w = 0, x = 0, y = 0, z = 0, A = 0, B = 0, C = 0, D = 0, E = 0, F = 0, G = 0, H = 0, I = 0, J = 0, K = 0, L = 0, M = 0, N = 0, O = 0, P = 0, Q = 0, R = 0, S = 0, T = 0, U = 0, V = 0;
        e = a >>> 16; f = a & 65535;
        if ((c | 0) == 1) {
            a = (d[b] | 0) + f | 0;
            g = a >>> 0 > 65520 ? a - 65521 | 0 : a;
            a = g + e | 0;
            h = (a >>> 0 > 65520 ? a + 15 | 0 : a) << 16 | g;
            return h | 0;
        }
        if (c >>> 0 < 16) {
            if ((c | 0) == 0) { i = f; j = e; } else {
                g = f; a = b; k = c; l = e;
                while (1) {
                    m = k - 1 | 0; n = (d[a] | 0) + g | 0; o = n + l | 0;
                    if ((m | 0) == 0) { i = n; j = o; break; } else { g = n; a = a + 1 | 0; k = m; l = o; }
                }
            }
            h = (j >>> 0) % 65521 >>> 0 << 16 | (i >>> 0 > 65520 ? i - 65521 | 0 : i);
            return h | 0;
        }
        do {
            if (c >>> 0 > 5551) {
                i = f; j = b; l = c; k = e;
                do {
                    l = l - 5552 | 0; a = 347; g = k; o = j; m = i;
                    while (1) {
                        n = (d[o] | 0) + m | 0; p = n + (d[o + 1 | 0] | 0) | 0;
                        q = p + (d[o + 2 | 0] | 0) | 0; r = q + (d[o + 3 | 0] | 0) | 0;
                        s = r + (d[o + 4 | 0] | 0) | 0; t = s + (d[o + 5 | 0] | 0) | 0;
                        u = t + (d[o + 6 | 0] | 0) | 0; v = u + (d[o + 7 | 0] | 0) | 0;
                        w = v + (d[o + 8 | 0] | 0) | 0; x = w + (d[o + 9 | 0] | 0) | 0;
                        y = x + (d[o + 10 | 0] | 0) | 0; z = y + (d[o + 11 | 0] | 0) | 0;
                        A = z + (d[o + 12 | 0] | 0) | 0; B = A + (d[o + 13 | 0] | 0) | 0;
                        C = B + (d[o + 14 | 0] | 0) | 0; D = C + (d[o + 15 | 0] | 0) | 0;
                        E = n + g + p + q + r + s + t + u + v + w + x + y + z + A + B + C + D | 0;
                        C = a - 1 | 0;
                        if ((C | 0) == 0) { break; } else { a = C; g = E; o = o + 16 | 0; m = D; }
                    }
                    j = j + 5552 | 0;
                    i = (D >>> 0) % 65521 >>> 0;
                    k = (E >>> 0) % 65521 >>> 0;
                } while (l >>> 0 > 5551);
                if ((l | 0) == 0) { F = k; G = i; break; }
                if (l >>> 0 > 15) { H = i; I = j; J = l; K = k; L = 1260; }
                else { M = i; N = j; O = l; P = k; L = 1261; }
            } else { H = f; I = b; J = c; K = e; L = 1260; }
        } while (0);
        if ((L | 0) == 1260) {
            while (1) {
                L = 0; Q = J - 16 | 0;
                e = (d[I] | 0) + H | 0; c = e + (d[I + 1 | 0] | 0) | 0;
                b = c + (d[I + 2 | 0] | 0) | 0; f = b + (d[I + 3 | 0] | 0) | 0;
                E = f + (d[I + 4 | 0] | 0) | 0; D = E + (d[I + 5 | 0] | 0) | 0;
                m = D + (d[I + 6 | 0] | 0) | 0; o = m + (d[I + 7 | 0] | 0) | 0;
                g = o + (d[I + 8 | 0] | 0) | 0; a = g + (d[I + 9 | 0] | 0) | 0;
                C = a + (d[I + 10 | 0] | 0) | 0; B = C + (d[I + 11 | 0] | 0) | 0;
                A = B + (d[I + 12 | 0] | 0) | 0; z = A + (d[I + 13 | 0] | 0) | 0;
                y = z + (d[I + 14 | 0] | 0) | 0; R = y + (d[I + 15 | 0] | 0) | 0;
                S = e + K + c + b + f + E + D + m + o + g + a + C + B + A + z + y + R | 0;
                T = I + 16 | 0;
                if (Q >>> 0 > 15) { H = R; I = T; J = Q; K = S; L = 1260; } else { break; }
            }
            if ((Q | 0) == 0) { U = R; V = S; L = 1262; }
            else { M = R; N = T; O = Q; P = S; L = 1261; }
        }
        if ((L | 0) == 1261) {
            while (1) {
                L = 0; S = O - 1 | 0; Q = (d[N] | 0) + M | 0; T = Q + P | 0;
                if ((S | 0) == 0) { U = Q; V = T; L = 1262; break; }
                else { M = Q; N = N + 1 | 0; O = S; P = T; L = 1261; }
            }
        }
        if ((L | 0) == 1262) { F = (V >>> 0) % 65521 >>> 0; G = (U >>> 0) % 65521 >>> 0; }
        h = F << 16 | G;
        return h | 0;
    }
    return bh;
}

function run_A10() {
    const buf = new Uint8Array(65536);
    for (let i = 0; i < 65536; i++) buf[i] = (i * 73 + 19) & 255;
    const adler = makeAdler(buf);
    const ITERS = 1200;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 10 : ITERS;
        let s = 1;
        const t0 = _now();
        for (let it = 0; it < iters; it++) s = adler(s, 0, 65536);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s >>> 0; }
    }
    _emit('A10', times, chk);
}

// ============================================================
// A11: Havlak-style Vector resize churn
// ============================================================
class Vec {
    constructor(cap) { this.arr = new Array(cap); this.len = 0; }
    append(v) {
        if (this.len >= this.arr.length) {
            const old = this.arr;
            const n = old.length;
            const na = new Array(n * 2);
            for (let k = 0; k < n; k++) na[k] = old[k];
            this.arr = na;
        }
        this.arr[this.len] = v;
        this.len += 1;
    }
}

function a11_resize_churn(rounds) {
    let sum = 0;
    for (let r = 0; r < rounds; r++) {
        const v = new Vec(16);
        for (let i = 0; i < 600; i++) v.append(i ^ r);
        sum = (sum + v.arr[599]) | 0;
    }
    return sum >>> 0;
}

function run_A11() {
    const ROUNDS = 3200;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const rounds = (r < 0) ? 20 : ROUNDS;
        const t0 = _now();
        const s = a11_resize_churn(rounds);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A11', times, chk);
}

// ============================================================
// A12: Richards Scheduler loop
// ============================================================
class Task {
    constructor(link, id, holding, waiting, pending, count) {
        this.link = link; this.id = id;
        this.holding = holding; this.waiting = waiting;
        this.pending = pending; this.count = count;
    }
    isHoldingOrWaiting() { return this.holding || (!this.pending && this.waiting); }
    run(head) {
        this.count -= 1;
        if (this.count <= 0) this.holding = true;
        return this.link ? this.link : head;
    }
}

class Sched {
    constructor(head) { this.head = head; this.cur = null; this.ran = 0; }
    schedule() {
        this.head.count = 20000;
        this.head.holding = false;
        this.cur = this.head;
        while (this.cur !== null) {
            if (this.cur.isHoldingOrWaiting()) {
                this.cur = this.cur.link;
                if (this.cur === this.head && this.head.holding) break;
            } else {
                this.ran += 1;
                this.cur = this.cur.run(this.head);
            }
        }
    }
}

function run_A12() {
    const ITERS = 150;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const t3 = new Task(null, 3, true, false, false, 0);
        const t2 = new Task(t3, 2, false, true, false, 0);
        const t1 = new Task(t2, 1, false, false, true, 20000);
        t3.link = t1;
        const sched = new Sched(t1);
        const iters = (r < 0) ? 3 : ITERS;
        const t0 = _now();
        for (let it = 0; it < iters; it++) sched.schedule();
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sched.ran >>> 0; }
    }
    _emit('A12', times, chk);
}

// ============================================================
// A13: asm.js LZ77 longest_match + HEAP32[p>>2] + HEAPU8
// ============================================================
function makeA13(buf) {
    const HEAPU8 = new Uint8Array(buf);
    const HEAP32 = new Int32Array(buf);
    function lz77(winBase, prevBase, n) {
        winBase = winBase | 0; prevBase = prevBase | 0; n = n | 0;
        let total = 0, pos = 256;
        const limit = (n - 260) | 0;
        while ((pos | 0) < (limit | 0)) {
            let cur = HEAP32[(prevBase + ((pos & 32767) << 2)) >> 2] | 0;
            let best = 2, chain = 16;
            const s0 = HEAPU8[winBase + pos | 0] | 0;
            const s1 = HEAPU8[winBase + pos + 1 | 0] | 0;
            let se = HEAPU8[winBase + pos + best | 0] | 0;
            while ((cur | 0) > 0 && (chain | 0) > 0) {
                const m = (winBase + cur) | 0;
                if ((HEAPU8[m + best | 0] | 0) == (se | 0) &&
                    (HEAPU8[m | 0] | 0) == (s0 | 0) &&
                    (HEAPU8[m + 1 | 0] | 0) == (s1 | 0)) {
                    let k = 2;
                    while ((k | 0) < 64 && (HEAPU8[winBase + pos + k | 0] | 0) == (HEAPU8[m + k | 0] | 0)) {
                        k = (k + 1) | 0;
                    }
                    if ((k | 0) > (best | 0)) {
                        best = k;
                        se = HEAPU8[winBase + pos + best | 0] | 0;
                        if ((best | 0) >= 64) break;
                    }
                }
                cur = HEAP32[(prevBase + ((cur & 32767) << 2)) >> 2] | 0;
                chain = (chain - 1) | 0;
            }
            total = (total + best) | 0;
            pos = (pos + 4) | 0;
        }
        return total | 0;
    }
    return lz77;
}

function run_A13() {
    const ab = new ArrayBuffer(262144);
    const h8 = new Uint8Array(ab), h32 = new Int32Array(ab);
    const winBase = 0, prevBase = 131072, n13 = 65536;
    for (let i = 0; i < n13; i++) h8[winBase + i] = ((i * 13 + (i >> 3) * 7) & 31);
    const head = new Int32Array(1024);
    for (let i = 0; i < n13 - 2; i++) {
        const h = ((h8[i] << 5) ^ h8[i + 1]) & 1023;
        h32[(prevBase + ((i & 32767) << 2)) >> 2] = head[h];
        head[h] = i;
    }
    const lz77 = makeA13(ab);
    const ITERS = 30;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 1 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) sum = (sum + lz77(winBase, prevBase, n13)) | 0;
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A13', times, chk);
}

// ============================================================
// A14: Box2D-style Vec2 temporaries (escape analysis / SR)
// ============================================================
class Vec2 {
    constructor(x, y) { this.x = x; this.y = y; }
    add(o) { return new Vec2(this.x + o.x, this.y + o.y); }
    sub(o) { return new Vec2(this.x - o.x, this.y - o.y); }
    scale(s) { return new Vec2(this.x * s, this.y * s); }
    dot(o) { return this.x * o.x + this.y * o.y; }
}

function a14_vec2_solver(px, py, vx, vy, n, iters) {
    let acc = 0.0;
    const nrm = new Vec2(0.6, 0.8);
    for (let it = 0; it < iters; it++) {
        for (let i = 0; i < n; i++) {
            const p = new Vec2(px[i], py[i]);
            const v = new Vec2(vx[i], vy[i]);
            const dv = v.sub(nrm.scale(v.dot(nrm) * 0.05));
            const np = p.add(dv.scale(0.016));
            px[i] = np.x; py[i] = np.y;
            vx[i] = dv.x; vy[i] = dv.y;
            acc += np.x + np.y;
        }
    }
    return acc;
}

function run_A14() {
    const N = 1024, ITERS = 4000;
    const px = new Float64Array(N), py = new Float64Array(N);
    const vx = new Float64Array(N), vy = new Float64Array(N);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N; i++) { px[i] = i * 0.1; py[i] = i * 0.2; vx[i] = 1.5; vy[i] = -0.5; }
        const iters = (r < 0) ? 10 : ITERS;
        const t0 = _now();
        const acc = a14_vec2_solver(px, py, vx, vy, N, iters);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = _u32Round(acc * 100.0); }
    }
    _emit('A14', times, chk);
}

// ============================================================
// A14b: RayTrace/Box2D conditional-branch SR with live array guards
// ============================================================
class HitVec {
    constructor(x, y, z) { this.x = x; this.y = y; this.z = z; }
}
class HitInfo {
    constructor(isHit, dist, nx, ny) {
        this.isHit = isHit;
        this.dist = dist;
        this.nx = nx;
        this.ny = ny;
    }
}

function a14b_ray_hit(px, py, pz, best, out, n, iters) {
    let acc = 0.0;
    const cx = 1.5, cy = -0.5, cz = 2.0;
    for (let it = 0; it < iters; it++) {
        const shift = (it & 7) * 0.25;
        for (let i = 0; i < n; i++) {
            const d = new HitVec(px[i] - cx + shift, py[i] - cy, pz[i] - cz);
            const info = new HitInfo(false, 0.0, 0.0, 0.0);
            const len2 = d.x * d.x + d.y * d.y + d.z * d.z;
            const t = len2 * 0.05;
            if (t > 0.0 && t < best[i]) {
                const inv = 1.0 / (t + 1.0);
                info.isHit = true;
                info.dist = t;
                info.nx = d.x * inv;
                info.ny = d.y * inv;
            }
            if (info.isHit) {
                acc += info.dist + info.nx * d.x + info.ny * d.y;
                out[i] = info.dist;
            }
        }
    }
    return acc;
}

function run_A14b() {
    const N = 1024, ITERS = 3000;
    const px = new Float64Array(N), py = new Float64Array(N), pz = new Float64Array(N);
    const best = new Array(N), out = new Array(N);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N; i++) {
            px[i] = (i & 31) * 0.25;
            py[i] = ((i >> 5) & 31) * 0.25;
            pz[i] = (i & 7) * 0.5;
            best[i] = 1.0 + (i & 15) * 0.2;
            out[i] = 0.0;
        }
        const iters = (r < 0) ? 10 : ITERS;
        const t0 = _now();
        let acc = a14b_ray_hit(px, py, pz, best, out, N, iters);
        for (let i = 0; i < N; i++) acc += out[i];
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = _u32Round(acc * 100.0); }
    }
    _emit('A14b', times, chk);
}

// ============================================================
// A15: 4-way polymorphic OOP execute() dispatch
// ============================================================
class AddC {
    constructor(a, b) { this.a = a; this.b = b; this.c = 0; }
    execute() { this.c = (this.a + this.b) | 0; this.a = (this.a + 1) & 1023; return this.c; }
}
class ScaleC {
    constructor(a, b) { this.a = a; this.b = b; this.c = 0; this.s = 3; }
    execute() { this.c = (this.a * this.s + this.b) | 0; this.a = (this.a + 1) & 1023; return this.c; }
}
class SubC {
    constructor(a, b) { this.a = a; this.b = b; this.c = 0; this.tag = 2; }
    execute() { this.c = (this.a - this.b) | 0; this.a = (this.a + 1) & 1023; return this.c; }
}
class XorC {
    constructor(a, b) { this.a = a; this.b = b; this.c = 0; this.x = 1; this.y = 2; }
    execute() { this.c = ((this.a ^ this.b) + this.x) | 0; this.a = (this.a + 1) & 1023; return this.c; }
}

function a15_poly_dispatch(cs, n, iters) {
    let sum = 0;
    for (let it = 0; it < iters; it++) {
        for (let i = 0; i < n; i++) sum = (sum + cs[i].execute()) | 0;
    }
    return sum >>> 0;
}

function run_A15() {
    const N = 1024, ITERS = 4000;
    const cs = new Array(N);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N; i++) {
            const k = i & 3;
            if (k === 0) cs[i] = new AddC(i, (i * 7) & 255);
            else if (k === 1) cs[i] = new ScaleC(i, (i * 7) & 255);
            else if (k === 2) cs[i] = new SubC(i, (i * 7) & 255);
            else cs[i] = new XorC(i, (i * 7) & 255);
        }
        const iters = (r < 0) ? 10 : ITERS;
        const t0 = _now();
        const s = a15_poly_dispatch(cs, N, iters);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A15', times, chk);
}

// ============================================================
// A16: Generational aging-nursery graph churn
// ============================================================
class ChurnNode {
    constructor(id, count, kids) { this.id = id; this.count = count; this.kids = kids; }
}

function a16_churn(rounds) {
    let sum = 0;
    const ring = new Array(2048);
    for (let i = 0; i < 2048; i++) ring[i] = null;
    for (let r = 0; r < rounds; r++) {
        for (let i = 0; i < 512; i++) {
            const slot = (r * 37 + i) & 2047;
            const tmp = { x: i, y: r };
            const kids = [i + r, i + 1 + r, i + 2 + r, i + 3 + r];
            const nd = new ChurnNode(tmp.x, i & 3, kids);
            ring[slot] = nd;
            sum = (sum + nd.kids[3]) | 0;
        }
    }
    return sum >>> 0;
}

function run_A16() {
    const ROUNDS = 2000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const rounds = (r < 0) ? 20 : ROUNDS;
        const t0 = _now();
        const s = a16_churn(rounds);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A16', times, chk);
}

// ============================================================
// A17: Megamorphic AST Walk (8 distinct shapes + string-keyed lookup)
// ============================================================
function AstLit(v, l, r, t, e)  { this.kind = 0; this.val = v; this.left = l; this.right = r; this.tag = t; this.extra = e; }
function AstAdd(v, l, r, t, e)  { this.val = v; this.kind = 1; this.right = r; this.left = l; this.tag = t; this.extra = e; this.e1 = 1; }
function AstSub(v, l, r, t, e)  { this.left = l; this.val = v; this.kind = 2; this.tag = t; this.right = r; this.extra = e; this.e2 = 2; }
function AstMul(v, l, r, t, e)  { this.right = r; this.tag = t; this.left = l; this.kind = 3; this.val = v; this.extra = e; this.e3 = 3; }
function AstNeg(v, l, r, t, e)  { this.tag = t; this.kind = 4; this.val = v; this.extra = e; this.left = l; this.right = r; this.e4 = 4; }
function AstCall(v, l, r, t, e) { this.extra = e; this.kind = 5; this.left = l; this.right = r; this.val = v; this.tag = t; this.e5 = 5; }
function AstRef(v, l, r, t, e)  { this.kind = 6; this.right = r; this.val = v; this.left = l; this.extra = e; this.tag = t; this.e6 = 6; }
function AstTern(v, l, r, t, e) { this.val = v; this.left = l; this.extra = e; this.kind = 7; this.tag = t; this.right = r; this.e7 = 7; }

const _a17Tags = ['lit', 'add', 'sub', 'mul', 'neg', 'call', 'ref', 'tern'];
const _a17Weights = { lit: 1, add: 2, sub: 3, mul: 5, neg: 7, call: 11, ref: 13, tern: 17 };
let _a17Rng = 0x9e3779b9 | 0;
function _a17Rand() {
    _a17Rng = (Math.imul(_a17Rng, 1664525) + 1013904223) | 0;
    return _a17Rng >>> 0;
}

function a17_build(depth) {
    const kind = _a17Rand() & 7;
    const val = _a17Rand() & 255;
    const extra = (kind * 17 + val) & 127;
    const tag = _a17Tags[kind];
    let left = null, right = null;
    if (depth > 0) {
        left = a17_build(depth - 1);
        right = a17_build(depth - 1);
    }
    switch (kind) {
        case 0: return new AstLit(val, left, right, tag, extra);
        case 1: return new AstAdd(val, left, right, tag, extra);
        case 2: return new AstSub(val, left, right, tag, extra);
        case 3: return new AstMul(val, left, right, tag, extra);
        case 4: return new AstNeg(val, left, right, tag, extra);
        case 5: return new AstCall(val, left, right, tag, extra);
        case 6: return new AstRef(val, left, right, tag, extra);
        default: return new AstTern(val, left, right, tag, extra);
    }
}

function a17_walk(nd) {
    if (nd === null) return 0;
    const lv = a17_walk(nd.left) | 0;
    const rv = a17_walk(nd.right) | 0;
    const v = nd.val | 0;
    const w = _a17Weights[nd.tag] | 0;
    switch (nd.kind) {
        case 0: return (v + w) | 0;
        case 1: return (lv + rv + w + v) | 0;
        case 2: return ((lv - rv) + w + (nd.extra | 0)) | 0;
        case 3: return (Math.imul(lv, 3) + rv + w) | 0;
        case 4: return ((-lv) + v + w) | 0;
        case 5: return ((lv ^ rv) + w + (nd.extra | 0)) | 0;
        case 6: return ((lv + v) ^ (rv + w)) | 0;
        default: return (((v & 1) ? lv : rv) + w + (nd.extra | 0)) | 0;
    }
}

function run_A17() {
    _a17Rng = 0x9e3779b9 | 0;
    const root = a17_build(10);
    const ITERS = 240;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 4 : ITERS;
        let sum = 0;
        const t0 = _now();
        for (let it = 0; it < iters; it++) sum = (sum + a17_walk(root)) | 0;
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = sum >>> 0; }
    }
    _emit('A17', times, chk);
}

// ============================================================
// A18: High-Pressure Large Loop + Rare Cold Branches (20+ live locals)
// ============================================================
function a18_cold1(acc, a, b, c) {
    const x = b ^ c;
    return ((acc ^ Math.imul(a, 2654435761)) + ((x >>> 13) | (x << 19)) + 0x9e3779b9) | 0;
}
function a18_cold2(acc, a, b) {
    return Math.imul((acc + (a ^ (b << 7))) | 0, 2246822519) | 0;
}
function a18_cold3(acc, x) {
    const y = (acc + 0x85ebca6b) | 0;
    return (((y >>> 11) | (y << 21)) ^ Math.imul(x, 3266489917)) | 0;
}

function a18_loop(a, b, n) {
    let s0 = 1, s1 = 2, s2 = 3, s3 = 4;
    let s4 = 5, s5 = 6, s6 = 7, s7 = 8;
    let s8 = 9, s9 = 10, s10 = 11, s11 = 12;
    let s12 = 13, s13 = 14, s14 = 15, s15 = 16;
    let idx0 = 0, idx1 = 17, acc = 0x12345678 | 0, mix = 0x9abcdef0 | 0;
    for (let i = 0; i < n; i++) {
        const va = a[idx0 & 4095] | 0;
        const vb = b[idx1 & 4095] | 0;
        s0 = ((s0 + va) | 0) ^ s15;
        s1 = ((s1 + vb) | 0) ^ s0;
        s2 = (s2 + s1 + (va & 255)) | 0;
        s3 = ((s3 ^ s2) + s14) | 0;
        s4 = ((s4 + s3) | 0) ^ (vb >>> 3);
        s5 = (s5 + s4 + s13) | 0;
        s6 = ((s6 ^ s5) + va) | 0;
        s7 = ((s7 + s6) | 0) ^ s12;
        s8 = (s8 + s7 + (vb & 511)) | 0;
        s9 = ((s9 ^ s8) + s11) | 0;
        s10 = ((s10 + s9) | 0) ^ (va >>> 2);
        s11 = (s11 + s10 + s5) | 0;
        s12 = ((s12 ^ s11) + vb) | 0;
        s13 = ((s13 + s12) | 0) ^ s4;
        s14 = (s14 + s13 + s2) | 0;
        s15 = ((s15 ^ s14) + s7) | 0;
        mix = (mix + (s0 ^ s5 ^ s10 ^ s15)) | 0;
        acc = (((acc + ((s3 + s8 + s13) | 0)) | 0) ^ mix) | 0;
        idx0 = (idx0 + 3 + (va & 1)) | 0;
        idx1 = (idx1 + 5 + (vb & 1)) | 0;
        if ((i & 0x3ffff) === 0x3ffff) acc = a18_cold1(acc, s0, s7, s15);
        if ((i & 0x7ffff) === 0x55555) mix = a18_cold2(mix, s3, s11);
        if ((i & 0xfffff) === 0xaaaaa) acc = a18_cold3(acc, idx0 ^ idx1);
    }
    return (s0 ^ s1 ^ s2 ^ s3 ^ s4 ^ s5 ^ s6 ^ s7 ^
            s8 ^ s9 ^ s10 ^ s11 ^ s12 ^ s13 ^ s14 ^ s15 ^
            idx0 ^ idx1 ^ acc ^ mix) >>> 0;
}

function run_A18() {
    const a = new Int32Array(4096), b = new Int32Array(4096);
    for (let i = 0; i < 4096; i++) {
        a[i] = (Math.imul(i, 2654435761) + 17) | 0;
        b[i] = (Math.imul(i, 2246822519) + 31) | 0;
    }
    const N = 750000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const n = (r < 0) ? 10000 : N;
        const t0 = _now();
        const s = a18_loop(a, b, n);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A18', times, chk);
}

// ============================================================
// A19: Short-Lived Script Startup + Single-Call OSR Entry
// 40 distinct helper functions called 5 times each + 0-warmup 1-call OSR loop
// ============================================================
function a19_h0(x)  { return ((Math.imul(x, 1103515245) + 12345) ^ (x >>> 0)) | 0; }
function a19_h1(x)  { return ((Math.imul(x, 1664525) + 1013904223) ^ (x >>> 1)) | 0; }
function a19_h2(x)  { return ((Math.imul(x, 214013) + 2531011) ^ (x >>> 2)) | 0; }
function a19_h3(x)  { return ((Math.imul(x, 69069) + 1) ^ (x >>> 3)) | 0; }
function a19_h4(x)  { return ((Math.imul(x, 134775813) + 1) ^ (x >>> 4)) | 0; }
function a19_h5(x)  { return ((Math.imul(x, 1140671485) + 12820163) ^ (x >>> 5)) | 0; }
function a19_h6(x)  { return ((Math.imul(x, 22695477) + 1) ^ (x >>> 6)) | 0; }
function a19_h7(x)  { return ((Math.imul(x, 16807) + 17) ^ (x >>> 7)) | 0; }
function a19_h8(x)  { return ((Math.imul(x, 48271) + 29) ^ (x >>> 0)) | 0; }
function a19_h9(x)  { return ((Math.imul(x, 65539) + 37) ^ (x >>> 1)) | 0; }
function a19_h10(x) { return ((Math.imul(x, 2654435761) + 41) ^ (x >>> 2)) | 0; }
function a19_h11(x) { return ((Math.imul(x, 2246822519) + 43) ^ (x >>> 3)) | 0; }
function a19_h12(x) { return ((Math.imul(x, 3266489917) + 47) ^ (x >>> 4)) | 0; }
function a19_h13(x) { return ((Math.imul(x, 668265263) + 53) ^ (x >>> 5)) | 0; }
function a19_h14(x) { return ((Math.imul(x, 374761393) + 59) ^ (x >>> 6)) | 0; }
function a19_h15(x) { return ((Math.imul(x, 1274126177) + 61) ^ (x >>> 7)) | 0; }
function a19_h16(x) { return ((Math.imul(x, 1597334677) + 67) ^ (x >>> 0)) | 0; }
function a19_h17(x) { return ((Math.imul(x, 2039874611) + 71) ^ (x >>> 1)) | 0; }
function a19_h18(x) { return ((Math.imul(x, 2584917313) + 73) ^ (x >>> 2)) | 0; }
function a19_h19(x) { return ((Math.imul(x, 3141592653) + 79) ^ (x >>> 3)) | 0; }
function a19_h20(x) { return ((Math.imul(x, 2718281829) + 83) ^ (x >>> 4)) | 0; }
function a19_h21(x) { return ((Math.imul(x, 1414213563) + 89) ^ (x >>> 5)) | 0; }
function a19_h22(x) { return ((Math.imul(x, 1732050809) + 97) ^ (x >>> 6)) | 0; }
function a19_h23(x) { return ((Math.imul(x, 2236067979) + 101) ^ (x >>> 7)) | 0; }
function a19_h24(x) { return ((Math.imul(x, 3628801) + 103) ^ (x >>> 0)) | 0; }
function a19_h25(x) { return ((Math.imul(x, 39916801) + 107) ^ (x >>> 1)) | 0; }
function a19_h26(x) { return ((Math.imul(x, 479001601) + 109) ^ (x >>> 2)) | 0; }
function a19_h27(x) { return ((Math.imul(x, 1309) + 13849) ^ (x >>> 3)) | 0; }
function a19_h28(x) { return ((Math.imul(x, 757) + 113) ^ (x >>> 4)) | 0; }
function a19_h29(x) { return ((Math.imul(x, 1299709) + 127) ^ (x >>> 5)) | 0; }
function a19_h30(x) { return ((Math.imul(x, 15485863) + 131) ^ (x >>> 6)) | 0; }
function a19_h31(x) { return ((Math.imul(x, 32452843) + 137) ^ (x >>> 7)) | 0; }
function a19_h32(x) { return ((Math.imul(x, 49979687) + 139) ^ (x >>> 0)) | 0; }
function a19_h33(x) { return ((Math.imul(x, 67867967) + 149) ^ (x >>> 1)) | 0; }
function a19_h34(x) { return ((Math.imul(x, 86028121) + 151) ^ (x >>> 2)) | 0; }
function a19_h35(x) { return ((Math.imul(x, 104395301) + 157) ^ (x >>> 3)) | 0; }
function a19_h36(x) { return ((Math.imul(x, 122949823) + 163) ^ (x >>> 4)) | 0; }
function a19_h37(x) { return ((Math.imul(x, 141650939) + 167) ^ (x >>> 5)) | 0; }
function a19_h38(x) { return ((Math.imul(x, 160481183) + 173) ^ (x >>> 6)) | 0; }
function a19_h39(x) { return ((Math.imul(x, 179424673) + 179) ^ (x >>> 7)) | 0; }

function a19_call_helpers(x) {
    for (let i = 0; i < 5; i++) {
        const v = (x + i) | 0;
        x = (a19_h0(v) ^ a19_h1(x) ^ a19_h2(v) ^ a19_h3(x) ^ a19_h4(v)
           ^ a19_h5(x) ^ a19_h6(v) ^ a19_h7(x) ^ a19_h8(v) ^ a19_h9(x)
           ^ a19_h10(v) ^ a19_h11(x) ^ a19_h12(v) ^ a19_h13(x) ^ a19_h14(v)
           ^ a19_h15(x) ^ a19_h16(v) ^ a19_h17(x) ^ a19_h18(v) ^ a19_h19(x)
           ^ a19_h20(v) ^ a19_h21(x) ^ a19_h22(v) ^ a19_h23(x) ^ a19_h24(v)
           ^ a19_h25(x) ^ a19_h26(v) ^ a19_h27(x) ^ a19_h28(v) ^ a19_h29(x)
           ^ a19_h30(v) ^ a19_h31(x) ^ a19_h32(v) ^ a19_h33(x) ^ a19_h34(v)
           ^ a19_h35(x) ^ a19_h36(v) ^ a19_h37(x) ^ a19_h38(v) ^ a19_h39(x)) | 0;
    }
    return x >>> 0;
}

function a19_osr(iters, seed) {
    let a = seed | 0, b = (seed ^ 0x55aa55aa) | 0, c = 1234567 | 0;
    const arr = new Int32Array(64);
    for (let i = 0; i < 64; i++) arr[i] = (Math.imul(i, 31) + seed) | 0;
    for (let i = 0; i < iters; i++) {
        const idx = i & 63;
        const v = arr[idx] | 0;
        a = ((a + v) | 0) ^ (b >>> 3);
        b = ((Math.imul(b, 1664525) + 1013904223) | 0) ^ a;
        c = (c + (a ^ b)) | 0;
        arr[idx] = c;
    }
    return (a ^ b ^ c ^ arr[31]) >>> 0;
}

function run_A19() {
    // Intentionally 0 warmup, 1 cold call to measure startup + OSR entry latency!
    const ITERS = 3000000;
    const t0 = _now();
    let s = a19_call_helpers(0x13579bdf | 0);
    s = (s ^ a19_osr(ITERS, s)) >>> 0;
    const dt = _now() - t0;
    _emit('A19', [dt], s);
}

// ============================================================
// A20: Splay-Tree Working-Set Churn + Payload Arrays
// Models Octane Splay / SplayLatency / AWFY Havlak
// ============================================================
function A20Payload(arr, tag) {
    this.arr = arr;
    this.tag = tag;
}

function A20Node(key, payload) {
    this.key = key;
    this.left = null;
    this.right = null;
    this.payload = payload;
}

function A20Tree() {
    this.root = null;
}

A20Tree.prototype.splay = function(key) {
    let root = this.root;
    if (root === null) return;
    const dummy = { key: 0, left: null, right: null, payload: null };
    let left = dummy;
    let right = dummy;
    for (;;) {
        if (key < root.key) {
            if (root.left === null) break;
            if (key < root.left.key) {
                const tmp = root.left;
                root.left = tmp.right;
                tmp.right = root;
                root = tmp;
                if (root.left === null) break;
            }
            right.left = root;
            right = root;
            root = root.left;
        } else if (key > root.key) {
            if (root.right === null) break;
            if (key > root.right.key) {
                const tmp = root.right;
                root.right = tmp.left;
                tmp.left = root;
                root = tmp;
                if (root.right === null) break;
            }
            left.right = root;
            left = root;
            root = root.right;
        } else {
            break;
        }
    }
    left.right = root.left;
    right.left = root.right;
    root.left = dummy.right;
    root.right = dummy.left;
    this.root = root;
};

A20Tree.prototype.insert = function(key, payload) {
    if (this.root === null) {
        this.root = new A20Node(key, payload);
        return;
    }
    this.splay(key);
    if (this.root.key === key) {
        this.root.payload = payload;
        return;
    }
    const nd = new A20Node(key, payload);
    if (key < this.root.key) {
        nd.left = this.root.left;
        nd.right = this.root;
        this.root.left = null;
    } else {
        nd.right = this.root.right;
        nd.left = this.root;
        this.root.right = null;
    }
    this.root = nd;
};

A20Tree.prototype.remove = function(key) {
    if (this.root === null) return null;
    this.splay(key);
    if (this.root.key !== key) return null;
    const removed = this.root;
    if (this.root.left === null) {
        this.root = this.root.right;
    } else {
        const rightSub = this.root.right;
        this.root = this.root.left;
        this.splay(key);
        this.root.right = rightSub;
    }
    return removed;
};

function a20_makePayload(tag) {
    const arr = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
    arr[tag & 7] = (tag * 3) & 255;
    return new A20Payload(arr, tag);
}

function a20_checksum(root) {
    if (root === null) return 0;
    const stack = new Array(2048);
    let sp = 0;
    stack[sp++] = root;
    let chk = 0;
    while (sp > 0) {
        const nd = stack[--sp];
        const p = nd.payload;
        const a = p.arr;
        const asum = (a[0] + a[1] + a[2] + a[3] + a[4] + a[5] + a[6] + a[7] + a[8] + a[9]) | 0;
        chk = (chk + (nd.key | 0) + (p.tag | 0) + asum) | 0;
        if (nd.left !== null) stack[sp++] = nd.left;
        if (nd.right !== null) stack[sp++] = nd.right;
    }
    return chk >>> 0;
}

function a20_workload(treeN, iters) {
    const tree = new A20Tree();
    const liveKeys = new Int32Array(treeN);
    let rng = 0x12345678 | 0;
    for (let i = 0; i < treeN; i++) {
        rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
        const key = (((rng >>> 0) & 0x0007ffff) << 11) | i;
        liveKeys[i] = key;
        tree.insert(key, a20_makePayload(i));
    }
    for (let i = 0; i < iters; i++) {
        const slot = i & (treeN - 1);
        const oldKey = liveKeys[slot];
        tree.remove(oldKey);
        rng = (Math.imul(rng, 1664525) + 1013904223) | 0;
        const newKey = (((rng >>> 0) & 0x0007ffff) << 11) | slot;
        liveKeys[slot] = newKey;
        tree.insert(newKey, a20_makePayload(treeN + i));
    }
    return a20_checksum(tree.root);
}

function run_A20() {
    const TREE_N = 2048;
    const ITERS = 30000;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 500 : ITERS;
        const t0 = _now();
        const s = a20_workload(TREE_N, iters);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A20', times, chk);
}

// ============================================================
// A21: PDF Stream Lexer + Array push/splice Token Buffer
// Models Octane PdfJS (Lexer.getObj, Stream.getByte, Type1Font)
// ============================================================
function A21RawStream(bytes, start, end) {
    this.bytes = bytes;
    this.pos = start;
    this.end = end;
}
A21RawStream.prototype.getByte = function() {
    if (this.pos >= this.end) return -1;
    return this.bytes[this.pos++];
};
A21RawStream.prototype.peekByte = function() {
    if (this.pos >= this.end) return -1;
    return this.bytes[this.pos];
};

function A21XorStream(bytes, start, end, key) {
    this.bytes = bytes;
    this.pos = start;
    this.end = end;
    this.key = key;
}
A21XorStream.prototype.getByte = function() {
    if (this.pos >= this.end) return -1;
    return this.bytes[this.pos++] ^ this.key;
};
A21XorStream.prototype.peekByte = function() {
    if (this.pos >= this.end) return -1;
    return this.bytes[this.pos] ^ this.key;
};

const _a21Ops = '|BT|ET|Tf|Td|Tj|cm|rg|RG|re|f|m|l|c|S|q|Q|';

function _a21BuildBuf(size) {
    const buf = new Uint8Array(size);
    const snippets = [
        'BT /F1 12 Tf 10 20 Td (ab) Tj ET ',
        '1 0 0 1 120 -45 cm 0 1 0 rg q Q ',
        '10 20 300 400 re f [1 2 3] m 5 6 l S ',
        'BT 24 Tf -15 80 Td 0 0 1 RG ET ',
        'q 2 0 0 2 -30 40 cm 99 100 c S Q '
    ];
    let pos = 0;
    let si = 0;
    while (pos < size) {
        const s = snippets[si % snippets.length];
        si++;
        for (let i = 0; i < s.length && pos < size; i++) {
            buf[pos++] = s.charCodeAt(i);
        }
    }
    // XOR-encode second half so XorStream decodes identically
    const half = size >> 1;
    for (let i = half; i < size; i++) {
        buf[i] = buf[i] ^ 0x5a;
    }
    return buf;
}

function a21_lexStream(stream, tokens, state) {
    let chk = state.chk | 0;
    let batches = state.batches | 0;
    for (;;) {
        let ch = stream.getByte();
        while (ch >= 0 && ch <= 32) ch = stream.getByte();
        if (ch < 0) break;

        if ((ch >= 48 && ch <= 57) || (ch === 45 && stream.peekByte() >= 48 && stream.peekByte() <= 57)) {
            let neg = 0;
            let val = 0;
            let len = 1;
            if (ch === 45) {
                neg = 1;
                ch = stream.getByte();
                len++;
            }
            val = ch - 48;
            for (;;) {
                const pk = stream.peekByte();
                if (pk >= 48 && pk <= 57) {
                    val = ((Math.imul(val, 10)) + (stream.getByte() - 48)) | 0;
                    len++;
                } else {
                    break;
                }
            }
            if (neg) val = (-val) | 0;
            tokens.push({ kind: 1, val: val, len: len });
        } else if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch === 47) {
            const c0 = ch;
            let c1 = 0, c2 = 0, c3 = 0, len = 1;
            for (let k = 1; k < 4; k++) {
                const pk = stream.peekByte();
                if ((pk >= 65 && pk <= 90) || (pk >= 97 && pk <= 122) || (pk >= 48 && pk <= 57)) {
                    const nc = stream.getByte();
                    if (k === 1) c1 = nc;
                    else if (k === 2) c2 = nc;
                    else c3 = nc;
                    len++;
                } else {
                    break;
                }
            }
            let op;
            if (len === 1) op = String.fromCharCode(c0);
            else if (len === 2) op = String.fromCharCode(c0, c1);
            else if (len === 3) op = String.fromCharCode(c0, c1, c2);
            else op = String.fromCharCode(c0, c1, c2, c3);
            const idx = _a21Ops.indexOf(op);
            tokens.push({ kind: 2, val: idx, len: len });
        } else {
            tokens.push({ kind: 3, val: ch, len: 1 });
        }

        if (tokens.length >= 16) {
            const sp = tokens.splice(0, 4);
            for (let j = 0; j < sp.length; j++) {
                const t = sp[j];
                chk = (Math.imul(chk, 1664525) + 1013904223 + (t.kind << 8) + (t.val | 0) + t.len) | 0;
            }
            batches++;
            if ((batches & 7) === 0 && tokens.length >= 8) {
                const mid = tokens.splice(2, 1);
                const mt = mid[0];
                chk = (chk ^ ((mt.val | 0) + (mt.len << 4) + mt.kind)) | 0;
            }
        }
    }
    state.chk = chk | 0;
    state.batches = batches | 0;
}

function run_A21() {
    const SZ = 65536;
    const HALF = SZ >> 1;
    const ITERS = 10;
    const buf = _a21BuildBuf(SZ);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 1 : ITERS;
        const t0 = _now();
        const state = { chk: 0x2468ace1 | 0, batches: 0 };
        const tokens = [];
        for (let it = 0; it < iters; it++) {
            const s0 = new A21RawStream(buf, 0, HALF);
            const s1 = new A21XorStream(buf, HALF, SZ, 0x5a);
            a21_lexStream(s0, tokens, state);
            a21_lexStream(s1, tokens, state);
        }
        let c = state.chk | 0;
        for (let j = 0; j < tokens.length; j++) {
            const t = tokens[j];
            c = (Math.imul(c, 1664525) + 1013904223 + (t.kind << 8) + (t.val | 0) + t.len) | 0;
        }
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = c >>> 0; }
    }
    _emit('A21', times, chk);
}

// ============================================================
// A22: Physics Contact Solver with Nested Object Field Chains
// Models Octane Box2D (SolveVelocityConstraints) / AWFY CD
// ============================================================
function A22Vec2(x, y) {
    this.x = x;
    this.y = y;
}

function A22Body(vx, vy, invMass, invI, angVel) {
    this.vel = new A22Vec2(vx, vy);
    this.invMass = invMass;
    this.invI = invI;
    this.angVel = angVel;
}

function A22Point(rAx, rAy, rBx, rBy, nMass, tMass, bias) {
    this.rAx = rAx;
    this.rAy = rAy;
    this.rBx = rBx;
    this.rBy = rBy;
    this.normalMass = nMass;
    this.tangentMass = tMass;
    this.normalImpulse = 0.0;
    this.tangentImpulse = 0.0;
    this.bias = bias;
}

function A22Contact(bodyA, bodyB, nx, ny, friction, pt0, pt1, next) {
    this.bodyA = bodyA;
    this.bodyB = bodyB;
    this.nx = nx;
    this.ny = ny;
    this.friction = friction;
    this.points = [pt0, pt1];
    this.next = next;
}

function a22_solve(head, iters) {
    for (let it = 0; it < iters; it++) {
        for (let c = head; c !== null; c = c.next) {
            const nx = c.nx;
            const ny = c.ny;
            const tx = ny;
            const ty = -nx;
            for (let p = 0; p < 2; p++) {
                const pt = c.points[p];
                const dvx = c.bodyB.vel.x - pt.rBy * c.bodyB.angVel - c.bodyA.vel.x + pt.rAy * c.bodyA.angVel;
                const dvy = c.bodyB.vel.y + pt.rBx * c.bodyB.angVel - c.bodyA.vel.y - pt.rAx * c.bodyA.angVel;
                const vt = dvx * tx + dvy * ty;
                let lambda = pt.tangentMass * (-vt);
                const maxF = c.friction * pt.normalImpulse;
                const newT = Math.max(-maxF, Math.min(pt.tangentImpulse + lambda, maxF));
                lambda = newT - pt.tangentImpulse;
                pt.tangentImpulse = newT;
                const P = new A22Vec2(lambda * tx, lambda * ty);
                c.bodyA.vel.x -= c.bodyA.invMass * P.x;
                c.bodyA.vel.y -= c.bodyA.invMass * P.y;
                c.bodyA.angVel -= c.bodyA.invI * (pt.rAx * P.y - pt.rAy * P.x);
                c.bodyB.vel.x += c.bodyB.invMass * P.x;
                c.bodyB.vel.y += c.bodyB.invMass * P.y;
                c.bodyB.angVel += c.bodyB.invI * (pt.rBx * P.y - pt.rBy * P.x);

                const dvx2 = c.bodyB.vel.x - pt.rBy * c.bodyB.angVel - c.bodyA.vel.x + pt.rAy * c.bodyA.angVel;
                const dvy2 = c.bodyB.vel.y + pt.rBx * c.bodyB.angVel - c.bodyA.vel.y - pt.rAx * c.bodyA.angVel;
                const vn = dvx2 * nx + dvy2 * ny;
                let nLambda = -pt.normalMass * (vn - pt.bias);
                const newN = Math.max(pt.normalImpulse + nLambda, 0.0);
                nLambda = newN - pt.normalImpulse;
                pt.normalImpulse = newN;
                const Q = new A22Vec2(nLambda * nx, nLambda * ny);
                c.bodyA.vel.x -= c.bodyA.invMass * Q.x;
                c.bodyA.vel.y -= c.bodyA.invMass * Q.y;
                c.bodyA.angVel -= c.bodyA.invI * (pt.rAx * Q.y - pt.rAy * Q.x);
                c.bodyB.vel.x += c.bodyB.invMass * Q.x;
                c.bodyB.vel.y += c.bodyB.invMass * Q.y;
                c.bodyB.angVel += c.bodyB.invI * (pt.rBx * Q.y - pt.rBy * Q.x);
            }
        }
    }
}

function run_A22() {
    const N = 512;
    const NB = N + 1;
    const ITERS = 1200;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const bodies = new Array(NB);
        for (let i = 0; i < NB; i++) {
            const vx = ((i % 13) - 6) * 0.25;
            const vy = ((i % 11) - 5) * 0.2;
            const invM = (i === 0) ? 0.0 : (0.5 + (i % 5) * 0.1);
            const invI = (i === 0) ? 0.0 : (0.25 + (i % 3) * 0.05);
            const av = ((i % 7) - 3) * 0.1;
            bodies[i] = new A22Body(vx, vy, invM, invI, av);
        }
        let head = null;
        for (let i = N - 1; i >= 0; i--) {
            const ang = (i % 8) * 0.25;
            const nx = Math.cos(ang);
            const ny = Math.sin(ang);
            const pt0 = new A22Point(0.2, -0.1, -0.2, 0.1, 0.4, 0.35, 0.01);
            const pt1 = new A22Point(-0.15, 0.12, 0.15, -0.12, 0.38, 0.32, 0.0);
            head = new A22Contact(bodies[i], bodies[i + 1], nx, ny, 0.3, pt0, pt1, head);
        }
        const iters = (r < 0) ? 10 : ITERS;
        const t0 = _now();
        a22_solve(head, iters);
        const dt = _now() - t0;
        if (r >= 0) {
            let acc = 0.0;
            for (let i = 0; i < NB; i++) {
                const b = bodies[i];
                acc += b.vel.x + b.vel.y + b.angVel;
            }
            times.push(dt);
            chk = _u32Round(acc * 100.0);
        }
    }
    _emit('A22', times, chk);
}

// ============================================================
// A23: Compiler Scanner + Megamorphic AST + Dict Symbol Table
// Models Octane Typescript (Scanner.scan + Parser + SymbolTable)
// ============================================================
function TsIdent(name, cnt) { this.kind = 0; this.name = name; this.cnt = cnt; }
function TsNum(val, tag)    { this.val = val; this.kind = 1; this.tag = tag; }
function TsBin(op, l, r)    { this.left = l; this.op = op; this.right = r; this.kind = 2; }
function TsCall(cal, arg)   { this.arg = arg; this.kind = 3; this.callee = cal; }
function TsAssign(nm, val)  { this.val = val; this.name = nm; this.kind = 4; }
function TsRet(expr, line)  { this.expr = expr; this.line = line; this.kind = 5; }

function _a23BuildSource(targetLen) {
    const names = [];
    const prefixes = ['val', 'node', 'item', 'count', 'index', 'state', 'cache', 'scope'];
    const suffixes = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    for (let p = 0; p < prefixes.length; p++) {
        for (let s = 0; s < suffixes.length; s++) {
            names.push(prefixes[p] + suffixes[s]);
        }
    }
    const kw = ['function', 'return', 'const', 'let', 'class', 'while', 'switch', 'if', 'else', 'for'];
    const out = [];
    let len = 0;
    let i = 0;
    while (len < targetLen) {
        const a = names[i % 80];
        const b = names[(i * 7 + 3) % 80];
        const c = names[(i * 13 + 11) % 80];
        const k = kw[i % kw.length];
        const n1 = (i * 17 + 5) % 97;
        const n2 = (i * 29 + 1) % 53;
        const stmt = k + ' ' + a + ' = ' + b + '(' + n1 + ') + ' + c + ' * ' + n2 + '; return ' + a + ' - ' + b + ';\n';
        out.push(stmt);
        len += stmt.length;
        i++;
    }
    return out.join('').substring(0, targetLen);
}

function a23_eval(nd) {
    switch (nd.kind) {
        case 0: return (nd.cnt * 3 + nd.name.length) | 0;
        case 1: return (nd.val + nd.tag) | 0;
        case 2: return ((a23_eval(nd.left) + a23_eval(nd.right)) ^ nd.op) | 0;
        case 3: return (Math.imul(a23_eval(nd.callee), 5) + a23_eval(nd.arg)) | 0;
        case 4: return ((a23_eval(nd.val) + nd.name.length) * 3) | 0;
        default: return (a23_eval(nd.expr) + nd.line) | 0;
    }
}

function a23_scanParse(src) {
    const n = src.length;
    const symTab = {};
    let pos = 0;
    let tokCnt = 0;
    let opCnt = 0;
    let numSum = 0;
    let astSum = 0;
    let line = 1;
    let pending = null;
    let lastOp = 43;
    while (pos < n) {
        const ch = src.charCodeAt(pos);
        switch (ch) {
            case 32:
            case 9:
            case 13:
                pos++;
                break;
            case 10:
                line++;
                pos++;
                break;
            case 43: case 45: case 42: case 47:
            case 61: case 60: case 62: case 38:
            case 124: case 94: case 33: case 58: case 63:
                lastOp = ch;
                opCnt++;
                tokCnt++;
                pos++;
                break;
            case 40: case 41: case 123: case 125:
            case 91: case 93: case 44: case 59: case 46:
                tokCnt++;
                if (ch === 59 && pending !== null) {
                    const retNode = new TsRet(pending, line);
                    astSum = (astSum + a23_eval(retNode)) | 0;
                    pending = null;
                }
                pos++;
                break;
            default:
                if (ch >= 48 && ch <= 57) {
                    let v = ch - 48;
                    pos++;
                    while (pos < n) {
                        const d = src.charCodeAt(pos);
                        if (d >= 48 && d <= 57) {
                            v = (Math.imul(v, 10) + (d - 48)) | 0;
                            pos++;
                        } else break;
                    }
                    numSum = (numSum + v) | 0;
                    tokCnt++;
                    const nd = new TsNum(v, tokCnt & 7);
                    pending = (pending === null) ? nd : new TsCall(pending, nd);
                } else if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch === 95) {
                    const start = pos;
                    pos++;
                    while (pos < n) {
                        const c = src.charCodeAt(pos);
                        if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c === 95) {
                            pos++;
                        } else break;
                    }
                    const ident = src.substring(start, pos);
                    const cnt = ((symTab[ident] | 0) + 1) | 0;
                    symTab[ident] = cnt;
                    tokCnt++;
                    const idNode = new TsIdent(ident, cnt);
                    if (pending === null) {
                        pending = new TsAssign(ident, idNode);
                    } else {
                        pending = new TsBin(lastOp, pending, idNode);
                    }
                } else {
                    pos++;
                }
                break;
        }
    }
    if (pending !== null) {
        astSum = (astSum + a23_eval(pending)) | 0;
    }
    let symSum = 0;
    const keys = Object.keys(symTab);
    for (let i = 0; i < keys.length; i++) {
        symSum = (symSum + (symTab[keys[i]] | 0)) | 0;
    }
    return ((tokCnt * 17) ^ (opCnt * 31) ^ numSum ^ astSum ^ (symSum * 13)) >>> 0;
}

function run_A23() {
    const src = _a23BuildSource(16384);
    const ITERS = 24;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 1 : ITERS;
        const t0 = _now();
        let s = 0x13572468 | 0;
        for (let it = 0; it < iters; it++) {
            s = (Math.imul(s, 1664525) + 1013904223 + a23_scanParse(src)) | 0;
        }
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s >>> 0; }
    }
    _emit('A23', times, chk);
}

// ============================================================
// A24: RegExp exec / test Throughput
// Models Octane RegExp / SunSpider regexp-dna
// ============================================================
function _a24BuildCorpus(targetLen) {
    const lines = [
        'visit http://alpha.example.com/v1/assets/app.js for function details; ',
        'docs at https://sub-2.domain.org/api_9/index.html return const class data. ',
        'note functional returned constant myclass meanwhile switched are not keywords! ',
        'while checking switch cases see http://cdn.net/pkg/core_1.2.min.js ok. ',
        'another https://mirror.io/docs/guide/ref-3.txt and function return const end.\n'
    ];
    const parts = [];
    let len = 0;
    let i = 0;
    while (len < targetLen) {
        const ln = lines[i % lines.length];
        parts.push(ln);
        len += ln.length;
        i++;
    }
    return parts.join('').substring(0, targetLen);
}

function _a24BuildCandidates() {
    return [
        'alpha_1', '_fooBar23', 'x99', '1bad', 'ab', 'foo-bar',
        'too_long_identifier_name_exceeding_limit_123', 'a$b',
        'Widget_42', '_x', 'validName0', 'z9_A', '9start', 'ok_ok',
        'helloWorld', 'A_B_C_1234567890', 'has space', 'sym#1', 'id2', 'Q__'
    ];
}

function a24_workload(corpus, cands, iters) {
    const reUrl = /https?:\/\/[a-z0-9._-]+\/[a-z0-9_\/.-]+/g;
    const reKw = /\b(function|return|const|class|while|switch)\b/g;
    const reId = /^[a-zA-Z_][a-zA-Z0-9_]{2,24}$/;
    let chk = 0;
    const nc = cands.length;
    for (let it = 0; it < iters; it++) {
        reUrl.lastIndex = 0;
        let m;
        while ((m = reUrl.exec(corpus)) !== null) {
            chk = (chk + m[0].length * 3 + (m.index & 1023)) | 0;
        }
        reKw.lastIndex = 0;
        while ((m = reKw.exec(corpus)) !== null) {
            chk = (chk + m[0].length * 5 + (m.index & 511)) | 0;
        }
        let ok = 0;
        for (let j = 0; j < 10000; j++) {
            if (reId.test(cands[j % nc])) ok++;
        }
        chk = (chk + ok * 7) | 0;
    }
    return chk >>> 0;
}

function run_A24() {
    const corpus = _a24BuildCorpus(32768);
    const cands = _a24BuildCandidates();
    const ITERS = 60;
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        const iters = (r < 0) ? 2 : ITERS;
        const t0 = _now();
        const s = a24_workload(corpus, cands, iters);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('A24', times, chk);
}

// ============================================================
// ORACLE1: DeltaBlue/Box2D Polymorphic Call ABI
// ============================================================
function O1Var(v) { this.val = v | 0; }
function O1Stay(v1, v2, dir) { this.v1 = v1; this.v2 = v2; this.dir = dir; }
O1Stay.prototype.execute = function() {};
function O1Eq(v1, v2, dir) { this.v1 = v1; this.v2 = v2; this.dir = dir; }
O1Eq.prototype.execute = function() {
    if (this.dir === 1) this.v2.val = this.v1.val;
    else this.v1.val = this.v2.val;
};
function O1Scale(v1, v2, dir, sc, of) { this.v1 = v1; this.v2 = v2; this.dir = dir; this.sc = sc; this.of = of; }
O1Scale.prototype.execute = function() {
    if (this.dir === 1) this.v2.val = (Math.imul(this.v1.val, this.sc.val) + this.of.val) | 0;
    else this.v1.val = (((this.v2.val - this.of.val) | 0) / this.sc.val) | 0;
};

function o1_plan_exec(plan, n) {
    for (let i = 0; i < n; i++) plan[i].execute();
}

function run_ORACLE1() {
    const N = 1000, REPS = 8000;
    const vars = new Array(N + 4);
    const plan = new Array(N);
    const sc = new O1Var(3), of = new O1Var(7);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        for (let i = 0; i < N + 4; i++) vars[i] = new O1Var(i);
        for (let i = 0; i < N; i++) {
            plan[i] = (i % 3 === 0)
                ? new O1Scale(vars[i], vars[i + 1], 1, sc, of)
                : new O1Eq(vars[i], vars[i + 1], 1);
        }
        const reps = (r < 0) ? 20 : REPS;
        const t0 = _now();
        for (let it = 0; it < reps; it++) o1_plan_exec(plan, N);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = vars[N].val >>> 0; }
    }
    _emit('ORACLE1', times, chk);
}

// ============================================================
// ORACLE2: Shared ArrayBuffer Views (HEAPU8/HEAPU16/HEAP32)
// ============================================================
function o2_shared_base(u8, u16, i32, iters) {
    let acc = 0;
    for (let i = 0; i < iters; i++) {
        const p = i & 0x3FFF;
        const b = u8[p];
        const q = (p + b) & 0x3FFF;
        const h = u16[q];
        const w = (h ^ p) & 0x3FFF;
        const x = i32[w] | 0;
        acc = (acc + x + b + h) | 0;
        u16[q] = acc & 0xFFFF;
    }
    return acc >>> 0;
}

function run_ORACLE2() {
    const BUFSZ = 4 * 1024 * 1024;
    const REPS = 8000000;
    const ab = new ArrayBuffer(BUFSZ);
    const u8 = new Uint8Array(ab);
    const u16 = new Uint16Array(ab);
    const i32 = new Int32Array(ab);
    const times = [];
    let chk = 0;
    for (let r = -1; r < _cfg.runs; r++) {
        u8.fill ? u8.fill(0) : (function() { for (let i = 0; i < 65536; i++) u8[i] = 0; })();
        for (let i = 0; i < 65536; i++) u8[i] = (i * 131 + 17) & 255;
        const reps = (r < 0) ? 20000 : REPS;
        const t0 = _now();
        const s = o2_shared_base(u8, u16, i32, reps);
        const dt = _now() - t0;
        if (r >= 0) { times.push(dt); chk = s; }
    }
    _emit('ORACLE2', times, chk);
}

// ============================================================
// Dispatch
// ============================================================
if (_shouldRun('A1a'))     run_A1a();
if (_shouldRun('A1b'))     run_A1b();
if (_shouldRun('A2'))      run_A2();
if (_shouldRun('A3'))      run_A3();
if (_shouldRun('A4'))      run_A4();
if (_shouldRun('A5'))      run_A5();
if (_shouldRun('A6'))      run_A6();
if (_shouldRun('A7'))      run_A7();
if (_shouldRun('A8'))      run_A8();
if (_shouldRun('A9'))      run_A9();
if (_shouldRun('A10'))     run_A10();
if (_shouldRun('A11'))     run_A11();
if (_shouldRun('A12'))     run_A12();
if (_shouldRun('A13'))     run_A13();
if (_shouldRun('A14'))     run_A14();
if (_shouldRun('A14b'))    run_A14b();
if (_shouldRun('A15'))     run_A15();
if (_shouldRun('A16'))     run_A16();
if (_shouldRun('A17'))     run_A17();
if (_shouldRun('A18'))     run_A18();
if (_shouldRun('A19'))     run_A19();
if (_shouldRun('A20'))     run_A20();
if (_shouldRun('A21'))     run_A21();
if (_shouldRun('A22'))     run_A22();
if (_shouldRun('A23'))     run_A23();
if (_shouldRun('A24'))     run_A24();
if (_shouldRun('ORACLE1')) run_ORACLE1();
if (_shouldRun('ORACLE2')) run_ORACLE2();
