// Natives that ignore `this`, called plainly and as properties, with and without conversions.
var n = 0;
var obj = { valueOf: function () { n++; return "42"; }, toString: function () { n++; return "7"; } };
var holder = { pi: parseInt, pf: parseFloat, nan: isNaN, fin: isFinite, ch: String.fromCharCode };
function run(v) {
    return [parseInt(v), parseFloat(v), isNaN(v), isFinite(v), String.fromCharCode(65, v),
            holder.pi(v), holder.pf(v), holder.nan(v), holder.fin(v), holder.ch(v, 66)].join(",");
}
var out = "";
for (var i = 0; i < 400; i++) out = run(i * 1.5);
print(out);
print(run("12.5e1px"), run(undefined), run(null), run(true));
print(run(obj), n);
function thrower() { return parseInt({ toString: function () { throw new Error("boom"); } }); }
for (var j = 0; j < 50; j++) { try { thrower(); } catch (e) { out = e.message; } }
print(out);
