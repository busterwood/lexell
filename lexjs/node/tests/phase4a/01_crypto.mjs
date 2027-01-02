import crypto from 'node:crypto';
import assert from 'node:assert/strict';

// 1. Digests: SHA-1, SHA-256, SHA-384, SHA-512, MD5, case/hyphen tolerance, copy(), update()
for (const alg of ['md5', 'sha1', 'sha256', 'sha-256', 'SHA384', 'sha512']) {
  const h = crypto.createHash(alg);
  h.update('hello ');
  const h2 = h.copy();
  h.update('world');
  h2.update('lexjs');
  console.log(alg.toLowerCase().replace(/-/g, '') + ':' + h.digest('hex') + ':' + h2.digest('base64'));
}

// Digest returning Buffer + binary input
const binInput = Buffer.from([0, 1, 2, 253, 254, 255]);
const rawHash = crypto.createHash('sha256').update(binInput).digest();
assert.ok(Buffer.isBuffer(rawHash));
assert.equal(rawHash.length, 32);
console.log('raw_hash:' + rawHash.toString('hex'));

// Digest already called throws
{
  const h = crypto.createHash('sha256');
  h.update('x');
  h.digest('hex');
  let threw = false;
  try { h.update('y'); } catch (e) { threw = true; }
  console.log('hash_after_digest_throws:' + threw);
}

// 2. HMAC across all 5 algorithms
for (const alg of ['md5', 'sha1', 'sha256', 'sha384', 'sha512']) {
  const m = crypto.createHmac(alg, 'super-secret-key');
  m.update('part1-');
  m.update('part2');
  const m2 = crypto.createHmac(alg, 'super-secret-key');
  m2.update('part1-part3');
  console.log('hmac_' + alg + ':' + m.digest('hex') + ':' + m2.digest('hex'));
}

// 3. PBKDF2 sync + async
const dk256 = crypto.pbkdf2Sync('password', 'salt', 1000, 32, 'sha256');
const dk512 = crypto.pbkdf2Sync('password', 'salt', 500, 64, 'sha512');
const dk1 = crypto.pbkdf2Sync('password', 'salt', 100, 20, 'sha1');
console.log('pbkdf2_256:' + dk256.toString('hex'));
console.log('pbkdf2_512:' + dk512.toString('hex'));
console.log('pbkdf2_1:' + dk1.toString('hex'));

await new Promise((resolve, reject) => {
  crypto.pbkdf2('password', 'salt', 1000, 32, 'sha256', (err, key) => {
    if (err) reject(err);
    else {
      assert.equal(key.toString('hex'), dk256.toString('hex'));
      console.log('pbkdf2_async:ok');
      resolve();
    }
  });
});

// 4. HKDF sync + async (returns ArrayBuffer!)
const okm = crypto.hkdfSync('sha256', 'ikm-data', 'salt-data', 'info-data', 42);
assert.ok(okm instanceof ArrayBuffer);
assert.equal(okm.byteLength, 42);
console.log('hkdf_256:' + Buffer.from(okm).toString('hex'));

await new Promise((resolve, reject) => {
  crypto.hkdf('sha256', 'ikm-data', 'salt-data', 'info-data', 42, (err, key) => {
    if (err) reject(err);
    else {
      assert.ok(key instanceof ArrayBuffer);
      assert.equal(Buffer.from(key).toString('hex'), Buffer.from(okm).toString('hex'));
      console.log('hkdf_async:ok');
      resolve();
    }
  });
});

// 5. AES-128-GCM & AES-256-GCM (AAD + authTag + decrypt + tamper rejection)
for (const [alg, keyLen] of [['aes-128-gcm', 16], ['aes-256-gcm', 32]]) {
  const key = Buffer.alloc(keyLen, 0x42);
  const iv = Buffer.alloc(12, 0x13);
  const aad = Buffer.from('header-aad');
  const pt = Buffer.from('The quick brown fox jumps over the lazy dog!');
  const c = crypto.createCipheriv(alg, key, iv);
  c.setAAD(aad);
  const ct = Buffer.concat([c.update(pt), c.final()]);
  const tag = c.getAuthTag();
  console.log(alg + '_ct:' + ct.toString('hex'));
  console.log(alg + '_tag:' + tag.toString('hex'));

  const d = crypto.createDecipheriv(alg, key, iv);
  d.setAAD(aad);
  d.setAuthTag(tag);
  const dec = Buffer.concat([d.update(ct), d.final()]);
  console.log(alg + '_dec:' + dec.toString('utf8'));

  // Tamper rejection
  const badTag = Buffer.from(tag);
  badTag[0] ^= 0xFF;
  const d2 = crypto.createDecipheriv(alg, key, iv);
  d2.setAAD(aad);
  d2.setAuthTag(badTag);
  let tamperedThrew = false;
  try {
    d2.update(ct);
    d2.final();
  } catch (e) { tamperedThrew = true; }
  console.log(alg + '_tamper_rejected:' + tamperedThrew);
}

// 6. AES-128-CBC & AES-256-CBC (with PKCS#7 padding)
for (const [alg, keyLen] of [['aes-128-cbc', 16], ['aes-256-cbc', 32]]) {
  const key = Buffer.alloc(keyLen, 0x24);
  const iv = Buffer.alloc(16, 0x07);
  const pt = Buffer.from('hello aes-cbc world with pkcs7 padding!');
  const c = crypto.createCipheriv(alg, key, iv);
  const ct = Buffer.concat([c.update(pt), c.final()]);
  console.log(alg + '_ct:' + ct.toString('hex'));
  const d = crypto.createDecipheriv(alg, key, iv);
  const dec = Buffer.concat([d.update(ct), d.final()]);
  console.log(alg + '_dec:' + dec.toString('utf8'));
}

