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

## One-shot optimization results

Median MB/s over seven interleaved, CPU-pinned runs on a Ryzen 7 8745HS.
All builds used native `-O`. The C column is main's Lexell wrapper around
`libzstd` 1.6.0, not a bare C API microbenchmark. Both implementations decoded
the same `libzstd` level-3 frames. Each timed loop ran 30 one-shot calls.

| Input | Level-3 encode: before → tuned / C | Decode: before → tuned / C |
|---|---:|---:|
| Compiler source | 129 → 183 / 396 | 263 → 558 / 1,769 |
| JSON rows | 469 → 947 / 2,418 | 1,196 → 1,604 / 4,429 |
| Skewed binary | 76 → 107 / 240 | 146 → 306 / 1,122 |
| Incompressible | 645 → 1,739 / 3,887 | 9,018 → 15,867 / 6,802 |
| Short-offset repeats | 1,047 → 5,264 / 6,264 | 7,973 → 13,737 / 2,481 |
| Mixed 550 kB | 137 → 194 / 423 | 289 → 600 / 1,857 |

Frame sizes did not change at levels 1 and 3. The compiler-source and JSON
level-3 frames remain 33% and 123% larger than `libzstd`'s, respectively.

## Decoder interleaving follow-up

The four Huffman streams advance together, following the organization of
upstream zstd 1.5.7's `HUF_decompress4X1_usingDTable_internal_body`. FSE
sequences still use one backward stream, so adjacent fields are extracted
in groups rather than read through separate, dependent cursor updates.
For disjoint match-copy chunks of at least 32 bytes, the final vector
ends at the logical end instead of using a scalar tail.

Seven interleaved, pinned runs used 100 one-shot decodes per sample and
identical libzstd level-3 frames. Compare columns within this run, not
absolute throughput against the earlier table.

| Input | Previous Lexell (MB/s) | Tuned Lexell (MB/s) | C wrapper (MB/s) |
|---|---:|---:|---:|
| Compiler source | 418 | 493 | 1,321 |
| JSON rows | 1,239 | 1,633 | 3,389 |
| Skewed binary | 233 | 262 | 870 |
| Incompressible | 12,237 | 12,323 | 1,533 |
| Short-offset repeats | 10,976 | 10,826 | 1,873 |
| Mixed 550 kB | 456 | 530 | 1,385 |

An isolated encoder A/B (10 alternating pairs at each of four code layouts)
kept the initial scalar word probe and used AVX2 for long match extension.
Level-3 encode improved 13% on JSON and 93% on short-offset repeats; the
other inputs were within 3%. All 25 differential output frames were identical
between the two builds.

## Encoder probe scheduling

Starting the current position's hash lookups before the independent repeat-offset
probe kept match selection and table update order unchanged. In nine pinned runs
per build at each of two code layouts (default and `LXL_PADB=32`), mixed-input
encoding improved about 2–4% at levels 1 and 3, and skewed-binary encoding
improved about 2–3%. Source and JSON results were layout-sensitive; the other
corpora were roughly flat. Speculatively hashing or loading the next position
did not show a repeatable gain and was not retained. All 25 differential output
frames from the retained reorder matched the baseline byte for byte.
