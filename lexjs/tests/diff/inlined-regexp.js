// A regex literal inside an inlined function: the slow allocation path (nursery full) used the
// outer function's constants and built some other regex.
function isWord(s) { return /^[a-z]+$/.test(s) }
function isNumber(s) { return /^[0-9]+$/.test(s) }
function classify(s) { var a = "first", b = "second", c = "third"; if (isNumber(s)) return a; if (isWord(s)) return b; return c }
var words = ["abc", "123", "a1", "zzz", "9"], count = { first: 0, second: 0, third: 0 }, junk;
for (var i = 0; i < 400000; i++) { count[classify(words[i % 5])]++; if (i % 7 == 0) junk = { i: i, a: [i] } }
print(JSON.stringify(count));
