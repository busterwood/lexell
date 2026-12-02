# Lexell conformance tests

Black-box tests of the language in `../SPEC.md`. They only use the compiler
driver, `lxlc file.lxl -o out` (native by default; `--c` builds through C).

    python3 lexell/tests/run.py [--compiler PATH] [-j N] [--live] [filters...]
    python3 lexell/tests/compiler/run_tests.py [--conformance] [filters...]

A filter is a substring of the test path (`s10_`, `error/s06`, `trap`). The
default compiler is `$LXLC`, else `../compiler/out/lxlc` (build it from the C
seed with `lexell/compiler/build.sh`; a `.py` path is run with python3, anything
else is executed directly).

`compiler/` holds the compiler tests: compiler choices and runtime limits
rather than the spec (`run/`, `error/`, and `unit/`, run tests built with
`// cflags:` such as `-DRT_STR_MAX=64`). They were the reference compiler's own
tests until ref was retired (2026-11-02, `../../archive/obx-ref/`), and use the
same format; `--conformance` runs this suite as well. Compile timeout 20 s,
run timeout 10 s; a test may raise the run timeout with `// timeout: SECONDS`.
One line per failure, then `N passed, M failed`; exit status 1 on any failure.

Tests that need a database or another running service exit 77 when it is
missing; their names carry `_live` for most of them. They are skipped by
default so that the quick and full gates are hermetic and deterministic;
`--live` runs them (they still exit 77, skipped, when the service is missing).

## Test tiers and the build cache

Quick gate, after every change (`lexell/tools/gate.sh quick`):

    python3 lexell/tools/seed_check.py           # builds compiler/out/lxlc from the seed; seed fixed point
    python3 lexell/tests/run.py                  # conformance
    python3 lexell/tests/compiler/run_tests.py   # compiler tests
    python3 lexell/lib/run_tests.py -j 8
    python3 lexell/tools/doc_check.py            # the lxl blocks of AGENTS.md and docs/lang/
    python3 lexell/tests/run_native.py --lib     # native backend against the C backend
    bash lexell/tools/native_selfbuild.sh

The seed check builds `compiler/out/lxlc` from `compiler/seed/lxlc.c`, has it
compile the current sources (stage 2), stage 2 compile them again (stage 3),
and requires the C of stages 2 and 3 to equal the seed; so a compiler change
needs `compiler/reseed.sh` before the gate passes.

Live gate, when the database servers and Redis are up (`lexell/tools/gate.sh live`):
the `*_live*` library tests and the native backend on the same, with `--live`.

Full gate, at the end of a fix round and before a merge (`lexell/tools/gate.sh full`):
the quick gate plus the red-team harnesses, rounds 1 to 5 (`lexell/redteam/rt.py`,
`round2/rt.py`, `round3/rt.py`, `round4/rt.py`, `round5/rt.py`) under ASan+UBSan, and the native
backend on the red-team corpora and on 200 + 200 generated programs (`lexell/tests/vrgen.py`,
`lexell/tests/loopgen.py`). The live tests are not part of it. The
script prints a summary with the time of each
step and the total, and exits 1 on any failure.

`python3 lexell/cmd/eza_gate.py -j 8` (or `python3 lexell/tests/eza.py`) is the eza golden
suite for `cmd/eza.lxl`, outside the gates (about 2.5 minutes; see
[../cmd/README.md](../cmd/README.md)).

`python3 lexell/cmd/tools_gate.py -j 8` (or `python3 lexell/tests/tools.py`, `--c` for the
C build, `--memory` for the leak checks) runs `cmd/cat.lxl`, `wc`, `sort`, `head` and
`tail` against GNU coreutils and their own goldens (`tests/tools/`), and `grep` against
GNU grep (346 cases, no goldens: skipped without a GNU grep), also outside the gates.

