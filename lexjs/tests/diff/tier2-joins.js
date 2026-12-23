function bb(v,n){ var lx=v[0].x, ux=v[0].x, ly=v[0].y, uy=v[0].y;
  for(var i=1;i<n;++i){ var x=v[i].x, y=v[i].y; lx=lx<x?lx:x; ly=ly<y?ly:y; ux=ux>x?ux:x; uy=uy>y?uy:y }
  return lx+","+ly+","+ux+","+uy }
var v=[{x:-0.5,y:-0.5},{x:0.5,y:-0.5},{x:0.5,y:0.5},{x:-0.5,y:0.5}], seen={};
for(var r=0;r<20000;r++){ var s=bb(v,4); seen[s]=(seen[s]||0)+1 }
print(JSON.stringify(seen));

// Other shapes where a value reaches a join by falling through.
function pick(v) { var a = 0, b = 0.5, c = 0; for (var i = 0; i < v.length; i++) { var x = v[i];
  a = x > 1 ? a : x; b = (x && b) || x; c = x < b ? (x < 0 ? -x : c) : x * 2; a += (c > a ? a : 1.5); } return [a, b, c].join(); }
var w = [3, 0, -2.5, 7, 0.25, -1, 4, 9], got = {};
for (var r = 0; r < 500; r++) { var p = pick(w); got[p] = (got[p] || 0) + 1; }
print(JSON.stringify(got));
