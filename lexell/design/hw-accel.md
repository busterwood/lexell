# Hardware acceleration roadmap and guardrails

Status: design record and risk ledger, 2026-12-21, branch `feat/hw-roadmap` from
main at `6faed62c` (which added bounded MONITORX/MWAITX/UMWAIT ring waits in
the kernel; M3 unifies the runtime capability bits with those guarded probes).
This is Milestone 1 of the roadmap.  It fixes the
capability contract, the `LXL_CPU` override grammar, the EVEX encoding shape,
the seven microarchitectural guardrails, and the experiment protocol that every
later milestone must follow.  No production code changes are part of M1.

The target is full use of modern x86-64 silicon (AMD Zen 4/5, Intel Ice
Lake/Sapphire Rapids and later) while keeping **x86-64-v3** (AVX2, FMA3, BMI1/2,
MOVBE, LZCNT, F16C, SSE4.1/4.2) as the portable baseline for user-space
binaries.  Ring-3 binaries must run unchanged on an OpenStack/KVM guest that
exposes only `x86-64-v3`, and `LXL_CPU=v3` must reproduce that environment on a
capable host.

## 0. Ground rules and oracle gate

- Work only in the isolated worktree `../lexell-hw` on `feat/hw-roadmap`; do
  not commit unrelated files from the primary tree and do not merge or push
  until approved.
- Each peephole, intrinsic, kernel or multi-versioned loop gets its own
  isolated commit and an A/B measurement:
  `flock ~/tpch/.bench.lock taskset -c 4-7 perf stat -x, -e instructions:u,cycles:u`
  on `-O` builds with `LXL_HASH_SEED=1`, interleaved and repeated.  Compare
  instruction counts first (steady to ~0.05%); a cycle claim is accepted only
  when the repeated min/median range agrees.  Negative or noise results are
  reverted and recorded in the negative-experiment ledger at the end of this
  file.
- All accelerated paths must be bit-identical to their `LXL_CPU=v3` fallback.
  Crypto tests, `gate.sh quick`, `tests/run/shani_blocks.lxl`, the Cells suite
  and the native self-build must pass with `LXL_CHECK=1` in both modes.
- Existing constraints that still apply: `AGENTS.md` rules (build natively,
  `-O` for any timing, `LXL_NOCACHE=1` for lexdb timings, shared bench lock for
  builds/tests and exclusive lock for timing), the repository's no-XMM/LOCK
  kernel build rule (`scripts/build_and_run_qemu.sh`), and the Cells/MPK design
  in `cells.md`.

## 1. Capability contract: `rt_hw_caps`

`native/rt.c` owns a single read-only global 64-bit mask, initialised once in
`rt_init` before any user code runs and exported to the native linker as
`uint64_t rt_hw_caps` (with the tiny accessor `uint64_t lxllib_hw_caps(void)`
for generated code and `extern "c"` callers).  Both the ordinary runtime
(`rtx.lxl`) and the Cells runtime (`rtx_cells.lxl`) define it; the C backend's
`rt.h` mirrors the initialiser.

Probing is two-level: CPUID/OS state alone is not enough.  A bit is set only
when both the CPU advertises the feature and the guest OS/hypervisor permits
and preserves it.

| bit | name | probe / condition |
|---:|---|---|
| 0 | `HW_AVX512` | `OSXSAVE` set; `XGETBV(0) & 0xE6 == 0xE6` (x87/SSE/AVX plus opmask, ZMM_Hi256, Hi16_ZMM); CPUID leaf 7 cohesive modern subset: `AVX512F`, `AVX512DQ`, `AVX512BW`, `AVX512VL`, `AVX512_VBMI`, `AVX512_VBMI2`, `AVX512_BITALG`, `AVX512_VPOPCNTDQ` |
| 1 | `HW_AVX512_HEAVY_OK` | `HW_AVX512` and not early 512-bit-frequency-penalty silicon: clear on Intel `family == 6, model == 0x55` (Skylake-X/Cascade Lake); set on AMD Zen 4/5 and Intel Ice Lake/Sapphire Rapids+ |
| 2 | `HW_SHANI` | CPUID leaf 7 EBX[29] (`SHA`) plus SSSE3/SSE4.1 |
| 3 | `HW_VAES512` | `VAES` (leaf 7 ECX[9]) and `VPCLMULQDQ` (ECX[10]) and `HW_AVX512` |
| 4 | `HW_GFNI` | CPUID leaf 7 ECX[8] |
| 5 | `HW_IFMA` | CPUID leaf 7 EBX[21] (`AVX512IFMA`) and `HW_AVX512` |
| 6 | `HW_ADX` | CPUID leaf 7 EBX[19] |
| 7 | `HW_FSRM` | CPUID leaf 7 EDX[4] |
| 8 | `HW_CLZERO` | CPUID `0x80000008` EBX[0] (AMD64 APM; verified on Zen 4) |
| 9 | `HW_RDPID` | CPUID leaf 7 ECX[22] |
| 10 | `HW_RDPRU` | CPUID `0x80000008` EBX[4] |
| 11 | `HW_MPK` | CPUID leaf 7 ECX[4] (`OSPKE`) **and** a live `SYS_pkey_alloc(0, 0)` followed by `SYS_pkey_free` probe (catches KVM masking and seccomp filters) |
| 12 | `HW_MWAITX` | AMD CPUID `0x80000001` ECX[29] **and** the timed startup self-test below |
| 13 | `HW_WAITPKG` | Intel CPUID leaf 7 ECX[5] (`WAITPKG`) **and** the timed startup self-test below |
| 14 | `HW_AESNI` | CPUID leaf 1 ECX[25] plus PCLMULQDQ/SSSE3/SSE4.1 (routing gate for legacy AES-NI helpers) |
| 15 | `HW_BASE_V3` | set after `rt_cpu_check()` confirms the mandatory x86-64-v3 baseline |
| 16..63 | reserved | must read zero; tests may use them for future features |

