#!/usr/bin/env node
const helper = require('./helper.cjs');
const data = require('./data.json');
const sub = require('./subdir');
const ev1 = require('events');
const ev2 = require('node:events');

console.log('main_eq=' + (require.main === module));
console.log('loaded_during=' + module.loaded);
console.log('fn_match=' + (__filename === module.filename));
console.log('dir_match=' + (__dirname === module.path));
console.log('helper=' + helper.greet('lex'));
console.log('helper_main_eq=' + helper.wasMain);
console.log('helper_loaded_after=' + require.cache[require.resolve('./helper.cjs')].loaded);
console.log('json=' + data.name + ':' + data.nums.join(','));
console.log('subdir=' + sub.kind);
console.log('events_same=' + (ev1 === ev2));

// Cache hit vs delete require.cache reload
const c1 = require('./counter');
console.log('c1=' + c1.next() + ',' + c1.next());
const c1b = require('./counter');
console.log('c1_cached=' + (c1 === c1b) + ',' + c1b.next());
const cPath = require.resolve('./counter');
delete require.cache[cPath];
const c2 = require('./counter');
console.log('c2_reloaded=' + (c1 !== c2) + ',' + c2.next());

// require.resolve with options.paths
const resolvedAlt = require.resolve('./special', { paths: [__dirname + '/alt'] });
console.log('resolve_alt=' + resolvedAlt.endsWith('/alt/special.js'));

// MODULE_NOT_FOUND
try {
  require('./does-not-exist');
  console.log('missing=UNEXPECTED');
} catch (e) {
  console.log('missing_code=' + e.code);
}

// Invalid JSON syntax error includes filename
try {
  require('./bad.json');
  console.log('bad_json=UNEXPECTED');
} catch (e) {
  console.log('bad_json_name=' + e.name);
  console.log('bad_json_has_file=' + String(e.message).includes('bad.json'));
}

// Stack trace line number accuracy (line 53 throws!)
function boom() {
  throw new Error('trace-check');
}
try {
  boom();
} catch (e) {
  console.log('stack_has_file=' + String(e.stack).includes('main.js'));
  console.log('stack_has_line=' + String(e.stack).includes(':53'));
}
