// Order of property keys: integer keys first, then insertion order, also after deletes and in dictionaries.
var o={};o.b=1;o[2]=1;o.a=1;o[1]=1;o[10]=1;console.log(Object.keys(o).join(),JSON.stringify(o));
var k=[];for(var x in o)k.push(x);console.log(k.join());
var d={};for(var i=0;i<20;i++)d['k'+(i*7%20)]=i;delete d.k7;d.k7=5;console.log(Object.keys(d).join());
k=[];for(var x in d)k.push(x);console.log(k.join());console.log(JSON.stringify(d));
console.log(Object.entries(d).join('|'));console.log(Object.keys({...d}).join());console.log(Object.keys(Object.assign({},d)).join());
var {k0,...r}=d;console.log(Object.keys(r).join());console.log(Reflect.ownKeys(d).join());
var e={z:1,y:2,x:3};delete e.z;e.z=4;e[3]=1;e[1]=2;console.log(Object.keys(e).join(),JSON.stringify(e));
console.log(Object.keys(JSON.parse('{"b":1,"2":2,"a":3,"1":4}')).join());
class A{m(){}static s(){}get g(){return 1}};console.log(Object.getOwnPropertyNames(A.prototype).join(),Object.getOwnPropertyNames(A).join());
