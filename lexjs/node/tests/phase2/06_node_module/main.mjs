import Module, { builtinModules, isBuiltin, createRequire, syncBuiltinESMExports } from 'node:module';

console.log('has_builtin_events=' + builtinModules.includes('events'));
console.log('has_builtin_module=' + builtinModules.includes('module'));
console.log('is_builtin_bare=' + isBuiltin('events'));
console.log('is_builtin_node=' + isBuiltin('node:events'));
console.log('is_builtin_mod=' + isBuiltin('node:module'));
console.log('is_builtin_fake=' + isBuiltin('definitely-not-builtin'));
console.log('mod_is_builtin=' + Module.isBuiltin('buffer'));
console.log('mod_sync_fn=' + (typeof syncBuiltinESMExports === 'function'));
console.log('mod_create_eq=' + (Module.createRequire === createRequire));
console.log('mod_resolve_fn=' + (typeof Module._resolveFilename === 'function'));

// createRequire with file:// string, URL object, and absolute path string
const r1 = createRequire(import.meta.url);
const r2 = createRequire(new URL(import.meta.url));
const r3 = createRequire(import.meta.filename);
console.log('req_file_url=' + r1('./val.cjs').v);
console.log('req_url_obj=' + r2('./val.cjs').v);
console.log('req_path=' + r3('./val.cjs').v);
console.log('cache_eq=' + (r1.cache === Module._cache));
console.log('same_cached=' + (r1('./val.cjs') === r2('./val.cjs')));
