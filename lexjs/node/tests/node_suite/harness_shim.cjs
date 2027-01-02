'use strict';
// Harness wrapper for unmodified Node.js test/parallel/ files.
// Only intercepts worker_threads.isMainThread / cluster.isPrimary required by
// test/common/index.js itself — upstream test files remain 100% unmodified.
const fs = require('node:fs');
const path = require('node:path');

const testFile = path.resolve(process.argv[2]);
process.argv = [process.execPath, testFile, ...process.argv.slice(3)];
process.env.NODE_SKIP_FLAG_CHECK = '1';

const origRequire = require;
const commonDir = path.resolve(path.dirname(testFile), '../common');
const modCache = Object.create(null);

function makeRequire(fromFile) {
  const baseDir = path.dirname(fromFile);
  const req = function(id) {
    if (id === 'worker_threads' || id === 'node:worker_threads') {
      return { isMainThread: true, threadId: 0, parentPort: null, workerData: null };
    }
    if (id === 'cluster' || id === 'node:cluster') {
      return { isPrimary: true, isMaster: true, isWorker: false };
    }
    if (id.startsWith('.') || id.startsWith('/')) {
      const target = path.resolve(baseDir, id);
      const candidates = [target, target + '.js', target + '.json', path.join(target, 'index.js')];
      for (const c of candidates) {
        if (fs.existsSync(c) && fs.statSync(c).isFile()) {
          if (c.endsWith('.json')) return JSON.parse(fs.readFileSync(c, 'utf8'));
          return loadWithShim(c);
        }
      }
    }
    return origRequire(id);
  };
  req.resolve = (id) => {
    if (id.startsWith('.') || id.startsWith('/')) return path.resolve(baseDir, id);
    return origRequire.resolve ? origRequire.resolve(id) : id;
  };
  req.cache = modCache;
  req.main = modCache[testFile];
  return req;
}

function loadWithShim(file) {
  if (modCache[file]) return modCache[file].exports;
  const mod = { id: file, filename: file, exports: {}, loaded: false, path: path.dirname(file), paths: [] };
  modCache[file] = mod;
  const src = fs.readFileSync(file, 'utf8').replace(/^#![^\n]*/, '');
  const fn = eval('(function(exports, require, module, __filename, __dirname){' + src + '\n})');
  fn(mod.exports, makeRequire(file), mod, file, path.dirname(file));
  mod.loaded = true;
  return mod.exports;
}

loadWithShim(testFile);
