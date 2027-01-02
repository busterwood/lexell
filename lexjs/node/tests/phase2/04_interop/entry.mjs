import cjsDefault, { foo, bar, add } from './cjs_mod.cjs';
import { beta, gamma } from './reexp.mjs';
import { EventEmitter as EE1 } from 'events';
import { EventEmitter as EE2 } from 'node:events';
import { createRequire } from 'node:module';

console.log('cjs_default=' + cjsDefault.foo + ':' + cjsDefault.bar);
console.log('cjs_named=' + foo + ':' + bar + ':' + add(2, 3));
console.log('reexp=' + beta + ':' + gamma);
console.log('builtin_same=' + (EE1 === EE2));
console.log('meta_url=' + import.meta.url.startsWith('file://') + ':' + import.meta.url.endsWith('/entry.mjs'));
console.log('meta_file=' + import.meta.filename.endsWith('/entry.mjs'));
console.log('meta_dir=' + import.meta.dirname.endsWith('/04_interop'));
console.log('meta_resolve=' + import.meta.resolve('./base.mjs').endsWith('/04_interop/base.mjs'));
console.log('meta_resolve_builtin=' + import.meta.resolve('events'));

const req = createRequire(import.meta.url);
console.log('create_req=' + req('./cjs_mod.cjs').foo);
console.log('create_req_main=' + (req.main === undefined));

// Dynamic import rejection on missing module (must return rejected Promise, not throw synchronously!)
let syncThrew = false;
let rejectedMsg = '';
const p = (function () {
  try {
    return import('./nonexistent_xyz.mjs');
  } catch (e) {
    syncThrew = true;
    return Promise.resolve();
  }
})();
p.catch((e) => {
  rejectedMsg = String(e.code || e.message).length > 0 ? 'rejected' : 'empty';
}).then(() => {
  console.log('dyn_sync_threw=' + syncThrew);
  console.log('dyn_missing=' + rejectedMsg);
});
