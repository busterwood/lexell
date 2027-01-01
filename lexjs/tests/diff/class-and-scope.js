// Class constructors, block-scoped functions, microtasks and custom prototypes of built-ins.
function t(n,f){ var r; try{ r=String(f()); }catch(e){ r="THROW "+(e&&e.message||e); } print(n+": "+r); }
function loop(f,n){ var r; for(var i=0;i<(n||6000);i++) r=f(i); return r; }
// block scoping
{ const d=5; let i=0; function g1(){ return d+":"+(i++) } print("blk top "+g1()+" "+g1()); }
t("blk fn",()=>{ { const d=5; let i=0; class K{v(){return 7}} function g(){ return d+":"+(i++)+":"+new K().v() } g(); return g() } });
t("blk pattern",()=>{ { let {a,b:[c,...r],e=4}={a:1,b:[2,3,9]}, z=3; function g(){ return [a,c,r,e,z].join() } return g() } });
t("blk asi",()=>{ { const a=1
 const b={x:[2]}
 function g(){ return a+b.x[0]+c }
 const c=`q${a}`
 return g() } });
t("blk use before",()=>{ { var r=[]; r.push(g(1)); function g(x){ return x+1 } let q=10; function h(){ return q } r.push(h()); return r.join() } });
t("blk loop closures",()=>{ var fs=[]; for(let i=0;i<3;i++){ let k=i*2; function f(){ return k+i } fs.push(f) } return fs.map(f=>f()).join() });
t("blk for header",()=>{ let j=99; { for(let j=0;j<2;j++){} function g(){ return j } return g() } });
t("blk nested",()=>{ let x="o"; { let x="i"; { function g(){ return x } return g() } } });
t("blk return expr",()=>{ let b=5; { let a=1
 if(a) b=6, a=7
 function g(){ return a+b } return g() } });
// constructor
t("ctor",()=>{ class F{} class G{m(){}} class H extends F{} return [new F().constructor===F,new G().constructor===G,new H().constructor===H,Object.keys(new F()).length].join() });
t("ctor many",()=>{ function mk(){ return class{} } var a=mk(),b=mk(); return [new a().constructor===a,new b().constructor===b].join() });
// exotic subclasses
class A extends Array{ sum(){ return this.reduce((x,y)=>x+y,0) } get first(){ return this[0] } set last(v){ this[this.length-1]=v } push(v){ return super.push(v*2) } }
t("arr sub",()=>{ var a=new A(); a.push(1); a.push(2); a.last=9; return [a.sum(),a.first,a.length,a instanceof A,a instanceof Array,Array.isArray(a),a.constructor===A,Object.keys(a),JSON.stringify(a)].join("|") });
t("arr hot",()=>{ var a=new A(),b=[]; return loop(i=>{ var q=(i&1)?a:b; q.length=0; q.push(3); return q[0]+":"+(q instanceof A)+":"+(q instanceof Array) })+" "+loop(i=>{ var q=(i&1)?b:a; q.length=0; q.push(3); return q[0]+":"+(q instanceof A) }) });
class B extends Uint8Array{ hex(){ return Array.from(this,x=>x.toString(16)).join("") } }
t("ta sub",()=>{ var b=new B(3); b[1]=255; b.fill(7,2); return [b.hex(),b.length,b instanceof B,b instanceof Uint8Array,b.constructor===B].join("|") });
class M extends Map{ get(k){ return "<"+super.get(k)+">" } inc(k){ this.set(k,(super.get(k)||0)+1); return this } }
t("map sub",()=>{ var m=new M([["a",1]]); m.inc("a"); return loop(()=>m.get("a"))+" "+m.size+" "+(m instanceof M)+" "+[...m] });
class S2 extends Set{ has2(x){ return this.has(x) } }
t("set sub",()=>{ var s=new S2([1,2]); return s.has2(1)+","+s.has2(5)+","+s.size });
class P extends Promise{ foo(){ return 1 } }
t("promise sub",()=>{ var p=new P(r=>r(1)); return p.foo()+","+(p instanceof P) });
class D extends Date{ y(){ return this.getTime()+1 } }
t("date sub",()=>{ var d=new D(5); return d.y()+","+(d instanceof D)+","+(d instanceof Date) });
t("setProto arr",()=>{ var a=[1,2]; Object.setPrototypeOf(a,{foo(){return "foo"+this.length},__proto__:Array.prototype}); return a.foo()+a.join()+Object.keys(a)+("foo" in a) });
t("setProto ta",()=>{ var a=new Uint8Array(2); a.__proto__={write(){return "w"+this.length},__proto__:Uint8Array.prototype}; return loop(()=>a.write())+(Object.getPrototypeOf(a)!==Uint8Array.prototype) });
t("null proto arr",()=>{ var a=[1]; Object.setPrototypeOf(a,null); return typeof a.push+","+a.length+","+a[0] });
// own overrides
t("own push",()=>{var a=[1],b=[1]; b.push=()=>"own"; return loop(i=>((i&1)?b:a).push(1))+","+loop(i=>b.push(1))});
t("own map.get",()=>{var a=new Map([[1,2]]),b=new Map([[1,2]]); b.get=()=>"own"; return loop(i=>((i&1)?b:a).get(1))+","+loop(i=>((i&1)?a:b).get(1))});
t("own ta.at",()=>{var a=new Uint8Array(2),b=new Uint8Array(2); b.at=()=>"own"; return loop(i=>((i&1)?b:a).at(1))+","+loop(i=>((i&1)?a:b).at(1))});
// builtin overrides
t("proto push",()=>{var a; function p(i){a=[1];return a.push(2)} var r=loop(p,30000),o=Array.prototype.push; Array.prototype.push=()=>"ov"; r+=","+loop(p,30000); Array.prototype.push=o; return r+","+p(1)});
t("proto push in loop",()=>{var o=Array.prototype.push,n=0; for(var i=0;i<60000;i++){ var a=[1]; if(i==50000) Array.prototype.push=()=>"ov"; if(a.push(2)==="ov") n++ } Array.prototype.push=o; return n});
t("proto pop",()=>{var a; function p(i){a=[1,7];return a.pop()} var r=loop(p,30000),o=Array.prototype.pop; Array.prototype.pop=()=>"ov"; r+=","+loop(p,30000); Array.prototype.pop=o; return r+","+p(1)});
t("proto map.get",()=>{var m=new Map([[1,2]]); function p(i){return m.get(1)} var r=loop(p),o=Map.prototype.get; Map.prototype.get=()=>"ov"; r+=","+loop(p); Map.prototype.get=o; return r+","+p(1)});
// jobs
var n1=0; for(let i=0;i<10000;i++) Promise.resolve(i).then(()=>{n1++}); Promise.resolve().then(()=>0).then(()=>0).then(()=>print("jobs "+n1));
(async()=>{ let c=0; for(let i=0;i<150000;i++) c+=await 1; print("awaits "+c) })();
var mm=new Map(); for(let i=-3000;i<3000;i++) mm.set(i,i*2).set(i+.5,i); let ok=mm.size==12000; for(let i=-3000;i<3000;i++) ok=ok&&mm.get(i)===i*2&&mm.get(i+.5)===i; mm.delete(5); print("intmap "+ok+" "+mm.has(5)+" "+mm.get(-0)+" "+mm.get(6));
