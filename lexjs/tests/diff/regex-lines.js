var L = typeof print === 'function' ? print : console.log;
var T = ['a\r\nb\r\n', 'a\rb', '\r', '\n\r', 'x\u2028y\u2029', 'aa\n\nbb', 'ab\r\ncd\n\ref', ''];
[/$/gm, /^/gm, /^.*$/gm, /a$/m, /^b/m, /(.*)$/m, /^$/gm, /\w+$/gm, /^\w/gm, /^(?:a|b|cd)/gm, /(?:b|d)$/gm, /[^]$/gm, /^\s*$/gm, /.$/gm, /\r$/m, /^ef/m, /y$/m, /^y/m, /^(.)(.?)$/gm, /^a|^e/gm].forEach(function (r) { T.forEach(function (t, i) { var o = []; r.lastIndex = 0; L(r.source, i, JSON.stringify(t.replace(r, '<$&>')), t.search(r), JSON.stringify(t.match(r)), JSON.stringify(t.split(r)), r.test(t)); r.lastIndex = 0; }); });
