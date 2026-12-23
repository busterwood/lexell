// The first interned property name on a fresh object, stored and read in compiled code.
var a = {}; a.prototype = 9;
print(a.prototype, a.hasOwnProperty("prototype"), "prototype" in a, Object.keys(a).join(), JSON.stringify(a));
a.b = 2; print(Object.keys(a).join(), JSON.stringify(a), a.prototype, a.b);
var q = { prototype: 7 };
print(q.hasOwnProperty("prototype"), Object.keys(q).join(), JSON.stringify(q), q.prototype);
function get(o) { return o.prototype; }
function set(v) { var o = {}; o.prototype = v; return o; }
for (var i = 0; i < 300; i++) { var x = set(i), y = get(x), e = get({}); }
print(y, JSON.stringify(x), e, get({ z: 1 }), get({ prototype: 3 }), get(q));