`HW_AVX512` is deliberately the cohesive subset, not just `AVX512F`: code
generated for the zmm paths may assume DQ/BW/VL/VBMI/VBMI2/BITALG/VPOPCNTDQ
without further checks.  Any kernel needing IFMA or GFNI checks its own bit in
addition to `HW_AVX512`.

### MWAITX / WAITPKG self-test

The existing Cells probe is kept and generalised:

- check CPUID, then run a 100-cycle C0 wait timed by `RDTSC` under a temporary
  `SIGILL` handler;
- disable the feature if `#UD` fires or if the elapsed `RDTSC` exceeds 1,500
  cycles (a hypervisor VM-exit trap makes the instruction useless);
- use `monitorx`/`mwaitx` with `eax = 0xF0` (shallow C0), `ecx = 2`,
  `ebx = slice_cycles` on AMD, and `umonitor`/`umwait` with `edi = 1` (C0.1)
  on Intel;
- callers arm the monitor, **re-read the watched word after arming** to avoid
  lost wakes, cap each slice at 5–8 µs, and fall back to the baseline `pause`
  loop when the bit is clear;
- `rt_init` must never execute zmm/EVEX or optional instructions; all probes
  live in guarded helpers using function-scoped `__attribute__((target(...)))`
  or explicit `.byte` inline assembly (Guardrail 7).

### `LXL_CPU` grammar

`LXL_CPU` is a comma/space/semicolon-separated token list, parsed once before
capability probing:

- `v3` or `x86-64-v3`: clear all optional bits 0..14 (keep `HW_BASE_V3`, since
  `rt_cpu_check` passed), the CI simulation of an OpenStack KVM v3 guest;
- `no-avx512`, `no-avx512-heavy`, `no-shani`, `no-vaes512`, `no-gfni`,
  `no-ifma`, `no-adx`, `no-fsrm`, `no-clzero`, `no-rdpid`, `no-rdpru`,
  `no-mpk`, `no-mwaitx`, `no-waitpkg`, `no-aesni`: clear the named bit after
  probing, for granular A/B toggles;
- unknown tokens are ignored (so `LXL_CPU=no-avx512,no-mwaitx` is valid);
- existing `LXL_MWAIT=0` continues to force the pause fallback, and
  `LXL_CELL_KEYS` continues to limit MPK key allocation;
- the C backend (`rt.h`) honours the same grammar.

Existing `rt_has_shani()` / `rt_has_aesni()` call sites are rerouted through
`rt_hw_caps` so `LXL_CPU=v3` disables SHA-NI and AES-NI as well as new paths.

### MPK (`PKRU`) hardening

- Key 0 stays enabled (`00`) at all times.
- Every Cell's `sigaltstack` lives on Key 0 (Linux enters signal handlers with
  `PKRU = 0x55555554`).
- Keep Key 15 unused with `AD = 1` (the Cell key pool holds at most 14 keys,
  1..14) so `PKRU != 0` and AMD Zen's `XINUSE[PKRU]` state is never cleared to
  zero across `sigreturn` `XRSTOR`.
- The live `pkey_alloc`/`pkey_free` probe allocates and immediately frees a
  key before `rt_keys_init` allocates the Cell key pool.

## 2. EVEX encoding layout (`x64.lxl`)

EVEX instructions carry a 4-byte prefix `62 P0 P1 P2` before the opcode:

```
P0: R' X' B' R 0 0 m m      extension bits inverted; bit3:2 = 00;
                            mm = 01 (0F), 10 (0F38), 11 (0F3A)
P1: W  v v v v 1 p p        W as REX.W; vvvv inverted; bit2 = 1;
                            pp = 00 none, 01 66, 10 F3, 11 F2
P2: z  L' L  b  V' a a a    z = zeroing mask; L'L: 00=128, 01=256, 10=512;
                            b = broadcast/rounding; V' = inverted bit4 of vvvv;
                            aaa = opmask k0..k7
```

Encoding rules:

- registers `zmm0..31` (and xmm/ymm via `AVX512VL`) use the inverted `R/X/B/R'`
  and `vvvv`/`V'` bits; `zmm16..31` require the `B'`/`X'` extensions and are
  preferred for scratch vectors so `xmm0..15` upper-dirty state is untouched;
- opmasks `k1..k7` appear in `P2[2:0]`; `{z}` sets `P2[7]`.  `k0` means no
  masking and cannot be used with `{z}`;
- compressed displacement `disp8*N` scales a signed 8-bit displacement by the
  tuple-type element size (e.g. 64 for a full zmm vector, 8 for qword
  scalar/dq, 4 for dword, 2 for word, 1 for byte); the encoder computes the
  scale from the instruction tuple type and emits `disp8` only when the byte
  displacement is an exact multiple and fits in signed 8 bits, otherwise
  `disp32`;
- the encoder exposes `evexRR` / `evexRM` helpers with fields
  `(pp, mm, w, l, vvvv, op, reg, rm, z, mask, bcast)`; `x64_encode_test.py`
  extends its random generator and explicit cases to compare 100% of the new
  bytes against `as`/`objdump`.

Initial EVEX instruction set required by the roadmap: `vmovdqu8` (masked tail
loads), `vmovdqu64`, `vpaddq`/`vpsubq`, `vpmullq`, `vpcmpq`/`vpcmpuq`,
`vprolq`/`vprold`, `vpternlogq`, `vpopcntq`, `vpcompressq` (register form
only), `vpmovm2q`/`vpmovq2m`, `vpermi2q`, `vpshldq`, `vpshrdq`,
`vpmadd52luq`/`vpmadd52huq`, `vaesenc`/`vaesenclast`/`vaesdec`/`vaesdeclast`,
`vpclmulqdq`, and the AVX-512 move/ALU forms needed by `fvec`/`lvec` and
`IF_FILTER`.

