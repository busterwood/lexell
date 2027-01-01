var L = typeof print === 'function' ? print : console.log;
function st() { return JSON.stringify([RegExp.lastMatch, RegExp.$1, RegExp.$2, RegExp.leftContext, RegExp.rightContext, RegExp.lastParen]); }
function go(s) { if (/(\d+)-(\w)/.test(s)) return RegExp.$1 + ':' + RegExp.$2; return 'no ' + RegExp.$1; }
var seen = {}; for (var i = 0; i < 20000; i++) { var k = go(i % 3 ? 'x' + (i % 5) + '-q' : 'none'); seen[k] = 1; } L(Object.keys(seen).sort().join());
L('abc12def'.replace(/([a-z])(\d)/g, function () { return '<' + RegExp.$1 + RegExp.$2 + '>'; })); L(st());
L('a1b2c3'.replace(/[a-z](\d)/g, function (m) { return RegExp.$1 + RegExp.lastMatch; })); L(st());
L('a,b;c'.split(/([,;])/).join('|')); L(st());
L('zzz'.replace(/q/, '')); L(st());
var g = /o(.)/g; while (g.exec('foo bor')) L(st());
L('é1ü2'.match(/(\d)/g) + ''); L(st());
L('xéy'.search(/é(y)/)); L(st());
L('a b'.replace(/ /g, '')); L(st());
var re = /(a)|(b)/; re.exec('b'); L(st()); L(typeof RegExp.$9, RegExp.$9 === '');
L('q1'.replaceAll(/q(\d)/g, 'z')); L(st());