// 7. ChaCha20-Poly1305
{
  const key = Buffer.alloc(32, 0x55);
  const iv = Buffer.alloc(12, 0xAA);
  const aad = Buffer.from('chacha-aad');
  const pt = Buffer.from('ChaCha20-Poly1305 authenticated message!');
  const c = crypto.createCipheriv('chacha20-poly1305', key, iv, { authTagLength: 16 });
  c.setAAD(aad);
  const ct = Buffer.concat([c.update(pt), c.final()]);
  const tag = c.getAuthTag();
  console.log('chacha_ct:' + ct.toString('hex'));
  console.log('chacha_tag:' + tag.toString('hex'));

  const d = crypto.createDecipheriv('chacha20-poly1305', key, iv, { authTagLength: 16 });
  d.setAAD(aad);
  d.setAuthTag(tag);
  const dec = Buffer.concat([d.update(ct), d.final()]);
  console.log('chacha_dec:' + dec.toString('utf8'));
}

// 8. timingSafeEqual
{
  const a = Buffer.from('abcdef');
  const b = Buffer.from('abcdef');
  const c = Buffer.from('abcdeg');
  const d = Buffer.from('short');
  console.log('tse:' + crypto.timingSafeEqual(a, b) + ',' + crypto.timingSafeEqual(a, c));
  let code = '';
  try { crypto.timingSafeEqual(a, d); } catch (e) { code = e.code; }
  console.log('tse_err:' + code);
}

// 9. randomBytes, randomFillSync, randomUUID, randomInt
{
  const rb = crypto.randomBytes(32);
  assert.equal(rb.length, 32);
  const rf = Buffer.alloc(16);
  const ret = crypto.randomFillSync(rf, 4, 8);
  assert.equal(ret, rf);
  assert.equal(rf[0], 0);
  const u = crypto.randomUUID();
  assert.ok(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(u));
  for (let i = 0; i < 20; i++) {
    const r = crypto.randomInt(10, 20);
    assert.ok(r >= 10 && r < 20);
  }
  console.log('random_ok:true');
}

// 10. getHashes()
const hs = crypto.getHashes();
console.log('has_sha256:' + hs.includes('sha256') + ',has_sha512:' + hs.includes('sha512'));

// 11. Global WebCrypto (crypto.getRandomValues, crypto.randomUUID, crypto.subtle)
{
  assert.ok(typeof globalThis.crypto === 'object');
  assert.ok(typeof globalThis.crypto.subtle === 'object');
  const ta = new Uint8Array(16);
  const ret = globalThis.crypto.getRandomValues(ta);
  assert.equal(ret, ta);

  // QuotaExceededError for > 65536 bytes
  let quotaThrew = false;
  try { globalThis.crypto.getRandomValues(new Uint8Array(65537)); }
  catch (e) { quotaThrew = true; }
  console.log('wc_quota_threw:' + quotaThrew);

  // subtle.digest
  const msg = new TextEncoder().encode('webcrypto-digest-test');
  const dig = await globalThis.crypto.subtle.digest('SHA-256', msg);
  assert.ok(dig instanceof ArrayBuffer);
  console.log('wc_digest:' + Buffer.from(dig).toString('hex'));

  // subtle HMAC importKey / sign / verify
  const hkey = await globalThis.crypto.subtle.importKey(
    'raw', new TextEncoder().encode('wc-hmac-key'),
    { name: 'HMAC', hash: 'SHA-256' }, true, ['sign', 'verify']
  );
  const sig = await globalThis.crypto.subtle.sign('HMAC', hkey, msg);
  const ok = await globalThis.crypto.subtle.verify('HMAC', hkey, sig, msg);
  const bad = await globalThis.crypto.subtle.verify('HMAC', hkey, sig, new Uint8Array([1, 2, 3]));
  console.log('wc_hmac:' + Buffer.from(sig).toString('hex') + ':' + ok + ':' + bad);

  // subtle AES-GCM importKey / encrypt / decrypt
  const akey = await globalThis.crypto.subtle.importKey(
    'raw', Buffer.alloc(32, 0x77),
    { name: 'AES-GCM' }, true, ['encrypt', 'decrypt']
  );
  const iv = Buffer.alloc(12, 0x33);
  const aad = new TextEncoder().encode('wc-aad');
  const ct = await globalThis.crypto.subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: aad }, akey, msg
  );
  console.log('wc_aesgcm_ct:' + Buffer.from(ct).toString('hex'));
  const pt = await globalThis.crypto.subtle.decrypt(
    { name: 'AES-GCM', iv, additionalData: aad }, akey, ct
  );
  console.log('wc_aesgcm_pt:' + new TextDecoder().decode(pt));

  // subtle PBKDF2 deriveBits
  const pkey = await globalThis.crypto.subtle.importKey(
    'raw', new TextEncoder().encode('password'),
    'PBKDF2', false, ['deriveBits']
  );
  const bits = await globalThis.crypto.subtle.deriveBits(
    { name: 'PBKDF2', salt: new TextEncoder().encode('salt'), iterations: 1000, hash: 'SHA-256' },
    pkey, 256
  );
  console.log('wc_pbkdf2:' + Buffer.from(bits).toString('hex'));
}