## 3. The six tracks

### Track A — zero-dispatch x86-64-v3 peepholes (M2)

1. **BMI2 variable shifts**: encode `SHLX`/`SHRX`/`SARX` (VEX.LZ, `0F38 F7`) in
   `x64.lxl`; use them in `x64gen.lxl` so variable shift counts can live in
   any GPR without `srcRCX` moves or flag clobbers.
2. **BMI1 `ANDN` / BMI2 `BZHI`**: wire scalar `andn dst, mask_to_invert, src`
   for `E_BIN(OP_AND)` where one operand is `E_BNOT`; match
   `x & ((1 << n) - 1)` for validated `0 <= n < 64` to `bzhi` where profitable.
3. **`MOVBE` loads**: encode `movbe reg, [mem]` and use it in `fusedLeLoad`
   when `LeMatch.be` is true (4/8-byte big-endian loads).  Do not emit `movbe`
   stores until A/B cycles beat `bswap + mov` (Guardrail 6).

Each peephole is a separate commit with isolated `lxlc` self-build,
`bench/bitpack.lxl`, `crypto_pq_test.lxl` and endian-decode A/B runs.

### Track B — runtime capability, waits and MPK (M3)

- Implement `rt_hw_caps` and the `LXL_CPU` parser in `native/rt.c`; mirror the
  capability state in `rt.h`, regenerate `rt.lxl`/`rtx.lxl`/`rtx_cells.lxl`
  with `gen_rt.py`/`gen_rtx.py` and verify the seed fixed point.
- Generalise the existing Cells and kernel `MONITORX`/`MWAITX`/`WAITPKG` paths
  to the unified bits and keep the existing re-check-after-arm and slice limits
  (the kernel intrinsics and ring wait paths landed in `6faed62c`).
- Add the live MPK key probe and Key 15 `AD=1` signal hardening; keep Key 0
  and signal stacks on Key 0.

### Track C — crypto and post-quantum (M4)

- `crypto_hash.lxl`: route bulk `SHA-256`/`SHA-1` (`>= 64 B`) through SHA-NI
  when `HW_SHANI` is set; add 4/8-way AVX-512 SHA-384/SHA-512 for multi-chunk
  LexCAS 64 KiB hashing (`vprolq` + `vpternlogq` across zmm lanes); exact
  parity with the scalar `sha512Block`.
- `crypto_sym.lxl`: add multi-block `VAES`/`VPCLMULQDQ` AES-GCM for bulk
  (`>= 256 B`) under `HW_VAES512`.
- `crypto_pq.lxl`: 4-way AVX-512 `keccakF1600` for SHAKE128/256 matrix
  sampling in ML-KEM-1024/ML-DSA-87, and evaluate vectorised NTT butterflies
  only where the oracle gate shows a win.
- `crypto_fiat.lxl` (and `crypto_ecc.lxl` Curve25519 `Fe25519`): evaluate
  `MULX` + `ADCX`/`ADOX` (`HW_ADX`) and `AVX512-IFMA`
  `vpmadd52luq`/`vpmadd52huq` on hot field multiplies; keep constant-time
  behaviour and scalar parity.
- All accelerated kernels are bit-for-bit identical to the `LXL_CPU=v3` path.

### Track D — strings and JSON masked scans (M4)

- When `HW_AVX512` is set, use 64-byte zmm scans with opmask tail loads
  (`k1 = (1ULL << rem) - 1; vmovdqu8 zmm0{k1}{z}, [ptr]`) for substring,
  delimiter and UTF-8 scans, safely covering short strings and page edges
  without page faults or scalar tail loops; fall back to the existing AVX2
  32-byte paths otherwise.
- JSON scans (`json_scan.lxl`/`json.lxl`) use the same masked tail loads for
  whitespace/structure classification while preserving the existing
  zero-DOM semantics.

### Track E — EVEX, multi-versioning and LexDB (M5)

- Add the EVEX encoder and exhaustive assembler/disassembler tests.
- Under default `-O`, vectorised float/int loops with dynamic trip count
  `n >= 32` branch once in the preheader on `HW_AVX512_HEAVY_OK` into an
  immediate 8-wide zmm body with `{k1}` masked tail, preferring `zmm16..31`
  for scratch vectors; otherwise run the existing 4-wide ymm AVX2 loop.
  Struct copies `<= 16 B` stay unchanged (STLF).  `fvec`'s small triangular
  loops keep their specialised path unless the trip-count gate and the oracle
  show an 8-wide win.
- Add `--arch=x86-64-v3` (default) and `--arch=x86-64-v4` to `main.lxl`;
  `v4` omits the v3 fallback loops and assumes the AVX-512 subset at run time.
- `LexDB` filter/bitpack: benchmark register-to-register
  `vpcompressq zmm_dst{k1}{z}, zmm_src` + unaligned `vmovdqu64 [out], zmm_dst`
  (never memory-destination `vpcompress*`), plus `vpopcntq`/`vpshld`
  against `x64gen.lxl`'s scalar branchless `selIf` (`IF_FILTER`), and keep
  only kernels whose `cycles:u` improve on real clickbench/tpch queries.
  Single-row primary-key `SELECT` instruction counts must not regress.

### Track F — bare-metal LexVM and LexKernel (M6)

1. **LexVM `lexvm.lxl`**:
   - replace the unconditional `v8[0x05c] = 1` with `tlb_control = 0` when
     re-entering an unchanged ASID on the same core, and `tlb_control = 3`
     (flush single guest ASID) only when `sysMapMem`/NPT mutations bump a
     per-slot `nptEpoch`;
   - track dirty VMCB state groups per `LexVmSlot` and populate VMCB Clean
     Bits (`offset 0x0C0`) so `VMRUN` skips reloading unchanged segment,
     `CRx`, `DRx`, `IOPM` and `NPT` fields on fast exits;
   - configure pause-filter exiting when more than one task contends, and
     expose a `tsc_scale` hook for cross-node migration invariance; document
     the `vgif` + `x2avic` interrupt-exit design.
