#!/usr/bin/env bash
# usage: lexell/tools/gate.sh quick|full|full-c|live
# No tier but full-c builds a test through the C backend: a test states what it should print
# (// expect:), so it is compared with that, and gcc only builds the compiler's seed.
#
# quick: the steps the change can break (see below): the C seed's fixed point (it also builds
#        compiler/out/lxlc from the seed, the compiler every later step uses), the conformance
#        suite, the compiler tests, the Stage 1 kernel smoke and the LexNet network simulator
#        (both Linux x86_64 only), the library tests, the documentation examples
#        (tools/doc_check.py), the borrow check (no library str parameter that the programs only
#        read: tools/borrow_check.py), the run and lib tests
#        as native, native -O and epoll (LXL_URING=0) builds (the conformance and library steps
#        then run their error tests only), the native self-build, and the lexdb suite when lexdb
#        changed. The library tests of an area are linked into one binary (tools/bundle.py).
# full:  every step of quick and the lexdb suite, the red-team programs among the native
#        variants, the http server's request parsing against Go's net/http and Node's llhttp on
#        generated request streams and the regex library against Go's regexp on random patterns
#        (each oracle skipped when not installed), and the kernel's subsystems as an ordinary
#        process. Before a merge.
# full-c: full, with the C backend under test as well: the native builds compared against the C
#        ones, the red-team harnesses (rounds 1-5) and the task, net, url, http, http server
#        and regex library tests under ASan+UBSan, the helper-pool and net tests under TSan,
#        and the generators that take the C build as their reference (value records, array
#        loops, http reply framings). Much the slowest: gcc builds every program. For a change
#        to the C backend or rt.h, and now and then.
# live:  the library tests that need a database or another running service (the `*_live*`
#        tests), and the native backend on the same. These are not part of the other tiers so
#        that those stay hermetic and deterministic.
#
# The seed step runs first and alone (it builds compiler/out/lxlc, which every other step
# uses); the rest run at once, GATE_JOBS (4) at a time, each reported with its time as it
# finishes. The Windows x64 steps are added when wine and x86_64-w64-mingw32-gcc are installed:
# the conformance suite as PE32+ programs under Wine, and from full up the library suite
# (run_win.py, minutes: its known gaps include tests that wait for a run timeout). The
# checked-in rtx_win.lxl is used as it is: gen_rtx_win.py is a separate check (the CI win64
# job's). full-c's comparison with C runs with LXL_CACHE=1: the key is the C text's hash, so a
# cached binary is the binary that C would compile. LXL_NOCACHE=1 turns the cache off.
set -u
tier=${1:-}
case "$tier" in quick|full|full-c|live) ;; *) echo "usage: $0 quick|full|full-c|live" >&2; exit 2;; esac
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
  case "$tier" in
    quick) native="native variants|python3 lexell/tests/run_native.py --lib --expect --all -j $J8" ;;
    full) native="native variants|python3 lexell/tests/run_native.py --lib --redteam --expect --all -j $J8" ;;
    full-c) native="native vs C|LXL_CACHE=1 python3 lexell/tests/run_native.py --lib --redteam --all -j $J8" ;;
  esac
  lexdb_cmd="LXL_NOCACHE=1 python3 lexell/tests/lexdb.py --compiler lexell/compiler/out/lxlc -j 4"
  steps=(
    "seed fixed point|python3 lexell/tools/seed_check.py"
    "conformance|python3 lexell/tests/run.py"
    "compiler tests|python3 lexell/tests/compiler/run_tests.py"
    "lib|python3 lexell/lib/run_tests.py -j $J8"
    "doc examples|python3 lexell/tools/doc_check.py"
    "borrow check|python3 lexell/tools/borrow_check.py -j $J8"
    "$native"
    "native selfbuild|bash lexell/tools/native_selfbuild.sh"
  )
  if [ "$(uname -sm)" = "Linux x86_64" ]; then
    steps+=("kernel stage 1|python3 lexell/tests/kernel_stage1/run.py --compiler lexell/compiler/out/lxlc")
    steps+=("kernel lexnet sim|python3 lexell/kernel-poc/tests/test_lexnet_sim.py")
    steps+=("kernel rng|python3 lexell/kernel-poc/tests/test_kernel_rng.py")
  else
    echo "SKIP: Stage 1 kernel smoke requires Linux x86_64"
  fi
  if [ "$win64" = 1 ]; then
    steps+=(
      "win64 conformance|python3 lexell/tools/win64check.py -j $J8"
    )
  fi