`python3 lexell/tests/zoxide.py [--c] [--ref PATH] [-k PATTERN] [-j N]` builds `cmd/zoxide.lxl` and runs
362 cases against the real zoxide 0.9.9 (`--ref`, `$ZOXIDE_REF` or `zoxide` on PATH; without
one it exits 2), outside the gates. See [../cmd/README.md](../cmd/README.md).

`LXL_PREV=old/lxlc python3 lexell/tests/run_prev.py [--native] [--lib] [--redteam] [--gen N]
[--eza]` compares the compiler against a previous build, outside the gates. Both compilers
build every run and error test, plus the library tests, the red-team rounds 1 to 5, N
fresh round-5 programs and eza. The two builds must fail alike, or the two programs must
print and exit alike under LXL_CHECK=1. Use it when a compiler change is meant to keep
every program's behaviour.

`python3 lexell/tests/vrgen.py [-n N] [--seed S] [--keep DIR]` generates programs that pass
value records with heap fields through small functions (by value, by borrow, receivers,
results, copies, array elements, match arms, loops, `x = f(x)`), and reads, writes and reads
again fields of heap records in straight-line code (directly and through `mut &` callees), builds
each through C, natively and with `--native -O`, and requires the same output and exit code under
LXL_CHECK=1: a check of the native backend's inlining and record rewrites (compiler/opt.lxl),
where a leak shows, and of -O's load reuse (compiler/cse.lxl).

`python3 lexell/tests/loopgen.py [-n N] [--seed S] [--keep DIR]` does the same with programs of
array loops (steps up and down, `<=` bounds, for ranges, nested loops; bodies that read and
write near the index, store then load, append, pop, reassign the array, pass it `mut &`,
change the index or the bound, break, continue, call a closure that appends to the array it
captures), many ending in a bounds or overflow trap: a check of the native loop pass
(compiler/loops.lxl).

`python3 lexell/compiler/fuzz.py [-n N] [--seed S] [--cc]` is a mutation fuzzer for the
compiler, outside the gates: every mutant of a test program must compile or be rejected
with one `file:line: message`, never crash or leak.

Every runner that builds a binary goes through `lexell/tools/cbuild.py`. Native is the
default: lxlc builds the binary directly. `LXL_CC=1` (or `LXL_CACHE=1`) builds through
the C backend (`lxlc --emit-c-json`) and enables the cache; `LXL_NOCACHE=1` forces
native. The cache is `$LXL_CACHE` (default `~/.cache/lxl-build`; `LXL_CACHE=1`
uses the default), trimmed to `$LXL_CACHE_MB` (default 2000) MB; a test that did
not change in C is not compiled again. Compile errors produce no C and are
never cached.

`LXLC` chooses the compiler for every runner: `lexell/compiler/out/lxlc` by default, or
another build, e.g. `LXLC=/tmp/lxlc python3 lexell/tests/run.py`. The gate's first step
rebuilds `compiler/out/lxlc` from the seed; run the gate with `LXLC` unset.

## Test format

Every `*.lxl` under `run/` and `error/` is one test, except that a directory
containing `main.lxl` is one multi-file test (the other files are its modules;
`main.lxl` is compiled and carries the directives). Directives are `//` comment
lines anywhere in the file:

| Directive | Where | Meaning |
|---|---|---|
| `// expect: text` | run | one line of expected stdout, in order; `// expect:` alone is an empty line. No `expect` lines means empty stdout. |
| `// stderr: text` | run | one line of expected stderr, in order; when a test has any, stderr is compared exactly (a runtime error's message) |
| `// exit: N` | run | expected exit code (default 0) |
| `// stdin: text` | run | a line fed to stdin, in order |
| `// error: words` | error | compile must fail and the output must contain `words` (case-insensitive). `a\|b` accepts either; empty accepts any failure. Several lines must all match. |
| `// line: N` | error | the output must contain `:N:` |
| `// needs: name` | run | the test is skipped when no `lib<name>.so*` is installed (a C library its externs link) |

A run test that exits with code 77 (and does not expect it) is reported as skipped:
the library tests that need a live database or Redis server exit 77 when there is none.

`run/` tests are run with `LXL_CHECK=1`, so a leaked object makes the exit
code 5 and fails the test. Stdout is compared exactly. Stderr is checked only
when the test has `// stderr:` lines.
Error tests prefer a name that must occur in any sane message (the offending
variable, function, variant or type, written with a distinctive spelling such
as `zed`, `CONSTX`, `fixedvar`); where a message could use several wordings the
`a|b` form lists them. Tests whose failure reason is not pinned down by the spec
(syntax errors) use an empty `// error:`.

## Conventions the tests rely on

- `println`/`print` take any `T: Show` (`println("")` prints a blank line).
- Calls borrow `&T` arguments implicitly (`f(x)`), while `mut &T` arguments
  need `f(mut &x)`; method calls borrow the receiver implicitly.
- `[]` is the empty array literal; its type comes from context.
- User types stand in for library types wherever possible (a `Dec` value record
  for Decimal, `D` records with a `drop` that prints for ownership order).
  `Option`, `Result`, `FastMap`/`SecureMap`, `sort`, `Ord` are the core std
  facilities used in most language tests (alongside dedicated tests for
  `Error`, `format`, `Serialize`/`Deserialize`, and `vector[T]`).

## Coverage by spec section (tests = run / error)

| Section | Topic | Run | Error |
|---|---|---:|---:|
| 2 | lexical: ASI, literals, char/string escapes, `$"..."` interpolation, comments, bad literals | 14 | 14 |
| 3 | precedence, no comparison chain, literal-in-condition, postfix | 8 | 1 |
| 4 | primitives, arrays, value/boxed records, closed types, `box fn`, aliases, nominal types | 52 | 55 |
| 5 | modules (multi-file), consts, globals, assoc fns, function values, interfaces | 44 | 50 |
| 6 | generics: fns, types, methods, constraints, inference, definition-time checks, interface values | 27 | 22 |
| 7 | overflow/division/shift/conversion traps, wrapping, operators as methods, derived traits, fractional literals, `try` / `box Error`, temporaries, eval order | 70 | 17 |
| 8 | statements, for/while, match (int/str/byte/closed, borrowing vs consuming, exhaustiveness) | 27 | 19 |
| 9 | moves, one-path/loop moves, drop order, destructors, replace/pop/swap | 37 | 28 |
| 10 | borrows: all seven rules, accepted and rejected | 24 | 59 |
| 11 | builtins: len, append, pop, swap, replace, move, array, assert, exit | 9 | 0 |
| 12 | extern "c": strlen, abs, getpid, atoi, malloc/free wrapper with drop, strdup/strFromC, `mut &int` | 13 | 14 |
| 14 | runtime exit codes 2, 3, 12 | 11 | 0 |

(Plus additional standalone conformance tests such as `simd*.lxl` and
`option_niche.lxl`; 500 run entries and 446 error entries in total.)
Exit code 10 is in section 7 (`s07_trap_*`); exit 5 (leak) is exercised by
every run test through `LXL_CHECK`. Section 13/15 are not testable.

## Notes on test assumptions

All early draft ambiguities listed in the Nov 2 notes (implicit `&T` calls,
fractional literal suffixes, qualified imported match arms, multiline `(...)`
calls, total `match` return checking, `make().name()` on temporaries, `const`
overflow phase, and `exit` skipping `LXL_CHECK`) have since been settled in
`SPEC.md`. Remaining test conventions:

- **`[]` empty array literal** takes its element type from context.
- **Error messages**: error tests prefer matching the offending identifier,
  type, or key phrase (`a|b` alternatives accept equivalent wordings).
- **Globals**: tests exercise constant initializers and `var ...: once T` /
  owned globals with `G.with(...)`.
- **`for x in xs` with a `var xs`** and an owned element freezes `xs` (reads
  such as `len(xs)` are allowed in the body).