2. **LexKernel** (`boot.lxl`, `vm.lxl`, `uaccess.lxl`, `sched.lxl`,
   `ffdc.lxl`, `fb.lxl`):
   - probe new CPUID bits in `boot.lxl`/`BootInfo` so QEMU vCPUs lacking a
     flag fall back cleanly;
   - when `invpcid` is present, replace full `writeCr3` reloads after
     single-page CoW/unmap with single-address `INVPCID` (type 0) in
     `vm.lxl`/`uaccess.lxl`; keep GPR-only kernel code;
   - extend CAT/MBA tracking to `CoreLocal.curCos`: `QOS_CRITICAL_SYS` and
     `QOS_LATENCY_SLA` use COS 0 (full L3, 100% DRAM bandwidth), and
     `QOS_BATCH_BG` is throttled to COS 1 only while an SLA task is active;
     coalesce `WRMSR(IA32_PQR_ASSOC)` strictly on cross-COS transitions;
   - on `amd_lbr_v2`, enable freeze-on-trap LBR in `boot.lxl` and capture the
     last 8–16 `(from_rip -> to_rip)` pairs into an extended FFDC ring
     (`/proc/ffdc_lbr`) on Ring-0 FRR or user faults;
   - use 1 GiB pages (`PS=1` in PDPT) for `PhysMapper` direct RAM mapping when
     `pdpe1gb` is present, and set PAT write-combining for framebuffer pages
     in the actual mapping path (`desktop_mod.lxl`/`vm.lxl`; `fb.lxl` is the
     console renderer).

## 4. Microarchitectural guardrails (mandatory)

1. **Never emit memory-destination `VPCOMPRESS*`.**  On Zen 4 it decodes to
   slow microcode.  Always use register-to-register
   `vpcompressq zmm1{k1}{z}, zmm0` followed by an unaligned vector store
   `vmovdqu64 [mem], zmm1`, and pad output buffers by one vector width.
2. **Never use `CLZERO` or non-temporal stores (`VMOVNTDQ`) on hot/small
   buffers (`< 512 KiB`).**  Keep `pmm.allocZeroed()` 4 KiB frames and active
   `ArenaBuf`s cache-warm; reserve `clzero`/`vmovntdq` for cold background
   zeroing or streaming writes of at least 512 KiB.
3. **Trip-count gate (`n >= 32`) and STLF discipline on 512-bit zmm.**
   Never use 64-byte or 32-byte loads/stores for small struct copies
   (`Decimal` is 32 B written with 8/16 B stores); keep copies in `<= 16 B`
   chunks.  Enter 8-wide zmm bodies only for `n >= 32` elements.  Prefer
   `zmm16..zmm31` for temporary vectors so `xmm0..15` remain clean for
   `libc`/`libm` calls without `vzeroupper`, and never execute zmm
   instructions during `rt_init` (keeps `XSAVE` `XINUSE[AVX512] == 0`).
4. **`MWAITX` C0-only (`eax = 0xF0`) and VM-exit latency cutoff.**  Never pass
   `eax = 0` (C1) to `MWAITX`; always re-read the monitored word after
   `MONITORX`/`UMONITOR`; cap each slice at 5–8 µs; disable the feature at
   boot if the 100-cycle probe takes more than 1,500 `RDTSC` cycles.
5. **Coalesce `WRMSR(IA32_PQR_ASSOC)`.**
   `WRMSR` costs ~60–150 cycles.  Never issue it on syscalls or same-COS
   task switches (`if newCos != core.curCos`), and never throttle COS 1
   when zero `QOS_LATENCY_SLA` tasks exist.
6. **`MOVBE` loads first; measure before emitting `MOVBE` stores.**
   `movbe reg, [mem]` is a win on Intel and AMD; `movbe [mem], reg` costs
   extra uops on several Zen chips, so only emit stores if A/B `cycles:u`
   beats `bswap + mov`.  Keep `x64gen.lxl`'s inline `mov`/xmm unrolled
   copies for fixed sizes `<= 64 B` rather than `FSRM` `rep movsb`.
7. **`gen_rtx.py` baseline safety.**  Optional EVEX/SHA-NI/MWAITX/PKRU
   helpers in `native/rt.c` use function-scoped `__attribute__((target(...)))`
   or explicit `.byte` inline assembly so gcc never leaks optional
   extensions into the unconditionally executed `rt_init` prologue.

## 5. Risk ledger

