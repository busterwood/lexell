import crypto from 'node:crypto';
import zlib from 'node:zlib';

// 1. SHA-256 of 1 MB buffer (x50)
const oneMb = Buffer.alloc(1024 * 1024, 0x41);
let t0 = performance.now();
let lastLen = 0;
for (let i = 0; i < 50; i++) {
  lastLen = crypto.createHash('sha256').update(oneMb).digest().length;
}
let t1 = performance.now();
console.log(`sha256_1mb_x50_ms=${(t1 - t0).toFixed(2)} len=${lastLen}`);

// 2. HMAC-SHA256 (x5000)
const hmacKey = Buffer.from('benchmark-hmac-secret-key-32byte');
const hmacMsg = Buffer.from('The quick brown fox jumps over the lazy dog');
t0 = performance.now();
for (let i = 0; i < 5000; i++) {
  lastLen = crypto.createHmac('sha256', hmacKey).update(hmacMsg).digest().length;
}
t1 = performance.now();
console.log(`hmac_sha256_x5000_ms=${(t1 - t0).toFixed(2)} len=${lastLen}`);

// 3. AES-256-GCM 64 KB encrypt + decrypt (x500)
const aesKey = Buffer.alloc(32, 0x55);
const aesIv = Buffer.alloc(12, 0x11);
const aesData = Buffer.alloc(65536, 0x42);
t0 = performance.now();
for (let i = 0; i < 500; i++) {
  const c = crypto.createCipheriv('aes-256-gcm', aesKey, aesIv);
  const ct = Buffer.concat([c.update(aesData), c.final()]);
  const tag = c.getAuthTag();
  const d = crypto.createDecipheriv('aes-256-gcm', aesKey, aesIv);
  d.setAuthTag(tag);
  const pt = Buffer.concat([d.update(ct), d.final()]);
  lastLen = pt.length;
}
t1 = performance.now();
console.log(`aes256_gcm_64kb_x500_ms=${(t1 - t0).toFixed(2)} len=${lastLen}`);

// 4. zlib gzip + gunzip of 256 KB text (x20)
const zInput = Buffer.from('Lorem ipsum dolor sit amet, consectetur adipiscing elit. '.repeat(4600), 'utf8');
t0 = performance.now();
for (let i = 0; i < 20; i++) {
  const gz = zlib.gzipSync(zInput);
  const out = zlib.gunzipSync(gz);
  lastLen = out.length;
}
t1 = performance.now();
console.log(`zlib_gzip_gunzip_256kb_x20_ms=${(t1 - t0).toFixed(2)} len=${lastLen}`);
