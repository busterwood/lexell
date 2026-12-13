#!/usr/bin/env bash
# usage: lexell/tools/gate.sh quick|full|live
# quick: the C seed's fixed point (it also builds compiler/out/lxlc from the seed, the compiler
#        every later step uses), the conformance suite, the compiler tests, the Stage 1 kernel
#        smoke (Linux x86_64 only), the library tests, the documentation examples (tools/doc_check.py),
#        the borrow check (no library str parameter that every program only reads: tools/borrow_check.py),
#        the native backend against the C backend (run + lib tests; with io_uring where the kernel
#        has it, and again with epoll and the helper pool, LXL_URING=0) and the native self-build.
#        The seed step runs first and alone (it builds compiler/out/lxlc, which every other step
#        uses); the rest run at once, GATE_JOBS (4) at a time, and each step is given enough
#        workers that the whole gate asks for about twice the CPUs: past that a process gets a
#        fifth of a CPU and a test that measures time fails for want of a scheduler slot. Each
#        test runs its four programs at once (tests/run_native.py), so a test that waits on a
#        timeout costs its longest run, not four of them.
#        The Windows x64 steps are added when wine and x86_64-w64-mingw32-gcc are installed, in
#        the same budget: quick adds the conformance suite as PE32+ programs under Wine (6 s on
#        8 workers, measured 2026-12-06) and full adds the library suite (run_win.py, minutes:
#        its known gaps include tests that wait for a run timeout). The checked-in rtx_win.lxl is
#        used as it is: the seed step's fixed point covers the C side, and gen_rtx_win.py is a
#        separate check (the CI win64 job's).
# full:  quick, then the red-team harnesses (rounds 1-5) and the task, net, url, http and http
#        server library tests under ASan+UBSan, the helper-pool and net tests under TSan, then
#        the native backend on the red-team corpora and on generated value-record and array-loop
#        programs, the http client on generated reply framings (both backends), the http server's
#        request parsing against Go's net/http and Node's llhttp on generated request streams
#        (each oracle skipped when not installed), the regex tests under ASan+UBSan and the regex
#        library against Go's regexp on random patterns (skipped without go).
# live:  the library tests that need a database or another running service (the `*_live*`
#        tests), and the native backend on the same. These are not part of quick or full so
#        that those tiers stay hermetic and deterministic.
# The steps that compile a program twice - the three native ones, which build it as C and
# natively and compare - run with LXL_CACHE=1: the C side is gcc work nobody wants three times
# a gate, and the key is the C text's hash, so a cached binary is the binary that C would
# compile. Every other step builds natively, as cbuild's default; the seed step alone sets
# LXL_CC=1, since emitting C is what it checks. LXL_NOCACHE=1 turns the cache off.
set -u
tier=${1:-}
case "$tier" in quick|full|live) ;; *) echo "usage: $0 quick|full|live" >&2; exit 2;; esac
R=$(cd "$(dirname "$0")/../.." && pwd)
cd "$R"
J=$(nproc 2>/dev/null || echo 4)
J8=$(( J / 2 > 0 ? J / 2 : 1 ))
# the Windows x64 suites need Wine and the runtime's cross compiler
win64=0
if command -v wine >/dev/null 2>&1 && command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then win64=1; fi
if [ "$tier" = live ]; then
  steps=(
    "lib (live)|python3 lexell/lib/run_tests.py --live -j 8"
    "native lib+run (live)|LXL_CACHE=1 python3 lexell/tests/run_native.py --lib --live"
    "redteam live|python3 lexell/redteam/rt.py lexell/lib/tests/run/pgwire_live.lxl lexell/lib/tests/run/pgwire_live_tls.lxl lexell/lib/tests/run/task_postgres_async.lxl lexell/lib/tests/run/task_postgres_pool.lxl"
    "redteam live tsan|LXL_SAN=thread python3 lexell/redteam/rt.py lexell/lib/tests/run/task_postgres_async.lxl lexell/lib/tests/run/task_postgres_pool.lxl"
  )
else
  steps=(
    "seed fixed point|python3 lexell/tools/seed_check.py"
    "conformance|python3 lexell/tests/run.py"
    "compiler tests|python3 lexell/tests/compiler/run_tests.py"
    "lib|python3 lexell/lib/run_tests.py -j $J8"
    "doc examples|python3 lexell/tools/doc_check.py"
    "borrow check|python3 lexell/tools/borrow_check.py -j $J8"
    "native lib+run|LXL_CACHE=1 python3 lexell/tests/run_native.py --lib -j 2"
    "native -O lib+run|LXL_CACHE=1 python3 lexell/tests/run_native.py --lib --opt -j 2"
    "native lib epoll|LXL_URING=0 LXL_CACHE=1 python3 lexell/tests/run_native.py --lib -j 2"
    "native selfbuild|bash lexell/tools/native_selfbuild.sh"
  )
  if [ "$(uname -sm)" = "Linux x86_64" ]; then
    steps+=("kernel stage 1|python3 lexell/tests/kernel_stage1/run.py --compiler lexell/compiler/out/lxlc")
  else
    echo "SKIP: Stage 1 kernel smoke requires Linux x86_64"
  fi
  if [ "$win64" = 1 ]; then
    steps+=(
      "win64 conformance|python3 lexell/tools/win64check.py -j $J8"
    )
  fi