| risk | impact | mitigation / evidence |
|---|---|---|
| 512-bit frequency drop on Skylake-X/Cascade Lake | cycles regression on short loops | `HW_AVX512_HEAVY_OK` clear on family 6 model 0x55; trip gate `n >= 32`; A/B interleaved cycles with repeatability check |
| zmm upper-state dirtying `libc`/`libm` | `vzeroupper` or transition penalties | prefer `zmm16..31`; no zmm in `rt_init`; check disassembly and `XINUSE` expectations |
| STLF stalls from wide copies | ~15-cycle stalls in Decimal/struct code | keep struct copies `<= 16 B`; only loop bodies use 64 B moves with `n >= 32` |
| hypervisor traps `MONITORX`/`MWAITX`/`UMWAIT` | multi-thousand-cycle VM exits in spin loops | CPUID + timed 100-cycle probe with 1,500-cycle cutoff and `#UD` recovery; `LXL_CPU=v3`/`no-mwaitx` override |
| MPK signal-entry PKRU reset / Zen `XINUSE[PKRU]` | stale key state or missed protection | Key 0 always on; signal stacks on Key 0; unused high key `AD=1`; live `pkey_alloc` probe |
| `LXL_CPU=v3` misses a helper (e.g. SHA-NI/AES-NI) | AC2 test divergence on v3 VMs | route all `rt_has_*` and new paths through `rt_hw_caps`; mirror C backend `rt.h` |
| EVEX encoding mistakes (`disp8*N`, `z`/mask, zmm16+) | wrong code or `#UD` | exhaustive `x64_encode_test.py` against GNU `as`/`objdump`; explicit 0..31 registers, masks, compressed displacements |
| multi-versioning code bloat/trip overhead | slowdowns on short slices | preheader branch only for dynamic `n >= 32`; default `-O` keeps v3 fallback; `--arch=v4` explicit |
| memory-destination `vpcompress*` / `clzero` / non-temporal misuse | silent Zen microcode/cache slowdown | Guardrails 1 and 2; code-review check in diffs and test disassembly |
| C backend drift (`rt.h` vs `native/rt.c`) | `--c` tests fail or miss acceleration | update both, run `gen_rt.py`/`gen_rtx.py` checks and `gate.sh quick` |
| kernel new instruction violates no-XMM/no-LOCK rule | kernel build rejects or guest breaks | GPR-only kernel code; add intrinsics in `x64gen.lxl`, `bare.lxl`, `arch.lxl`; build/verify via `build_and_run_qemu.sh` and KVM tests |
| Limine-owned HHDM page tables | 1 GiB direct map corrupts boot mappings | restrict to validated/kernel-owned tables; probe `pdpe1gb`; QEMU/KVM boot test with fallback to existing 2 MiB mappings |
| `vmcb_clean` stale state | guest corruption/data loss | conservative dirty-group tracking, invalidate all groups on unknown writes; keep flushbyasid fallback path verified |
| guest lacks optional CPUID flags in QEMU/KVM | Ring-0 boot failure | probe every bit in `boot.lxl` before use; fallback paths; run KVM e2e with host/default and reduced-feature CPU models |
| AC2 user-mode `qemu-x86_64` absent | acid-test gap | run under `LXL_CPU=v3` plus `qemu-system-x86_64`/KVM reduced CPU if available; note environment limitation in report |
| benchmark data/environment variance | false A/B claims | pin to CPUs 4–7 under exclusive bench lock, `LXL_HASH_SEED=1`, interleaved repeated runs, report instructions and min/median cycles |

## 6. Negative-experiment ledger

(Every reverted micro-optimization is recorded here with the exact workload,
build, command, instruction/cycle delta and the reason it was reverted.)

### M2: BZHI for `(x & ((1 << n) - 1))` — reverted

- Workloads: the four M2 oracle runs — compiler self-build
  (`lxlc main.lxl --native -O`), `lexell/bench/bitpack.lxl`,
  `lexell/lib/tests/run/crypto_pq_test.lxl` and the endian-decode
  microbenchmark — plus the synthetic direct-pattern loop
  `/tmp/bzhi_test4.lxl` (10^6 iterations of
  `x = x *% 6364136223846793005 +% 1; s += x & ((1 << (i & 15)) - 1)`).
- Build: the prototype appended to `x64gen.lxl` a `binAluTo` match for a
  64-bit `E_BIN(OP_AND)` whose mask is `(1 << n) - 1` (unchecked `E_BIN`
  shift/sub or the inlined `rt_shl_int`/`rt_shl_u64` +
  `rt_sub_int`/`rt_sub_u64`/`rt_wsub_*` calls), accepted only when `n` is
  a direct `e & C` with `0 <= C <= 62` and simple `e`, so the original
  shift/overflow traps could be dropped; all other shapes were left alone.
  Base compiler `/tmp/lexell-hw-base-lxlc`, prototype `/tmp/hwbase/lxlc-bzhi`;
  binaries `/tmp/bzhi4_base`, `/tmp/bzhi4_new` (`-O`, `LXL_HASH_SEED=1`).
- Command: `flock ~/tpch/.bench.lock taskset -c 4-7 perf stat -x, -e
  instructions:u,cycles:u <binary>`, 7 interleaved reps (AB/BA).
- Delta: synthetic `bzhi_test4` instructions 16,011,473 -> 11,011,473
  (-31.228%; -5,000,000 exactly), cycles 4,435,042 -> 4,464,247 min
  (+0.659%) and 4,548,179 -> 4,475,983 median (-1.587%, noise spread) —
  the loop is latency-bound on the `imul` chain, so the removed shift/sub
  instructions did not move cycles. On the oracle: `bitpack`,
  `crypto_pq_test` and the endian microbenchmark generated byte-identical
  binaries (no match; `bitpack` computes `let mask = (1 << bits) - 1` once
  per call and reuses the local); the self-build disassembly had no BZHI
  sites and instructions were 14,765,004,494 -> 14,765,255,535
  (+0.0017%) for the extra matcher checks while compiling.
- Reason reverted: no oracle improvement and a small self-build
  instruction regression (and no cycle win on the only site that fired).
  Matching hoisted mask locals safely would need range facts from
  `loops.lxl` (to prove `0 <= n <= 62` and keep the original
  shift/overflow traps) before this is worth revisiting.

### M4: ADX/IFMA field multiplies and 512 B `find_set` — evaluated / threshold

- **ADX (MULX/ADCX/ADOX) and AVX512-IFMA on `crypto_fiat.lxl` / `crypto_ecc.lxl`:**
  evaluated on the hot field workload (`X25519` x8 + 20,000 `p256Mul`).  Native
  disassembly contains 87 `mul`, 172 `adc`, 29 `imul` and zero `mulx`/`adcx`/
  `adox`/`vpmadd52*`; `x64gen.lxl` has no ADX emission and fiat/ECC field work is
  serial 64-bit Montgomery arithmetic.  A runtime helper per field multiply would
  add call/boxing overhead and risk constant-time/inlining regressions, while IFMA
  would require changing the limb representation and a batched workload.  Deferred
  to backend codegen work (Track A/E), no production change.
