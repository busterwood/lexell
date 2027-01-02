'use strict';
const log = (x) => console.log(x);

// TextEncoder / TextDecoder
const enc = new TextEncoder();
const dec = new TextDecoder();
log('teEnc=' + enc.encoding + ' tdEnc=' + dec.encoding + ' fatal=' + dec.fatal + ' ignoreBOM=' + dec.ignoreBOM);
const bytes = enc.encode('hi 🌍 café');
log('teLen=' + bytes.length + ' tdRt=' + (dec.decode(bytes) === 'hi 🌍 café'));

const dest = new Uint8Array(5);
const into = enc.encodeInto('hi 🌍', dest);
log('encodeInto=' + into.read + ',' + into.written + ',' + dest[0] + ',' + dest[1]);

const bomBytes = new Uint8Array([0xEF, 0xBB, 0xBF, 0x41, 0x42]);
log('bomStrip=' + dec.decode(bomBytes));
const decKeep = new TextDecoder('utf-8', { ignoreBOM: true });
log('bomKeepLen=' + decKeep.decode(bomBytes).length);

// atob / btoa
const b = btoa('hello world!');
log('btoa=' + b + ' atob=' + atob(b));
log('btoaLatin1=' + (atob(btoa('\u00e9\u00ff')) === '\u00e9\u00ff'));

// URL / URLSearchParams
const u = new URL('/path/to?a=1&b=2#frag', 'https://user:pass@example.com:8443');
log('href=' + u.href);
log('origin=' + u.origin + ' proto=' + u.protocol + ' user=' + u.username + ' pass=' + u.password);
log('host=' + u.host + ' hostname=' + u.hostname + ' port=' + u.port + ' path=' + u.pathname + ' search=' + u.search + ' hash=' + u.hash);
u.searchParams.append('c', '3');
u.searchParams.set('a', '9');
log('liveSearch=' + u.search);
u.search = '?x=10&y=20';
log('syncParams=' + u.searchParams.get('x') + ',' + u.searchParams.get('y'));
log('canParse=' + URL.canParse('https://example.com') + ',' + URL.canParse('not a url'));
log('urlParseNull=' + (URL.parse('not a url') === null));

const sp = new URLSearchParams('z=3&a=1&a=2&m=hello+world');
log('spGet=' + sp.get('a') + ' getAll=' + sp.getAll('a').join(',') + ' has=' + sp.has('m') + ' m=' + sp.get('m') + ' size=' + sp.size);
sp.sort();
log('spSorted=' + sp.toString());
sp.delete('a');
log('spDel=' + sp.toString());
const pairs = [];
for (const [k, v] of sp) pairs.push(k + '=' + v);
log('spIter=' + pairs.join('|'));

// structuredClone
const src = {
  n: 42,
  bi: 999999999999999999n,
  d: new Date(1700000000000),
  r: /abc/gi,
  m: new Map([['k', 'v']]),
  s: new Set([1, 2, 3]),
  u8: new Uint8Array([10, 20, 30]),
  buf: Buffer.from('xy'),
  arr: [1, { z: 2 }]
};
src.self = src;
const cl = structuredClone(src);
cl.u8[0] = 99;
cl.buf[0] = 0x5A;
log('scSelf=' + (cl.self === cl && cl !== src));
log('scVals=' + cl.n + ',' + cl.bi + ',' + cl.d.getTime() + ',' + cl.r.source + '/' + cl.r.flags);
log('scColl=' + cl.m.get('k') + ',' + cl.s.has(2) + ',' + cl.s.size);
log('scBin=' + src.u8[0] + ',' + cl.u8[0] + ',' + src.buf.toString() + ',' + cl.buf.toString() + ',' + Buffer.isBuffer(cl.buf));

let fnCloneThrew = false;
try { structuredClone(() => {}); } catch (e) { fnCloneThrew = true; }
log('scFnThrows=' + fnCloneThrew);

// performance
log('perf=' + (typeof performance.now() === 'number' && performance.now() >= 0 && typeof performance.timeOrigin === 'number'));
