// Built-in prototypes link back to their constructor, without enumerating it.
var k = [], p;
for (p in [1, 2]) k.push(p); for (p in { a: 1 }) k.push(p); 
for (p in Array.prototype) if (p === "constructor") k.push("AP"); for (p in new Date()) if (p === "constructor") k.push("D");
for (p in /a/) if (p === "constructor") k.push("R");
print(k.join());
function F() {}
print([[].constructor === Array, "".constructor === String, (5).constructor === Number, ({}).constructor === Object,
  F.constructor === Function, /a/.constructor === RegExp, new Date().constructor === Date, Array.prototype.constructor === Array].join());
var protos = [Object.prototype, Function.prototype, Array.prototype, Number.prototype, String.prototype, RegExp.prototype, Date.prototype];
print(protos.map(function (o) {
  var c = Object.assign({}, o), s = { ...o };
  return [Object.keys(o).indexOf("constructor"), Object.entries(o).some(function (e) { return e[0] === "constructor"; }),
    o.hasOwnProperty("constructor"), o.propertyIsEnumerable("constructor"),
    Object.getOwnPropertyDescriptor(o, "constructor").enumerable, "constructor" in c && c.constructor !== Object,
    s.constructor !== Object, (o === Date.prototype ? -1 : String(JSON.stringify(o)).indexOf("constructor"))].join();
}).join(";"));