fi
if [ "$tier" = full ]; then
  steps+=(
    "redteam round 1|python3 lexell/redteam/rt.py"
    "redteam round 2|python3 lexell/redteam/round2/rt.py"
    "redteam round 3|python3 lexell/redteam/round3/rt.py"
    "redteam round 4|python3 lexell/redteam/round4/rt.py"
    "redteam round 5|python3 lexell/redteam/round5/rt.py"
    "redteam tasks|python3 lexell/redteam/rt.py $(ls lexell/lib/tests/run/task_*.lxl lexell/lib/tests/run/net_*.lxl lexell/lib/tests/run/proc_*.lxl lexell/lib/tests/run/url_*.lxl lexell/lib/tests/run/http_*.lxl lexell/lib/tests/run/pgwire_*.lxl lexell/lib/tests/run/redis_*.lxl | grep -v -e '_live' -e 'task_postgres_' | tr '\n' ' ')"
    "redteam regex|python3 lexell/redteam/rt.py lexell/lib/tests/run/regex_*.lxl lexell/lib/tests/run/regex_re2search/main.lxl"
    "redteam tsan|LXL_SAN=thread python3 lexell/redteam/rt.py lexell/lib/tests/run/task_blocking_*.lxl lexell/lib/tests/run/net_*.lxl lexell/lib/tests/run/redis_basic.lxl"
    "native redteam|LXL_CACHE=1 python3 lexell/tests/run_native.py --lib --redteam"
    "native generated|python3 lexell/tests/vrgen.py -n 200"
    "native loops gen|python3 lexell/tests/loopgen.py -n 200"
    "http framing gen|python3 lexell/tests/httpgen.py -n 40"
    "http server gen|python3 lexell/tests/httpsrvgen.py -n 5000"
    "regex vs Go|python3 lexell/tests/regexgen.py --fast"
  )
  if [ "$win64" = 1 ]; then
    steps+=(
      "win64 lib|python3 lexell/tests/run_win.py -j $J8"
    )
  fi
fi
log=$(mktemp -d); status=0; summary=(); t0=$SECONDS
# The steps after the seed run at once: they read the compiler the seed step builds and otherwise
# share nothing (each test runs in its own directory, and listens on port 0). The seed step runs
# first and alone, since it is what builds compiler/out/lxlc for every other step.
run_step() {                                    # $1 name, $2 command, $3 index
  local t=$SECONDS rc
  bash -c "$2" > "$log/$3.out" 2>&1; rc=$?
  # the red-team runners exit 0 whatever they find: any class but OK is a failure
  if [[ $1 == redteam* ]] && grep -Eq '^[A-Z]+ +[A-Za-z0-9_]+:' "$log/$3.out"; then rc=1; fi
  echo "$rc $((SECONDS - t))" > "$log/$3.res"
}
maxjobs=${GATE_JOBS:-4}
i=0
for st in "${steps[@]}"; do
  name=${st%%|*}; cmd=${st#*|}
  echo ">> $name: $cmd"
  if [ "$name" = "seed fixed point" ]; then
    run_step "$name" "$cmd" $i
  else
    while [ "$(jobs -rp | wc -l)" -ge "$maxjobs" ]; do sleep 1; done
    run_step "$name" "$cmd" $i &
  fi
  i=$((i + 1))
done
wait
i=0
for st in "${steps[@]}"; do
  name=${st%%|*}; rc=1; t=0
  [ -f "$log/$i.res" ] && read -r rc t < "$log/$i.res"
  if [ "$rc" -ne 0 ]; then
    status=1
    if [[ $name != redteam* ]]; then tail -n 30 "$log/$i.out"; else grep -E '^[A-Z]+ +[A-Za-z0-9_]+:' "$log/$i.out" | head -20; fi
  else
    tail -n 3 "$log/$i.out"
  fi
  summary+=("$(printf '%-18s %-5s %4ds' "$name" "$([ "$rc" -eq 0 ] && echo ok || echo FAIL)" "$t")")
  i=$((i + 1))
done
echo; echo "== $tier gate"; printf '%s\n' "${summary[@]}"
echo "total $((SECONDS - t0))s: $([ $status -eq 0 ] && echo PASS || echo FAIL)"
rm -rf "$log"; exit $status