fi
if [ "$tier" = full ] || [ "$tier" = full-c ]; then
  steps+=("lexdb|$lexdb_cmd")
  if [ "$(uname -sm)" = "Linux x86_64" ]; then
    steps+=("kernel subsystems|python3 lexell/kernel-poc/tests/test_kernel_subsystems.py")
  fi
  if [ "$tier" = full-c ]; then
    steps+=(
      "redteam round 1|python3 lexell/redteam/rt.py"
      "redteam round 2|python3 lexell/redteam/round2/rt.py"
      "redteam round 3|python3 lexell/redteam/round3/rt.py"
      "redteam round 4|python3 lexell/redteam/round4/rt.py"
      "redteam round 5|python3 lexell/redteam/round5/rt.py"
      "redteam tasks|python3 lexell/redteam/rt.py $(ls lexell/lib/tests/run/task_*.lxl lexell/lib/tests/run/net_*.lxl lexell/lib/tests/run/proc_*.lxl lexell/lib/tests/run/url_*.lxl lexell/lib/tests/run/http_*.lxl lexell/lib/tests/run/pgwire_*.lxl lexell/lib/tests/run/redis_*.lxl | grep -v -e '_live' -e 'task_postgres_' | tr '\n' ' ')"
      "redteam regex|python3 lexell/redteam/rt.py lexell/lib/tests/run/regex_*.lxl lexell/lib/tests/run/regex_re2search/main.lxl"
      "redteam tsan|LXL_SAN=thread python3 lexell/redteam/rt.py lexell/lib/tests/run/task_blocking_*.lxl lexell/lib/tests/run/net_*.lxl lexell/lib/tests/run/redis_basic.lxl"
      "native generated|python3 lexell/tests/vrgen.py -n 200"
      "native loops gen|python3 lexell/tests/loopgen.py -n 200"
      "http framing gen|python3 lexell/tests/httpgen.py -n 40"
      "http server gen|python3 lexell/tests/httpsrvgen.py -n 5000"
      "regex vs Go|python3 lexell/tests/regexgen.py --fast"
    )
  else
    steps+=(
      "http server gen|python3 lexell/tests/httpsrvgen.py -n 5000 --native-only"
      "regex vs Go|python3 lexell/tests/regexgen.py --native -n 400 --texts 8"
    )
  fi
  if [ "$win64" = 1 ]; then
    steps+=(
      "win64 lib|python3 lexell/tests/run_win.py -j $J8"
    )
  fi