- **AVX-512 `find_set` below 1024 B:** measured 512 B break-even: 1.046x cycles
  (regression) versus ~0.88x at >=1024 B, so the 64-byte nibble-LUT path is gated
  at 1024 B and smaller sets stay on the AVX2 path.  Kept kernel wins on 64 KiB
  and multi-block scans (see §7).

### M6: 1 GiB direct map, MBA and LBR stack MSRs — deferred

- **1 GiB direct-map pages:** deferred because Limine owns/shares the HHDM page
  tables (`kernelCr3` and upper-half entries reused by `newUserPml4`); changing
  PDPT PS=1 entries in place would require validating holes/MMIO attributes and
  cross-core TLB shootdowns and risks boot corruption.  Requires a future
  kernel-owned direct-map hierarchy built from PMM frames for usable ranges.
- **AMD PQoS MBA:** host reports `mba`, but the base/throttle MSR packing was not
  verified from local sources; left at firmware default (100% DRAM), no risky
  WRMSR added.
- **AMD LBR v2 stack capture/freeze:** CPUID probing and `DBG_EXTN_CFG.LBRV2EN`
  enable are implemented safely, but FROM/TO stack MSRs and freeze-on-trap
  control bits are absent from local verified headers, so `/proc/ffdc_lbr` is a
  non-faulting scaffold (`pairs=0`) rather than hardware capture.

## 7. Milestone implementation log


### M3 — runtime capability contract, waits and MPK (2026-12-21)

- Added `uint64_t rt_hw_caps` and `uint64_t lxllib_hw_caps(void)` to the
  ordinary and Cells native runtimes (`native/rt.c`), the hosted C runtime
  (`rt.h`) and the Windows native runtime (`native/rt_win.c`).  The accessor is
  declared in `native/lxlrt.h` (the native header parser accepts functions, not
  global variables; `rt_hw_caps` is still a non-static exported symbol in every
  runtime) and every runtime is regenerated into `rt.lxl`, `rtx.lxl`,
  `rtx_cells.lxl` and `rtx_win.lxl`.
- `rt_hw_init()` runs once from `rt_init` after `rt_cpu_check()` and before
  `rt_keys_init()`/`rt_cell_enter()`: CPUID/OS probing (XGETBV only behind
  OSXSAVE+AVX), live `pkey_alloc`/`pkey_free` for `HW_MPK`, independent timed
  self-tests for `HW_MWAITX` and `HW_WAITPKG` (100-cycle C0 wait, temporary
  SIGILL recovery, 1,500-cycle cutoff), the full `LXL_CPU` grammar and
  `LXL_MWAIT=0`.  Features disabled by an override skip their live probe.
  `rt_mwait_init()` now derives the Cells wait kind from the caps bits and only
  calibrates the TSC.
- Corrected the design-table CPUID leaf for `HW_CLZERO` to AMD64 APM
  `0x80000008 EBX[0]` after checking Zen 4 (`0x80000001 EBX[0]` is clear on the
  host while Linux exposes `clzero`).  `LXL_CPU=v3` clears optional bits 0..14
  and keeps `HW_BASE_V3`; `HW_AESNI` includes PCLMULQDQ because the legacy
  AES-GCM helpers use it.
- `rt_has_shani()`/`rt_has_aesni()` read the mask directly (no lazy CPUID cache),
  so `LXL_CPU=v3`, `no-shani` and `no-aesni` route SHA-NI/AES-NI to the scalar
  fallback.  MPK hardening reserves Key 15 (`RT_CM_KEYS_MAX=14`, never allocated,
  `AD=1` in every PKRU value) and uses the live MPK bit so `no-mpk`/`v3`/seccomp
  disable key allocation safely.
- Verification: `reseed.sh` fixed point and `seed_check.py` pass; conformance
  986/986 both default and `LXL_CPU=v3`; compiler/cells tests (including
  `spin_multiwait`, `stress_mpk_write`, `cell_isolation`, `fault_sibling_mpk`)
  pass under default, `v3`, `no-mpk`, `no-mwaitx` and `LXL_MWAIT=0`; crypto lib
  tests 10/10 default and `v3`; host mask `0xdeff` before the CLZERO correction
  (`0xdfff` after) and `0x8000` under `LXL_CPU=v3`, identical native/`--c`.
- Startup A/B (trivial `-O` program, 7 interleaved pinned runs under the bench
  lock): baseline 8,886 instructions; new default 13,138 (+47.9%); new
  `LXL_CPU=v3` 11,056 (+24.4%).  Minimal-environment control: 1,920 -> 2,368
  (+448; `v3` 2,188, +268).  The full-environment delta is the one-time scan of
  the 211-entry environment for `LXL_CPU`/`LXL_MWAIT` (the native `getenv` is a
  linear scan); steady-state and kernel/probe work is unaffected.  The probe
  itself costs ~180 instructions.

### M4 — crypto, PQC and masked string/JSON kernels (2026-12-21, commits `5753f53a`, `1837124b`)

- **SHA-256/SHA-1:** existing SHA-NI block helpers now route through `rt_hw_caps`;
  64 KiB hashing is -92.8% instructions versus scalar (`v3`/`no-avx512`) with
  bit-identical digests.  `crypto_hash.lxl` adds `sha384Chunks`/`sha512Chunks`
  backed by the 8-way AVX-512 `lxllib_sha512_chunks8` runtime helper (zmm lanes,
  `vprolq`/`vpternlogq`, lane padding identical to `sha512Block`) and LexCAS
  `packBinaryWithAlg` batches full 64 KiB SHA-384 chunks.
- **AES-GCM:** existing `lxllib_aes_gcm_*` internals gain a VAES/VPCLMULQDQ bulk
  path (`HW_VAES512`, >=256 B): 16-block zmm CTR and multi-block GHASH
  aggregation, keeping AES-NI for small inputs and software for non-AESNI.
  Bench default vs `no-vaes512`: 11.57M vs 26.64M instructions (-56.6%); vs
  software `v3`: -99.7%; seal/open parity and tamper tests included.
