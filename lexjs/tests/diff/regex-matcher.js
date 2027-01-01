// The backtracking matcher: captures, lazy and nested quantifiers, lookaround, backreferences,
// sticky and global positions, case folding, sets; short subjects and long ones.
var L = typeof print === 'function' ? print : console.log;
var res = [/(a+)+b/, /(a*?)(b|ab)*c/, /(?:(a)|(b)|c)+/, /^(?:(\w+)\s?)+$/, /(x)?\1y/, /(?=(\d+))\1:/, /(?!ab)\w{2}/, /(?<=\$)\d+(\.\d\d)?/, /(?<!\$)\b\d+/,
  /(['"])(?:\\.|(?!\1).)*\1/, /(?<y>\d{4})-(?<m>\d\d)/, /\b(\w)(\w)\2\1\b/i, /[^\x00-\x7f]+/, /(a|ab)(c|bcd)(d*)/, /(z)((a+)?(b+)?(c))*/, /a{2,4}?b{0,2}/, /[\]\-a^]+/, /^$|^\s+$/m, /(?:)/, /\u{61}/u, /\p{Lu}\p{Ll}+/u, /(\2)(a)/, /.*?,(.*?),/s, /[k-m]+/i];
var subs = ['', 'aaab', 'aaaaaaaaac', 'ababc', 'abcabc', 'one two three', 'xxy y', '123:45', 'abcd', 'cost $12.50 or 30', '"a\\"b" \'c\'', 'on 2027-01-31', 'Abba noon', 'né 好x', 'abcd', 'zaacbbbcac', 'aaaaabbb', 'x^]-a', ' \n\n  ', 'Élan Paris', 'p,q\nr,s', 'KLMklm\u212a'];
var f = ['', 'g', 'y', 'i', 'gi'], h = 0;
function add(s) { for (var i = 0; i < s.length; i++) h = (h * 33 + s.charCodeAt(i)) | 0; }
res.forEach(function (re0, ri) {
  subs.forEach(function (s, si) {
    f.forEach(function (fl) {
      var re = new RegExp(re0.source, Array.from(new Set(re0.flags + fl)).join('')), m, c = 0;
      do { m = re.exec(s); add(m ? m.index + ':' + re.lastIndex + JSON.stringify(m) + JSON.stringify(m.groups || 0) : 'null' + re.lastIndex); if (m && m[0] === '') re.lastIndex++; } while (m && (re.global || re.sticky) && ++c < 20);
      if (re.global) { add(JSON.stringify(s.match(re))); add(s.replace(re, '<$&$1>')); }
      if (!re.sticky) add(JSON.stringify(s.split(re)));
    });
  });
  L(ri, re0.source, h);
});
var big = 'lorem ipsum dolor '.repeat(3000) + 'the end 42';
L(big.match(/\bd\w+/g).length, big.search(/(\w+) (\d+)$/), /(?:\w+ )+(\d+)/.exec(big)[1], big.replace(/o(.)/g, '$1o').length);
