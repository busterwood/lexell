import path from 'node:path';
import posix from 'node:path/posix';
import win32 from 'node:path/win32';
import { isBuiltin, builtinModules } from 'node:module';

console.log('builtins:', isBuiltin('path'), isBuiltin('node:path'), isBuiltin('path/posix'), isBuiltin('node:path/win32'), isBuiltin('fs/promises'), isBuiltin('node:stream/promises'), isBuiltin('assert/strict'));
console.log('has_all:', ['assert','assert/strict','fs','fs/promises','os','path','path/posix','path/win32','querystring','stream','stream/promises','string_decoder','url','util'].every((m) => builtinModules.includes(m)));
console.log('same_posix:', path.posix.sep === posix.sep, path.win32.sep === win32.sep, path.sep, path.delimiter, win32.sep, win32.delimiter);

// POSIX join / normalize / resolve / relative
const joins = [
  [],
  ['a', 'b', 'c'],
  ['/a', 'b', '../c'],
  ['a/', '/b/', 'c/'],
  ['', '', ''],
  ['.', './a', 'b/..'],
];
for (const j of joins) {
  console.log('p.join', JSON.stringify(j), '=>', JSON.stringify(path.join(...j)));
}

const norms = ['', '.', '..', '../a', '/..', '/a/b/..', 'a//b/./c/', '/', '//a//b', 'a/b/../../..'];
for (const n of norms) {
  console.log('p.norm', JSON.stringify(n), '=>', JSON.stringify(path.normalize(n)));
}

console.log('p.res.abs:', path.resolve('/a', 'b', '../c', './d'));
console.log('p.res.override:', path.resolve('/a', '/b', 'c'));
console.log('p.res.rel_eq:', path.resolve('a', 'b') === path.join(process.cwd(), 'a', 'b'));

const rels = [
  ['/a/b/c', '/a/b/d'],
  ['/a/b', '/a/b'],
  ['/a/b', '/a/b/c/d'],
  ['/a/b/c/d', '/a/b'],
  ['/a/bc', '/a/b'],
  ['/', '/a/b'],
  ['/a/b', '/'],
];
for (const [f, t] of rels) {
  console.log('p.rel', f, t, '=>', JSON.stringify(path.relative(f, t)));
}

// dirname, basename, extname, parse, format, isAbsolute
const samples = ['', '/', '/a', '/a/', '/a/b', '/a/b/', '/a/b.txt', '/a/.gitignore', '/a/.env.local', 'a.b.c', 'a.', '..', '.', 'dir/.hidden', 'dir/file.js/'];
for (const s of samples) {
  console.log('p.meta', JSON.stringify(s),
    'dir=' + JSON.stringify(path.dirname(s)),
    'base=' + JSON.stringify(path.basename(s)),
    'ext=' + JSON.stringify(path.extname(s)),
    'abs=' + path.isAbsolute(s),
    'parse=' + JSON.stringify(path.parse(s)));
}
console.log('p.bsuf1:', JSON.stringify(path.basename('/foo/bar.js', '.js')));
console.log('p.bsuf2:', JSON.stringify(path.basename('/foo/bar.js', '.ts')));
console.log('p.bsuf3:', JSON.stringify(path.basename('/foo/bar.js/', '.js')));
console.log('p.bsuf4:', JSON.stringify(path.basename('.js', '.js')));
console.log('p.fmt1:', path.format({ root: '/ignored', dir: '/home/user/dir', base: 'file.txt' }));
console.log('p.fmt2:', path.format({ root: '/', base: 'file.txt', ext: '.ignored' }));
console.log('p.fmt3:', path.format({ dir: '/home/user', name: 'index', ext: '.mjs' }));
console.log('p.fmt4:', path.format({ name: 'foo', ext: '.js' }));
console.log('p.ns:', path.toNamespacedPath('/a/b'));

// win32
console.log('w.join1:', win32.join('C:\\foo', 'bar', '..', 'baz'));
console.log('w.join2:', win32.join('foo', 'bar\\baz\\'));
console.log('w.norm1:', win32.normalize('C:\\temp\\\\foo\\bar\\..\\'));
console.log('w.norm2:', win32.normalize('C:////temp\\\\/\\/foo/bar'));
console.log('w.dir1:', win32.dirname('C:\\foo\\bar\\baz.js'));
console.log('w.dir2:', win32.dirname('C:\\foo'));
console.log('w.base1:', win32.basename('C:\\foo\\bar.txt', '.txt'));
console.log('w.base2:', win32.basename('C:bar.txt'));
console.log('w.ext1:', win32.extname('C:\\foo\\.env.local'));
console.log('w.ext2:', win32.extname('C:\\foo\\.gitignore'));
console.log('w.abs:', win32.isAbsolute('C:\\foo'), win32.isAbsolute('C:/foo'), win32.isAbsolute('C:foo'), win32.isAbsolute('\\\\srv\\share\\a'), win32.isAbsolute('a\\b'));
console.log('w.parse1:', JSON.stringify(win32.parse('C:\\path\\dir\\file.txt')));
console.log('w.fmt1:', win32.format({ dir: 'C:\\path\\dir', name: 'file', ext: '.txt' }));
console.log('w.rel1:', win32.relative('C:\\orandea\\test\\aaa', 'C:\\orandea\\impl\\bbb'));
console.log('w.rel2:', win32.relative('C:\\foo\\bar', 'c:\\FOO\\baz'));
console.log('w.res1:', win32.resolve('C:\\foo\\bar', '.\\baz'));
console.log('w.res2:', win32.resolve('C:\\foo', 'D:\\bar'));