- **PQC:** `lxllib_keccak_f1600_x4` (4 independent states in ymm lanes under
  AVX512F/VL) batches ML-KEM-1024 matrix A and ML-DSA-87 `dsaComputeMatrixA`
  SHAKE128 sampling with scalar fallback; `lxllib_mlkem_ntt_avx512` supplies a
  16-wide zmm NTT (scalar steps 4/2) with an isolated A/B of -8.84% instructions
  and -7.0% median cycles.  ML-KEM/ML-DSA tests and ACVP KATs pass on native,
  `--c` and `LXL_CPU=v3`.
- **Strings/JSON:** runtime `rt_find1`/`rt_find_set`/`rt_find_str`/`rt_find_pair`
  gain 64-byte AVX-512 masked-tail scans (`vmovdqu8 zmm{k}{z}`), and
  `json_scan.lxl` uses gated zmm helper paths for whitespace, plain-ASCII string,
  string and container scans.  Benchmarks show -41% to -81% instructions on
  long scans with identical hashes across default/`v3`/`no-avx512`, native/`--c`;
  guard-page tests confirm no over-read.  GCC 16's IPA-CP miscompile in the C
  backend (`MAX_EXPR` jump function narrowing `from`) was worked around with a
  branchless normalization in the find helpers.  `strings.lxl`'s 32-byte VB
  helpers and JSON UTF-8/unescape remain AVX2/scalar by design.
- **Verification:** full conformance 986/986 under default, `v3`, `no-avx512`;
  compiler tests 136 + unit/cells pass; full library suite 537 passed, 0 failed;
  crypto/string/JSON matrices pass default, `v3`, `no-vaes512`, `no-avx512`,
  `no-shani`, `no-aesni`; reseed fixed point and `seed_check.py` pass; win64
  scans compile/run under Wine.

### M5 — EVEX, multi-versioning and LexDB (2026-12-21, commits `15bb488d`, `047b2b37`, `58167035`)

- **EVEX encoder:** `x64.lxl` gains `evexHead/evexRR/evexRM` (all 0..31 zmm
  registers, masks k0..k7, `{z}`, broadcast, 128/256/512 lengths, compressed
  `disp8*N` tuple scales 1..64 with disp32/RIP/absolute/SIB fallbacks) and the
  required move/integer/compare/rotate/ternary/popcnt/compress/mask-move/permute/
  shift/IFMA/VAES/VPCLMUL instruction wrappers, plus 512-bit f64 arithmetic and
  compare/mask wrappers needed by vector loops.  `x64_encode_test.py` random and
  explicit cases cover zmm16..31, masks, zeroing, broadcast, k-destination
  compares, register-only `vpcompressq`, and disp8*N boundaries; 33,075/110,261
  instruction batches match GNU as/objdump byte for byte.
- **Multi-versioning and `--arch`:** `-O` f64 element-wise loops with dynamic
  span >=32 branch once in the preheader on `(rt_hw_caps & HW_AVX512_HEAVY_OK)`
  (inline RIP load, no call) into an 8-wide zmm body with `{k1}` masked tail
  (`vmovdqu8 zmm{k}{z}` load/store, k1 via bzhi/kmovq), otherwise the existing
  4-wide ymm AVX2 loop plus scalar tail.  zmm16..23 hold vector locals and
  zmm24..31 are scratch; no zmm0..15, no EVEX in `rt_init`, no memory-destination
  `vpcompress*`.  `--arch=x86-64-v3` is the default; `--arch=x86-64-v4` omits
  the ymm fallback (native and C `-march=x86-64-v4`).  Results are bit-identical
  across default/`v3`/`no-avx512`/`v4` for trip counts around 31..33 and tails.
  Matmul A/B: instructions -42.1% but cycles +7.8%/+8.7% on this Zen 4 host
  (double-pumped 512-bit ALU/store throughput plus per-invocation gate; the
  required default zmm path is kept and the cycle regression is recorded rather
  than claimed as a win; compute-heavy synthetic loop cycles -2.5% min).
- **LexDB filter/bitpack:** an AVX-512 `IF_FILTER` select path uses
  register-to-register `vpcompressq zmm_dst{k1}{z}, zmm_src` followed by
  unaligned `vmovdqu64` stores for i64 index/value and 3-test conjunction
  filters, with scalar `selIf` fallback and exact output order/semantics.
  `bench/bitpack.lxl`: -21.2% instructions and -30.0% median/min cycles;
  focused filter loops -77%..-80% instructions, -66%..-68% min cycles.  Single-row
  primary-key SELECT binaries and the `lexdb` server binary are byte-identical
  to HEAD, so real clickbench/tpch server queries neither regress nor change;
  i32/pointer filters stay scalar.
- **Deferred/negative:** int32/int64 checked arithmetic loops are not vectorized
  (trap-point parity would need lane-wise overflow checks); `fvec` keeps its
  specialized small triangular AVX2 path (no demonstrated 8-wide win);
  `bench/strings.lxl`/json_bench were neutral/noise in M4 A/B (masked scans win
  on long kernel workloads, not those parsers).

### M6 — LexVM and LexKernel (2026-12-21, commits `4f04a91a`, `23429e99`, `84f450ec`)

