# Random hot loops with ternaries, &&/|| and mixed int/float values, for comparing with node.
# Output is rounded and reduced to skip two known formatting gaps: -0, and integers past 2^53.
import random, sys
def gen(seed, nfn=12):
    r = random.Random(seed)
    out = ["function q(x){return x!==x?'N':''+((Math.round(x*1000)%1000003)+0)}"]
    for f in range(nfn):
        kind = r.choice(['int','float','mixed'])
        def lit():
            if kind=='int': return str(r.randint(-9,9))
            if kind=='float': return r.choice(['0.5','-1.5','2.25','-0.0','3.0','0.1'])
            return r.choice(['1','0','-3','0.5','-2.5','100'])
        names = ['a','b','c','d']
        def atom():
            return r.choice(names+names+['x','y','i','o.p','o.q',lit()])
        def cond(d):
            c = f"{expr(d)} {r.choice(['<','<=','>','>=','==','!=','===','!=='])} {expr(d)}"
            if r.random()<0.15: c = f"{c} {r.choice(['&&','||'])} {atom()} < {atom()}"
            return c
        def expr(d):
            if d<=0 or r.random()<0.35: return atom()
            k = r.random()
            if k<0.35: return f"({cond(d-1)} ? {expr(d-1)} : {expr(d-1)})"
            if k<0.5: return f"({expr(d-1)} {r.choice(['&&','||'])} {expr(d-1)})"
            if k<0.8: return f"({expr(d-1)} {r.choice(['+','-','*'])} {expr(d-1)})"
            if k<0.86: return f"(({expr(d-1)} {r.choice(['&','|','^','>>','<<','>>>'])} {expr(d-1)})|0)"
            if k<0.93: return f"Math.{r.choice(['abs','floor','sqrt'])}({expr(d-1)})"
            return f"Math.{r.choice(['min','max'])}({expr(d-1)}, {expr(d-1)})"
        def stmt(d):
            n = r.choice(names); k = r.random()
            if k<0.6: return f"{n} = {expr(3)};"
            if k<0.75: return f"if ({cond(1)}) {{ {stmt(d-1) if d>0 else n+'++;'} }} else {{ {n} = {expr(2)}; }}"
            if k<0.82: return f"{n} {r.choice(['+=','-='])} {expr(2)};"
            if k<0.9: return f"o.p = {expr(2)};"
            return f"{n} = w[(i + {r.randint(0,3)}) & 7] {r.choice(['+','-','*'])} {atom()};"
        body = " ".join(stmt(1) for _ in range(r.randint(2,5)))
        vals = ", ".join(lit() for _ in range(8))
        out.append(f"""
function f{f}(v, w, o) {{ var a={lit()}, b={lit()}, c={lit()}, d={lit()};
  for (var i = 0; i < v.length; i++) {{ var x = v[i], y = w[i]; {body} }}
  return q(a)+","+q(b)+","+q(c)+","+q(d)+","+q(o.p) }}
var v{f}=[{vals}], w{f}=[{", ".join(lit() for _ in range(8))}], res{f}={{}};
for (var k = 0; k < 300; k++) {{ var s = f{f}(v{f}, w{f}, {{p:{lit()}, q:{lit()}}}); res{f}[s] = (res{f}[s]||0)+1 }}
print("f{f} " + Object.keys(res{f}).map(function(s){{return s+" x"+res{f}[s]}}).join(" | "));""")
    return "\n".join(out)
print(gen(int(sys.argv[1])))
