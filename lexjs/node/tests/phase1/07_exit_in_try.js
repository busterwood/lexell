'use strict';
process.on('exit', (code) => {
  console.log('exit-event:' + code);
});
try {
  process.exit(3);
  console.log('BAD-AFTER-EXIT');
} catch (e) {
  console.log('BAD-CAUGHT');
}
console.log('BAD-OUTSIDE');
