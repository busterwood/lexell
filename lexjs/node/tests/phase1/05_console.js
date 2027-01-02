'use strict';

console.log('str=%s int=%d float=%f json=%j pct=%%', 'hi', 42, 3.5, { a: 1 });
console.info('info-msg');
console.debug('debug-msg');
console.warn('warn-msg');
console.error('error-msg');
console.assert(true, 'should-not-print');
console.assert(false, 'assert-msg');
console.count('c');
console.count('c');
console.countReset('c');
console.count('c');

// Buffer / Map / Set / BigInt / circular
console.log(Buffer.from([0x68, 0x69]));
const m = new Map([['k', 1]]);
console.log(m);
const s = new Set([1, 2]);
console.log(s);
console.log(123n);
const circ = { a: 1 };
circ.self = circ;
console.log('circ=' + (typeof circ.self === 'object'));

// group / groupEnd
console.group('grp');
console.log('inside');
console.groupEnd();
