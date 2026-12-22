# Native Zstandard differential benchmark

From the repository root, with `lexell/compiler/out/lxlc` built:

```sh
python3 lexell/bench/zstd/run_diff.py --verify-only
flock ~/tpch/.bench.lock taskset -c 4 env LXL_HASH_SEED=1 \
  python3 lexell/bench/zstd/run_diff.py --repeat 5
```

The harness requires host `libzstd` as a reference, not as a dependency of
`lib/zstd.lxl`. It checks both directions on six generated or in-tree corpora
and checks a formatted dictionary trained by `libzstd`. The timed loops
measure native Lexell encode, decode of a libzstd level-3 frame, and XXH64;
libzstd is not timed. Throughput is in decimal MB/s.

For A/B runs, compile `diff_bench.lxl` with `--native -O` against each
version of the library, then pass `--exe /path/to/baseline --exe /path/to/tuned`.
The runner alternates the executables and verifies each result against the
same fixtures. Compare medians across runs.
