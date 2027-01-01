// Overriding built-in methods, and subclasses of built-ins, before and after code is compiled.
function chk(n,ok){ print((ok?"ok   ":"FAIL ")+n) }
function rep(f,n){ var r; for(var i=0;i<(n||20000);i++) r=f(i); return r }
// second override after the prototype is already dirty, also in a running loop
var oPop=Array.prototype.pop,oPush=Array.prototype.push;
Array.prototype.push=function(){return "x"}; Array.prototype.push=oPush;
(function(){ var n=0; for(var i=0;i<60000;i++){ var a=[1,2]; if(i==50000) Array.prototype.pop=()=>"ov"; if(a.pop()==="ov") n++ } Array.prototype.pop=oPop; chk("pop in loop "+n,n==10000) })();
// one call site, plain then subclass, before/after the first subclass exists
function site(a){ return a.push(9) } var plain=[1]; rep(()=>{plain.length=1; return site(plain)});
class P extends Array{ push(x){ return "P"+x } } var p=new P(); chk("sub push",site(p)==="P9"); chk("sub push hot",rep(()=>site(p))==="P9");
chk("plain after",rep(()=>{plain.length=1; return site(plain)})===2);
chk("mixed",rep(i=>{plain.length=1; return site(i&1?p:plain)})==="P9");
// created inside a hot loop
(function(){ var bad=0,o=[1]; for(var i=0;i<60000;i++){ o.length=1; if(i==50000){ o=[1]; o.push=()=>"own" } var r=o.push(2); if((i<50000)!=(r===2)) bad++ } chk("own push in loop "+bad,bad==0) })();
class B extends Uint8Array{ slice(){return "B"} } var b=new B(4),u=new Uint8Array(4); function ts(x){return x.slice(1)}
rep(()=>ts(u)); chk("ta sub",rep(()=>ts(b))==="B"&&rep(()=>ts(u)).length===3&&rep(i=>ts(i&1?b:u))==="B");
class M extends Map{ get(k){ return "M"+super.get(k) } } var m=new M([[1,2]]),m0=new Map([[1,2]]); function mg(x){return x.get(1)}
rep(()=>mg(m0)); chk("map sub",rep(()=>mg(m))==="M2"&&rep(()=>mg(m0))===2&&rep(i=>mg(i&1?m:m0))==="M2");
class J extends Array{ toJSON(){return "J"} } var j=new J(); j.push(1); chk("json",JSON.stringify({a:j,b:[1]})==='{"a":"J","b":[1]}');
class T extends Array{ toString(){return "T!"} } var t=new T(); function cat(x){return ""+x} rep(()=>cat([1])); chk("toString",rep(()=>cat(t))==="T!"&&"abc".indexOf(new T())===-1&&"aT!".indexOf(t)===1);
class F extends Array{ forEach(f){ f("F") } map(){return "mm"} } var f=new F(1,2,3),s; function fe(a){ s=""; a.forEach(x=>{s+=x}); return s+a.map(x=>x) }
rep(()=>fe([1,2])); chk("iter",rep(()=>fe(f))==="Fmm"&&rep(()=>fe([1,2]))==="121,2"&&rep(i=>fe(i&1?f:[1,2]))==="Fmm");
Array.prototype.last=function(){return this[this.length-1]}; class L extends Array{ last(){return "L"} } var l=new L(1,2); function la(a){return a.last()}
chk("user proto fn",rep(()=>la([3,4]))===4&&rep(()=>la(l))==="L"&&rep(i=>la(i&1?l:[3,4]))==="L");
