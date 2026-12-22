# Exchange Arena: ownership, sharing and freeing

Status: proposal, 2026-12-22. Nothing here is built. It revises section 9.5 of
[cells.md](cells.md) for one new need: several Cells reading one buffer.

## 1. Where we are

The Arena was designed for handoff. A Cell fills a buffer and sends it; the
send moves the handle; whoever holds it frees it by dropping it. One holder at
any moment, so there is nothing to count.

LexDB's parallel aggregation (242c5b04, b2d872f2) wanted several Cells to read
one buffer, and added `ArenaBuf.share(): ArenaRef`. An `ArenaRef` is a copy of
the handle number. Nothing counts it or ties it to the buffer, and to make it
work the runtime stopped checking that the viewing Cell owns the slot. From
safe code, with no `ffi`:

| Program | Result |
|---|---|
| a view through a ref, held after a 16 MiB buffer is dropped | segfault |
| the same with a 4 KiB buffer, then another allocation | reads the new buffer's bytes |
| the owner writes while a ref's view is live | the view changes |
| control: the first case through the owner's own view | refused by the compiler |

`ArenaRef` goes, whatever else is decided.

## 2. The rules proposed

A buffer is in one of two states, and they are two types.

| | `ArenaBuf` (writable) | `FrozenBuf` (frozen) |
|---|---|---|
| holders | exactly one | one or more |
| may write | the holder | nobody, ever |
| a send moves | the buffer | one hold on the buffer |
| a drop | frees it | releases one hold; the last frees it |
| owner | the holder | none |

```lxl-frag
var b = cell.arenaBuf(n).unwrap()   // one holder, writable
fill(mut &b)
let f = b.freeze()                  // consumes b: one hold, read-only
tx.send(f.share())                  // a second hold, moved to another Cell
let v = f.bytes()                   // a view borrows the handle
                                    // f drops here; the memory stays while the other Cell holds it
```

**Who owns a frozen buffer?** Nobody. The Cell that made it holds one handle
like any other and is not special: it may drop it at once, end, or fault, and
the readers go on.

**When is it freed?** When the last hold goes, by whichever Cell drops it.

**Does a send still move ownership?** It moves a handle. What dropping that
handle does depends on its type.

**Why not count every arena?** A writable buffer's count is always one, and the
type system already knows it. A single counted type would turn "may I write?"
into a check at run time, where it is now a compile error. This is the split
between a `str` and a `task.Shared`, or Rust's `Vec` and `Arc`.

Because views borrow a handle, the compiler's existing borrow rules stop a
handle being dropped or sent while a view of it is live. That closes all the
failures in section 1. Buffers hold no handles, so there are no cycles and
counting frees everything.

## 3. Runtime

- A slot keeps a hold count per Cell (32) and one for holds in transit. The
  buffer is freed when all are zero.
- `share` adds to the caller's count. A send moves one from the Cell to
  transit, a receive from transit to the receiver. A discarded message releases
  its transit hold.
- A faulted Cell runs no drops, so reclamation clears its column. This is why
  the counts are per Cell and not one total.
- Views require the caller to hold the buffer: the check 242c5b04 removed comes
  back.
- `freeze` calls `mprotect(PROT_READ)`. Release makes the mapping writable
  again before it enters the reuse cache, or unmaps it.

## 4. What the hardware protection covers

Tried with `mprotect` on an `ArenaBuf`:

| After protecting | Result |
|---|---|
| a worker Cell reads | works |
| a worker Cell writes | that Cell faults (`MemoryViolation`); main goes on |
| Cell 0 writes | the process segfaults |
| code lifts the protection, then writes | succeeds |

So it catches `ffi`, runtime and compiler bugs, not hostile code. Two points
are reasoned and not tested: a direct or io_uring read already under way is
not stopped by it (the types must cover that: the read holds a mutable view, so
`freeze` cannot run), and its cost per freeze is unmeasured.

Protection is per page. Each buffer has its own mapping today; if small buffers
are later carved from shared slabs (cells.md 9.5), frozen ones must still be
page aligned.

## 5. What changes

- **Library and compiler:** `FrozenBuf` with `freeze`, `share`, `bytes`,
  `ints`, `i128s`, `str`; a new arena handle type wherever `ArenaBuf` is
  classified. It crosses like `ArenaBuf`: as a channel payload, not inside a
  deep-copy message, not as a spawn argument or join result. `ArenaRef` and
  `ArenaBuf.share` are removed.
- **LexDB, the scanned data:** each worker reads only its own range, so no
  sharing is needed. Go back to one moved buffer per worker.
- **LexDB, the merge:** every merger reads every partial buffer. Freeze each,
  and send each merger its own holds one at a time, after its job, since a
  handle cannot sit inside the job message.

Left out until something needs them: `thaw()` (the sole holder gets an
`ArenaBuf` back), and frozen forms of `ArenaStr` and `ArenaArray`.

## 6. The page cache is a different problem

These rules suit work handed to Cells. A shared page cache would strain them:

- **Slots.** The Arena has 4,096. A cache holds hundreds of thousands of 4 KiB
  pages, so buffers would have to be segments of many pages.
- **Freeze is whole and final.** A cache fills and evicts page by page. With
  segments it would have to fill one, freeze it, and evict it whole.
- **Replicas are processes.** The Arena is private memory of one process.
  Sharing with replicas needs shared memory, or replicas as Cells, which 132
  mutable globals now prevent.

It wants its own design. Nothing above rules it out.

## 7. Open questions

1. Two types as above, or one arena type that is always counted?
2. Should the page cache shape this design now, or come after it?
