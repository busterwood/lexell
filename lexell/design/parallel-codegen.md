# Native code generation in parallel (par.map)

Status: paused after S1b (2026-11-30). Units have their own assembler (S1a) and symbols (S1b); the obstacles found
then (section 6) make the rest a large refactor for at most ~0.9 s, so it waits for a decision.

## 0. Why, and how much

Profile of `lxlc -O lexell/cmd/lexdb.lxl` (5.1 s after a75b18e0, which took fvec's quadratic arrays out:
15.0 s before). Shares of all samples, inclusive:

| part | share | parallel? |
|---|---:|---|
| x64gen `genAll` (every function's code) | 19.5% | yes: per function, the IR read only |
| x64gen `newGen` (`countUses`, `simplify` over the program) | 10.0% | per function too, but `simplify` rewrites the IR |
| loops, opt, cse, bfold, lvec (the -O passes) | ~33% | not easily: one node arena rewritten in place |
| check, emit, lower, syntax | ~25% | no: shared symbol tables (parsing files apart: ~3%) |
| the operating system (page faults, clearing pages) | ~8% | no (less allocation would cut it) |

Generating functions in parallel is the large piece that the IR's shape allows. With the machine's 16 threads, the
code generation's ~1 s becomes ~0.1 s: about 4.1 s for lexdb's -O build, 20% less. Moving `simplify` and
`countUses` into the per-function work as well adds another ~0.4 s.

## 1. What stands in the way today

`genLive` is a worklist. `genFunc(f)` writes into the one assembler `g.a`; generating f names functions
(`symFunc`), which become pending, and the lowest pending one is next. Along the way, generating a function changes
state the next one sees:

- **The symbol table** `g.syms`, with the memos `funcSym`, `strSym`, `fltSym`, `importSym`: a symbol's number is
  its order of first use.
- **The assembler**: positions (`funcPos`), label numbers, relocations, the peephole's state.
- **Trap stubs and growth paths** (`stub`, `grows`): shared across functions, and keyed by message and place. A
  stub is made by the first function that needs it, and later functions jump to it.
- **Per-local arrays** (`reg`, `slots`, `uses` and others, as long as the program's locals): set per function and
  reset through `touched`.

## 2. The design

1. **Reachability first.** The functions reachable from `main` and from live globals' initializers, found from the
   IR (the names in their bodies) before any code is made. This is a superset of what generated code names, since
   `simplify` and the generator's own inlining drop some calls.
2. **One function, one unit.** Each function is generated into an `Asm` of its own, with its own labels, stubs and
   growth paths at its end, and symbols requested by key (a function's index, a string, a float's bits, a runtime
   or an imported name) in a table of its own. The result is a record of the code bytes, the relocations against
   the local symbols, and the local symbol keys.
3. **In parallel.** The reachable functions, cut into chunks of about equal IR size (a few per thread), go to
   `par.map`. Each chunk makes one worker generator, with its per-local arrays allocated once per chunk, never per
   function: that is the quadratic trap fvec fell into. The worker state is a new record; `Gen`'s program-wide parts
   (the IR, `rtSym`, the settings read from the environment) are captures, read only.
4. **Link, in order.** The main thread replays today's order rule (the lowest pending function next, pending once
   a placed function names it) over the units' symbol lists, appends each unit's bytes at its aligned position,
   maps its local symbols to the global table, and drops the units no placed function names. Then globals, data and
   the ELF, as now.

The result is deterministic, whatever the number of threads (`par.map` returns results in order). It is not
byte-identical to today's: stubs are per function, not shared across functions.

## 3. Purity (par.map's kernel check)

Everything a worker runs must be a kernel (design/parallel.md 2.5): no I/O, no `var` global, no C call.

- `padFromEnv` and every other environment read move before the `par.map` (they are already in `newGen`).
- `panic` traps, which a kernel may do. `ir.failAt` (`g.fail`, 37 calls in x64gen.lxl) writes the message to fd 2
  and exits: I/O, which a kernel may not do. In a worker, a failure becomes the unit's result instead (its first
  error, as text). The main thread reports it after `par.map`, the first in unit order, exactly as now.
- x64gen.lxl and x64.lxl have no `var` globals, and the only environment reads are in `newGen` (checked
  2026-11-30).

## 4. Stages

