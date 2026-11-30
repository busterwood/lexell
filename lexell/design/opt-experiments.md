# Optimization experiments from two outside reviews (2026-11-21)

Status: experiments on branch `exp/opt-ideas` (worktree `~/Work/lexell-optexp`), from
main `5f30415d`. One change is kept on the branch (`3a6f4ddf`); the rest were measured
or counted and not built. The goal stays the one in
[small-fast-compiler.md](small-fast-compiler.md): a small, fast compiler, so an idea is
judged by "Judging a pass" (HISTORY.md) and by its size and compile cost, and is counted
before it is built where a count can bound it.

Two reviews proposed about seventeen ideas. Some had already been measured here: the
SSA/GVN oracle, interprocedural registers (`perf18`), branch layout (`perf20`), bool
folding, live-range splitting, and check removal (HISTORY.md, "Tried and shelved").
Others no longer apply: `str` reference counts went away with owned strings
(`5c4dd44f`).

## Method

- **Compilers are compared as matched stage-2 builds without `-O`.** Each compiler is
  built by the seed-built compiler, then builds itself. An earlier comparison had `-O`
  on the base build only. That alone looked like +4% compile cost, and it was an
  artifact: `-O` is not the default, and perfsuite builds its compilers without it.
- **perfsuite inputs are frozen at `5f30415d` (`--frozen`).** The script's default,
  `af99f933`, predates the `lexell/` rename, so `git archive` of it fails. From section 32 on
  the default is `a1c47b3c`, whose run suite has the five programs added on 23 November.
- **Point selects** use the in-process harness, `pt.lxl`, from the R3 work:
  20,000 statements, `LXL_HASH_SEED=1`, instructions per statement.
- **The machine was shared** with another session's suite. Two byte-identical copies
  of one binary differed by up to 9.7% in cycles, so instructions decide and cycles
  only have to agree in sign.

## 1. Kept: jump tables and bit tests (`3a6f4ddf`, revised in the next commit)

The native backend lowered every `match` on a closed type, every int if-chain and every
`S_SWITCH` as a linear compare chain. lexdb has 22 matches with 8-15 arms and 2 with
16-31. Among them are `sql.text`, `ops.kindOf`, `rows.encVal` and `access.encKeyPart`,
all per value. The compiler's own dispatch is `k == E_A || k == E_B || ...` sets.

The change is about 160 lines in `x64gen.lxl` and 20 in `x64.lxl`:

- **Jump tables.** `genChain` matches `if x == a {..} else if x == b || x == c {..} ...`
  in three shapes: a plain if, an if alone in a block, and the fused
  `bool c = ...; if (c)`. x must be a load that cannot fail (`loadOnly`, the same tree
  each time). With **eight or more arms and eight or more constants** (span <= 4 per
  constant, <= 1024), the chain becomes `sub; cmp; ja default; lea rcx,[rip+T];
  movsxd rax,[rcx+rax*4]; add rax,rcx; jmp rax`, with a table of 32-bit offsets in
  the text. The assembler's fix-ups gained a base label for table entries.
- **Bit tests.** In `branch`, `branchBits` turns an `||` of four or more `x == c`
  within 64 of each other into `mov rcx,mask; xor edx,edx; cmp x,span; cmova rcx,rdx;
  bt rcx,x; jc/jnc`. There is one branch, on the answer, and none on the range.

### The first version regressed cmark, json and jq (found with PERFORMANCE.md's benchmarks)

The first version (`3a6f4ddf`, merged as `671520bf`) built tables from three arms, and its
bit test had a branch on the range (`cmp; ja`). PERFORMANCE.md's application set, run
interleaved on CPU 4 (`~/tpch-w/opt/perfmd/apps2.sh`, 7 rounds, fresh copies), showed the
problem; perfsuite's run suite has none of these programs.

| | instructions | cycles | branch misses |
|---|---:|---:|---:|
| cmark | -3.40% | **+4.33%** | **+54.7%** |
| json | -0.73% | -0.08% (median +1.51%) | +7.4% |
| jq | -0.64% | +0.60% | +3.5% |

The branch-miss profiles named two causes:

- **cmark: `markdown.Out.escape`.** `c == '&' || c == '<' || c == '>' || c == '"'` runs
  on every output byte. The compare chain is four branches that are almost never taken,
  so they predict perfectly. The bit test's range check (`c > 62`) is taken on letters
  and not on spaces, digits and punctuation: that is the text, and it mispredicts.
  The range check is now a `cmov` that empties the mask.
- **json: `json.writeValue`.** It is a six-arm `match` on `Json`. The chain predicted
  better than one indirect jump on this data. Tables now start at eight arms; lexdb's
  per-value matches have 13-15.

The revised version against main, with every timed step under the exclusive bench lock
(`~/tpch-w/opt/perfmd/all3.sh`):

