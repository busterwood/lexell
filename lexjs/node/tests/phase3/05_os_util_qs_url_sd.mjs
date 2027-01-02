import os from 'node:os';
import util from 'node:util';
import qs from 'node:querystring';
import { StringDecoder } from 'node:string_decoder';
import url, { fileURLToPath, pathToFileURL } from 'node:url';

// 1. node:os
console.log('os.plat:', os.platform(), os.arch(), os.type(), os.endianness(), JSON.stringify(os.EOL), os.devNull);
console.log('os.vals:',
  os.hostname().length > 0,
  os.homedir().length > 0,
  os.tmpdir().length > 0,
  os.uptime() > 0,
  os.totalmem() > 0,
  os.freemem() > 0,
  os.loadavg().length === 3,
  os.cpus().length >= 1,
  os.availableParallelism() >= 1,
  typeof os.userInfo().username === 'string',
  typeof os.networkInterfaces() === 'object',
  os.constants.signals.SIGINT,
  os.constants.signals.SIGTERM,
  os.constants.errno.ENOENT
);

// 2. node:util
console.log('u.fmt:', util.format('%s=%d %% %j', 'x', 42, { a: 1 }));
console.log('u.insp:', util.inspect({ b: 2, a: 1 }, { sorted: true }));
const customObj = { [util.inspect.custom]() { return '<Custom>'; } };
console.log('u.custom:', util.inspect(customObj));
console.log('u.deep:', util.isDeepStrictEqual({ a: [1, new Map([[2, 3]])] }, { a: [1, new Map([[2, 3]])] }), util.isDeepStrictEqual(1, '1'));

const cbFn = (a, b, cb) => setTimeout(() => cb(null, a + b), 1);
const pFn = util.promisify(cbFn);
console.log('u.promisify:', await pFn(19, 23));

const asyncFn = async (x) => x * 2;
const cbd = util.callbackify(asyncFn);
console.log('u.callbackify:', await new Promise((r, j) => cbd(21, (e, v) => e ? j(e) : r(v))));

const parsed = util.parseArgs({
  args: ['-ab', '--name=lex', '--tag', 'x', '--tag', 'y', '--', 'pos1', '--pos2'],
  options: {
    alpha: { type: 'boolean', short: 'a' },
    beta: { type: 'boolean', short: 'b' },
    name: { type: 'string' },
    tag: { type: 'string', multiple: true },
    def: { type: 'string', default: 'fallback' },
  },
  allowPositionals: true,
});
console.log('u.parseArgs:', JSON.stringify(parsed));

// util.types
console.log('u.types:',
  util.types.isDate(new Date()),
  util.types.isRegExp(/abc/),
  util.types.isMap(new Map()),
  util.types.isSet(new Set()),
  util.types.isPromise(Promise.resolve()),
  util.types.isUint8Array(new Uint8Array(2)),
  util.types.isTypedArray(new Int32Array(2)),
  util.types.isArrayBuffer(new ArrayBuffer(2)),
  util.types.isDataView(new DataView(new ArrayBuffer(2))),
  util.types.isNativeError(new TypeError('x')),
  util.types.isAsyncFunction(async () => {}),
  util.types.isGeneratorFunction(function* () {}),
  util.types.isProxy(new Proxy({}, {})),
  util.types.isProxy({}),
  util.types.isWeakMap(new WeakMap()),
  util.types.isWeakSet(new WeakSet()),
  util.types.isBoxedPrimitive(new String('x')),
  util.types.isBoxedPrimitive('x'),
  util.types.isAnyArrayBuffer(new ArrayBuffer(1))
);

// 3. node:querystring
const q = qs.parse('a=1&b=hello+world&b=2%203');
console.log('qs.parse:', JSON.stringify(q));
console.log('qs.str:', qs.stringify({ a: '1', b: ['x', 'y z'] }));

// 4. node:string_decoder (split 3-byte € and 4-byte 🚀 across chunk boundaries!)
const dec = new StringDecoder('utf8');
const euro = Buffer.from('€', 'utf8'); // 3 bytes: E2 82 AC
const rocket = Buffer.from('🚀', 'utf8'); // 4 bytes: F0 9F 9A 80
let out = '';
out += dec.write(euro.subarray(0, 1));
out += dec.write(euro.subarray(1, 2));
out += dec.write(euro.subarray(2, 3));
out += dec.write(rocket.subarray(0, 2));
out += dec.write(rocket.subarray(2, 3));
out += dec.write(rocket.subarray(3, 4));
out += dec.end();
console.log('sd:', out, out === '€🚀');

// 5. node:url extras
const uFile = pathToFileURL('/tmp/hello world.txt');
console.log('url.f2p:', uFile.href, fileURLToPath(uFile));
const legacy = url.parse('https://user:pass@example.com:8080/p/q?a=1&b=2#h', true);
console.log('url.parse:', legacy.protocol, legacy.hostname, legacy.port, legacy.pathname, JSON.stringify(legacy.query), legacy.hash);
console.log('url.fmt:', url.format({ protocol: 'https:', hostname: 'example.com', pathname: '/a', query: { k: 'v' } }));
console.log('url.res:', url.resolve('https://example.com/a/b', '../c'));
