// `%` is exact (C fmod), in every tier.
function m(a, b) { return a % b; }
var r;
for (var k = 0; k < 200; k++) r = [m(1e17, 1000003), m(123456789012345678, 7), m(5.5, 2), m(-7, 3), m(0.3, 0.1),
  m(1e300, 3), m(5, 1 / 0), m(5, 0), m(1 / 0, 2), m(-7.5, 2), m(7, -3)];
print(r.join());
var x = 1e17; x %= 97; print(x);
function loop() { var s = 0; for (var i = 0; i < 100; i++) { var v = 1e17 + i * 1024; s += v % 1000003; } return s; }
for (var k = 0; k < 200; k++) var z = loop();
print(z);
