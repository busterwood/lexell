# Lexell Compiler Specification Delta for `--kernel` Mode

This document defines the exact compiler additions and `--kernel` subset restrictions against **Lexell Core Language Draft 1 (2026-11-02)** required to compile `lib/arch.lxl` and `kernel/*.lxl`.

---

## 1. Minimal Language Superset (Zero New Reserved Keywords)

### 1.1 Primitive Type `u16`
- Add `u16` (16-bit unsigned integer, `0` to `65535`) alongside `byte`, `i32`, `u32`, `int`, `u64`, `i128`, `u128` in Section 4.1.
- Copy type; checked arithmetic (`+ - * / %`), wrapping arithmetic (`+% -% *%`), bitwise (`& | ^ ~ << >>`), and checked explicit conversions `u16(x)`, `int(x)`, `u32(x)`, `u64(x)`, `byte(x)` follow Section 7.1–7.2 rules.

### 1.2 Fixed-Size Inline Arrays `[N]T` and Repeat Initializer `[expr; N]`
- **Type grammar extension:** In `type`, allow `"[" expr "]" type` where `expr` folds at compile time to a positive `int` constant `N` (`[48]byte`, `[256]KernelMsg`, `[64]Tcb`).
- **Storage & Ownership:** Stored inline by value (no heap pointer). `[N]T` is a `copy` type iff `T` is a `copy` type (in `--kernel` mode, all types are `copy` or second-class borrows).
- **Repeat literal:** `[e; N]` where `e` has a `copy` type `T` and `N` is a compile-time non-negative `int` constant constructs `[N]T` with `e` copied into each slot.
- **Slice coercion & indexing:**
  - `a[i]` indexes element `i` (bounds-checked against `0 <= i < N`, exit 3 / `kpanic`).
  - `a[lo..hi]`, `&a`, and `mut &a` coerce to `&[T]` and `mut &[T]` slices (pointer to element 0 + length `N`), satisfying all Section 4.2a and Section 10 borrow rules.

### 1.3 Hardware / ABI Record Layout: `extern value record`
- **Grammar extension:** In `typedef`, allow `[ "extern" ] "value" "record" "{" { field } "}"` (reusing existing keyword `extern`).
- **Layout semantics:**
  - Fields are emitted in exact declaration order (compiler must never reorder fields).
  - Standard System V AMD64 / C struct alignment and trailing padding apply (`typedef struct { ... }` in the C backend; natural field alignment in the native backend).
  - Enables deterministic byte-offset sharing with `boot.S`, `trap.S`, PCIe VirtIO rings, and 64-byte cache-line-padded SPSC queues.

### 1.4 Bitmask Bounds-Check Elision Optimization
- When indexing `[N]T` or a slice of statically known length `N` with an expression of the form `expr & MASK` (or `int(u) & MASK`) where `MASK` is a non-negative compile-time constant `< N`, elide the runtime bounds-check branch.

---

## 2. The `--kernel` Freestanding Subset Pass

When `--kernel` is passed to the compiler:

1. **No Heap / Boxed Types:** Reject `record` (without `value`), `closed` (without `value`), growable `[]T` (except static `const` tables of Section 5.2, which decay to `&[T]`), owned `str` (static `&str` views of string literals/constants remain valid!), `rc T`, `box I`, and `box fn(...)`.
   - *Allowed zero-allocation indirections:* `value record`, `value closed`, `[N]T`, `&T`, `mut &T`, `&[T]`, `mut &[T]`, `&str`, `&I` / `mut &I` borrowed interface fat pointers, `fn(...)`, and `&fn(...)` stack closures.
2. **No Floating-Point or SIMD in Ring 0:** Reject `float`, fractional `f` literals, and `vector[T]`.
   - Pass `-ffreestanding -fno-stack-protector -fno-pic -mno-red-zone -mgeneral-regs-only -mcmodel=kernel` to the C backend compiler (or disable XMM/YMM register classes and red-zone emission in the native x86-64 backend). Note: instruct C/native lowering to emit integer/rep-movs struct copies rather than SSE `movups`.
