'use strict';
const log = (x) => console.log(x);

// Subclass & predicates
const b0 = Buffer.from('hello');
log('instanceof Buffer=' + (b0 instanceof Buffer));
log('instanceof Uint8Array=' + (b0 instanceof Uint8Array));
log('isView=' + ArrayBuffer.isView(b0));
log('isBuffer(buf)=' + Buffer.isBuffer(b0));
log('isBuffer(u8)=' + Buffer.isBuffer(new Uint8Array(4)));
log('isEncoding utf8=' + Buffer.isEncoding('utf8') + ' utf-8=' + Buffer.isEncoding('utf-8') + ' base64url=' + Buffer.isEncoding('base64url') + ' utf16le=' + Buffer.isEncoding('utf16le') + ' bogus=' + Buffer.isEncoding('bogus'));
log('poolSizeOk=' + (typeof Buffer.poolSize === 'number' && Buffer.poolSize > 0));
log('index=' + b0[0] + ',' + b0[4] + ' len=' + b0.length + ' byteLen=' + b0.byteLength);

// Encodings roundtrip
const utf = 'Hello, 世界 🌍!';
const bUtf = Buffer.from(utf, 'utf8');
log('utf8=' + (bUtf.toString('utf8') === utf) + ' byteLength=' + Buffer.byteLength(utf, 'utf8') + ' match=' + (bUtf.length === Buffer.byteLength(utf, 'utf8')));
const hex = bUtf.toString('hex');
log('hex=' + (Buffer.from(hex, 'hex').equals(bUtf)));
const b64 = bUtf.toString('base64');
log('b64=' + (Buffer.from(b64, 'base64').equals(bUtf)));
const b64u = Buffer.from([0xfb, 0xff, 0xfe, 0x3f]).toString('base64url');
log('b64u=' + b64u + ' rt=' + Buffer.from(b64u, 'base64url').toString('hex'));
const lat = Buffer.from('\u00e9\u00ff', 'latin1');
log('latin1=' + lat.toString('hex') + ' rt=' + (lat.toString('latin1') === '\u00e9\u00ff'));
const asc = Buffer.from([0x41, 0xc2]);
log('ascii=' + asc.toString('ascii'));
const u16 = Buffer.from('AB😀', 'utf16le');
log('utf16le=' + (u16.toString('utf16le') === 'AB😀') + ' len=' + u16.length);

// alloc / fill / concat / compare / copy
const a1 = Buffer.alloc(6, 'ab');
log('allocFill=' + a1.toString());
const a2 = Buffer.alloc(4, 0x41);
log('allocByte=' + a2.toString());
const c = Buffer.concat([Buffer.from('foo'), Buffer.from('bar'), Buffer.from('baz')]);
log('concat=' + c.toString());
const cShort = Buffer.concat([Buffer.from('foo'), Buffer.from('bar')], 4);
log('concatShort=' + cShort.toString());
log('compare=' + Buffer.compare(Buffer.from('abc'), Buffer.from('abd')) + ',' + Buffer.compare(Buffer.from('abc'), Buffer.from('abc')) + ',' + Buffer.compare(Buffer.from('abd'), Buffer.from('abc')));
log('instCompare=' + Buffer.from('xxabcyy').compare(Buffer.from('zzabczz'), 2, 5, 2, 5));

// slice/subarray aliasing
const orig = Buffer.from('abcdef');
const sl = orig.slice(2, 5);
sl[0] = 0x58; // 'X'
log('sliceAlias=' + orig.toString() + ' sub=' + orig.subarray(1, 4).toString());

// from ArrayBuffer view aliasing
const ab = new ArrayBuffer(8);
const bv = Buffer.from(ab, 2, 4);
bv.write('test', 0, 'ascii');
log('abView=' + new Uint8Array(ab)[2] + ',' + bv.byteOffset + ',' + bv.length + ',' + bv.toString());

// overlapping self-copy (memmove)
const mv = Buffer.from('0123456789');
mv.copy(mv, 2, 0, 5);
log('memmove=' + mv.toString());

// indexOf / lastIndexOf / includes
const h = Buffer.from('hello world hello');
log('search=' + h.indexOf('world') + ',' + h.indexOf('hello', 1) + ',' + h.lastIndexOf('hello') + ',' + h.includes('world') + ',' + h.includes('xyz'));

// toJSON
log('json=' + JSON.stringify(Buffer.from([1, 2, 3]).toJSON()));

// swap16/32/64
const s16 = Buffer.from([1, 2, 3, 4]);
s16.swap16();
log('swap16=' + s16.toString('hex'));
const s32 = Buffer.from([1, 2, 3, 4, 5, 6, 7, 8]);
s32.swap32();
log('swap32=' + s32.toString('hex'));
const s64 = Buffer.from([1, 2, 3, 4, 5, 6, 7, 8]);
s64.swap64();
log('swap64=' + s64.toString('hex'));

// Numeric read/write (LE/BE + BigInt + Float/Double + lowercase aliases)
const num = Buffer.alloc(64);
num.writeInt8(-42, 0);
num.writeUInt8(200, 1);
num.writeUint8(201, 2);
num.writeInt16LE(-1234, 4);
num.writeInt16BE(-1234, 6);
num.writeUInt16LE(50000, 8);
num.writeUint16BE(50001, 10);
num.writeInt32LE(-123456789, 12);
num.writeInt32BE(-123456789, 16);
num.writeUInt32LE(3000000000, 20);
num.writeUint32BE(3000000001, 24);
num.writeBigInt64LE(-9007199254740993n, 28);
num.writeBigInt64BE(-9007199254740993n, 36);
num.writeBigUInt64LE(18446744073709551615n, 44);
num.writeFloatLE(3.5, 52);
num.writeDoubleBE(3.141592653589793, 56);
log('num8=' + num.readInt8(0) + ',' + num.readUInt8(1) + ',' + num.readUint8(2));
log('num16=' + num.readInt16LE(4) + ',' + num.readInt16BE(6) + ',' + num.readUInt16LE(8) + ',' + num.readUint16BE(10));
log('num32=' + num.readInt32LE(12) + ',' + num.readInt32BE(16) + ',' + num.readUInt32LE(20) + ',' + num.readUint32BE(24));
log('num64=' + num.readBigInt64LE(28) + ',' + num.readBigInt64BE(36) + ',' + num.readBigUInt64LE(44));
log('numF=' + num.readFloatLE(52) + ',' + num.readDoubleBE(56));