- **S0** (done): the profile above. The fvec fix (a75b18e0), byte-identical output.
- **S1. Units, still sequential.** Reachability up front; per-function `Asm`, local symbols and stubs; the linker
  of 2.4. Single-threaded. Gate: `tools/gate.sh quick`, the lexdb suite and TPC-H level, lexdb's binary size within
  1%, and point selects level in instructions (the layout differs: cycles are reported, not gated).
  - **S1a** (built): `genLive` generates each function on a fresh `x64.Asm` and then appends it
    (`Asm.appendUnit`), moving its relocations. The unit starts at the function's final position modulo 64,
    which the loops' padding reads (`placeCode`). The symbol table is still shared.
    - Output: byte-identical for lexdb without -O and for the compiler's self-build. Optimized lexdb differs in
      one function (`tds.Cur.usvarchar`): a stale `wideAt` from the function before had matched a position
      there by accident (that function's layout shortens its jumps, which moves later code down), so one copy
      went 16 bytes at a time. `wideAt` is now reset per function, as intended.
    - Gate quick passes; lexdb suite 454/454.
  - **S1b** (built): while a function is generated (`Gen.unit`), `symFunc`, `symStr`, `symFlt`, `symRt` and
    `symImport` make the unit's own symbols (`LSym`, numbered from `LOCAL_SYM` = 2^40, with memos per unit).
    `mapUnit` makes the program's symbols for them in the order the unit made them, which is the order generating
    the function made them before, and `appendUnit` maps the relocations. Globals' symbols are the program's
    already. `symKind` reads either table.
    - One rule depended on the order functions were generated in: a string literal's address counted as a
      constant (`constAddrSym`, a simple operand) only if some function before had made its symbol. Now it
      always does (`isConstAddr`). With the old rule kept (strSym or the unit's memo), lexdb was byte-identical
      with and without -O, which checks the mapping.
    - The new rule: lexdb -O 12 KB smaller (19,918,408 to 19,906,120 bytes). Point selects, instructions per
      statement: PostgreSQL 22,167.6 to 22,159.6; T-SQL 108,210.1 to 108,134.6.
    - Gate quick passes; lexdb suite 454/454.
  - **S1c** (next): reachability up front, and stubs checked to be per function (`genStubs` already clears
    `stubOf` per function).
  - **Placement in S3.** Running units in parallel, their final positions are not known when they are made. Either
    lay out a unit's loops at link time (keep its pre-layout form), or start every unit with loops at a 64-byte
    boundary (more padding: measure).
- **S2. Worker state.** Split `Gen` into the program-wide part and the worker part; generate chunk by chunk through
  one worker record per chunk. Still sequential; the same gates.
- **S3. par.map.** The kernel check passes; `LXL_PAR=0` gives the same output; timed on lexdb and the compiler's
  self-build.
- **S4** (maybe). `countUses` and `simplify` per function, in the workers.

## 5. Risks

- Per-function stubs make the code a little larger: measure in S1.
- The per-local arrays are as long as the program's locals (hundreds of thousands in lexdb). Per chunk this is
  fine; per function it would bring fvec's quadratic cost back.
- Results come back to the main thread without copying (par's heaps, design/parallel.md 2.2), so code buffers
  cost nothing to return.

## 6. Found after S1b: what generating a function shares besides symbols

Measured on lexdb's -O build: 562,140 locals, 5,600,618 nodes, 12,069 functions, 7,529 of them generated.

- **Worker memory.** The per-local arrays (22 of them, about 400 accesses in x64gen.lxl) and the per-node arrays
  (`posOf`, `posSeen`, `siteIdx`, `siteStamp`) are as long as the program's: about 370 MB per generator. A copy per
  worker (16) is out. Workers need arrays indexed relative to their functions, which first needs each function's
  locals and nodes made contiguous (a renumbering pass before x64gen), and the ones of the functions the generator
  inlines (`inlineTarget`) covered too.
- **The generator writes the IR while it generates a function.**
  - `remat` (called by `genFunc`) rewrites the function's own body for good: declarations dropped, uses
    replaced by the place.
  - `applyAlias`/`unalias` rewrite an inlined callee's body for the time it is generated in place, then put it
    back. Two workers inlining one callee would race.
  - The inlined callee's body is read as it is at that moment, so it depends on whether the callee was itself
    generated (and `remat`-ed) before. That is a dependence on generation order, like the string rule fixed in S1b.
- **`inl`**, the inlining memo, is filled lazily; it depends only on the IR before generation, so a pass up front
  can fill it.

So parallel workers need, besides the renumbering: `remat` as an overlay, or run on all functions before
generation; `applyAlias` as an overlay that the generator's node reads consult; and an `inl` pass up front. That
is a refactor of the generator's core, for at most ~0.9 s of lexdb's 5.1 s -O build (`genAll` is 19.5%).

The rest of the profile is flat (no function over 3.5% self). Small known items, about 1-2% each:
- `simplify`'s `rename` walks the whole rest of a block for each merged declaration (quadratic in block length).
  It could stop when all of t's names are renamed (`uses[t] - 1`).
- `Ir.funcHasVec`/`nodeHasVec` walk a body again at each query, from `genFunc`, `inlinable` and the register
  scan. A memo per function would do.