3. **No Mutable Globals:** Reject `var` and `once` top-level declarations (`const` values and `const` tables in `.rodata` remain allowed). All mutable per-core state lives in `CoreLocal` and is passed down from `bspMain` / `ap1Main` via `mut &`.
4. **No Unbounded Recursion (Optional Static Stack Check):** Reject recursive cycles in the static call graph (including conservative indirect `fn` signature targets) and verify maximum call-chain frame size `< 12 KiB` (leaving 4 KiB headroom on the 16 KiB per-core stack).
5. **Freestanding Panic / Trap Lowering:** Arithmetic overflow (`+ - * / %`), narrow conversion traps, `assert`, `panic`, and slice bounds checks emit a cold call to a kernel runtime hook:
   `rt_kernel_panic(msg_ptr: *const u8, msg_len: usize, where_cstr: *const c_char) -> !` (which writes directly to UART `0x3f8` and executes `cli; hlt`).

---

## 3. Library-Root `extern "intrinsic"` Table (`lib/arch.lxl`)

Following **Section 15** of Draft 1 (`intoPtr` / `fromPtr` rule), `extern "intrinsic" fn ...` declarations are accepted **only** in modules loaded from a compiler library root (`import "arch"`), and rejected everywhere else:

| Intrinsic Name | Lowering (C Backend / Native x86-64) |
|---|---|
| `lxl_inb(port: u16): byte` | `in al, dx` |
| `lxl_outb(port: u16, val: byte)` | `out dx, al` |
| `lxl_inl(port: u16): u32` | `in eax, dx` |
| `lxl_outl(port: u16, val: u32)` | `out dx, eax` |
| `lxl_rdmsr(msr: u32): u64` | `rdmsr` -> `(rdx << 32) \| rax` |
| `lxl_wrmsr(msr: u32, val: u64)` | `wrmsr` (`eax = lo`, `edx = hi`, `ecx = msr`) |
| `lxl_mmio_read8/16/32(va: u64)` | `*(volatile uintN_t *)(uintptr_t)va` |
| `lxl_mmio_write8/16/32/64(va: u64, v)` | `*(volatile uintN_t *)(uintptr_t)va = v` |
| `lxl_load_acquire_u32(s: &u32): u32` | `__atomic_load_n(s, __ATOMIC_ACQUIRE)` (plain `mov eax, [rdi]` on x86) |
| `lxl_load_acquire_u64(s: &u64): u64` | `__atomic_load_n(s, __ATOMIC_ACQUIRE)` (plain `mov rax, [rdi]` on x86) |
| `lxl_store_release_u32(s: mut &u32, v: u32)` | `__atomic_store_n(s, v, __ATOMIC_RELEASE)` (plain `mov [rdi], esi` on x86) |
| `lxl_sti_hlt()` | `sti; hlt; cli` (wakes on IRQ, runs ISR, returns with IF=0 into kernel loop!) |
| `lxl_cli_hlt(): never` | `cli; for(;;) hlt;` |
| `lxl_pause()` | `pause` (`_mm_pause` / `rep nop`) |
| `lxl_phys_slice_mut[T: copy](hhdm: u64, phys: u64, n: int): mut &[T]` | Constructs slice `{ ptr: (T*)(uintptr_t)(hhdm + phys), len: n }` |
| `lxl_syscall_entry_addr(): u64` | `(uint64_t)(uintptr_t)&syscall_entry` (symbol in `trap.S`) |
| `lxl_read_cr3(): u64` | `mov rax, cr3` |
| `lxl_write_cr3(phys: u64)` | `mov cr3, rdi` |
| `lxl_resume_tcb_idx(corePtr: u64, tcbPtr: u64): never` | Tail-calls `lxl_resume_tcb(rdi=corePtr, rsi=tcbPtr)` in `trap.S` |

> **Important Note on `lxl_sti_hlt()`:** Inside the kernel event loop, Ring 0 runs with interrupts masked (`IF = 0`) so no interrupt re-enters mid-mutation of `CoreLocal`. Only when `scheduleNext` has zero ready tasks does it call `arch.waitForInterrupt()`, which executes `sti; hlt; cli`—atomically enabling interrupts for the `hlt` sleep, handling the waking APIC/VirtIO ISR (Ring 0 case in `trap.S`), and immediately re-masking `cli` before looping back into `scheduleNext`!
