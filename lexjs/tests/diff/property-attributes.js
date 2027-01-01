// Property attributes: enumerable, writable, configurable, and who lists or honours them.
var L=typeof print==='function'?print:console.log;
function ks(o){var r=[];for(var k in o)r.push(String(k));return r.join()}
function d(o,k){var x=Object.getOwnPropertyDescriptor(o,k);return x?[typeof x.value,x.writable,x.enumerable,x.configurable,typeof x.get,typeof x.set].join():'none'}
function t(n,f){var r;try{r=f()}catch(e){r=e.name}L(n,String(r))}
var vals={re:/a/,date:new Date(0),map:new Map,set:new Set,arr:[1,,3],fn:function(){},str:"ab",num:5,prom:Promise.resolve(),err:new Error("x"),ta:new Uint8Array(2),ab:new ArrayBuffer(2),math:Math,json:JSON,refl:Reflect,sobj:new String("xy"),it:[][Symbol.iterator]()};
for(var k in vals)L(k,ks(vals[k]),'|',Object.keys(Object(vals[k])).join());
for(const C of [RegExp,Date,Map,Set,Array,Function,String,Number,Promise,Uint8Array,ArrayBuffer,DataView,WeakMap,Symbol,Object,Boolean])L("|"+ks(C)+"|"+Object.keys(C).join()+"|"+Object.keys(C.prototype).join());
class A{constructor(){this.x=1} m(){} get g(){return 1} static s(){} static f=3;['c'+1](){}}
class B extends A{n(){}}
L(ks(new A),ks(new B),Object.keys(A.prototype).join(),Object.keys(A).join(),d(A.prototype,'m'),d(A.prototype,'g'),d(A,'s'),d(A,'f'),d(A.prototype,'constructor'));
L(d(RegExp.prototype,'exec'),d(Math,'PI'),d([1],'length'),d([1],0),d(function(a,b){},'length'),d(function(){},'prototype'));
t('ro',()=>{'use strict';var o={};Object.defineProperty(o,'x',{value:1});o.x=2;return o.x});
t('ro2',()=>{var o={};Object.defineProperty(o,'x',{value:1});o.x=2;return o.x+ks(o)+d(o,'x')});
t('ro-loop',()=>{var s=0;for(var i=0;i<3000;i++){var o={a:i};Object.defineProperty(o,'x',{value:1,enumerable:true});o.x=i;o.a=2;s+=o.x+o.a}return s});
t('ro-inh',()=>{var p={};Object.defineProperty(p,'q',{value:1});var o=Object.create(p);o.q=5;return o.q+','+o.hasOwnProperty('q')});
t('ro-inh-strict',()=>{'use strict';var p={};Object.defineProperty(p,'q2',{value:1});var o=Object.create(p);o.q2=5;});
t('ro-hot',()=>{function w(o,v){o.zz=v}var s=0;for(var i=0;i<5000;i++){var o={zz:1};w(o,i);s+=o.zz}var r={zz:1};Object.defineProperty(r,'zz',{writable:false});for(i=0;i<5000;i++)w(r,i);return s+','+r.zz});
t('del',()=>{var o={};Object.defineProperty(o,'x',{value:1});return delete o.x});
t('del-strict',()=>{'use strict';var o={};Object.defineProperty(o,'x',{value:1});return delete o.x});
t('redef',()=>{var o={};Object.defineProperty(o,'x',{value:1});Object.defineProperty(o,'x',{value:2})});
t('redef-same',()=>{var o={};Object.defineProperty(o,'x',{value:1});Object.defineProperty(o,'x',{value:1});return 'ok'});
t('redef-w',()=>{var o={};Object.defineProperty(o,'x',{value:1,writable:true});Object.defineProperty(o,'x',{value:3,writable:false});return d(o,'x')+o.x});
t('redef-c',()=>{var o={};Object.defineProperty(o,'x',{value:1,configurable:true});Object.defineProperty(o,'x',{enumerable:true});return d(o,'x')+o.x});
t('acc',()=>{var o={};Object.defineProperty(o,'x',{get(){return 7},configurable:true});Object.defineProperty(o,'x',{value:2});return d(o,'x')+o.x});
t('acc2',()=>{var o={x:1};Object.defineProperty(o,'x',{get(){return 7}});return d(o,'x')+o.x+ks(o)});
t('acc3',()=>{var o={};Object.defineProperty(o,'x',{get(){return 7}});Object.defineProperty(o,'x',{set(v){}})});
t('both',()=>{Object.defineProperty({},'x',{get(){},value:1})});
t('badget',()=>{Object.defineProperty({},'x',{get:5})});
t('defprops',()=>{var o=Object.defineProperties({},{a:{value:1},b:{value:2,enumerable:true},c:{get(){return 3},enumerable:true}});return d(o,'a')+d(o,'b')+d(o,'c')+ks(o)+JSON.stringify(o)});
t('create',()=>{var o=Object.create({},{a:{value:1},b:{value:2,enumerable:true}});return d(o,'a')+ks(o)});
t('assign',()=>{var o={b:1};Object.defineProperty(o,'h',{value:1});return ks(Object.assign({},o))+ks({...o})+Object.getOwnPropertyNames(o)});
t('hid-dict',()=>{var o={a:1,b:2,c:3};Object.defineProperty(o,'b',{enumerable:false});delete o.a;o.a=5;o.b=9;return ks(o)+o.b+JSON.stringify(o)+d(o,'b')});
t('hid-dict-hot',()=>{var s='';for(var i=0;i<3000;i++){var o={a:1,b:2,c:3};Object.defineProperty(o,'b',{enumerable:false});delete o.a;var k='b';o[k]=i;s=ks(o)+o.b+Object.getOwnPropertyNames(o)}return s});
t('shadow',()=>{var p={a:1,b:2};var o=Object.create(p);Object.defineProperty(o,'a',{value:1});o.z=1;return ks(o)});
t('objproto',()=>{Object.prototype.zzz=1;var r=ks({a:1})+ks([1])+ks("a")+Object.keys({a:1});delete Object.prototype.zzz;return r+ks({a:1})});
t('err',()=>{var e=new TypeError('m',{cause:1});return ks(e)+Object.keys(e)+JSON.stringify(e)+d(e,'message')+d(e,'cause')});
t('pie',()=>{var o={a:1};Object.defineProperty(o,'h',{value:1});return [o.propertyIsEnumerable('a'),o.propertyIsEnumerable('h'),[1].propertyIsEnumerable(0),[1].propertyIsEnumerable('length'),"ab".propertyIsEnumerable]. length});
t('pi',()=>{Math.PI=3;return Math.PI}); t('undef',()=>{undefined=1;return undefined}); t('pis',()=>{'use strict';Math.PI=3});
t('fnprops',()=>{function f(a){};f.x=1;Object.defineProperty(f,'y',{value:2});return ks(f)+d(f,'y')+f.y});
t('fname',()=>{function f(a){};Object.defineProperty(f,'name',{value:'zip'});return f.name+d(f,'name')});
t('arrbag',()=>{var a=[1,2];a.foo=1;Object.defineProperty(a,'bar',{value:2});return ks(a)+Object.keys(a)+a.bar});
t('ta',()=>{var a=new Uint8Array(3);a.foo=1;return ks(a)+Object.keys(a)+JSON.stringify(a)});
t('date',()=>{var a=new Date(0);a.foo=1;return ks(a)+Object.keys(a)+a.foo+a.hasOwnProperty('foo')+(delete a.foo)+a.foo});
t('sobj',()=>{var a=new String('hi');a.foo=1;return ks(a)+Object.keys(a)+a.foo+a[1]+Object.getOwnPropertyNames(a)});
t('mapbag',()=>{var a=new Map();a.foo=1;return ks(a)+a.foo+(delete a.foo)+a.foo});
t('many',()=>{var o={};for(var i=0;i<700;i++)o['p'+i]=i;Object.defineProperty(o,'h',{value:1});var n=0;for(var k in o)n++;return n+Object.keys(o)[699]+d(o,'h')});
t('freeze',()=>{var o=Object.freeze({a:1});return d(o,'a')});
t('seal-redef',()=>{var o=Object.seal({a:1});Object.defineProperty(o,'a',{value:2});return o.a+d(o,'a')});
t('ext',()=>{var o=Object.preventExtensions({a:1});Object.defineProperty(o,'b',{value:2})});
t('refl',()=>{var o={};Object.defineProperty(o,'x',{value:1});return Reflect.defineProperty(o,'x',{value:2})});
t('setproto',()=>{var o={a:1};Object.defineProperty(o,'h',{value:1});Object.setPrototypeOf(o,{z:1});return ks(o)+d(o,'h')});
t('global',()=>{globalThis.gx=1;var n=0,h='';for(var k in globalThis)if(k==='gx'||k==='parseInt'||k==='Math')h+=k;return h});
t('proxykeys',()=>{var o={a:1};Object.defineProperty(o,'h',{value:1});return Object.keys(new Proxy(o,{ownKeys(){return ['a','h']}}))});
t('rest',()=>{var o={a:1,b:2,c:3};Object.defineProperty(o,'h',{value:1});var {a,...r}=o;return ks(r)});
t('negz',()=>{var o={};Object.defineProperty(o,'x',{value:0});Object.defineProperty(o,'x',{value:-0})});
t('arrlen',()=>{var a=[1,2,3];Object.defineProperty(a,'length',{value:1});return a.length+'|'+a});
t('symk',()=>{var s=Symbol('q');var o={[s]:1,a:2};Object.defineProperty(o,s,{enumerable:false});return Object.getOwnPropertySymbols(o).length+','+Object.getOwnPropertySymbols({...o}).length});
t('date-hot',()=>{function g(o){return o.foo}var a=new Date(0),b=new Date(1),n=0;for(var i=0;i<9000;i++)if(g(a)===undefined)n++;b.foo=7;for(i=0;i<9000;i++)n+=g(b);for(i=0;i<9000;i++)if(g(a)===undefined)n++;return n});
t('date-shadow-hot',()=>{function g(o){return o.getTime()}var a=new Date(5),b=new Date(1),n=0;for(var i=0;i<9000;i++)n+=g(a);b.getTime=function(){return 2};for(i=0;i<9000;i++)n+=g(b)+g(a);return n});
t('sobj-hot',()=>{function g(o){return o.foo}var a=new String('a'),b=new String('b'),n=0;for(var i=0;i<9000;i++)if(g(a)===undefined)n++;b.foo=7;for(i=0;i<9000;i++)n+=g(b);return n+Object('xyz').length+('1' in Object('xyz'))+('foo' in b)+('foo' in a)});
t('hasown',()=>{return [new Date(0).hasOwnProperty('x'),new String('ab').hasOwnProperty(1),new String('ab').hasOwnProperty('length'),new Uint8Array(2).hasOwnProperty(1),new Uint8Array(2).hasOwnProperty(2),(()=>1).hasOwnProperty('prototype'),(function(){}).hasOwnProperty('prototype'),/a/.hasOwnProperty('lastIndex'),Object.hasOwn([1],'length')]+''});
