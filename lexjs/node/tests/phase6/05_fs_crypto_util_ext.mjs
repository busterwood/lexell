import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import util from 'node:util';

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'lexp6-'));

try {
  // 1. fs.realpathSync.native & fs.realpath.native
  console.log('realpath native:', typeof fs.realpathSync.native, typeof fs.realpath.native);
  const rp = fs.realpathSync.native(tmp);
  console.log('realpath eq:', rp === fs.realpathSync(tmp));

  // 2. fs.cpSync & fs.promises.cp
  const srcDir = path.join(tmp, 'src');
  fs.mkdirSync(path.join(srcDir, 'sub'), { recursive: true });
  fs.writeFileSync(path.join(srcDir, 'a.txt'), 'alpha');
  fs.writeFileSync(path.join(srcDir, 'sub', 'b.txt'), 'beta');
  const dst1 = path.join(tmp, 'dst1');
  fs.cpSync(srcDir, dst1, { recursive: true });
  console.log('cpSync:', fs.readFileSync(path.join(dst1, 'a.txt'), 'utf8'), fs.readFileSync(path.join(dst1, 'sub', 'b.txt'), 'utf8'));
  const dst2 = path.join(tmp, 'dst2');
  await fs.promises.cp(srcDir, dst2, { recursive: true, filter: (s) => !s.endsWith('b.txt') });
  console.log('cp filter:', fs.existsSync(path.join(dst2, 'a.txt')), fs.existsSync(path.join(dst2, 'sub', 'b.txt')));

  // 3. fs.opendirSync & fs.promises.opendir
  const dSync = fs.opendirSync(srcDir);
  const names1 = [];
  let ent;
  while ((ent = dSync.readSync()) !== null) names1.push(ent.name);
  dSync.closeSync();
  names1.sort();
  console.log('opendirSync:', names1.join(','));

  const dAsync = await fs.promises.opendir(srcDir);
  const names2 = [];
  for await (const e of dAsync) names2.push(e.name + ':' + (e.isDirectory() ? 'D' : 'F'));
  names2.sort();
  console.log('opendir async:', names2.join(','));

  // 4. statSync({ bigint: true }) & lstatSync & fstatSync
  const fpath = path.join(srcDir, 'a.txt');
  const bs = fs.statSync(fpath, { bigint: true });
  console.log('stat bigint:', typeof bs.size, bs.size.toString(), typeof bs.mtimeNs, bs.mtimeNs > 0n, bs.isFile());
  const lbs = fs.lstatSync(fpath, { bigint: true });
  console.log('lstat bigint:', typeof lbs.ino, lbs.ino === bs.ino);
  const fd = fs.openSync(fpath, 'r');
  const fbs = fs.fstatSync(fd, { bigint: true });
  fs.closeSync(fd);
  console.log('fstat bigint:', typeof fbs.size, fbs.size === 5n);

  // 5. statfsSync & fs.promises.statfs
  const sf = fs.statfsSync(tmp);
  console.log('statfs:', sf.bsize > 0, sf.blocks > 0);
  const sfa = await fs.promises.statfs(tmp);
  console.log('statfs async:', sfa.bsize === sf.bsize);

  // 6. crypto.hash
  console.log('crypto.hash sha256:', crypto.hash('sha256', 'hello'));
  console.log('crypto.hash md5 b64:', crypto.hash('md5', 'hello', 'base64'));

  // 7. crypto.scryptSync & scrypt (RFC 7914 vector)
  const sc1 = crypto.scryptSync('password', 'NaCl', 32, { N: 16, r: 1, p: 1 });
  console.log('scryptSync:', sc1.toString('hex'));
  const sc2 = await new Promise((resolve, reject) => {
    crypto.scrypt('password', 'NaCl', 32, { N: 16, r: 1, p: 1 }, (err, dk) => err ? reject(err) : resolve(dk));
  });
  console.log('scrypt eq:', sc1.equals(sc2));

  // 8. Ed25519 generateKeyPairSync + sign/verify + export
  const ed = crypto.generateKeyPairSync('ed25519');
  const msg = Buffer.from('wave-a-test-message');
  const sig = crypto.sign(null, msg, ed.privateKey);
  console.log('ed25519 sig len:', sig.length);
  console.log('ed25519 verify ok:', crypto.verify(null, msg, ed.publicKey, sig));
  console.log('ed25519 verify bad:', crypto.verify(null, Buffer.from('tampered'), ed.publicKey, sig));
  const pem = ed.publicKey.export({ type: 'spki', format: 'pem' });
  console.log('ed25519 pem:', pem.startsWith('-----BEGIN PUBLIC KEY-----'));

  // 9. X25519 keygen
  const x = crypto.generateKeyPairSync('x25519');
  console.log('x25519 der len:', x.publicKey.export({ type: 'spki', format: 'der' }).length);

  // 10. EC P-256 generateKeyPairSync + createSign / createVerify
  const ec = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  const signer = crypto.createSign('sha256');
  signer.update('hello ecdsa');
  const ecSig = signer.sign(ec.privateKey);
  const verifier = crypto.createVerify('sha256');
  verifier.update('hello ecdsa');
  console.log('ecdsa verify ok:', verifier.verify(ec.publicKey, ecSig));

  // 11. util.stripVTControlCharacters, styleText, aborted
  console.log('stripVT:', util.stripVTControlCharacters('\u001b[31mred\u001b[39m \u001b[1mbold\u001b[22m'));
  const prevForce = process.env.FORCE_COLOR;
  process.env.FORCE_COLOR = '1';
  const styled = util.styleText('green', 'ok');
  console.log('styleText:', JSON.stringify(styled), 'stripped:', util.stripVTControlCharacters(styled));
  if (prevForce === undefined) delete process.env.FORCE_COLOR;
  else process.env.FORCE_COLOR = prevForce;

  const ac = new AbortController();
  const abP = util.aborted(ac.signal, {});
  ac.abort();
  await abP;
  console.log('util.aborted: ok');
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}