- **LexVM:** `BootInfo.cpuid8000000aEdx` and `CoreLocal.svmFeatures` gate
  `vmcb_clean`, `flushbyasid`, `pausefilter`, `tsc_rate_msr`, `vgif`, `x2avic`.
  `LexVmSlot` tracks `nptEpoch`/last-run state: TLB_CONTROL is 0 only for
  same-slot/same-core re-entry with unchanged NPT epoch, else 3 with
  `flushbyasid` (1 fallback); `sysMapMem` bumps the epoch and invalidates state.
  VMCB clean bits (offset 0x0c0) are computed conservatively by comparing old vs
  new IOPM/NP/CRx/DRx/SEG groups before overwrite (ASID/TLB/intercepts remain
  clear; GPR/RIP/RSP/RFLAGS always written); clean state resets on create/free/
  mutation/invalid exit. Pause filter (thresh 400/count 3000, INTERCEPT_PAUSE
  word3 bit23) enables only with `pausefilter` and contention; `lexvmm.c`
  advances RIP on `SVM_EXIT_PAUSE` (0x077). `setVmTscOffset` writes VMCB
  TSC_OFFSET (migration offset hook; MSR_AMD64_TSC_RATIO scale documented).
  `vgif`/`x2avic` interrupt-exit design is documented in `lexvm.lxl` comments.
- **LexKernel probes and INVPCID:** BootInfo now carries CPUID leaf7 EBX,
  `0x80000001` EDX, `0x8000000a` EDX and `0x80000022` EAX/EBX; CoreLocal carries
  `hasInvpcid`, `hasPdpe1gb`, `hasLbrV2`, LBR stack size/freeze/enabled flags and
  renamed `curCos` at the same offset. A GPR-only `lxl_invpcid` intrinsic is
  implemented in the encoder, native kernel stub, freestanding C preamble and
  deterministic bans; `arch.invpcidAddr/AddrPcid/Ctx/All` build the 16-byte
  descriptor. `PhysMapper` carries `hasInvpcid`; single-page CoW/unmap
  invalidation in `uaccess` (both copy paths), `sched` (5 CoW/blk-batch sites),
  `lexvm.sysMapMem` and `vm.invalidateCurrentPage` uses INVPCID type 0 with the
  current CR3 PCID when possible and falls back to full CR3 reload; address-space
  switches, shootsowns and multi-page/global MMIO syncs keep full reloads.
- **CAT/MBA QoS:** `CoreLocal.curCos` plus `tcb.catTargetCos/setCatCos/
  applyCatCos/applyGuestCatCos` coalesce `WRMSR(IA32_PQR_ASSOC)` strictly on
  cross-COS transitions. CRITICAL/SLA/INTERACTIVE use COS0 (full L3); BATCH and
  LexVM guests use COS1 (half L3) only while tier-0/SLA work is ready/active,
  else COS0. CAT switching is disabled unless at least two COS and >=2 CBM bits
  were programmed; the raw WRMSR bypass in `lexvm.lxl` was removed. AMD PQoS MBA
  left at firmware default 100% (MSR semantics not locally verified; documented).
- **LBR v2/FFDC, PAT WC, 1 GiB:** AMD LBR v2 is probed from CPUID `0x80000022`
  (max-leaf checked), `MSR_AMD_DBG_EXTN_CFG` bit6 LBRV2EN is read-modify-written
  only when supported, and an 8-entry `FfdcLbrRing` (up to 8 pairs) is wired
  into CoreColdState, Ring-0 FRR/user-fault capture hooks and `/proc/ffdc_lbr`
  as a safe scaffold (zero pairs until FROM/TO MSR addresses are verified; no
  unverified MSR reads/writes). PAT verification: boot programs IA32_PAT with
  PA1=WC and `desktop_mod` framebuffer mmap -> `mapDeviceBarToUserProt` selects
  PTE_WC=PWT (PAT index 1) for 4 KiB/2 MiB; Gate 26 confirms `pat=0x00070106...`
  and `/dev/fb0` WC mmap. 1 GiB direct-map pages are deferred: HHDM tables are
  Limine-owned/shared by `newUserPml4`/`ensureKernelHhdmRoots`; mutating them is
  unsafe (risk ledger) and a future kernel-owned direct-map hierarchy with PMM
  frames is required.
- **Verification:** verify_abi PASS (535 static asserts; BootInfo 496, CoreLocal
  19872, CoreColdState 28744); kernel link-only full/`--emit-c`/server PASS with
  0 XMM/YMM/ZMM, 0 LOCK, 0 XCHG and server symbol exclusion; kernel stage1 PASS;
  host subsystem smoke PASS; Gate 15/46/26 PASS under KVM (nested SVM
  `vmexits=120`, lexlink 100, `/proc/ffdc_lbr`, PAT/WC framebuffer); M6B1 full
  conformance 988/988, compiler 136 + layout/CLI/opt_size/cells, lib 537/537;
  x64_encode_test 33,198 instructions identical (seeds 1/2); reseed fixed point.
  Final quick gate results are reported with the hand-off.

### Gate follow-up fixes (2026-12-21, commits `ac42d29c`, `02936505`)

- **`-O0` C builds:** `lxa_*` lib tests build the C side with gcc `-O0`; gcc
  rejects a non-constant immediate passed through
  `rt_ghash_vpclmul(..., imm)` to `__builtin_ia32_vpclmulqdq_v8di`.  Split into
  `rt_ghash_vpclmul00`/`rt_ghash_vpclmul11` with literal immediates (ordinary
  and native runtimes), regenerated `rt.lxl`/`rtx.lxl`/`rtx_cells.lxl` and the
  seed.  All 57 `lxa_*` C builds now pass at `-O0`.
- **Runtime size budget:** the M3 capability/probe code inlined into every
  program's `rt_init` pushed the hello runtime part to 26,728 bytes (limit
  24,576).  The cold capability/probe helpers now use `optimize("Os")` and
  `rt_hw_init` stays out of `rt_init`; hello is 22,792 bytes and all four
  reachable-runtime parts pass.  `LXL_CPU`/`LXL_MWAIT` behavior and masks are
  unchanged.
- **Final quick gate:** `lexell/tools/gate.sh quick` passes all steps: seed
  fixed point, conformance 988/988, compiler tests (136 + layout/CLI/opt_size/
  cells), lib 537/537, doc examples 79/79, borrow check, all three native
  lib+run modes 979/979 with `runtime parts: ok`, native self-build fixed
  point, kernel stage 1 smoke, win64 conformance 523/523.

