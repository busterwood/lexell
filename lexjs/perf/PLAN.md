# LexJS vs V8 JIT: where the gap is (2026-12-23)

Base: `main` at 8f5c3647. Branch `perf/lexjs-v8`. CPU boost off (3.8 GHz), the
same method as LEXJS.md. Single machine; Octane scores vary by about 2%.

## Status: step 0 done

Both bugs found by this study are fixed, along with others met on the way
(`valueOf` never called, unary `+` a no-op, call arguments unseen by the
pre-scan, inexact `%`, dictionary-mode built-in prototypes). LEXJS.md has
re-measured numbers: Octane geomean 12,098, V8 JIT 75,040 (6.2x);
SunSpider 192.6 ms against 151.8 ms.

Step 1 done (geomean 13,713, 5.5x; SunSpider 190.7 ms): bit ops on booleans
and large doubles, `.prototype` on closures, one-pass assigned-name scan,
environments up to 64 slots, `new Array()` and the first `push` inline,
global natives such as `parseInt` off the slow path, number and
null/undefined/boolean `==`, string and double truthiness. Also the nursery
may grow to 8 MiB while under 5% survives. Closure creation was already fixed
upstream. The measurements below are from before the fixes, at 8f5c3647, so
Box2D figures there are not valid.

Measured and left (small or one benchmark only):
- A runtime crossing costs about 280 cycles. Per-operation entry points would
  gain a few percent, mostly on PdfJS.
- Box2D calls its accessor properties through the runtime; an accessor inline
  cache would gain perhaps 8% on it.
- Typed arrays held in closure variables (zlib) are not specialised.
- Tier-2 demotes int variables beyond 7 to boxed values, compares ints with
  int constants in floating point, and boxes dead temporaries (`am3`: 9 ns an
  iteration against node's 2.3).
- `+` on strings crosses into the runtime (Splay 9M calls a run).

What is left is mostly compiled-code quality (Richards is 98% compiled code and
3.9x behind) and GC (Splay). That is step 3, and past it an optimising
compiler.

Known conformance gaps seen and left: integer `-0` prints as `0`; integers
above 2^53 print in exponent form (and small ones as `e-08`); built-in methods
are enumerable; `for-in` over a string yields nothing.

`lexjs/tests/diff` and `lexjs/tests/fuzz` compare both tiers with node.

## The gap

| | Octane geomean | SunSpider total |
|---|---:|---:|
| LexJS as measured | 13,909 | 195 ms |
| LexJS with correct Box2D | ~12,000 | (unverified) |
| V8 JIT (node 26.14.0) | 72,226 | 156 ms |

About 6x on Octane, 1.25x on SunSpider.

V8 / LexJS per benchmark, as measured (Box2D excluded):
DeltaBlue 12.3, PdfJS 10.7, RayTrace 10.3, zlib 10.0, RegExp 9.6,
Mandreel 8.7, Splay 7.7, EarleyBoyer 5.9, Crypto 4.5, Gameboy 4.2,
Richards 3.8, Typescript 3.8, NavierStokes 2.8, CodeLoad 1.6.

## Cause 1: JIT code leaves for the runtime (about 30 ns each time)

`--stats` reports `bridge=0` because `bridgeCalls` is never incremented. With
real counters (`instrumentation.patch`):

| Operation | Calls in one run | Where | ns/op LexJS : V8 (`micro.js`) |
|---|---:|---|---|
| `&` `\|` on booleans, doubles >= 2^31 | 35M | zlib | 36 : 0.6 |
| `.prototype` load on a function (never cached) | 11M | RayTrace | 87 : 4.8 |
| closure creation | 5.7M | EarleyBoyer | 82 : 1.9 |
| env with more than 6 slots | 3.4M | EarleyBoyer | 210 : 12 (with closure) |
| `+` on strings | 8M / 3M | Splay, PdfJS | 31 : 2.4 |
| `new Array()`, `push` natives | 4.4M | DeltaBlue | 90 : 0.3, 21 : 3 |
| string truthiness, `.length`, regexp `exec`, property stores | 14M | RegExp | 32 : 1.9, 103 : 0.7 |

Time in runtime + GC rather than JIT code: RegExp 92%, PdfJS 89%, Splay 80%,
RayTrace 60%, EarleyBoyer 48%.

The crossing itself: `jitSlowBridge` has a 0x298-byte frame, builds a closure,
goes through `percell.with` and into a 35 KB body.

## Cause 2: the generated code is bulky

For benchmarks that stay in JIT code (NavierStokes 100%, Richards 99%, Crypto
93%), this is the whole gap.

- Tier-2 keeps int loop counters in registers, but boxes each intermediate to
  the stack, reloads it, re-checks its tag, and canonicalises NaN after every
  f64 op. The hot `lin_solve` loop is about 165 instructions; about 20 would do.
- `am3` (81% of Crypto) has about 450 instructions in its loop for 9 lines.
- Tier-2 deopts on int32 overflow even when the result goes to `|0`:
  `s = (s + i) | 0` ran 131k of 6M iterations in Tier-2 (`lastDeopt=ADD_R`).
- Tier-2 skips loops containing calls (`T2-SKIP ... op:CALL`).

## Other costs

- `srcMayAssignIdent` (`js_compile.lxl:4371`) rescans the whole source at each
  self-call site: 16% of Mandreel.
- `lxllib_peek_i32`, `peek_ptr`, `poke_*` and `pokeU64` are real calls to one
  or two instructions; several percent in allocation-heavy runs. A Lexell
  compiler inlining matter, so lexdb would gain too.
- GC: about 1 s each in Splay and EarleyBoyer.

## Prototyped (`prototype-fixes.patch`, about 40 lines; tests pass)

The patch also holds the comparison fix, which is a stopgap (object/object
only, `valueOf` order not handled).

| Change | Micro | Octane |
|---|---|---|
| bit ops accept bool/null/undefined, any double < 2^63 | 36 → 3 to 5 ns | zlib +14%, PdfJS +6% |
| closure init guard matches the runtime's condition | 83 → 8 ns | EarleyBoyer +14% |

Richards read -3% (3 runs); not investigated. Overall geomean: about +2%.

Tried, not in the patch: 8 MiB nursery gives EarleyBoyer a further +25%
(GC 1,061 → 258 ms) but halves SplayLatency (17,271 → 9,528). Needs adaptive
sizing.

## Order of work

0. **Correctness.** Fix both bugs properly. Add a differential harness that
   compares interpreter, Tier-1, Tier-2 and node output on the benchmark
   kernels. Re-publish the numbers. Every speedup below needs this net.
1. **Stop leaving JIT code** (small to medium each): the two prototypes;
   `.prototype` inline cache; env slots > 6; `new Array()`/`push`/`pop` inline;
   string truthiness and `.length`; string concat; `|0` wrapping in Tier-2;
   `srcMayAssignIdent` once per binding.
2. **Cheaper bridge** (medium): per-operation entry points that take the VM
   pointer, without `percell` or closure. Helps everything left over.
3. **Register allocation in Tier-2, then Tier-1** (large): values stay unboxed
   in registers across ops; check tags once; box and canonicalise only at
   exits; drop dead stores. Then let Tier-2 take loops with inlinable calls.
4. **GC** (medium): adaptive nursery sizing, cheaper promotion.

## How close this can get (a guess, not a measurement)

Steps 1 and 2: geomean perhaps 16-18k (about 4x behind V8). Steps 3 and 4:
perhaps 25-30k (2.5-3x). Within 1.5x would need type-speculating, whole-function
optimisation over an IR with inlining and escape analysis, which is a change to
LexJS's "no AST, no SSA" design.
