var now = typeof __nowMs === 'function' ? __nowMs : function(){return performance.now()};
var sink;
function t(name, f, n) { var a = now(); sink = f(n); var d = now() - a; print(name + " " + (d*1e6/n).toFixed(2)); }
function empty(n){var s=0;for(var i=0;i<n;i=i+1){s=(s+i)|0}return s}
function bitBool(n){var s=0;for(var i=0;i<n;i=i+1){s=(s+((i<5)|((i&1)==0)))|0}return s}
function bitBig(n){var s=0;var x=3000000000.5;for(var i=0;i<n;i=i+1){s=(s+(x&255))|0}return s}
function bitUndef(n){var s=0;var u=void 0;for(var i=0;i<n;i=i+1){s=(s+(u|1))|0}return s}
function protoLoad(n){var F=function(){};F.prototype.k=1;var s=0;for(var i=0;i<n;i=i+1){s=(s+F.prototype.k)|0}return s}
function closures(n){var s=0;for(var i=0;i<n;i=i+1){var f=function(){return i};s=(s+f())|0}return s}
function bigEnv(n){var s=0;function mk(a){var b=a,c=a,d=a,e=a,f=a,g=a,h=a,j=a;return function(){return a+b+c+d+e+f+g+h+j}}for(var i=0;i<n;i=i+1){s=(s+mk(i)())|0}return s}
function strLen(n){var a="abcdefghijklmnop";var s=0;for(var i=0;i<n;i=i+1){var x=a+"q";s=(s+x.length)|0}return s}
function strConcat(n){var s=0;for(var i=0;i<n;i=i+1){var x="key"+(i&1023);s=(s+1)|0}return s}
function strTruthy(n){var a=["abcdefghij","","x"];var s=0;for(var i=0;i<n;i=i+1){if(a[i%3])s=(s+1)|0}return s}
function push(n){var s=0;for(var i=0;i<n;i=i+100){var a=new Array();for(var j=0;j<100;j=j+1)a.push(j);s=(s+a.length)|0}return s}
function newArr(n){var s=0;for(var i=0;i<n;i=i+1){var a=new Array();s=(s+a.length)|0}return s}
function alloc(n){function P(x,y){this.x=x;this.y=y}var keep;var s=0;for(var i=0;i<n;i=i+1){keep=new P(i,i);s=(s+keep.x)|0}return s}
function allocLit(n){var keep=[];var s=0;for(var i=0;i<n;i=i+1){var o={x:i,y:i,z:null};keep[i&1023]=o;s=(s+o.x)|0}return s}
function charCodes(n){var a="abcdefghijklmnop";var s=0;for(var i=0;i<n;i=i+1){s=(s+a.charCodeAt(i&15))|0}return s}
function protoCall(n){function A(){this.v=1}A.prototype.get=function(){return this.v};var o=new A();var s=0;for(var i=0;i<n;i=i+1){s=(s+o.get())|0}return s}
function floats(n){var x=0.5,y=0;for(var i=0;i<n;i=i+1){y=y+x*1.000001-(x*0.5)}return y}
function arrRW(n){var a=new Array(1024);for(var i=0;i<1024;i=i+1)a[i]=i;var s=0;for(var i=0;i<n;i=i+1){a[i&1023]=(a[(i+1)&1023]+1)|0;s=(s+a[i&1023])|0}return s}
var N=3000000;
var list=[["int-loop",empty],["bitop-bool",bitBool],["bitop-bigdouble",bitBig],["bitop-undefined",bitUndef],["fn.prototype-load",protoLoad],["closure",closures],["closure+9var-env",bigEnv],["str.length-on-concat",strLen],["str-concat",strConcat],["str-truthy",strTruthy],["array-push",push],["new-Array()",newArr],["new-Point",alloc],["obj-literal-retained",allocLit],["charCodeAt",charCodes],["proto-method-call",protoCall],["float-loop",floats],["array-rw",arrRW]];
for (var k=0;k<list.length;k++){ t(list[k][0], list[k][1], N); t(list[k][0], list[k][1], N); }