fi
# quick runs what the change can break, by the files that differ from origin/main (or are
# new): the compiler, its runtime, the tools and anything not listed here run every step; a
# library, the lexdb or another program's change runs less. GATE_ALL=1 runs every step, and
# so does a tree with nothing changed.
if [ "$tier" = quick ] && [ -z "${GATE_ALL:-}" ]; then
  base=$(git merge-base HEAD origin/main 2>/dev/null || echo HEAD)
  changed=$({ git diff --name-only "$base"; git ls-files --others --exclude-standard; } 2>/dev/null | sort -u)
  compiler=; lib=; app=; lexdb=; docs=
  for f in $changed; do
    case $f in
      *.md) docs=1 ;;
      lexell/lib/*) lib=1 ;;
      lexell/cmd/lexdb*|lexell/tests/lexdb*) lexdb=1 ;;
      lexell/cmd/*|lexell/bench/*) app=1 ;;
      *) compiler=1 ;;
    esac
  done
  [ -z "$changed" ] && compiler=1
  want="seed fixed point,conformance,doc examples"
  [ -n "$compiler" ] && want+=",compiler tests,lib,borrow check,native variants,native selfbuild,kernel stage 1,kernel lexnet sim,win64 conformance"
  [ -n "$lib" ] && want+=",lib,borrow check"
  [ -n "$app$lexdb" ] && want+=",borrow check"
  [ -n "$lexdb" ] && { want+=",lexdb"; steps+=("lexdb|$lexdb_cmd"); }
  picked=(); skipped=()
  for st in "${steps[@]}"; do
    name=${st%%|*}
    if [[ ",$want," == *",$name,"* ]]; then picked+=("$st"); else skipped+=("$name"); fi
  done
  steps=("${picked[@]}")
  echo "changed since main:${compiler:+ compiler}${lib:+ lib}${lexdb:+ lexdb}${app:+ programs}${docs:+ docs}"
  if [ ${#skipped[@]} -gt 0 ]; then
    echo "not run, as nothing they test changed (GATE_ALL=1 runs them): $(IFS=,; echo "${skipped[*]}")"
  fi
fi
# The native variants step runs every conformance and library run test against its // expect:
# lines, plain with LXL_CHECK=1 among them: beside it, those two steps need only their error tests.
if [[ " ${steps[*]} " == *" native variants|"* ]]; then
  for i in "${!steps[@]}"; do
    case ${steps[$i]} in
      "conformance|"*|"lib|"*) steps[$i]="${steps[$i]%%|*} errors|${steps[$i]#*|} error/" ;;
    esac
  done
fi
log=$(mktemp -d); status=0; summary=(); t0=$SECONDS
# The steps after the seed run at once: they read the compiler the seed step builds and otherwise
# share nothing (each test runs in its own directory, and listens on port 0). The seed step runs
# first and alone, since it is what builds compiler/out/lxlc for every other step.
total=${#steps[@]}
run_step() {                                    # $1 name, $2 command, $3 index
  local t=$SECONDS rc took msg
  bash -c "$2" > "$log/$3.out" 2>&1; rc=$?
  took=$((SECONDS - t))
  # the red-team runners exit 0 whatever they find: any class but OK is a failure
  if [[ $1 == redteam* ]] && grep -Eq '^[A-Z]+ +[A-Za-z0-9_]+:' "$log/$3.out"; then rc=1; fi
  echo "$rc $took" > "$log/$3.res"
  # Reported as it finishes, a failure with its output: one write, so steps do not interleave.
  msg=$(printf '%-4s %-18s %4ds   [%d/%d done, %ds in all]' "$([ $rc -eq 0 ] && echo ok || echo FAIL)" \
    "$1" "$took" "$(ls "$log"/*.res | wc -l)" "$total" "$((SECONDS - t0))")
  if [ $rc -ne 0 ]; then
    if [[ $1 == redteam* ]]; then msg+=$'\n'$(grep -E '^[A-Z]+ +[A-Za-z0-9_]+:' "$log/$3.out" | head -20)
    else msg+=$'\n'$(tail -n 30 "$log/$3.out"); fi
    msg+=$'\n'"     (all of its output: $log/$3.out)"
  fi
  printf '%s\n' "$msg"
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
  [ "$rc" -ne 0 ] && status=1
  summary+=("$(printf '%-18s %-5s %4ds' "$name" "$([ "$rc" -eq 0 ] && echo ok || echo FAIL)" "$t")")
  i=$((i + 1))
done
echo; echo "== $tier gate"; printf '%s\n' "${summary[@]}"
echo "total $((SECONDS - t0))s: $([ $status -eq 0 ] && echo PASS || echo FAIL)"
if [ $status -eq 0 ]; then rm -rf "$log"; else echo "logs kept in $log"; fi
exit $status
