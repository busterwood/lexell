import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'lexnode-fs-'));
try {
  // writeFileSync / readFileSync (Buffer & utf8, string, URL, Buffer path)
  const f1 = path.join(root, 'hello.txt');
  fs.writeFileSync(f1, 'hello world');
  const b1 = fs.readFileSync(f1);
  console.log('isBuf:', Buffer.isBuffer(b1), 'len:', b1.length, 'str:', fs.readFileSync(f1, 'utf8'));
  console.log('encObj:', fs.readFileSync(f1, { encoding: 'utf8' }));
  console.log('urlPath:', fs.readFileSync(pathToFileURL(f1), 'utf8'));
  console.log('bufPath:', fs.readFileSync(Buffer.from(f1), 'utf8'));

  // appendFileSync & binary write/read
  fs.appendFileSync(f1, '!');
  console.log('appended:', fs.readFileSync(f1, 'utf8'));
  const binPath = path.join(root, 'bin.dat');
  const raw = Buffer.from([0, 1, 2, 127, 128, 254, 255]);
  fs.writeFileSync(binPath, raw);
  console.log('binEq:', Buffer.compare(fs.readFileSync(binPath), raw) === 0);

  // copyFileSync + COPYFILE_EXCL
  const f2 = path.join(root, 'copy.txt');
  fs.copyFileSync(f1, f2);
  console.log('copy:', fs.readFileSync(f2, 'utf8'));
  let exclCode = '';
  try { fs.copyFileSync(f1, f2, fs.constants.COPYFILE_EXCL); } catch (e) { exclCode = e.code + ':' + e.errno; }
  console.log('copyExcl:', exclCode);

  // renameSync
  const f3 = path.join(root, 'renamed.txt');
  fs.renameSync(f2, f3);
  console.log('renamed:', !fs.existsSync(f2), fs.existsSync(f3));

  // mkdirSync recursive return value
  const nested = path.join(root, 'a', 'b', 'c');
  const firstCreated = fs.mkdirSync(nested, { recursive: true });
  console.log('mkdirFirst:', firstCreated === path.join(root, 'a'));
  const secondCreated = fs.mkdirSync(nested, { recursive: true });
  console.log('mkdirAgain:', secondCreated === undefined);
  fs.writeFileSync(path.join(nested, 'deep.txt'), 'deep');

  // readdirSync (plain, withFileTypes, recursive)
  const names = fs.readdirSync(root).sort();
  console.log('readdir:', JSON.stringify(names));
  const dents = fs.readdirSync(root, { withFileTypes: true }).sort((x, y) => x.name.localeCompare(y.name));
  console.log('dirents:', dents.map((d) => `${d.name}:${d.isFile() ? 'F' : d.isDirectory() ? 'D' : 'O'}`).join(','));
  const rec = fs.readdirSync(path.join(root, 'a'), { recursive: true }).sort();
  console.log('readdirRec:', JSON.stringify(rec));

  // statSync / lstatSync / symlinkSync / readlinkSync / realpathSync / linkSync
  const linkPath = path.join(root, 'link.txt');
  fs.symlinkSync(f3, linkPath);
  const stLink = fs.statSync(linkPath);
  const lstLink = fs.lstatSync(linkPath);
  console.log('stat:', stLink.isFile(), stLink.isSymbolicLink(), stLink.size, stLink.mtime instanceof Date);
  console.log('lstat:', lstLink.isFile(), lstLink.isSymbolicLink());
  console.log('readlink:', fs.readlinkSync(linkPath) === f3);
  console.log('realpath:', fs.realpathSync(linkPath) === fs.realpathSync(f3));
  console.log('statNoThrow:', fs.statSync(path.join(root, 'missing'), { throwIfNoEntry: false }) === undefined);

  const hardPath = path.join(root, 'hard.txt');
  fs.linkSync(f3, hardPath);
  console.log('hardlink:', fs.statSync(hardPath).ino === fs.statSync(f3).ino);

  // accessSync / chmodSync / truncateSync / utimesSync
  fs.accessSync(f3, fs.constants.F_OK | fs.constants.R_OK | fs.constants.W_OK);
  fs.chmodSync(f3, 0o600);
  console.log('mode:', (fs.statSync(f3).mode & 0o777).toString(8));
  fs.truncateSync(f3, 5);
  console.log('trunc:', fs.readFileSync(f3, 'utf8'));
  const t = new Date('2025-01-01T00:00:00.000Z');
  fs.utimesSync(f3, t, t);
  console.log('utimes:', Math.floor(fs.statSync(f3).mtimeMs / 1000) === Math.floor(t.getTime() / 1000));

  // low-level fd APIs
  const fdFile = path.join(root, 'fd.bin');
  const fd = fs.openSync(fdFile, 'w+');
  const wlen = fs.writeSync(fd, Buffer.from('ABCDEFGH'), 0, 8, 0);
  const rbuf = Buffer.alloc(4);
  const rlen = fs.readSync(fd, rbuf, 0, 4, 2);
  const fst = fs.fstatSync(fd);
  fs.ftruncateSync(fd, 6);
  const fst2 = fs.fstatSync(fd);
  fs.fsyncSync(fd);
  fs.closeSync(fd);
  console.log('fd:', wlen, rlen, rbuf.toString('utf8'), fst.size, fst2.size);

  // Node-compatible error codes
  for (const [label, fn] of [
    ['ENOENT', () => fs.readFileSync(path.join(root, 'nope'))],
    ['EEXIST', () => fs.mkdirSync(path.join(root, 'a'))],
    ['EISDIR', () => fs.readFileSync(path.join(root, 'a'))],
    ['unlinkENOENT', () => fs.unlinkSync(path.join(root, 'nope'))],
  ]) {
    try { fn(); console.log('err_' + label, 'NO_ERR'); }
    catch (e) { console.log('err_' + label, e.code, e.errno < 0, Boolean(e.syscall), Boolean(e.path)); }
  }
} finally {
  fs.rmSync(root, { recursive: true, force: true });
}
console.log('cleaned:', !fs.existsSync(root));
