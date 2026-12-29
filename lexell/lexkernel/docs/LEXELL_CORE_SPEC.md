# Lexell Core Language Reference Notes (Draft 1, 2026-11-02)

This kernel codebase adheres strictly to the **Lexell Core Language Draft 1 (2026-11-02)** grammar and ownership rules (`design/generic-core-rethink.md`), plus the minimal freestanding extensions in `COMPILER_KERNEL_SPEC.md`.

Key Draft 1 invariants respected across `lib/*.lxl` and `kernel/*.lxl`:
- **26 Reserved Keywords:** `as break closed const continue else extern false fn for if import in interface let match mut never once pub record return true try type value var while` (no new reserved keywords added).
- **Statement Terminators:** Newlines end statements after identifiers, literals, `)`, `]`, `}`, or `return break continue never`; `;` separates single-line items.
- **Explicit Mutable Borrows:** Passing a mutable borrow requires `mut &x` at the call site and `param: mut &T` in the signature. By-value parameters mutated locally declare `var param: T`.
- **Rule 10.3 Call Overlap Compliance:** Two overlapping borrows of the same root (`core` and `&core.tcbs[i]`) are never passed simultaneously to a single call; functions like `arch.resumeTcb(core, slotIdx)` take `core: mut &CoreLocal` and an index `slotIdx: int`.
- **Qualified Closed Variants:** All variants of user `value closed` types are always written qualified (`TaskState.Ready`, `SyscallCont.None`, `IoWaiter.Empty`), while prelude `Some`, `None`, `Ok`, `Err` may be written bare.
- **Checked vs. Wrapping Arithmetic:** Standard `+ - * / %` trap on overflow; monotonic lock-free ring indices (`head`, `tail`, `availIdx`, `lastUsedIdx`, `ticks`) explicitly use wrapping `+%` and `-%`.
- **No Variable Shadowing Within Functions:** Local variable names never shadow parameters or outer locals in the same function.
