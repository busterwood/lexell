// A recursive function that is reassigned must not keep calling its old self.
function a(n) { return n ? a(n - 1) : "old"; }
function b(n) { return n ? b(n - 1) : "old"; }
function c(n) { return n ? c(n - 1) : "old"; }
function d(n) { return n ? d(n - 1) : "old"; }
function e(n) { return n ? e(n - 1) : "old"; }
var oa = a, ob = b, oc = c, od = d, oe = e;
a = function () { return "new a"; };
b += 0; c ||= 1; d ??= 1; oe(0); e
  = function () { return "new e"; };
print([oa(3), typeof b, oc(2), od(2), oe(2)].join());
function keep(n) { return n > 0 ? keep(n - 1) + 1 : 0; }
var cnt = 0; cnt++; var keepX = 1; keepX += 1; var x_keep = 2; x_keep = 3;
print(keep(100) + " " + (keep == keep));