| PERFORMANCE.md section | instructions | cycles |
|---|---:|---:|
| ten microbenchmarks, `-O` | all identical | within ±0.4% |
| regex / json / jq / decimal | +0.02 / -0.17 / -0.19 / +0.16% | -0.67 / +0.23 / +0.07 / +0.12% |
| cmark | -1.86% | **-3.88%** (interleaved: -3.78%, branch misses -5.1%) |
| json / jq, interleaved | -0.17 / -0.19% | -0.88 / -0.68%, branch misses level |
| compile.py: hello / nine programs / self-build | | 13.4 to 14.3 / 131.8 to 131.1 / 470.6 to 471.2 ms |
| grep, sort, tail, eza (interleaved) | all identical | within ±0.3% (tail's 0.3 ms ±3%, eza -l -1.25%) |
| HTTP server, 1/10/100 clients, 2 alternated rounds | | level (107.6k/177.1k/173.0k against 107.6k/177.5k/172.8k req/s) |
| perfsuite compile suite / run suite | -0.20 / +0.00% | -0.66 / +0.03% |
| lexdb point selects (5 modes, fixed seed) | -0.02% to -0.08% | |
| TPC-H, server instructions per query | **-0.81%** geomean (q6 -3.82, q7 -2.42, q22 -1.93, q12 -1.73, q1 -1.21, q19 -1.16, q21 -1.08; worst q18 +0.04%) | |

TPC-H results are identical and all 22 are `ok`. `gate.sh quick` passes, and the lexdb
suite passes 271/271.

### The first version's TPC-H run, kept for the record

TPC-H (SF1, lexdb only; lexdb at main `52fe2606` built `-O` by main's compiler and by
the first version):

- **Order:** ABBA, one run at a time, each under the exclusive bench lock
  (`~/tpch-w/opt/ab.sh`).
- **Results:** identical in all four runs.
- **Instructions:** geomean -0.68%.
- **Time:** CPU total -1.86%.

## 2. Counted, not built

**Sethi-Ullman ordering (review 1, 1.3).** x64gen is an accumulator generator. `pairC`
already evaluates b first when a is simple, constant, in a register, or a pure load. The
order only matters at the general fall-through, where a waits in a "hold" while b is
generated. If b contains a call, the hold goes to a frame slot or a callee-saved register.
Counted over the whole self-build:

- the fall-through runs at 381 static sites;
- 53 of them have a call-free a that could go second (41 frame slots, 12 callee-saved);
- lexdb has 349 such sites out of about 10 MB of code.

Each site saves at most one store and one load. That is below any gate, so it was not
built.

**Niche-filled `Option` (review 1, 1.1).**

- The compiler has no `Option` of a pointer.
- lexdb has 59 such instantiations, held in 39 struct fields. Of those fields, 26 are
  `Option[Expr]`, plus `Option[Prog]` and `Option[BNode]`: AST and plan nodes built once
  per statement, not per row.
- The representation change touches check, emit, lower, the drop glue and both backends.

The likely gain is a fraction of a percent of point-select instructions. Deferred, not
rejected: worth revisiting if per-row data structures start holding optional boxes.

**Interprocedural registers (review 2, 5).** `perf18`: 761 of 25,358 static call sites
(3%) reach a leaf function. The runtime is C, so its clobber set is everything, and most
non-leaf calls reach it. Nothing in the compiler has changed that since.

## 3. Built, measured, dropped: profile-ordered function placement (review 1, 1.7)

**How it was built.** A post-generation relayout: functions move as whole blocks, with
their labels, fix-ups and relocations. They are relocatable because labels are
function-local and calls go through symbol relocations. Under an experimental
`LXL_NATIVE_ORDER`, the 442 functions that cover 99% of the self-build's instructions
were placed first, ordered by instruction samples. Output was byte-identical. The code
is kept in the session scratchpad, not on the branch.

**Results** (8 alternated rounds, fresh copies, median, profile order against source
order):

| compile of | cycles | L1i misses | iTLB misses |
|---|---:|---:|---:|
| compiler (training input) | +0.17% | +5.9% | 2.7x (from ~10K) |
| lexdb `-O` | +0.27% | +9.7% | 4.4x |
| jq | +0.18% | +5.4% | 2.8x |

**Reading.** Hotness order alone is worse than source order. Source order already groups
callers with their callees by module. The ceiling is small too: 2.3M L1i misses against
2.17G cycles is about 1-2% of the compiler's cycles.

**What it leaves open.** A call-graph (Pettis-Hansen) clustering might beat source order,
but it can win at most that 1-2%. It does not touch the lexdb point-select placement swing,
which shows up as branch misses at equal instructions (pts.sh, R1/R6), not as i-cache misses.

## 4. Not pursued, and why

| idea | reason |
|---|---|
| borrow-aware RC elimination (1.4) | `str` counts are gone with owned strings; `rc T` handles are rare |
| region allocation (1.5) | a library or runtime design question for lexdb's per-query temporaries; needs the allocation-site census first |
| BURG selection (1.6) | the measured selection misses were covered by hand (`lea`); a generated matcher is a large step for the remaining addressing-mode cases (codegen-audit rank 5, 80-150 lines by hand) |
| superoptimizer (1.8) | research; no candidate patterns are known to be hot |
| park as an all-clobber call (2.1) | `rt_ctx_swap` is a 51-byte routine (the self-build's map); the saves are small next to a park's run-queue work |
| exact task stack sizes (2.2) | memory, not speed; listed in concurrency.md 7 |
| balanced polling (2.3) | there are no back-edge checks yet to place |
| globals across non-parking calls (2.4) | not counted; globals are first-use initialized and changed with `G.with`, and the hot loops measured here (compiler, lexdb point selects) are not global-bound |
| loop inversion (2.7) | loops are already rotated (`perf20`: 1,926 backward jcc against 275 backward jmp) |
| Perceus reuse (2.8) | plausible: allocation is about 5% of the compiler's samples (malloc, rt_free, pools). The ceiling is the share of drop-then-same-size-alloc pairs, which needs a runtime census first |
| multi-return Result (2.9) | the review itself expects it below the gate |

## 5. The allocator's size class (runtime, `native/rt.c`)

Allocation was 4-11% of instructions:

| program | share |
|---|---:|
| the compiler | 4.8% |
| lexdb point selects | 4.1% |
| cmark | 6.4% |
| json | 8.9% |
| jq | 11.4% |

That came to 25-37 instructions per `malloc`. The fast path itself is a free-list pop
(5 instructions). The rest was `class_of`, a linear scan of the 32 size classes above
120 bytes:

- gcc vectorized the scan with AVX2, ending in `vzeroupper`.
- It also hoisted the vector set-up above the test for small sizes, so every allocation
  paid for it.

The fix:

- **Small sizes** (8-120 bytes) keep their arithmetic, `(n + 7) >> 4`.
- **Larger sizes** take one load from a 4 KB table. Every class size is 16k + 8, so the
  sizes in (16(k-1) + 8, 16k + 8] share the smallest class of at least 16k + 8: entry k.
  The classes are unchanged.

Two lessons came out of it:

- **A table load for the small sizes made bench alloc 29% slower**, at some heap addresses
  only. It was deterministic with ASLR off: 1,760M against 1,360M cycles, and 1,245-1,762M
  with ASLR on. The blocks' stores and the load collided. So the small sizes keep their
  arithmetic, and that version runs at 1,202-1,341M.
- **Filling the table one entry at a time cost about 40K instructions at start** (`tail -n 5`
  +14%). It is now filled a class at a time: +1.1K.

Results against main's compiler (`e3`). Every timed step ran under the exclusive bench lock,
interleaved where it says so:

| measure | instructions | cycles |
|---|---:|---:|
| lexdb point select / sel1 / gs / insert / update (fixed seed) | -2.41 / -2.92 / -2.90 / -2.24 / -2.34% | battery round -1% to -19%, later rounds ±9% noise from an unlocked suite on the machine |
| TPC-H, server instructions per query | **-1.03%** geomean, all 22 down (q2 -2.67, q20 -2.09, q13 -1.55, q9 -1.45, q22 -1.44, q7 -1.42; least q1 -0.17%) | results identical, all `ok` |
| perfsuite run suite / compile suite | -1.34 / -0.98% | -1.35 / -0.02% |
| bench alloc / lists / trees / strings / maps (interleaved, 5 rounds) | -8.33 / -3.85 / -3.34 / -3.27 / -0.70% | -4.8 / -3.5 / -6.1 / -1.3 / -0.5% (medians) |
| cmark / jq / json / the compiler compiling itself (interleaved) | -0.81 / -1.44 / -1.31 / -0.72% | -0.90 / +0.60 / +0.22 / -0.04% (medians) |
| regex, decimal | -0.08 / -0.48% | +0.78 / -0.38% |
| fib, loop, array, sieve, tokens | level | level |
| grep, sort, eza `-T`, eza `-l` | -0.00 to -1.58% | -2.1 to -0.1% |
| HTTP server, 1/10/100 clients, 2 alternated rounds | | level |
| startup (`tail` on two lines) | +0.4% (268K to 269K) | |

`gate.sh quick` passes, and the lexdb suite passes 271/271. This passes "Judging a pass" on
its first rule: the run suite gains at least 1%, and the compile suite costs nothing.

## 6. Frame set-up and tear-down (the ceiling for shrink-wrapping)

**Method.** Instruction samples (`perf record -e instructions:u`) landing on the program
functions' pushes of callee-saved registers, `mov rbp,rsp`, the entry `sub rsp`, `leave` and
`ret`. The epilogue's restores are loads and are not counted, so this is a lower bound.

| program | frame share | in leaf functions | elsewhere |
|---|---:|---:|---:|
| the compiler (built without `-O`) | 6.10% | 1.46% | 4.64% |
| cmark | 4.38% | 1.04% | 3.34% |
| jq | 4.59% | 1.64% | 2.96% |
| lexdb point select | 0.99% | 0.13% | 0.86% |

A leaf function here makes no call but the traps. The hottest one is jq's
`json.Decoder.skipSpace`, at 1.25% of samples:

- It is a leaf, yet keeps `d` in `rbx` (a callee-saved register it must save).
- It copies the string header to two frame slots and reads them back.
- So it needs a full frame; about 8 of its roughly 25 instructions a call are frame work.

**Reading.** Shrink-wrapping proper only helps the non-leaf share on paths that make no
call. In leaf functions the levers are caller-saved registers and fewer frame slots: the
second is item 3's scalar replacement. The gain is at most 1-2% of instructions for
cmark, jq and the compiler, and almost nothing for lexdb.

## 7. `str` as `{p, len, cap}`: a stall on store-to-load forwarding

**Found in** jq's `json.canonicalLiteral`, at 5.7% of samples. The hot instructions were
an 8-byte store into a string's slot, then a 4-byte load of `len` from the upper half of
that same word (`mov %r10,-0x58(%rbp)`; `mov -0x54(%rbp),%eax`).

**Measured on this CPU (Zen 4):** that load cannot take its value from the store. A
store-then-load chain runs 8 cycles at offset 4 and 1 cycle at offset 0
(`scratchpad/stlf.c`). Strings are copied 8 bytes at a time, so every read of `len`
soon after a copy paid the stall: `len` was at offset 12 in `{p, cap, len}`.

**The change.** The layout is now `{p, len, cap}`, putting `len` at offset 8, the start
of a word. `cap` is read where `len` is too (appends), so those paths stall once, as before.
What changed:

- `rt.h` and `native/lxlrt.h`;
- the 16 positional initializers in `rt.c` and `rt.h`, made designated;
- `emit.lxl`'s two literal initializers;
- x64gen's view builder, index checks and inline `rt_str_eq`;
- `loops.lxl`'s three matches of `len` as "member 12, u32" (two of them made the first
  build lose the string-header hoisting, so tokens ran +7% instructions until they were
  fixed).

Results against main (`a3`); every timed step ran under the exclusive bench lock:

| measure | instructions | cycles |
|---|---:|---:|
| interleaved, 5 rounds: jq / json / maps / the compiler / cmark | -0.23 / -0.19 / -0.34 / -0.14 / -0.20% | -4.8 / -3.6 / -2.4 / -1.1 / -0.7% (medians) |
| regex / json / jq / cmark / decimal (apps.py) | -0.04 / -0.19 / -0.23 / -0.21 / -0.12% | -6.4 / -3.3 / -4.1 / -1.4 / -1.0% |
| grep `-o -w`, eza `-T`, eza `-l` | -0.28 / -0.35 / -0.85% | -3.4 / -2.6 / -2.6% |
| TPC-H, server instructions per query | -0.49% geomean (q8 -1.36, q15 -1.10; worst q1 +0.03%) | results identical, all `ok` |
| perfsuite compile suite / run suite | -0.21 / -0.19% | -0.66 / -0.82% |
| lexdb point selects (5 modes) | -0.09% to -0.42% | within noise |
| compile.py self-build | | 468 to 464 ms |
| HTTP server, 2 alternated rounds | | level |
| bench lists | identical | +2-2.7% |

The lists rise is placement: the same instructions and data-cache misses, branch misses
175K to 348K over 3G instructions. No string is involved; the runtime's string functions
changed size and everything after them moved.

**Follow-up:** the same stall hits any value record whose 4-byte (or smaller) field sits at
a non-zero offset within an 8-byte word, read soon after an 8-byte copy. `str` was the
frequent case. A census of narrow reads at offset 4 within a word of frame slots right
after copies would size the rest.

## 8. Forwarding stalls by counter, and `Decimal` as `{v: i128, exp, dscale}`

**The counter.** Zen 4's `ls_bad_status2.stli_other` counts loads that cannot complete
because an older store cannot forward to them. A census on main (f51abd4a), per million
user instructions: loop, array and sieve near 0; fib 2,900 (pushes reloaded through rbp);
lists 610; the compiler 10,400; jq, json, regex 6,400-6,900; strings 7,300; Decimal
13,000-53,000. The event counts retries, so its totals overstate the cycles lost. Its
samples skid a few instructions, and IBS on this CPU has no forwarding-failure bit.

A microbenchmark (two loads and stores in a dependent chain, ticks per round trip) gives
the rule: a load forwards from one older store that contains it at the same start (0.8; a
16-byte SSE store also at +8, 8.5); a load wider than the store (8-byte store, 16-byte load:
18.5), or spanning stores (two 8-byte stores, one 16-byte load: 18.5; two 4-byte stores,
one 8-byte load: 14.6) does not. copyMem's 8-byte copies and the literal stores of a lone
narrow field as its whole word (native.md) already follow it; no other frame-slot pair in
one function breaks it. Decimal's stalls are its by-value copies across calls
(record-abi.md); `strings`' are in the runtime's string building (not attributed yet).

**`Decimal`.** It was `{coef: u128, exp: int, dscale: int, neg: bool}`: 33 bytes used,
48 with the u128's 16-byte alignment. A coefficient is below 10^38 < 2^127, so the sign fits
in a two's-complement i128: `{v: i128, exp: int, dscale: int}`, 32 bytes with no padding.
The magnitude algorithms are unchanged (`mag(v)`, `signed(m, neg)`); add at equal
exponents adds the signed values when the signs differ (same signs: the u128 magnitudes,
whose sum may pass 2^127), and compare at equal exponents, with a zero or with different
signs is one signed compare. toBin, hash and every output are unchanged.

It needed two native backend changes, because main's Decimal used only u128 arithmetic:

- i128 arithmetic was always a runtime call. Now inline: wrapping + - * (the bits of u128's),
  checked + and - (the overflow flag of the high words' ADC or SBB, not the carry), and
  checked negation (0 - a; i128's minimum traps as the runtime does).
- a 128-bit compare with a constant whose low word is 0 is the high words' CMP: `v < 0` and
  `v >= 0` are a sign test (the low words' CMP leaves no borrow, so SBB's flags are CMP's).

Also measured, dropped: the sign in bit 127 of a u128 (`c & MAG` for the magnitude): 10%
more instructions and 5% more cycles over dbench, because the backend rebuilds the
128-bit mask at each use.

| measure | new/old instructions | cycles |
|---|---:|---:|
| dbench, 40 cases (geomean) | +0.9% | -1.5% |
| add at equal exponents (M2, M4) | -7 to -12% | -6 to -14% |
| compare, equal exponents (M10:same) | -20% | -25% |
| compare, different exponents (M1) | +10 to +16% | +5 to +18% |
| quantize (M6) | +8% | +2 to +5% |
| TPC-H server instructions per query | -1.56% geomean, all 22 down (q4 -3.5, q22 -3.3) | results identical |
| json (apps) | 0.00% | -2.0% |
| lexdb point selects | -0.32 to -0.48% | within noise (±15% between rounds) |
| perfsuite compile / run suite | +0.01% / 0.00% | +0.10% / +0.02% |
| lexdb binary | 13,746,808 to 13,599,352 bytes (-1.1%) | |

The remaining cost is the magnitude: a branch, a negation and the checked i128-to-u128
conversion (there is no unchecked one: SPEC 7.2), where the bool was one byte compare.

**Also built, dropped: epilogues that pop.** fib's stall hits are pushes in the prologue
reloaded through rbp in the epilogue. Restoring with `lea -8k(%rbp), %rsp; pop ...; pop rbp`
(as gcc does) cut fib's count by 58% at identical cycles (3,986M), with 4.5% more
instructions; trees took 6% more cycles. Those stalls were hidden behind other work: the
counter locates conflicts, and only cycles say whether they cost anything.

## 9. Integer to text written straight into the string (runtime)

`rt_i128_to_str` and `rt_u128_to_str` wrote the digits backwards into a stack buffer one byte at
a time and `rt_str_of` then copied it with memcpy, whose 8-byte loads of a 9- to 20-digit number
span byte stores just made (the forwarding rule of section 8). Below 2^64 the digit count now
comes first (the bit length times 1233/4096, then one compare with a power of ten: no loop, no
division), and the digits go straight into the new string. Same in rt.h for the C backend.

| measure | new/old instructions | cycles |
|---|---:|---:|
| a loop of `n.toStr()` and `"row " + i.toStr() + ": " + ...` | -5.6% | -9.7% |
| bench strings | -2.2% | -6.5 to -7.9% |
| perfsuite compile / run suite | -0.02% / -0.23% | +0.27% / -0.49% |
| grep -n omega (560K line numbers) | -0.78% | +2.3% (8 alternated rounds) |
| apps (regex, json, jq, cmark, decimal) | 0.00% (decimal -0.4%) | level |
| TPC-H server instructions, point selects | level | level (point selects ±4% between rounds) |
| HTTP server, 2 alternated rounds | | level to +2% at 100 clients |

grep -n's rise has the same L1 misses, branch misses and stall counts as before; its runtime
functions (rt_find1, rt_str_find) moved, so it reads as placement. The larger fix for chains
(`"word" + i.toStr() + "-" + ...`) is a single concatenation that sizes the result and formats
the integers in place, with no intermediate strings: section 10 builds the first half.

## 10. A chain of `+` on `str` built once (check.lxl `xChain`, as built)

`a + b + c` was `rt_str_concat(rt_str_concat(a, b), c)`: each intermediate string allocated,
both sides copied in, read straight back by the next `+` (wide loads of bytes just stored:
section 8) and freed. Now a left-nested chain of three or more `+` whose first operand is a
`str` is one call, `rt_str_concat3` to `rt_str_concat8` (`native/rt.c` and `rt.h`), that sums
the lengths, allocates once and copies each part once. As the nested form, a lone non-empty
part is duplicated (a static one shared) and a result of 4 GiB traps.

**Semantics.** The parts are read later than the nested form reads them, so a part stays in
the group only if nothing after it can change it: a temporary, a string literal, or a field
chain of a local or parameter (no run-time check in its C) whose name no later operand has,
except later operands that are themselves such a read (`s + "," + s`). Anything else (a
global, a borrow a call returns, `xs[i]`, a local named inside a later call) makes the group
join before the next operand, where the nested form would have joined it, so evaluation
order, the hold on the left operand while the second runs, trap order and drops are the
nested form's: `s + "" + grab(mut &s)` still compiles and reads the old `s`. Chains longer
than 8 are joined 8 at a time. Non-`str` chains (int, float, operator methods) go through
the nested form operator by operator. `s += a + b + c` builds `a + b + c` once, then appends.

**Chain lengths** (stage-2 C of the compiler / lexdb, parts per chain): 3: 140 / 486,
4: 61 / 112, 5-8: 140 / 394, 9 or more: 36 / 157.

**Arity choice.** Eight register-and-stack functions against one `rt_str_concatn(parts, n)` over
a stack array (`declArr`) for 4 or more parts: the array made the compiler's code 10.5 KB and
lexdb's 15 KB larger, so the fixed arities stayed. Capping groups at 4 parts instead of 8:
lexdb 25 KB larger.

Matched stage-2 compilers without `-O` (main `cbc38895` against this branch); every timed step
under the exclusive bench lock, pinned:

| measure | new/old instructions | cycles |
|---|---:|---:|
| bench strings (-O), 5 interleaved rounds | 4,293M to 3,441M, -19.8% | 934M to 709M, -24.1% (median) |
| a loop of `"word" + i.toStr() + "-" + r.toStr()` and longer chains (-O) | 8,331M to 5,666M, -32.0% | 1,697M to 1,177M, -30.7% |
| perfsuite compile suite / run suite (`--frozen 5f30415d`) | -0.62% / -1.48% | -0.66% / -1.78% |
| perfsuite: compiler `--emit-c`, eza -T | -1.63%, -1.89% | -1.18%, -0.95% |
| apps: regex / json / jq / cmark / decimal (2 rounds) | 0.00 / 0.00 / 0.00 / -0.01 / -1.75% | +0.03 / -0.4 / +0.2 / **+1.2** / -1.6% |
| lexdb point select / insert / update (pt.lxl, instructions per statement) | -0.37 / -0.73 / -0.24% | noise (±20% between rounds) |
| HTTP server, 1 / 10 / 100 clients, 2 alternated rounds | | level (±0.5%); idle RSS level |
| code size: compiler / lexdb / httpd | -0.14% / -1.07% / -1.8% | |
| seed/lxlc.c | 6,520,404 to 6,517,294 bytes | |

cmark's +1.2% is placement: instructions -0.01%, forwarding stalls level, branch misses
2.04M to 2.20M; its only changed hot function is `Doc.html` (128 bytes smaller), and the
three new runtime functions move everything after the string functions by 1,152 bytes.

**Not built: integers formatted in place.** A part `x.toStr()` of an integer still makes its
own string. The ceiling, bench strings with the integers' text made beforehand: 3,441M to
2,507M instructions (-27%), of which the digits themselves stay; the applications above
build few strings that way. It would need a marker part (the integer in the pointer word, a
`cap` no string has) or per-shape runtime functions, and a type test of the receiver before
it is checked.

## 11. Followed up, nothing kept (2026-11-22)

- **Code alignment.** Already done and measured (microarch.md 3.1-3.3): generated functions at
  64 bytes, loop tops at 16 with the 64-byte inner-loop rule, the runtime at
  `-falign-functions=64 -falign-loops=32`. Today's "placement" swings (lists, grep -n, cmark,
  point selects) come with equal instructions and misses after code moved, which alignment does
  not address (predictor and cache-set aliasing between moved functions, presumably).
- **No inlining of never-returning functions.** Skipping `u.stops` in `inlinable`: the -O
  compiler the same size, lexdb -O 37 KB larger (+0.27%). The inlined stop bodies were paying
  for themselves (presumably by showing that the code after the call is unreachable). Dropped.
- **Sign facts for i128 magnitudes.** In `if v < 0 { u128(0 -% v) }` the check of the
  conversion cannot go: for i128's minimum `0 -% v` is still negative, and only the library
  knows a coefficient never is. What could go is the else branch's test and jump, 2 of about 8
  instructions per magnitude: not worth a rule.
- **Load reuse.** cse.lxl already reuses loads and checked element addresses across statements
  of a straight-line run. What it leaves out by design: reuse within one statement (the native
  backend's evaluation order is its own) and across writes or program calls. Not attempted.
## 12. bench tokens against Rust: four small changes (as built)

`tokens` was the one microbenchmark behind Rust (1.24) and 1.22 times its C build's cycles. A
profile against the C build found the gap in the bucket loop of `main`, not in the byte scan
(the native identifier loop is 9 instructions a byte, gcc's 11):

- **`rt_as_slice` inline** (x64gen `genAsSlice`, quiet): `for x in a[i]` called the runtime for
  `{a.data, a.len}` and passed the result through the frame.
- **An aggregate argument that is a place of more than a local is copied into a local when the
  inlined body loops** (opt.lxl, `W_LOOPS`). `hash(t.text)` was bound as the expression
  `t.text`, which loops.lxl cannot follow: the hash loop kept a bounds check a byte. With
  `let tx = t.text` or `LXL_INLINE=0` the check was proved, so the binding was the cause.
- **Masked loop-carried locals** (loops.lxl `maskWrites`): a local whose every write in the
  loop is `x & c` (c >= 0) and that is in [0, h] at the entry stays in [0, max(c, h)], so
  `h = (h * 33 + b) & 0xFFFFFF` proves its multiply. With **a local's own kind bounding its
  range** (a byte is 0 to 255) and **a widening conversion having its operand's value**
  (`int(b)` is `rt_cvs_int((i128)b)` in the IR), the add is proved too: the hash loop has no
  check left.
- **`%` by a power of two** (x64gen `inlineDiv`): after the zero check, `lea rdx, [rcx-1]; test
  rdx, rcx`, and with a dividend >= 0 the remainder is `x & (n - 1)`; else the divide as
  before. `hash % len(table)` was an `idiv` per lookup; gcc removed it only by proving the
  table's length is 1024. The test costs a predictable branch where the divisor is not a power
  of two. tests/run/native_rem_pow2.lxl checks every kind, sign and extreme against the C
  build.

| measure | new/old instructions | cycles |
|---|---:|---:|
| bench tokens (-O), 5 interleaved rounds | -3.96% | -3.77% |
| perfsuite compile / run suite | -0.23% / +0.01% | -0.16% / -0.58% |
| apps (regex, json, jq, cmark, decimal) | 0.00% | level |
| TPC-H server instructions per query | -0.12% geomean (all within ±0.21%) | |
| point selects select / insert / update | -0.36 / -0.11 / -0.22% | noise |
| HTTP server, 2 alternated rounds | | level |
| lexdb -O binary | -20 KB (-0.15%) | |

tokens is now 1.16 times its C build's cycles. What remains: the bucket loop's `str` compare
(`rt_str_eq` and memcmp, 7% of the instructions) and frame traffic.

## 13. `str ==` without memcmp for up to 16 bytes (runtime)

`rt_str_eq` (the native code compares the lengths inline first) called memcmp for every equal
length; in bench tokens' bucket loop that was 7% of the instructions. Now up to 16 bytes are two
overlapping words of the widest size that fits (8 or 4 bytes), 1 to 3 bytes the first, middle
and last byte, and longer strings memcmp; native/rt.c and rt.h alike.
tests/run/s04_str_eq_lengths.lxl checks every length 0 to 40 with a difference at each position.

| measure | new/old instructions | cycles |
|---|---:|---:|
| bench tokens (-O), 5 interleaved rounds | -4.8% | -3.9% |
| perfsuite compile / run suite | -0.64% / -0.39% | -0.54% / +0.04% |
| perfsuite tokens / maps / grep -cE | -3.4 / -1.0 / -1.2% | -3.5 / 0.0 / -1.0% |
| perfsuite strings / grep -n | 0.00 / -0.6% | +2.1 / +3.3% (placement: the runtime moved) |
| lexdb point selects select / insert / update | -0.96 / -0.83 / -0.83% | level |
| TPC-H server instructions per query | -0.22% geomean | |
| apps, HTTP | level | level |

## 14. Range tests, bfold before loops, multiplies as shifts (as built)

A profile of bench tokens against Rust after section 13: Lexell 1.09 times Rust's instructions and
about 1.18 times its cycles. Three code-shape gaps in the byte loops, each general:

- **A range test as one compare** (x64gen `branchRange`). In a branch, `x >= lo && x <= hi`
  (either compare strict, either order, x a load that cannot fail, constants of 32 bits) is
  `x - lo` against `hi - lo` unsigned, and `x < lo || x > hi` the jump the other way. Two ranges
  of one x a bit m apart, the first without m and the second with it in every value
  (`'A'..'Z' || 'a'..'z'`, m 0x20), are one compare of `x | m`. `isLetter(c) || isDigit(c)` was
  five compare-and-branch pairs a byte; it is two compares and the `== '_'`.
- **bfold before loops** (main.lxl). loops.lxl saw `while i < n && p(s[i])` as `bool b = i < n;
  if (b) { S; b = V; } if (!b) break;`, which states no fact, so the `i += 1` in the body kept its
  overflow check. After bfold it is `if (!(i < n)) break; S; if (!V) break;`. Proofs: compiler
  +22 bounds and +28 overflow checks, lexdb +55 and +183; lexdb -8 KB of code.
- **Wrapping multiplies by 2^j, 2^j + 1, 2^j - 1** (x64gen `leaMul`) as a move, a shift and an add
  or a subtract: two cycles on the value's path where imul takes three (`h * 33` in a hash loop).
  More instructions (three for one), fewer cycles.

tests/run/native_range_fold.lxl (every kind, both orders, strict and not, the merged ranges, the
extremes) and native_mul_shift.lxl (every constant form, kind and extreme) check them against the
C build.

| measure | new/old instructions | cycles |
|---|---:|---:|
| bench tokens (-O), 5 interleaved rounds | +3.0% | -5.2% |
| perfsuite compile / run suite, two runs | -0.06% / +0.05% | +0.82, -0.22% / -0.41, -0.31% |
| perfsuite tokens / strings / eza -T | +1.95 / 0.00 / -0.94% | -3.2, -2.8 / -1.0, -1.7 / -0.8, -1.0% |
| apps json / jq / cmark | -1.26 / -1.92 / -0.62% | -1.31 / -2.11 / -1.99% |
| apps regex / decimal | 0.00 / -0.19% | level |
| TPC-H server instructions per query | +0.02% geomean (-0.09% to +0.38%) | |
| point selects | within 0.01% | level |
| HTTP server, 2 alternated rounds | | level (noise) |

The first perfsuite run's compile suite (+0.82% cycles at -0.06% instructions) was placement: the
second run had -0.22%.

What remains in tokens is frame traffic (the token list's header and the slice staged through the
frame), scalar replacement's ground.

## 15. Decimal mul, div and cmp fast paths (library, as built)

Against Java BigDecimal and .NET System.Decimal, mul (6 by 6 digits), div (12 by 6, scale 2) and
cmp (19 digits) were behind. The profile showed instructions, not stalls (4.7 per cycle): 383 a
mul, 574 a div, 68 a cmp. Each did the general work for the common small case:

- **mul** went through U256, makeDecCore and digits for every product. Now, with both coefficients
  within 63 bits (18 digits or fewer), the signed i128 product is the result coefficient with its
  sign (below 2^126 < 10^38). Trailing zeros go by the inverse of 5 in 64 bits (stripTens), and the
  digit count only where the display-scale cap can bind. mulExact has the same path written out:
  as a shared function (an out parameter, or a returned Decimal with 0 as "fall back") mul was a
  third slower.
- **div**'s 64-bit path now rounds (HALF_EVEN and HALF_AWAY inline, the other modes through
  roundIncrement), strips and builds the result itself. Its entry test no longer divides
  M64 / 10^t in 128 bits (a runtime call).
- **cmp** is the equal-exponent test alone, under the inliner's 25 nodes, with the rest in
  cmpApart. Reading both coefficients into locals first was a fifth faster than comparing the
  members twice.

lib/tests/run/decimal_fast_edges.lxl checks 36 by 36 values (around 2^63, trailing zeros, the
exponent limits, the scale cap, every rounding mode at five scales) against the old library's
output, on both backends.

| measure | old | new | |
|---|---:|---:|---:|
| decbench mul, 6 by 6 | 17.0 ns | 8.9 ns | -48% |
| decbench div, 12 by 6 | 23.1 ns | 14.1 ns | -39% |
| decbench cmp | 2.72 ns | 2.17 ns | -20% |
| decbench-big mul, 19 digits | 18.8 ns | 13.4 ns | -29% |
| add, parse, format | | | level |
| apps decimal | | | -1.1% cycles |
| TPC-H server instructions per query | | | +0.03% |
| point selects | | | level |

TPC-H does not move: lexdb computes numerics in batches as scaled integers (lexdb_vec.arith) and
uses Decimal only on the row path and where a batch result does not fit.

What remains of mul and cmp is the call and the 32-byte copies in and out: the inliner's 25-node
limit keeps mul out of line. A per-function inline mark would let it in.

## 16. Next, in order

1. Done: TPC-H and the PERFORMANCE.md set (section 1); merged into main, with the revision.
   Lesson: perfsuite's run suite has no cmark, json or jq. Check a code-shape change against
   PERFORMANCE.md's applications interleaved, with branch misses, before merging.
2. A census of drop-then-alloc pairs of one size class (runtime counters), to bound
   Perceus-style reuse.
3. Scalar replacement of small records (review 1, 1.2) remains the largest structural
   lever. mid-ir.md's M1 found frame aggregates dominate the spills; it is a project, not
   an experiment.

## 17. Against Java 21: string chains, drop loops (as built)

**The comparison.** Ten ports of the microbenchmarks to Java (OpenJDK 21.0.13, default tiered
C1/C2, checked arithmetic with `addExact` and `multiplyExact`), checksums equal, on this machine
(`~/Work/bench-results/2026-11-23-java`: `Bench.java`, `run.sh`, two runs that agree). Lexell is
native `-O`, best of 5 wall; Java is the best of 5 in-process runs after one warm-up.

| program | Lexell | Java warm | |
|---|---:|---:|---|
| fib | 1,063 ms | 793 ms | Java 1.34x |
| loop | 534 ms | 677 ms | Lexell 1.27x |
| array | 432 ms | 351 ms | Java 1.23x |
| alloc | 322 ms | 36 ms | Java 9x: escape analysis removes the allocation |
| lists | 224 ms | 73 ms | Java 3.1x |
| strings | 186 ms | 56 ms | Java 3.3x |
| trees | 156 ms | 51 ms | Java 3.1x |
| tokens | 135 ms | 206 ms | Lexell 1.5x |
| sieve | 380 ms | 660 ms | Lexell 1.7x |
| maps | 406 ms | 305 ms | Java 1.33x |

An outside study on another machine found the same causes, with two corrections from the
profiles here: `strings` already builds a chain with one allocation (section 10), and its cost
was elsewhere; and `maps` spends 36% in SipHash here, not 7%.

**What was built** (one commit):

- **Integers written into a chain** (check.lxl `xChain` and `intPart`; section 10's "not
  built"). A part `x.toStr()` or `intToStr(x)` of an `int` (std's: no program function of that
  name) is evaluated into an int local where the string was, and passed as
  `(lxl_str){.p = (char*)x, .len = 2, .cap = 1}`: no string has a cap below its length (an owned
  one has cap >= len, a static one cap 0). `rt_str_concat3` to `8`, and `rt_str_concat` for a
  chain joined early to two parts, count its digits and write them straight into the result.
  The part's string, its allocation and its free are gone.
- **The concat functions** (native/rt.c) read each part's `p` and `len`, never the part as one
  16-byte value: a part passed on the stack is two 8-byte stores in the caller, and gcc's 16-byte
  copy of it could not be forwarded (31M stall events for 5M calls in `strings`). Parts of up to
  16 bytes are copied inline (two overlapping 8- or 4-byte moves, or up to 3 bytes); int parts and
  longer parts go to one out-of-line function. `rt_int_to_str` formats 64-bit values without the
  u128 path.
- **Drop actions that loop** (emit.lxl `selfLoop`). An action that pushes its own action (a
  list's next node, a tree's children) holds each such push back and loops on the last one: that
  action is the next to run when this one returns (the stack is LIFO), so the order of every drop
  and free is the same. A list's drop is a loop with no pushes; a tree's pushes one child a node
  instead of two.
- **Packed literal words** (x64gen `fillEntries`). An 8-byte word of a literal made of two or more
  small integer constants is one 8-byte store, as a lone narrow field already was: the int part's
  `len` and `cap` are read as one word.
- **The consuming `for`'s reverse** (check.lxl `forConsume`) uses two indices, with no `len / 2`
  per turn.

**A regression found and fixed on the way.** The concat functions became more callers of
`rt_str_new`, and gcc then stopped inlining it into `rt_str_of` (and inlined `rt_str_of` into
`rt_str_dup` instead): every `rt_str_dup` paid a call more, +1.0 to 1.2% instructions in json, jq
and cmark. `rt_str_mk` is now always inline in `rt_str_new` and `rt_str_of`.

| measure (main 6c7d3bf5 against this) | instructions | cycles |
|---|---:|---:|
| bench strings / lists / trees (perfsuite, best of 5) | -36.4 / -18.7 / -4.6% | -37.8 / -18.5 / -10.3% |
| bench maps / the other six | -1.7% / level | -1.4% / level |
| perfsuite run suite / compile suite (`--frozen 5f30415d`) | -4.54 / -0.41% | -4.94 / -0.14% |
| apps regex / json / jq / cmark / decimal (5 interleaved rounds) | -0.01 / 0.00 / -0.01 / -0.20 / -0.37% | -0.2 / +0.5 / +0.1 / 0.0 / -0.7% |
| TPC-H SF1, server instructions per query (22) | -0.03% geomean (-0.30 to +0.09%) | |
| lexdb point select (icount6, 4 alternated rounds) | -0.48% (173,438 to 172,595) | +1.9% (97,762 to 99,572) |
| code size: lexdb -O / the compiler built by each | -16 KB / -1.7 KB of program code | runtime +6.5 KB (concat3 to 8) |

The point selects' cycles move against their instructions: L1i misses per statement ranged
296-521 for this build against 281-385 for main's, and a recording of them by function moves
by hundreds both ways between unrelated functions (`Wire.fill` 427 to 21, `gl_act` 491 to 675):
placement, as in sections 3 and 11. Branch misses are +10 a statement (+2.5%), spread the same way,
with `malloc` the largest (+27%: the sequence of sizes changed with fewer temporary strings).

Tests: tests/run/str_chain_int_parts, str_chain_int_shadow, for_consume_order, drop_chain_loop,
native_packed_literal, their expectations from main's compiler.

**Next** (being built): one level of recursive inlining (fib, trees, lists; C2's
MaxRecursiveInlineLevel = 1), and boxed records that never escape kept in a local (alloc).

## 18. Recursion inlined once, records that never escape (as built)

The second half of section 17's plan, both in opt.lxl.

- **One level of recursion** (`visit`, the `selfOnce` pass; C2's `MaxRecursiveInlineLevel = 1`).
  After f is optimized and its form taken, a function that calls itself (the `W_CALLEES` walk
  notes it) and whose form is at most `RECUR_LIMIT` (60) nodes is inlined into its own calls
  once; the copy's calls of f stay calls. fib's real calls are about halved; a tree's walk and
  build do two levels a call, a list's sum two nodes. The limit is above the usual 25 because the
  growth is one copy, as C2 lets a recursive call in from its hot band (`lists.sum` is about 40
  nodes, `trees.build` and `check` up to 60).
  The form shares f's statements, which the pass changes, and f's locals, which the calls'
  arguments name: inlining f into itself with f's own locals bound the caller's `d` in `d - 1`
  (bench trees crashed). So the pass inlines `deep`'s copy of the form, every local renamed, with
  its parameters in `fpList` (`par`, `npar` in `expand` and `copyArg`); callers of f later inline
  the same copy.
- **Boxed records that never escape** (`unbox`, after inlining and before the form is taken).
  `T* p = (T*)rt_alloc(sizeof T)` whose pointer is only copied into locals declared to it,
  dereferenced and freed (`rt_free(p)`: the drop of a record with no field to drop, once the glue
  is inlined) becomes a local `T` of f: the dereferences name it, the allocation and the frees go.
  Locals that are assigned or whose address is taken disqualify their group; anything else that
  names the pointer (a call argument, a store, a comparison, `Some(p)`) is an escape. A
  constructor's literal counts once inlined (`allocs[g]` passes to the caller in `expand`). This
  is the JVM's escape analysis on the alloc benchmark, where Java ran 9 times faster.

**Compile cost.** The first version sized `unbox`'s facts to every local of the program for each
function, and found recursion and allocation with two more walks of each body: compiling the
compiler +50% instructions. Now the facts are kept for the locals a function names (`ubSeen`,
reset after it), and the existing `W_CALLEES` walk sets `recur` and `allocs`: level.

| measure (section 17's build against this) | instructions | cycles |
|---|---:|---:|
| bench fib / alloc / lists / trees (perfsuite, best of 5) | -11.5 / -79.1 / -2.1 / -1.1% | -34.4 / -86.7 / -6.4 / -1.8% |
| the other bench programs, grep, sort, wc, eza | level | level (sort +1.5% at equal instructions) |
| perfsuite run suite / compile suite | -10.19 / -0.23% | -14.48 / -0.20% |
| apps regex / json / jq / cmark / decimal (5 interleaved rounds) | 0.00% each | -0.1 / -0.2 / +0.1 / +0.3 / -0.1% |
| TPC-H SF1, server instructions per query (22) | -0.05% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | +10 a statement (+0.006%) | -1.6% |
| code size: lexdb -O | +8 KB | |

Tests: tests/run/inline_recursive_once (branching recursion, a borrow through a match, a `mut &`
accumulator, records by value, strings, a 100,000-node list), unbox_local_record (unboxed:
loops, copies, string fields, an inlined constructor; kept: passed, returned, stored, moved into
an Option, a drop method). The quick gate, an `-O` self-build fixed point, the lexdb suite,
vrgen and loopgen (200 each) and the native red-team corpus pass.

## 19. Small allocations and frees inline (as built)

After sections 17 and 18, allocation and freeing were 46% of `lists`' instructions and 28% of
`trees`': about 56 instructions a node for a call to `rt_alloc` (which called `malloc`) and one
to `rt_free`, around fast paths of about 15. Java allocates with a bump of about ten inline
instructions and frees nothing per object; with its heap capped at 16 MB it is still about
twice as fast on `lists`, so its lead is the cost per object, not memory.

- **Generated code** (x64gen `memInline`): `rt_alloc(n)` of a constant n of at most 120 bytes
  pops the free list of n's class from the main heap (`rt_mheap.cur_free`, cur_live counted);
  `rt_free(p)` pushes p back when p is in the current chunk and its header is a bare class.
  Anything else (an empty list, another chunk, a large or tagged block) calls `rt_alloc_miss`
  or `rt_free` out of line, the registers they change saved (genStubs, as rt_arr_push's growth).
  Not in kernel functions or dynamically linked programs.
- **The runtime** (native/rt.c): `rt_mheap.inline_ok` is set once the heap is up, and cleared
  under LXL_CHECK (which counts every block) and when a par pool starts (malloc then goes
  through the pool's hooks); static asserts hold the offsets x64gen uses. `rt_alloc_miss` is
  rt_alloc with malloc's paths inline, for the inline code's misses only.
- **Tried and dropped:** the same fast path in the runtime's own `rt_alloc` (strings -3.7%), and
  malloc inlined into `rt_alloc`. Both changed how gcc compiled the allocator around them: json
  +0.5 to 1.6% instructions, jq +2% cycles at fewer instructions (`malloc` and `realloc` slower
  per call). `rt_alloc`, `malloc` and `realloc` are left exactly as they were.

| measure (section 18's build against this) | instructions | cycles |
|---|---:|---:|
| bench lists / trees (5 interleaved rounds) | -20.1 / -14.2% | -14.4 / -13.9% |
| bench strings / maps | level | level |
| apps regex / json / jq / cmark / decimal (5 interleaved rounds) | -0.05 / +0.33 / 0.00 / 0.00 / 0.00% | -0.3 / +0.1 / +0.4 / -0.9 / 0.0% |
| perfsuite compile suite | level | level |
| TPC-H SF1, server instructions per query (22) | 0.00% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | level (172,317 to 172,330) | +1.4% (-0.8% in an earlier pair of rounds of the same generated code); branch misses +17 a statement |

json's +0.33% is the inline check before each miss: it allocates mostly fresh blocks. The point
selects' extra branch misses come with the allocation sites' own branches, which share no
predictor history as malloc's one branch did.

Test: tests/run/native_inline_alloc (lists across several chunks, three size classes, boxes
kept, and the same after a par.map has started its pool), with LXL_CHECK on and off.

## 20. Floating point: memory operands, doubles in their registers, addresses across stores (as built)

The five programs added to the microbenchmarks on 2026-11-23 found the generated code's weak
cases. `nbody` ran 8.78G instructions against Rust's 1.89G: every double went through xmm0 (a
load into xmm0, then into its register; an operand moved back into xmm0 and the other into
xmm1), and `bs[i].x`, `bs[i].y`, ... each multiplied i by the element size again.

- **Elements as SSE operands** (x64gen `fMem`): a double loaded through `place` whose address is
  integer code alone (pure, nothing of a float type below it) is the memory operand of
  addsd/subsd/mulsd/divsd after the left operand is in xmm0; the address uses only the integer
  registers.
- **Doubles in their destination** (`fT`, `genFT`): a double assigned to (or declared as) a local
  in a float register is computed in that register when it is a load, sqrt of such an expression,
  or + - * / of one and a load; at a statement xmm0 and xmm1 are free, so a right operand that is
  itself such an expression is computed in one of them. The destination may be read only as the
  first operand (the one moved into the register first: `fLaterReads`). `pairF` computes such a
  right operand in xmm1 rather than parking the left one.
- **Element addresses across stores** (cse `addrOnly`, `killMem`): an address that is arithmetic
  on locals alone (no load, no local whose address is taken) reads no memory, so a store or a call
  does not change it, only an assignment of one of its locals. It stays available across them,
  and a store's own place and value are visited; it is worth a local when the element size is not
  one an addressing mode scales by (1, 2, 4, 8).

| measure (main fe29b218 against this) | instructions | cycles |
|---|---:|---:|
| bench nbody / matmul (5 interleaved rounds) | -44 / -25% | -31 / -27% |
| bench interp / closures | level | level |
| perfsuite run suite / compile suite | 0.00 / +0.09% | +0.28 / +0.61% |
| apps regex / json / jq / cmark / decimal | -0.10 / -0.09 / -0.10 / -0.05 / 0.00% | -0.7 / +0.1 / -1.4 / -0.3 / +0.1% |
| TPC-H SF1, server instructions per query (22) | -0.13% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | level (172,348 both) | +0.3% |

The compile suite's +0.09% is the new analysis. What remains in `nbody` (4.92G instructions,
1.23G cycles, against Rust's 1.89G and 0.78G) is mostly copies between the IR's temporaries
(`t = dx * dx` into one register, then copied into the next temporary): register coalescing.

Test: tests/run/native_float_targets (a destination read on the right, nested sqrt and
quotients, stores to an element then reads through an equal index, an index reassigned between
uses, a float converted to an index).

## 21. sortBy and str.cmp (library, as built)

`closures` (three stable sorts of 200,000 records with comparator closures) ran 2.2 times
Rust's time. Its profile: the merge loop 37%, `rt_str_cmp` 20%, the comparators 21%, the
permutation's swaps 7%.

- **str.cmp compared twice**: `cmpOf(a < b, a > b)`, two calls of `rt_str_cmp` for every
  unequal pair. `strCmp` is now an intrinsic for the runtime's three-way comparison (added to
  the compiler first, a commit of its own, so that the seed knows it before std uses it), and
  `str.cmp` calls it once.
- **sortBy** (collections.lxl) still sorts indices and permutes the elements at the end (T may
  be owned), but sorts runs of 16 by insertion first, merges between two index arrays instead
  of copying each merged run back, takes two runs already in order as they are (one comparison
  at their boundary: the second sort in `closures` starts from key order), and keeps the current
  left and right indices in locals.

| measure (main e0c96b21 against this) | instructions | cycles |
|---|---:|---:|
| bench closures (5 interleaved rounds) | -28% | -25% |
| apps regex / json / jq / cmark / decimal | 0.00% each | +0.1 / -0.2 / +1.0 / 0.0 / 0.0% |
| TPC-H SF1, server instructions per query (22) | -0.33% geomean (q12 -1.8, q22 -1.8, q19 -1.3, q8 -1.1) | |
| lexdb point select (icount6, 2 alternated rounds) | level (172,309 to 172,315) | +0.3% |

Test: lib/tests/run/collections_sortby_stable (320 cases: sizes around the run and merge widths,
few and many distinct keys, ascending, descending and equal inputs, owned strings; stable, a
permutation, sorted, leak-free).

## 22. Where Java leads on lists, trees and strings (profiles), and a concat fix

**Method.** `perf record -e cycles:u` of the JVM (OpenJDK 21.0.13, default G1) with
`-XX:+UnlockDiagnosticVMOptions -XX:+DumpPerfMapAtExit` for the JIT's symbols and
`-Xlog:gc` for the collections, 40 timed runs in one JVM; Lexell's profiles at main 0846b6de
(LXL_NATIVE_MAP). Milliseconds per run, from each profile's shares:

| | Lexell | Java |
|---|---:|---:|
| lists: the walk (`sum`) / building / freeing | 53 / 36 / 20 | 33 / 25 / 0.5 (collection) |
| trees: `build` / `check` / freeing (drop actions, push, pop) | 32 / 24 / 33 | 19 / 15 / 0.5 |
| strings: the concatenation and digits / the rest | 54 / 37 | 35 in `stringsMain`, everything inlined / 10 |

**Reading.** Collection is about 1% of Java's time: 22 ms of pauses over 42 runs, at most 2.3 ms
each, the young generation holding almost nothing live. Its lead is in three parts:

- **Freeing costs it nothing per object**: 18% of Lexell's `lists` and 35% of `trees`.
- **Its walks and building are 1.6 times faster.** Its nodes are 24 bytes (compressed
  references: a 12-byte header and the fields); Lexell's are 32 (`lists`: value and
  `Option[Node]`, a tag and a pointer, then the 8-byte block header) and 48 (`trees`: two
  options, rounded up to the 40-byte class). A null-pointer `None` for boxed records (section 2's
  deferred niche) would make a tree node 24 bytes with its header and turn each `Some` test into a
  pointer test, in the walks and in the drop actions alike.
- **strings**: C2 inlines the whole concatenation into the method (section 17's notes).

**Fix (native/rt.c).** The concat functions counted an int part's digits twice, for the total
length (`rt_part_len`) and again when writing it (`rt_cat_slow`): `rt_ipart_len` was 18% of
`strings`. The lengths are now counted once and passed to the writes.

| measure (main 0846b6de against this) | instructions | cycles |
|---|---:|---:|
| bench strings (5 interleaved rounds) | -7.1% | -7.9% |
| apps regex / json / jq / cmark / decimal | 0.00 / 0.00 / 0.00 / 0.00 / +0.05% | +0.3 / +0.4 / -0.8 / -0.3 / 0.0% |

Only the concat functions changed size (the runtime's other sections are as they were).

**Next, from this:** a null-pointer `None` for `Option` of a boxed record (the representation:
check, emit, lower, the drop glue, both backends), measured first on `lists` and `trees`. Built:
section 24.

## 23. Doubles: temporaries coalesced, stores from a dying temporary, addresses that set a local (as built)

The IR keeps the left operand of an operation in a temporary when the right one has effects
(a bounds check: `t7 = bs[i].x; dx = t7 - bs[j].x`) and splits sums into temporaries
(`t18 = dx * dx; t19 = t18 + dy * dy; d2 = t19 + dz * dz`). Each temporary had a register of its
own, so every step was a `movapd` into the next one's. Rust's `nbody` is level with this one in
the loop's arithmetic; it leads by unrolling the five bodies and computing two pairs at a time
(`vsqrtpd`, `vmulpd`): vectorisation, not copies.

- **Coalescing** (x64gen `joins`): a double declared with an initializer that reads local o only
  as its first operand (what `genFT` moves into the target register before anything else:
  `firstOpLocal`), where o's range ends, may share o's register. The two ranges meet only at
  that declaration, which reads o's register before it writes the new local's. Both must be
  declared with initializers in the same loop: a temporary declared before a loop and read by
  the body's last declaration is live around the loop, its range widened to the loop's end.
  The allocator tries the partner's register first.
- **Stores from a dying temporary** (`fIntoTemp`): `t = p.vx; p.vx = t - dx * mj` computes the
  value in t's register when the statement before declared t and nothing else reads it (its uses:
  the declaration and this read), then stores from there; before, it went through xmm0.
- **Addresses that set a local** (`addrCode`): a load whose address computation assigns an
  integer local (cse's `rbx = &bs[i]`, kept for the next statements) is a memory operand too,
  as a pure one is: integer code alone, no call.

| measure (main fc9b8580 against this) | instructions | cycles |
|---|---:|---:|
| bench nbody / matmul (5 interleaved rounds) | -17.3 / -6.6% | -2.6 / -6.9% |
| bench interp / closures | level | +0.8 / +0.1% |
| perfsuite run suite / compile suite | 0.00 / +0.15% | -0.02 / -0.06% |
| apps regex / json / jq / cmark / decimal | 0.00% each | -0.1 / 0.0 / -2.2 / +0.2 / -0.1% |
| TPC-H SF1, server instructions per query (22) | +0.01% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | level (172,346-172,422 against 172,330-172,350) | +1.4 / +2.1% |

`nbody`'s cycles moved less than its instructions: the loop is bound by the latency of
`sqrtsd` and `divsd`, not by its instruction count. The compile suite's +0.15% is the new
bookkeeping per local. The point select's cycles: one function of lexdb changed (the planner's
`grpCost`, 64 bytes smaller), so everything after it moved; its instructions are level.

Test: tests/run/native_float_coalesce (nbody's pair loop, a temporary read again on the right,
a temporary live around a loop whose body's last declaration reads it, a temporary read by two
stores, compound assignments of elements).

## 24. An Option of a box is a pointer (as built)

Section 22 found Java's walks over `lists` and `trees` 1.6 times faster, its nodes 24 bytes
against Lexell's 32 and 48: `Option[Node]` was a tag and a pointer. Now a value closed type of
two variants, one without fields and one whose single field is a boxed type (a record or closed
type that is not a value type, not `rc` or `Shared`), is that box's pointer alone, the null
pointer its other variant (sema `niche`). A box is never null, so nothing else changes meaning.
`Option[Node]` is 8 bytes; a `lists` node is 16 bytes with its 8-byte header (the 24-byte class,
from 32), a `trees` node 24 (from 48).

- **Layout** (emit `layout`): `struct { union { struct { Node* f_0 } V_Some } u }`, no tag; the
  payload is where it was, so every `u.V_Some.f_0` reads it as before.
- **Tests** (check `tagIs`): a match arm, `for ... in`'s end and `try` test the pointer
  (`!!p`, `!p`) instead of the tag; the glue's switches on the tag (clone, eq, hash, toStr) switch
  on `p ? some : none` (emit `tagX`); a drop is `if (p) { the box's drop }` (emit `cases`).
- **Construction** (`nicheInit`): `Some(x)` is `{.u.V_Some = {x}}`, `None` a null pointer of the
  field's type; constants alike.
- **Generic bodies**: in `fn (o: &Option[T]) isSome()` whether T is a box is known per instance,
  so the test and the initializer are holes (`H_TAGIS`, `H_VINIT`) that emit fills per instance.

| measure (main 21aade84 against this) | instructions | cycles |
|---|---:|---:|
| perfsuite lists / trees | -8.4 / -4.3% | -18.2 / -19.3% |
| perfsuite run suite / compile suite | -0.81 / +0.06% | -2.75 / -0.06% |
| apps regex / json / jq / cmark / decimal | 0.00% each | +0.2 / +0.1 / -0.1 / -0.1 / 0.0% |
| TPC-H SF1, server instructions per query (22) | -0.04% geomean (q22 -0.6%) | |
| lexdb point select (icount6, 2 alternated rounds) | -0.18% (172,008-172,023 against 172,320) | +1.9 / +0.7% |

lexdb's `Option[Expr]`, `Option[Prog]` and the like are now pointers too: the point select's
instructions fall a little; its cycles rose with more branch misses (463 against 420-432 a
statement), which the instruction counts do not explain: flagged, not traced.

Test: tests/run/option_niche (lists and trees built, walked, cloned and dropped; ==, hash,
toStr; arrays and maps of them; a user type with the empty variant first; an Option of an
Option of a box, which keeps its tag; an iterator whose next returns one; a closed type whose
Ok holds a box; replace; a boxed closed type in an Option), the same on --c, --native and -O.

## 25. r10 and r11 for locals (as built)

`interp` kept a temporary of each arithmetic case in its frame (a store and a load a step):
every register a local could have was taken (rbx and r12-r15 saved, rsi, rdi, r8 and r9 where
nothing calls), while r10 and r11 held nothing between statements: they are the code
generator's scratch registers. Now an integer local used in a loop (raw weight 128) may have one
where no position of its range runs code that uses them (`SCRATCH_REGS`, `loud1011`):

- calls and 128-bit code (loud and loud89 positions, as for the other registers);
- `clobbers1011`: an aggregate copied or built (`copyMem`, `initAt`, `fillEntries`), a store
  through an address it computes or to a global (`genAssign` holds the address in r11), a
  post-increment of a place in memory, a selection (`genConstSel`), a declaration of an
  aggregate, a return;
- an array filled by `rep stos` (rdi kept in r11), at all of the loop's positions;
- the entry (no argument arrives in either).

The stubs of the inline growth and allocation paths save r8-r11 already. Neither register is
saved or restored: the range has no call.

| measure (main 928ada8b against this) | instructions | cycles |
|---|---:|---:|
| bench interp (7 interleaved rounds) | -1.6% | -2.2% (1,147-1,163M; main 1,180-1,191M, or 1,320-1,340M in 3 of 7) |
| perfsuite run suite / compile suite | -0.03 / +0.29% | -0.22 / +0.15% |
| apps regex / json / jq / cmark / decimal | 0.00 / -0.03 / 0.00 / +0.05 / -0.03% | +1.1 / -0.5 / -0.6 / +0.4 / -0.1% |
| TPC-H SF1, server instructions per query (22) | -0.15% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | level (172,022-172,025 against 172,020-172,021) | -3.7 / -2.2% |

The compile suite's +0.29% is the new marks of the scan; without the loop's threshold every
local could take r10 or r11 (TPC-H -0.27%, decimal -0.24%) and the compile suite paid +0.52%.

Test: tests/run/native_scratch_regs (many integers live at once across stores through computed
addresses and to a global, records copied and built, post-increments of elements, selections
between large constants, a fill by rep stos, a return from a branch, 128-bit arithmetic).

## 26. Drops of trees in a stack of their own; an exhaustive match's last arm untested (as built)

After section 24 a census of `lists` and `trees` (profiles, LXL_NATIVE_MAP) showed where Java's
lead now is. `lists` frees in 1.5% of its time: 96% is the recursive walk `sum`. `trees` drops
in a third of its: its drop action (23%), `rt_dpush` (5%) and `rt_drun`'s loop with an indirect
call per pushed node (6%).

- **Drop actions** (emit `selfLoop`): a recursive type's action already followed one child in a
  loop and pushed the others onto the worklist (`rt_dpush`, run by `rt_drun` through a call per
  entry). When no drop method is reachable from the type (`noUserDrop`: nothing can see the order
  of its parts' drops), its own children wait in a stack of the action's own (`void* ls[32]`,
  `DSTACK`) and go to the worklist only beyond it: a tree's drop makes no call but `rt_free`'s
  (inline). A type with a drop method keeps the worklist alone, and its order.
- **An exhaustive match's last arm** (check): when the arms before it name every other variant,
  the last is the `else` of the tests before (no load and test of the tag again). In `sum` this
  ended the re-test of `None` and the register it kept live across the call.

| measure (main f1b607aa against this) | instructions | cycles |
|---|---:|---:|
| perfsuite trees / lists | -13.2 / -2.9% | -18.6 / -3.5% |
| perfsuite run suite / compile suite | -1.06 / -0.22% | -1.33 / -0.44% |
| apps regex / json / jq / cmark / decimal | 0.00 / -0.03 / -0.02 / 0.00 / -0.20% | -0.1 / -0.2 / +0.7 / -0.3 / -0.1% |
| TPC-H SF1, server instructions per query (22) | -0.14% geomean (q5 -0.6%) | |
| lexdb point select (icount6, 2 alternated rounds) | -0.16% (171,760 against 172,030-172,060) | -3.3 / -3.1% |

What remains in `lists` is the walk: `sum` (inlined into itself once) saves and restores four
callee-saved registers a call. Two of them hold values that are only read as the call's
arguments or only written from its result, which the allocator's positions (a statement each)
count as live across the call.

Test: tests/run/drop_local_stack (balanced trees, a left spine of 1,000 nodes, far deeper than
the stack, nodes with strings and arrays, a match whose last arm is untested, a type with a
drop method whose drops keep their order), the same on --c, --native and -O, no leak under
LXL_CHECK=1.

## 27. Code layout: measuring over placements, and jumps in their 2-byte form (as built)

**Why the cycles moved.** Most "placement" swings in single perfsuite runs (fib -8.9%, alloc +5.1%
at equal instructions) were not code placement:

- **The machine.** fib pinned to CPU 2 ran at 2,640M cycles every time; on CPU 4, whose sibling
  (12) was busy with another session's database containers, at 2,900M. With ASLR off
  (`setarch -R`) it was as bimodal as with it on.
- **Unpinned processes.** A process that is not pinned lands on whichever core is free, so best
  of 5 was a draw between the two levels.

**perfsuite** therefore gained:

- **`--placements N`.** Every program, and the compilers of the compile suite when they are
  built from revisions or trees, is built with `LXL_PADB` = 0, 64/N, ... and measured at each.
  Cycles are the median over the placements of each placement's best. Each row adds both sides'
  spread, and "apart" when the ranges do not overlap.
- **`--cpu N`** pins every measured command.
- **The load average** is printed at the start and the end.
- **A source tree** (a worktree's `lexell/`) can be BASE or NEW, as well as a revision or a
  compiler's path.

On two known pairs (4 placements, best of 3): the r10/r11 change (f1b607aa) gave fib -1.0% with
a 10% spread on both sides, not apart (it was -8.9% in one layout). The niche Option (c31e68c9)
gave lists -17.8% and trees -17.6%, apart. `LXL_PADB` moves functions by whole 64-byte lines,
because functions are 64-aligned. It samples the placement of functions against each other, not
of code within a line.

**Every jump was 4-byte.** The assembler emitted every `jcc` as 6 bytes and every `jmp` as 5
(rel32), where gcc's and LLVM's assemblers use the 2-byte rel8 form for targets within -128..127.

- **How it is built.** `placeCode` now calls `x64.layout`, which does, for each function in one
  pass:
  - the prologue's insertion;
  - the loop-top pads (`loopPad`);
  - each jump to one of the function's labels in its short form where the target is in reach.
- **The reach check.** It starts with every jump short and makes long the ones out of reach. It
  repeats until none is, since a long jump moves others and the pads; a jump only goes from
  short to long, so it ends.
- **Moving the code.** The pieces of code between the edits move in place: those moving left
  from the left, then those moving right from the right. Each byte moves once.
- **Mapping.** Fix-ups and relocations are mapped with running pointers (they are in code order).
- **Knobs.** `LXL_SHORTJ=0` keeps the long forms; `LXL_LOOPLINES` sets the loop rule below.

- **Size.** The self-built compiler is 2.1% smaller (3,065,368 to 3,008,192 bytes); lexdb `-O`
  2.4% (14.41 to 14.07 MB).
- **Compile cost.** The first version copied each function's code into a new buffer and back,
  with four binary searches per jump in each round: +1.56% instructions to compile the
  compiler. The in-place moves and the running pointers brought that to +0.22%.

**The inner-loop rule.** Short jumps alone moved cycles both ways by up to 9% at equal
instructions:

- **wc +8.4%.** Its 84-byte scan loop went from spanning three lines to spanning three lines
  with its branches packed into one.
- **The two halves of the change.** Keeping only the jumps to the trap stubs long, or only
  those short, each left wc at the long form's speed.

The rule that moved a loop of up to 64 bytes into one line is now: an innermost loop of up to
`LOOP_LINES` = 128 bytes is placed to span the fewest lines its size allows. On 11 programs:

| variant (against long jumps, 64-byte rule) | geomean | worst |
|---|---:|---|
| short jumps, 64 | -0.8% | wc +8.4% |
| short jumps, 128 | -1.8% | alloc +4.8%, grep -cE +2.8% |
| short jumps, 192 | -1.2% | alloc +4.8%, trees +3.4% |
| long jumps, 128 | -0.5% | strings +1.9% |

alloc's loop stores a record's field to the frame and loads it straight back: a forwarding
chain whose speed follows the instructions' addresses (Zen 4 predicts store-to-load forwarding
by address), not their lines. The fix there would be the field in a register.

| measure (ec44bc27 against this; perfsuite 4 placements, best of 3, CPU 2) | instructions | cycles |
|---|---:|---:|
| run suite | 0.00% | -1.50% |
| fib / sort / eza -T / trees / tokens / wc -w / grep -n / lists | 0 | -10.3 / -7.0 / -3.4 / -3.1 / -2.7 / -2.6 / -2.6 / -1.7% |
| alloc / grep -cE | 0 | +8.9 / +2.5% |
| compile suite | +0.18% | -0.32% |
| apps regex / json / jq / cmark / decimal | 0 | -0.3 / +0.7 / -2.3 / -0.4 / -0.5% |
| TPC-H SF1, server instructions per query (22) | 0.00% geomean | |
| lexdb point select (icount6, 2 alternated rounds) | 171,800-171,870 against 171,800-171,820 | -0.7 / +1.6%; branch misses 449 against 383 |

**The judgement.** Under "Judging a pass" a layout change can only be judged by its cycles:
the run suite gains 1.5% and the compile suite costs nothing. The point selects keep their
instructions. Their branch misses rose 17%, at cycles within the two rounds' spread: the same
placement-sensitive count that moved at c31e68c9 and came back at ec44bc27.

**Still open:**
- A cold section for the trap stubs.
- Call-graph function order (section 3's ceiling).
- Sampling placements within a line, for example functions at 16 with `LXL_PADB` 16/32/48. That
  would judge code shape over more layouts than the one that ships.

Test: tests/run/native_short_jumps: forward jumps over, and back jumps around, bodies of 1 to 24
statements, so that the distances cross rel8's reach (the loops switch from all-short to a mix
between 5 and 6 statements). The bodies have checked jumps to the stubs and padded loop tops.
The output must equal the script's own simulation. Every build in the suites now uses the
short forms (vrgen, loopgen, native, the self-build's fixed point).

## 28. Records with fields written, and value-record literals, as one local per field (as built)

After section 27, alloc's loop still kept its unboxed record in the frame:

- **The loop.** `ub.f_v = i; ub.f_w = 2;` was followed by `total + ub.f_v + ub.f_w`, a store
  and a load back of each field every iteration.
- **The cost.** Its speed followed the code's addresses: +8.9% at equal instructions after
  section 27, at one placement.
- **Why the pass missed it.** opt.lxl's `scalars` pass replaced a record by its fields only when
  it was declared as a copy of a place and never written. alloc's record and every value record
  declared by a literal (`var p = P{...}`, lowered as a temporary `T t = (T){...}` copied into
  `p`) were declared and then written field by field.

**The change** (opt.lxl, the fresh candidates of `scalars`):

- **Which records.** A record local declared without an initializer, or by a compound literal
  or initializer entries, is a fresh candidate.
- **Writes.** A fresh candidate's fields may be assigned or incremented.
- **What disqualifies it:**
  - being named whole;
  - an address taken, its own or a field's;
  - fields that overlap (a record field also read member by member);
  - a field it uses that has no entry in the literal.
- **The rewrite.** Each field becomes a local, declared where the record was: with its entry's
  value, in the literal's order, or without an initializer.
- **Moves.** `T m = n;` right after n's declaration (the literal's temporary) moves n: m stands
  for the same fields, and any later naming of n keeps both as records.
- **What a fresh candidate does without.** The copy kind's shortcuts depend on nothing writing
  the record: dups and drops removed, `T m = n` sharing fields, copies of nested fields. Those
  don't apply.

| measure (d5d4bca1 against this; perfsuite 4 placements, best of 3, CPU 2) | instructions | cycles |
|---|---:|---:|
| alloc | -14.3% | -16.0% (apart) |
| the other run-suite programs | 0 (eza -0.1%) | within 0.5%, none apart |
| run suite / compile suite | -0.96 / +0.08% | -1.13 / +0.19% |
| apps regex / json / jq / cmark / decimal | 0 / 0 / 0 / -3.13 / 0% | -0.1 / -0.1 / +0.9 / -3.4 / 0% |
| TPC-H SF1, server instructions per query (22) | +0.02% geomean | |
| lexdb point select (icount6, 4 placements each) | 170,721-170,929 against 170,784-170,835 | median 99,484 against 98,855 (+0.6%, not apart) |

- **alloc `-O`** keeps its cycles (160M: the loop was already at its two dependent checked adds
  a turn) and loses 15% of its instructions.
- **The point selects.** At one placement they were +2.1 and +3.6% cycles. Only 13 of lexdb's
  6,060 functions changed size, none on the point-select path, so everything after 0x651dc0
  moved. At four placements the ranges overlap (98,270-99,543 against 96,966-99,962), and so do
  the branch misses (386-477 against 395-438): placement.
- **lexdb `-O`** is 4 KB smaller.

Test: tests/run/sra_fresh_record. These split: an unboxed record; a literal whose fields are
written in branches and by compound assignment; floats; a record passed whole to an inlined
function. These stay records: one copied whole and then written, one whose address is passed,
a record field read whole and member by member, and a str field. It runs on --c, --native and
-O, and the expected output is the previous compiler's.

## 29. Live ranges that start at a local's first write (built, measured, not kept)

The goal was the lists walk: `sum` saved four callee-saved registers a call, and two of them hold
values that are never live across its call. One is the match result `t4`, declared without an
initializer before the inner `if` and first written after the call. The other is the node pointer
read only to build the call's argument.

**What was built** (x64gen; the patch, its test and the measurements are kept in
`~/Work/bench-results/2026-11-24-lazy-ranges`):

- **Ranges.** A local declared without an initializer, outside any loop or marked fresh by cse,
  starts its live range where it is first named after the declaration (`lazyAt`). It is put back
  at the declaration when that first naming is in a loop the declaration is not in, since its
  value may then go around the loop.
- **Calls.** An integer local first set by `l = e;` has `defAt` there, as a declaration with an
  initializer does, so a call in `e` doesn't cross it: genAssign writes the register last.
- **The argument rule.** Treating a call's arguments as their locals' last use was not built.
  The final load of the argument registers is in order, with no conflict handling, and the
  non-direct arguments' code may use rsi and rdi. A quiet local read as an argument could be
  overwritten first.

`sum` went from four saved registers to three (`t4` in rsi).

| measure (5dd010ef against this; perfsuite 4 placements, best of 3, CPU 2) | instructions | cycles |
|---|---:|---:|
| lists | -0.59% | -0.88% (apart) |
| every other run-suite program, the apps | 0 | level |
| run suite / compile suite | -0.04 / +0.07% | -0.08 / +0.20% |
| TPC-H SF1, server instructions per query (22) | -0.01% geomean | |
| lexdb point select (icount6, 2 rounds) | -0.06% | |

**Why it was not kept.** It fails "Judging a pass": the run suite gains 0.08%.

**What it showed about lists.** A register's save and restore are two instructions a call: about
1% of the benchmark for each register. `sum` is 57% of lists' cycles, about 11.7 cycles a node,
on the chain of dependent loads from one node to the next (about 5 cycles a level) and the call
and return. The argument rule would take another 1%. Java's lead in lists (1.48) is not in the
saved registers, so section 22's reading of it is corrected here.

## 30. Jumps to a jmp go to its target (as built)

`interp`'s match ended each case with a jump to the end of the match, where the only code was the
`while true` loop's jump back to its top. So every instruction the interpreter ran took two
unconditional jumps in a row.

- **The count.** Lexell needed 25.5 instructions, 7.9 branches and 6.85 cycles an interpreted
  instruction, against Rust's 22.4, 6.0 and 5.9.
- **Branch misses** were negligible (6,401 in all), so the loop was limited by taken jumps and
  instructions, not by prediction.
- **perf20** had counted the general case: 1,019 static sites in the self-build. This loop runs
  one 170 million times.

**The change** (x64.lxl `thread`, called by `layout` before the reach check):

- **Retargeting.** A jump or jcc to one of the function's labels where a jmp to another of its
  labels stands now goes to that jmp's target, along a chain of up to 8.
- **Recognising a jmp.** A jmp is known by its fix-up (op 1, at its position), so bytes that only
  look like one, such as a jump table's entries, are never followed.
- **The bypassed jmp** stays where it is: still the target of the code that falls into it, or
  dead.
- **The lookup.** The jmps' positions are in code order, so a binary search finds them. A first
  version used a map per function, which cost +0.14% compile instructions.

In the self-built compiler, jumps whose target is a jmp go from 501 to 45. The 45 left go to
jmps outside the function or to labels made before it.

| measure (f63b11f7 against this) | instructions | cycles |
|---|---:|---:|
| bench interp (`-O`, 4 placements, best of 3) | -3.92% | -26.8% (apart; 1,188.9M to 870.8M) |
| nbody / closures / matmul / pingpong | 0 / -0.3 / 0 / 0% | 0 / +0.9 / 0 / +0.2%, none apart |
| perfsuite run suite (4 placements) | -0.01% | +0.11%, none apart |
| compile of the compiler (binary-search version) | level (5,582.8-5,584.0M against 5,583.7-5,583.9M) | |
| apps regex / json / jq / cmark / decimal | 0 / 0 / 0 / -0.1 / -0.2% | 0 / -0.1 / +3.2 / -0.3 / -0.1% |
| TPC-H SF1, server instructions per query (22) | -0.29% geomean (q18 -0.7%) | |
| lexdb point select (icount6, 2 rounds) | -0.15% (170,562-170,593 against 170,801-170,945) | |

- **jq's +3.2%** came from one placement. At four, its medians are 962.9M against 970.9M, with
  overlapping ranges (957.7-969.2M against 963.2-978.3M).
- **interp is now ahead of Rust's port** (1,005M cycles).

**The judgement.** perfsuite's run suite does not contain interp: its frozen inputs predate the
five programs added on 23 November. So the change does not meet "Judging a pass" as written.
It was kept because it runs no new instruction anywhere, costs no compile time, and makes one
program 27% faster. On the inputs frozen at `a1c47b3c` (perfsuite's default since, with the five
programs in its run suite), f63b11f7 against 7669ea76 gives interp -3.23% instructions and -30.2%
cycles (apart), the run suite -0.18 / -1.73% and the compile suite +0.03 / +0.04%, so it passes.

The first lexdb run had two failures. Three reruns passed 360 of 360, two of them with this
compiler confirmed by comparing it byte for byte. Another session's lexdb work was running on
the machine at the time.

Test: tests/run/native_jump_threading: a match in a loop whose cases end in jumps to the jump
back to the top, nested loops with break and continue, if chains whose branches all end in
jumps to one place, and returns from a loop. It runs on --c, --native and -O, and the expected
output is the previous compiler's.

## 31. Division by constants (Hacker's Delight ch. 10): counted, not built

The native backend divides by every constant with `div`/`idiv`, powers of two included: `x / 2`,
`x % 8` and `x / 4096` each run a full divide. gcc, LLVM and Rust use a shift with a sign
correction for those, and a multiply by a reciprocal for other constants. The sources hold about
650 divisions by literals that are not powers of two (lexdb's date, time and number code: `% 60`,
`/ 1000000`, `/ 10`) and about 170 by 2 and 8.

**The count** (`ex_div_count` and `ex_div_busy`, the cycles the divider is busy, user mode,
CPU 2):

| workload | divides | divider busy (share of cycles) |
|---|---:|---:|
| compile of the compiler | 122,521 | 0.04% |
| json / jq / cmark / regex | 19 / 470 / 5,029 / 11,929 | 0.00 / 0.00 / 0.01 / 0.06% |
| tokens, maps, sort, eza, grep -n | 0 to 318 each | 0.00% |
| lexdb server, TPC-H SF1 q1-q22 (q18 stopped by max_statement_mem) | 12,962,198 | 0.30% |
| decimal (all cases) | 119,319,693 | 15.4% |

**Reading.** Outside decimal the ceiling is 0.3% of TPC-H, below "Judging a pass". decimal's
divides are mostly by variable divisors: `quantize`'s `ac / pow10(k)` and `ac % pow10(k)`, where
the divisor comes from a table. Its constant ones are `makeDec`'s `x % 10 == 0`, which guards the
trailing-zero strip.

**The guard tried without.** The strip loop itself already tests divisibility by 10 with the
inverse of 5 (`INV5`, Granlund and Montgomery). Removing the `% 10` guard, at both sites, cost
+0.59% instructions and +0.82% cycles over the decimal cases, up to +8 to +10% on M6. For a value
that is not a multiple of 10, the two divides of the guard cost less than the 128-bit multiply.
The guard stays.

A compiler pass is worth revisiting if a hot loop divides by a constant. The pass would cover
powers of two by shifts, others by multiply-high, and `x % d == 0` by the inverse. For decimal,
the lever is `quantize`'s division by a power of ten from a table: a library change
(decimal-perf-research.md), not this pass.

## 32. Parameters stay in the quiet registers they arrive in (as built)

closures' comparators spilled their parameters, as every function did:

```
mov %rdi,-0x8(%rbp)
mov %rsi,-0x10(%rbp)
mov -0x8(%rbp),%rax
...
```

The allocator marks the entry (position 0) loud, since the arguments arrive there in rdi, rsi,
rdx, rcx, r8 and r9. A parameter's range always contains position 0, so a parameter never got a
quiet register. One named only once or twice is not worth a callee-saved one either, so it went
to the frame.

**The change** (x64gen `arrivesQuiet` and a pass before the allocation loop):

- **The rule.** A parameter that arrives in rdi, rsi, r8 or r9 (an aggregate result in memory
  shifts them by one) keeps that register when nothing loud follows in its range. r8 and r9 also
  need no 128-bit code in the range.
- **Why it is safe.** No parameter ever takes another parameter's arrival register, so the
  prologue moves nothing into a register that another argument still holds. `movRR` drops the
  move to the same register.
- **The order.** The pass runs before the heaviest-first loop, since staying costs nothing and
  saves a store and a load. Run inside the loop instead, `byKey`'s second parameter lost rsi to
  the inlined `cmp`'s locals.

| measure (d6af3e45 against this; perfsuite on the a1c47b3c inputs, 4 placements, CPU 2) | instructions | cycles |
|---|---:|---:|
| compile suite | -1.35% | -0.53% (compiler --native apart) |
| run suite | -0.25% | +0.42% |
| closures / maps / lists / pingpong | -2.52 / -0.39 / -0.59 / -0.79% | +0.5 / 0 / -0.2 / +6.2% (apart) |
| wc -w | 0 | +2.1% (apart); `-O`, 4 placements: +3.4% (581.4 to 600.9M) |
| apps regex / json / jq / cmark / decimal | -0.49 / -0.61 / -0.55 / -0.57 / -0.20% | -0.3 / +1.3 / +1.2 / +0.2 / -0.3%; json at 4 placements +0.5%, overlapping |
| TPC-H SF1, server instructions per query (22) | -0.78% geomean (every query -0.5 to -1.5%) | |
| lexdb point select (icount6, 2 rounds) | -0.55% (169,563-169,631 against 170,546-170,564) | +0.6 / 0% |
| code size: lexdb -O | -12 KB | |

**The two programs that are slower in cycles.**

- **pingpong.** Only one function changed: `gl12_rest`, a drop glue, 8 bytes shorter (no frame,
  no store of rdi). Yet the program takes 4 to 9% more cycles in every variant tried (default,
  `LXL_SHORTJ=0`, `LXL_LOOPLINES=64`). Stores that can't forward to the loads that follow
  (`ls_bad_status2.stli_other`) go from 21.9M to 27.2M, about the cycles lost. The conflicts are
  spread over the runtime's task-switch code (its register saves and restores), not at one pair
  of instructions.
- **wc.** The scan loop is the same instructions. With the shorter prologue it starts 16 bytes
  before a 64-byte line instead of on one, and it still spans two lines. The loop rule (section 27)
  places by line count only. Preferring a line-aligned start when the count is the same would be
  a follow-up to measure.

**The judgement.** Instructions go down nearly everywhere, and the compile suite's cycles agree.
The run suite's cycles do not (+0.42%), so the change does not strictly meet "cycles must agree
in sign". It was kept because the two losses come through code it does not touch: one is a
store-forwarding timing effect in the task switch, the other a loop's placement within a line.

Test: tests/run/native_param_regs. It covers a comparator; six and eight parameters (r8 and r9,
two on the stack); an aggregate result in memory; a parameter read after a call; doubles and
integers mixed; a guard; narrow types; and calls through function values and a closure. It runs
on --c, --native and -O, and the expected output is the previous compiler's.

## 33. The runtime's swap moves words, not bytes (as built)

**What closures spends its time on.** The closures benchmark sorts records with `sortBy` and a
closure comparator. `sortBy` sorts an index slice, then moves the elements into place with
`rt_swap`, and `rt_swap` swapped one byte at a time. For 24- and 32-byte elements, that is 24 to 32
loads and stores each way, and it accounted for about 9% of the program's instructions.

**The change.** `rt_swap` (native/rt.c) now swaps 8-byte words through `__builtin_memcpy`, which
works at any alignment, and swaps a tail of fewer than 8 bytes one byte at a time. When the two
positions are the same, each word is swapped with itself, as before. `rtx.lxl` is regenerated from rt.c.

| measure (2977ded0 against this; perfsuite on the a1c47b3c inputs, 4 placements, CPU 2) | instructions | cycles |
|---|---:|---:|
| closures | -8.70% | -5.68% (apart) |
| run suite | -0.45% | -0.26% |
| compile suite | 0 | -0.10% |
| closures `-O`, 3 interleaved rounds | -9.2% | -3.7 to -4.4% (489.4-499.6M to 471.2-477.5M) |
| apps regex / json / jq / cmark / decimal | 0 | -0.2 / -0.3 / +0.8 / 0 / -0.1%, ranges overlapping |
| TPC-H SF1, server instructions per query (22) | +0.01% geomean | |
| lexdb point select (icount6) | level (169,567-169,649 against 169,592-170,501) | one disturbed round on each side |

The gate, the lexdb tests (360), vrgen and loopgen (300 each) and run_native (1,816) all pass.

**What is left in sortBy.** The comparator runs through the index slice, so every comparison
loads two indices and then two elements from wherever they are. On the benchmark's 200,000
elements, those loads miss the cache. A sort that moves the elements themselves would need the
runtime to call the closure, and the C FFI has no closure callbacks. Doing that means a runtime
or language feature, so it is a design question, not a code-generation change.

## 34. Reusing a dropped block for the next allocation (Perceus-style reuse): counted, not built

**The idea.** Perceus (Koka; Lean 4 does the same) turns a drop followed by an allocation of the
same size into a reuse of the dropped cell in place. The win is the free and the allocation
skipped: about 14 instructions for the inline free and 9 for the inline constant-size
allocation, and some 20 for the variable-size path through `rt_alloc`.

**The census.** A temporary runtime patch, `LXL_CENSUS=1`, turned the inline paths off and
counted, at each allocation, whether the heap's last operation was a free of the same size class
(adjacent). It also counted whether the class had had a free since its last allocation (within
class). The counts are split into constant-size allocations, which are the record and enum
cells a compile-time reuse would target, and variable-size ones (strings, vectors, slices).

| program | allocations, constant / variable | adjacent pairs, constant / variable | within class, constant / variable |
|---|---:|---:|---:|
| compiler --native (self) | 0 / 4.81M | 0 / 1.09M | 0 / 2.89M |
| eza --native / grep --native | 0 / 0.65M, 0 / 1.68M | 0 / 0.13M, 0 / 0.30M | 0 / 0.38M, 0 / 1.04M |
| lists | 20.0M / 0 | 1,999 / 0 | 1,999 / 0 |
| trees | 13.2M / 0 | 399 / 1 | 399 / 1 |
| maps | 0 / 4.0M | 0 / 0.40M | 0 / 1.60M |
| closures | 0 / 0.40M | 0 / 0.20M | 0 / 0.20M |
| pingpong | 20.0M / 4.0M | 4.0M / 0 | 10.0M / 4.0M |
| json | 0.55M / 4.57M | 0 / 1.27M | 0.05M / 2.33M |
| jq | 0 / 5.33M | 0 / 1.10M | 0 / 2.22M |
| cmark | 0 / 1.22M | 0 / 0.25M | 0 / 0.81M |
| regex | 0.01M / 0.05M | 875 / 12,076 | 11,839 / 24,547 |
| alloc, fib, loop, array, sieve, nbody, interp, matmul, decimal | under 3,000 each | about 0 | about 0 |

**What it shows.** Constant-size cells are almost never freed just before one is made, except in
pingpong. lists and trees build their whole structure and then drop it. The compiler keeps its
trees in index arrays, and alloc's records no longer reach the heap (section 28). pingpong's 4M
pairs are its promise cells: a waited future is dropped and the next `task.promise` is made in
the library, across a task switch. At 23 instructions a pair, that is at most 3.7% of pingpong's
instructions, in a program whose cost is mostly the task switch.

The variable-size pairs are temporaries: strings and vectors built, dropped, and built again.
Their sizes are known only at run time, so a compile-time reuse cannot match them. At about 35
instructions a pair, their ceiling is about 0.7% of the compiler, 1.2% of jq and json, and 0.7%
of cmark, and only if every pair could be reused. The LIFO free lists already hand back the
block just freed, which is still in cache, so the cycles gained would be less than the
instructions.

**Not built.** Constructor reuse has nothing to work on. A variable-size allocation inline in the
generated code (the class from the size, then the pop, as with constant sizes) would reach all
4.8M of the compiler's allocations, not just the pairs. That would be the one to count next.

## 35. String and array drops in place (as built)

**What the profile showed.** In jq, 73% of the calls to `rt_free` came through `rt_str_drop`, and
15% through `rt_arr_free`. Each drop of a str made two calls. The generated code also copied the
16-byte value through a temporary into rdi and rsi, and `rt_str_drop` tested the cap and jumped
on to `rt_free`.

**The change** (x64gen `dropInline`). `rt_str_drop(s)` and `rt_arr_free(a)` of a place are
generated in place. The code tests s's cap (the 4 bytes at 12) or a's data pointer where the
value is, skips a literal, a view or an empty array, and otherwise loads the pointer into rdi and
calls `rt_free` directly. That is one call instead of two, with no copy. The position stays loud
(a call), so register allocation is unchanged. Kernel functions keep the call.

**Tried and dropped.**

- **The whole of `rt_free`'s inline path at every drop site** (section 19's, the miss out of line
  with six registers saved). lexdb grew from 14.6 to 18.1 MB, and point selects took 10% more
  cycles (i-cache, iTLB and branch misses), at 0.3% fewer instructions. A block outside the
  current chunk, common for long-lived strings, paid the inline test and then the call: maps
  +0.2% and jq +0.1% in instructions.
- **Section 19's inline allocation and freeing in dynamically linked programs** (lexdb, jq and
  the compiler are dynamically linked, so none of them has it). With the compact drops, point
  selects were -1.3% in instructions but only about -1% in cycles, with 80 more branch misses a
  statement, against -3.6% and -6.2% without it.

| measure (dc3f17fe against this; perfsuite on the a1c47b3c inputs, 4 placements, CPU 2) | instructions | cycles |
|---|---:|---:|
| compile suite | -2.07% | -1.28% (every row apart) |
| run suite | -0.22% | -0.16% |
| strings / grep -cw / eza -T | -1.47 / -1.07 / -1.00% | -0.85 / -0.68 / -1.29% |
| apps regex / json / jq / cmark / decimal | -0.20 / -0.64 / -0.69 / -1.51 / -0.25% | 0 / -1.16 / -1.53 / -1.38 / -0.17% |
| TPC-H SF1, server instructions per query (22) | -1.19% geomean (no query worse; q2 -3.4%) | |
| lexdb point select (icount6, 2 rounds) | -3.67% (163,393-163,430 against 169,594-169,621) | -6.4% (90.6-91.6K against 97.2-97.4K) |
| code size: lexdb -O | -4.3% (14.56 to 13.94 MB) | |

nbody +0.34% in cycles (apart) has the same instructions; it has no drop in its loop, so the
change there is placement.

The gate, the lexdb tests (363), vrgen and loopgen (300 each) and run_native (1,818) pass.

Tests: tests/run/native_inline_drop, and native_inline_drop_dyn (the same in a dynamically linked
program). They cover owned strings, literals, views, empty arrays, drops through drop glue, and a
variable assigned again, over several chunks.

## 36. SipHash: the hash table's cost, and rotates in place (built, measured, not kept)

**The question.** Should `Map` use xxHash instead of SipHash-1-3? `lib/hash.lxl` explains why the
default is keyed SipHash: Map is keyed by input (headers, JSON keys, ids, SQL values), and a
hash whose collisions can be found without the key lets a sender make every insert scan the
table. xxHash is not designed against that, so it would only be a choice for trusted keys
(`newMapWith(fxHashStr)` already is one).

**Where the time is.**

- **lexdb, TPC-H q1-q22** (cycles sampled over the server): `sipKeyedStr` is 0.42%. `Map_probe` is
  3.45%, mostly cache misses on the table, which the hash does not change.
- **The compiler** hashes with `fxHashStr`.
- **jq and json:** SipHash is not among their top functions.
- **maps:** SipHash is 36% of the program, about 127 cycles a hash, against about 20 for its four
  rounds (one block and three finalization rounds for a key of under 8 bytes). The hash is the
  first read of each key's bytes. The 400,000 keys are spread over the heap, so the hash takes
  the cache misses, as any hash would.

**What was built.** In SipHash's rounds, `v1 = rotl(v1, 13) ^ v0` compiled to `mov rax, v1; rol rax;
xor rax, v0; mov v1, rax`, and `v0 = rotl(v0, 32)` to three instructions. x64gen `rotIntoLocal`
rotated the local in its own register and combined the other operand into it: `rol v1, 13; xor
v1, v0`, and one `rol`.

| measure (325e9991 against this; perfsuite on the a1c47b3c inputs, 4 placements, CPU 2) | instructions | cycles |
|---|---:|---:|
| maps | -10.57% | -0.68% |
| run suite / compile suite | -0.53% / 0 | 0 / 0 |
| apps regex / json / jq / cmark / decimal | 0 (cmark -0.07%) | level |
| TPC-H SF1, server instructions per query (22) | -0.27% geomean | |
| lexdb point select (icount6, 2 rounds) | -0.4% (162,755-162,777 against 163,411-163,431) | +3.6 to +4.2% (92.9-94.6K against 89.7-90.3K), branch misses +45 a statement |

**Not kept.** The moves it removed were register-to-register, which Zen 4 does at rename with no
latency. SipHash's speed is its dependency chain (add, rotate, xor) and the miss on the key, so
the instructions fell and the cycles did not. Point selects took 4% more cycles from code that
moved. The pass meets neither rule in HISTORY.md ("Judging a pass").

## 37. Filter loops without a branch: `&&` as `&`, the selection-vector append by cmov (as built)

**What the profile showed.** bench bitpack (against Rust 1.08) spends most of its time in the
filter `if d >= lo && d <= hi && qty[i] < max { sel[nsel] = i; nsel += 1 }`: three
data-dependent branches and a bounds check on `sel[nsel]`. perf counted 51.9M branch misses
against Rust's 36.7M, at 1.91G against 1.76G cycles.

**The changes.**

- **`l = x < b ? x : b` bounds l by b whatever x is** (loops.lxl `defineCond`, `minOfExpr`,
  `sameVal`). The batch length `cnt = if n - pos < batch { n - pos } else { batch }` was
  unknown because its arms are calls (`rt_sub_int`); now `cnt <= 1024`, and with the counter
  fact `nsel <= i < cnt`, `sel[nsel]` is proved.
- **`&&` as `&` in a versioned loop's unchecked copy** (loops.lxl `andIf`). The C of `b = x && y`
  is `bool b = x; if (b) { b = y; }`; when y can be evaluated whatever b is (locals, constants,
  conversions, operators other than division, and loads whose bounds checks the versioning
  removed, which hold on every iteration), the if becomes `b = b & y`. Only for the bool locals
  that decide, directly or through copies, an if the native code generator makes branch-free
  (`andConsumers`): a count `n += 1` (incIf) or a selection-vector append. Everywhere else an `&&`
  of predictable tests is cheaper as branches: applied to every `&&` in a versioned loop (about
  100 sites in lexdb, most of them character classes in parsers), point selects took +38 to +75
  instructions a statement.
- **The append to a selection vector without a branch** (x64gen `selIf`, for an if the loop pass
  marks `IF_FILTER`): `if (c) { *(p + n) = v; n = n + 1; }` with its bounds check proved computes
  the element's address, replaces it by a frame slot's when c is false (`cmp c, 1; cmovb`), stores,
  and adds c to n (`sbb n, -1`). The element is written only when c holds, as by the if, so no
  store is speculated; the slot takes the other stores. Unmarked, the same shape in lexdb's
  per-statement code cost point selects +21 instructions.

**Results** (lxlc before against after, interleaved on CPU 4, 5 rounds, boost on):

| measure | instructions | cycles | branch misses |
|---|---:|---:|---:|
| bench bitpack | +20.8% | -40.0% (1,910M to 1,146M; Rust 1,758M) | -99.4% (51.9M to 0.3M) |
| bench bitpack, the && change alone | +16.5% | -28.3% | -80.6% |
| other microbenchmarks, cmark, jq, json, regex, decimal, eza, compiler | identical executables | | |
| lexdb point select (icount6, 2 rounds each) | 58,775-58,783 against 58,766-58,793 | | |
| compile of lexdb -O | +0.01% | | |

lexdb's code changed in one loop, `leafk.countOfCols` (`lo <= v && v <= hi`, counted). The suites
(conformance 939, library 385, run_native --lib --opt --redteam 1,886, run_prev --native 3,103,
loopgen and vrgen 300 each) pass.

Tests: tests/run/native_select_store (the three changes, the slot after the last selected
element keeping its value, a negated test, byte elements, a shorter array in the second test) and
native_select_and_trap (the second test's bounds check stops the program only where the first
holds).

## 38. `t = t + x + y` as `t + (x + y)` when x and y have one sign (as built)

**What the code showed.** bench alloc (against Java 1.20) is, after section 28's scalar
replacement, `total = total + i + 2`: two checked additions in a row on `total`, `add; jo; add; jo`,
two cycles a pass on the chain from one iteration to the next, 160M cycles for 80M passes.

**The change** (loops.lxl `reassoc`, in the rewrite of a checked addition that its operands'
ranges cannot prove). `(A + B) + C`, both additions checked at one location, becomes
`A + (B + C)` with `B + C` wrapping, when B and C are constants, locals or such sums already
regrouped, both >= 0 (or both <= 0), and their sum cannot overflow. The value is the same, and the
program stops in the same cases at the same place: with B, C >= 0, A + B overflows only above the
kind, and then A + B + C does too; the other way round the original stops at its second addition.
Operands of mixed signs are left alone (`p + j + (0 - j)` must stop where p + j overflows). The
accumulator then has one addition on its chain, and one overflow check is gone.

| measure (section 37's compiler against this; interleaved on CPU 4, 5 rounds, boost on) | instructions | cycles |
|---|---:|---:|
| bench alloc | -30.0% | -50.0% (160M to 80M) |
| bench regex / jq / grep -c / grep -o -w / tail | -0.09 / 0 / 0 / 0 / 0% | -0.65 / -0.19 / 0 / -0.02 / noise |
| compiler self-build | -0.14% | +0.32% (median -0.43%) |
| lexdb point select (icount6, 2 rounds each) | -83, -108 a statement (58,726-58,758 against 58,809-58,866) | -1.6%, -2.8% |
| other microbenchmarks, cmark, json, decimal, eza | identical executables | |

Tests: tests/run/native_reassoc_add (values, a mixed-sign pair that must not be regrouped) and
native_reassoc_trap (a regrouped sum stops where the original does).

## 39. Element-wise float loops four lanes at a time (compiler/lvec.lxl, as built)

**What the code showed.** bench matmul (against Java 2.48, Rust 0.55) spends its time in
`row[j] += aik * bk[j]`, which `-O` had already made an unchecked loop (loops' versioning) and the
backend ran one element a pass: `vmovsd; vmulsd; vaddsd; vmovsd`. Java's C2 runs it in vectors.

**The change** (a pass after fvec, `-O` only; LXL_LVEC=0 turns it off). An innermost counted loop
`for (j = lo; j < h; j++)`, lo a constant >= 0, whose body is only copies of j, doubles computed
from elements at j, loop-invariant locals, constants and `+ - * /`, and stores of such doubles to
elements at j (no call, no check, no other write), becomes, under the guard `h >= lo`,
`h <= 2^40` and "every array written is each other array or apart from it over [0, h)", a loop of
four lanes (`V_LOAD`, `V_STORE`, splats of the invariants made before it) and then the rest one
element at a time; otherwise the loop as it was. Each lane does what its iteration did, by the
same operations in the same order (no fused multiply-add, no reassociation), so the doubles are
bit for bit the scalar ones, x / 0, NaN and -0 included. A vector reads lanes v .. v + 3 before it
writes them; that differs from one element at a time only when an array written overlaps another
at a different offset, which the guard sends to the original loop (safe Lexell cannot make
such a pair: a `mut &` and a `&` of one array cannot both be live).

**Tried and dropped.** Eight elements a pass (two vectors): bench matmul +3% cycles at -12%
instructions. The loop waits on memory: b's 400 rows are 1.28 MB, more than the 1 MB L2.

| measure (section 38's compiler against this; CPU 4, boost on) | instructions | cycles |
|---|---:|---:|
| bench matmul | -71.8% (2,318M to 655M) | -52.5% (374M to 177M) |
| other microbenchmarks, apps, commands, compiler | identical executables | |
| lexdb point select (icount6, 2 rounds each) | 58,771-58,889 against 58,840-58,898 | |

lexdb has six such loops, among them the float arrays the join planner fills (`costOrder`).

Tests: tests/run/native_lvec (every length from 0 to 13, a loop from 2, the same array read and
written, a store read back in its iteration, an invariant and constants, x / 0, 0 / 0, -0).

## 40. A recursion that sums, as a loop (compiler/linrec.lxl, as built)

**What the profile showed.** bench lists (against Java 1.49) spends 47% of its time in
`sum(list) = n.value + sum(&n.next)`: one call per two nodes (section 18 inlines the recursion
once), each saving four callee-saved registers, about 9.5 cycles a node against about 6 for
Java's walk (section 22).

**The change** (a pass before opt's inlining, `-O` only; LXL_LINREC=0 turns it off). A function of
one parameter, `copies; if (C) { pure declarations; t = f(A); return v + t (checked) } else
{ return K }`, with nothing but the one call that can write, call or stop the program, becomes a
loop over the same steps in the same order (the copies, C, the declarations, A) that adds
K + v0 + v1 + ... with wrapping additions, noting whether one overflowed (`(acc ^ s) & (v ^ s)`)
and the values' signs (`|` and `&` of them). Its sum is the recursion's when nothing overflowed;
and when all values have one sign, the recursion's partial sums from the end overflow exactly
when the loop's from the front do, since both run monotonically to the total. Otherwise (an
overflow, or values of both signs: `[max, 1, -5]` sums to max - 4 from the end although max + 1
overflows from the front) the function returns what the recursion, kept as `f_rec`, computes, and
stops where it does. The walk only reads, so walking twice is not seen. A list so long that the
recursion would overflow the stack is summed by the loop (the fallback still recurses).

| measure (section 39's compiler against this; CPU 4, boost on) | instructions | cycles |
|---|---:|---:|
| bench lists | +3.2% | -9.0% (405M to 369M); `sum` 47% to 35% of the program, about 6.5 cycles a node |
| other microbenchmarks, apps, commands, compiler | identical executables | |
| lexdb point select (icount6, 2 rounds each) | 58,764-58,784 against 58,717-58,794 | |

lexdb has one such function, `pipe.joinDepth`. What is left of lists is building (33%) and
freeing (32%) its nodes, the per-object cost Java does not pay (section 22).

Tests: tests/run/native_linrec (ascending, descending and empty lists, a mixed-sign list whose
front sum overflows, a long list, an overflow that stops the program where the recursion does).
