# Lexell core language

Status: draft 1, 2026-11-02. This is the stage 1 document of
[generic-core-rethink.md](design/generic-core-rethink.md). It defines
the language that the compiler (`compiler/`) implements; the Python reference
compiler that first implemented it was retired on 2026-11-02
(`../archive/obx-ref/`). Where this document and the compiler disagree, this
document wins until it is changed on purpose.

Choices marked **(default)** were made while writing this draft without a
separate decision from the user; they are the ones to revisit first.

## 1. Principles

- One owner per value, borrows that cannot outlive their owner, no collector.
  Copy types are copied; every other type is moved.
- Generics from day one. The compiler knows primitives, arrays, strings,
  borrows, function values, boxed interface/closure values, and SIMD vectors.
  Option, Result, Decimal, Money, HashMap/FastMap/SecureMap and the formatting
  functions are library code.
- Generic code is checked once, where it is written. A generic body may use
  only what its constraints promise, and code generation is per instance.
- Each module is parsed to a tree, checked, then compiled in one walk per
  instance. Declarations may appear in any order.
- Arithmetic is checked: integer overflow, division by zero and a lossy
  conversion stop the program. Wrapping arithmetic is spelled differently.

## 2. Lexical structure

- Source is UTF-8 (invalid UTF-8 is a compile error). A line ends at LF, CRLF
  or a lone CR. Comments run from `//` to the end of the line.
- Identifiers: an ASCII letter or `_`, then ASCII letters, digits and `_`.
  Outside comments, string and character literals the source is ASCII.
- A newline ends a statement when the last token on the line is an
  identifier, a literal, `)`, `]`, `}`, or one of `return break continue
  never`.
  `;` also ends a statement. Inside `(` `)` and `[` `]` a newline never ends
  a statement, so arguments and array literals may span lines.
- Integer literals: `123`, `1_000`, `0xff`, `0b1010`. A character literal
  `'a'` is a `byte`; escapes `\n \t \r \0 \\ \' \" \xHH`.
- A fractional literal has a fraction, an exponent or both: `12.34`,
  `1.5e3`, `2e-7`, `6.02e23` (digits on both sides of a point; the exponent is
  `e` or `E`, an optional sign and digits). It must end in a suffix, `f` for a
  `float` or `m` for a `Decimal` (`12.34m`, `1.5e3f`, `6.02e23f`); without one
  it is a compile error that names both (`0.1: a fractional literal needs a
  suffix: 0.1m for a Decimal, 0.1f for a float`). The suffix may also follow an
  integer literal: `1f` is the float 1 and `1m` the Decimal 1 (scale 0). See
  section 7.3. A point not followed by a digit is not part of a literal:
  `5.toStr()` calls `toStr` on `5`, and `1.0f.sqrt()` and `-1.5f` are a method
  call on a literal and a negated literal. The suffix must end the number: a
  letter, digit or `_` after it (`1.0fx`, `1mm`) is a compile error. Hex and
  binary literals take no suffix (`0x1f` is the integer 31; `0x1m` is an
  error), and an integer literal without a suffix stays an integer.
- A number literal longer than 1,000 characters is a compile error.
- String literals `"..."` use the same escapes and may not span lines.
- Raw string literals `` `...` `` have no escapes: every byte up to the next
  backtick is part of the string, and they may span lines. A raw string cannot
  contain a backtick. Each line break inside one is a single LF byte whatever
  the source uses (LF, CRLF or a lone CR), so a raw string never contains a CR.
  It is a `str` like any string literal, and a newline after its closing
  backtick ends a statement.
- Interpolated strings `$"..."` (and raw multiline `` $`...` ``) embed
  expressions in `{expr}` or `{expr:spec}`: `{{` and `}}` produce literal
  braces, and an unmatched `}` or empty `{}` is a compile error. Without a
  `:spec`, a `str`/`&str`/`rc str` is appended directly, a `u16` is formatted
  in decimal, and any other value calls its `toStr()` method (`Show`, declared
  or derived). With `:spec`, the
  specifier `[[fill]align][sign][#][0][width][,][.precision][type]` is parsed
  and type-checked at compile time (`d x X b o` for integers, `f e E g G` for
  `float`, `f c` for `Decimal`, `s q` for text/Show; `,` adds thousands
  grouping). Parts are evaluated left to right into an owned `str` (a literal
  with no `{...}` interpolations behaves as an ordinary string literal). A
  newline after the closing quote or backtick ends a statement.

Keywords:

```
as break closed const continue else extern false fn for if import in
interface let match mut never once pub record return true try type value var
while
```

`value` is reserved only before `record` and `closed`. `rc` and `box` are
contextual keywords before types (`rc T`, `box I`, `box fn(...)`, and
`box fn(...) { ... }`). `copy` and `Self` are names with a fixed meaning in
constraint and interface positions.

## 3. Grammar

```ebnf
module      = { import } { [ "pub" ] topdecl } EOF ;
import      = "import" STRING [ "as" IDENT ] ;
topdecl     = typedecl | fndecl | constdecl | globaldecl | externdecl ;

typedecl    = "type" IDENT [ tparams ] "=" typedef ;
typedef     = ( [ "value" ] | "extern" "value" ) "record" "{" { field } "}"
            | [ "value" ] "closed" "{" { variant } "}"
            | "interface" "{" { member } "}"
            | type ;                               (* alias *)
field       = [ "pub" ] IDENT { "," IDENT } ":" type sep ;
variant     = IDENT [ "(" [ type { "," type } ] ")" | "{" { field } "}" ] sep ;
member      = "fn" [ "(" recvmode ")" ] IDENT "(" [ params ] ")" [ ":" type ] sep ;
recvmode    = "Self" | "&" "Self" | "mut" "&" "Self" ;

tparams     = "[" tparam { "," tparam } "]" ;
tparam      = IDENT [ ":" constraint { "+" constraint } ] ;
constraint  = "copy" | qualname [ targs ] ;

fndecl      = "fn" [ receiver ] IDENT [ tparams ] "(" [ params ] ")"
              [ ":" type ] block ;
receiver    = "(" [ [ "var" ] IDENT ":" ] type ")" ;   (* no name: associated fn *)
params      = param { "," param } ;
param       = [ "var" ] IDENT ":" type ;

constdecl   = "const" IDENT [ ":" type ] "=" expr sep ;
globaldecl  = "var" IDENT ":" type "=" expr sep
            | "var" IDENT ":" "once" type sep ;
externdecl  = "extern" STRING "fn" IDENT "(" [ params [ "," "..." ] ] ")"
              [ ":" type ] [ "as" STRING ] { "blocking" | "pure" | "optional" } sep ;

type        = "never" | "&" type | "mut" "&" type | "[]" type
            | "rc" type | "box" type | "vector" "[" type "]"
            | "&" "fn" "(" [ type { "," type } ] ")" [ ":" type ]  (* closure *)
            | "&" "[" type "]" | "mut" "&" "[" type "]"     (* slices *)
            | [ "extern" ] "fn" "(" [ type { "," type } ] ")" [ ":" type ]
            | qualname [ targs ] ;                  (* extern fn: section 12 *)
targs       = "[" type { "," type } "]" ;
qualname    = IDENT { "." IDENT } ;

block       = "{" { stmt } "}" ;
stmt        = ( "let" | "var" ) IDENT [ ":" type ] "=" expr sep
            | ( "let" | "var" ) qualname [ targs ] "{" fieldpat { "," fieldpat } "}"
              "=" expr sep                                (* destructuring *)
            | "if" expr block [ "else" ( block | ifstmt ) ]
            | "while" expr block
            | "for" IDENT "in" expr [ ".." expr ] block
            | "match" expr "{" { arm(block) } [ "else" block ] "}"
            | "return" [ expr ] sep | "break" sep | "continue" sep
            | block
            | expr [ assignop expr ] sep ;
arm(B)      = qualname [ "(" pattern { "," pattern } ")" ] B
            | item { "," item } B ;
item        = literal | qualname ;                  (* a constant, section 8 *)
pattern     = IDENT | "_" ;
fieldpat    = IDENT [ ":" pattern ] ;
assignop    = "=" | "+=" | "-=" | "*=" | "/=" | "%=" | "|=" | "&=" | "^=" ;

expr        = orexpr ;
orexpr      = andexpr { "||" andexpr } ;
andexpr     = cmpexpr { "&&" cmpexpr } ;
cmpexpr     = bitexpr [ ( "==" | "!=" | "<" | "<=" | ">" | ">=" ) bitexpr ] ;
bitexpr     = shiftexpr { ( "|" | "^" | "&" ) shiftexpr } ;
shiftexpr   = addexpr { ( "<<" | ">>" ) addexpr } ;
addexpr     = mulexpr { ( "+" | "-" | "+%" | "-%" ) mulexpr } ;
mulexpr     = unary { ( "*" | "/" | "%" | "*%" ) unary } ;
unary       = ( "-" | "!" | "~" | "&" | "mut" "&" | "try" ) unary | postfix ;
postfix     = primary { "." IDENT [ targs ] | "[" index "]" | "(" [ args ] ")" } ;
index       = expr | [ expr ] ".." [ expr ] ;
args        = expr { "," expr } ;
primary     = INT | FRACTION | CHAR | STRING | RAWSTRING | INTERPSTRING
            | "true" | "false"
            | qualname [ targs ] [ "{" [ inits ] "}" ]
            | "[" [ args ] "]"
            | "(" expr ")"
            | ifexpr
            | "match" expr "{" { arm(branch) } [ "else" branch ] "}"
            | [ "box" ] "fn" "(" [ lparam { "," lparam } ] ")" [ ":" type ] block ;  (* closure *)
ifexpr      = "if" expr branch "else" ( branch | ifexpr ) ;
branch      = "{" ( expr | "return" [ expr ] | "break" | "continue" ) "}" ;
lparam      = IDENT [ ":" type ] ;
inits       = IDENT ":" expr { "," IDENT ":" expr } ;
sep         = ";" | NEWLINE ;
```

The empty array literal is `[]`; it needs an expected type. `X{...}` after a name is a record or variant literal, except in the condition
of `if`, `while`, `for` and `match`, where `{` starts the block (wrap the
literal in parentheses there). `&` is a borrow in unary position and bitwise
and between operands. A comparison does not chain: `a < b < c` is an error.
A statement that starts with `if` or `match` is the statement, not the
expression of section 7.8. In an arm, a single `qualname` is a variant or a
constant, and `arm(B)` with `B` = `block` or `branch` means the arm body is a
block or one expression.

## 4. Types

### 4.1 Primitive types

| Type | Meaning |
|---|---|
| `int` | 64-bit signed integer |
| `i32`, `u32`, `u64`, `u16`, `byte` | 32-bit signed, 32-, 64-, 16-, and 8-bit unsigned |
| `i128`, `u128` | 128-bit signed and unsigned integers (what the library decimal is built from) |
| `float` | 64-bit IEEE 754 |
| `bool` | `true` or `false` |
| `str` | immutable byte string |
| `ptr` | an opaque C pointer; only for `extern` declarations and their wrappers |

`str` is an **owned** type (design/owned-str.md): a string has one owner,
`let t = s` moves it, and it is freed when its owner is dropped. `s.clone()`
makes a second, independent string. A string that several owners read is an
`rc str` (section 4.9). Its bytes are not required to be UTF-8. `s[a..b]` is
the substring of bytes `a` to `b - 1`, always a view of the bytes of `s` (a
`&str`, no copy), as `xs[a..b]` is always a slice of an array; an owned
substring is `s[a..b].clone()` (design/consistency-designs.md, finding 5). A
slice of a literal or a `str` constant is a view of static bytes, with no
root; a slice of a string global is a copy held for the statement (a global
cannot be lent, section 5.2), so it too is kept with `.clone()`. `s[a..]` and `s[..b]` run to the end and from
the start. `s[i]` is the byte at index `i` (a `byte`), on an owned or
borrowed `str`; it is a value, not a place, so it cannot be assigned or
borrowed `mut` (a string is immutable). Out-of-range indices and bounds stop
the program (exit 3). A string is at most
4 GiB − 1 bytes long; making a longer one stops the program (exit 2).
`s += x` on an owned string variable, field or element appends to its own
buffer, which grows geometrically, so a run of appends costs time linear in
the final length; `s + x` makes a new string. So a string is its own
buffer: `s.addByte(c)`, `s.addInt(n)` and `s.addLine(x)` append the same way,
`s.clear()` empties it but keeps the buffer for the next appends, and
`s.bytes()` lends its bytes as a `&[byte]` slice without a copy (there is no
separate string builder type).

A shared `&str` is a **view**: the string's header (a pointer to its bytes and
its length) by value. `s[a..b]` (and `&s[a..b]`) borrows the bytes `a` to
`b - 1` of `s` without copying them; `s[a..b].clone()` copies them. In the
runtime a string owns a buffer of the heap, except the static bytes of
literals and constants (and of `strStatic`, section 11), which are never
freed and which copies may share (design/owned-str.md, "Stage 2"). A view
is a borrow (sections 4.5 and 10): its root is the root of `s`. A `&str` does
not convert to `str` by itself: where an owned string is needed, write
`s.clone()`. `mut &str` borrows a `str` variable or
field for writing, as for any `T`. A shared borrow or slice of an array of
`str` may be used as one of views (`&[]str` as `&[]&str`, `&[str]` as
`&[&str]`): the elements are read as views rooted where the array is
(`strings.join(&names, ",")`). Not the other way, and not through `mut`.

A string literal, or a `str` constant (section 5.2), where a shared `&str` is
expected (an argument, a typed `let`, a field of a record literal, an
`Option` or `Result` payload, an array element, a `return`) is a view of
static bytes. It has **no root**: it may be passed, kept in a value that holds
borrows, joined with any root, and returned from any function
(`fn kind(k: int): &str { return "word" }`). Elsewhere it is a new owned `str`,
as is a `str` constant read where an owned value is wanted.

All primitive types except `str` are copy types.

### 4.2 Arrays

`[]T` is a growable array that owns its elements. It is an owned type for every
`T`, including copy `T`. Elements are stored inline. Indexing is checked. In an array
literal whose element type is a shared borrow `&T`, an element that is a `T`
is borrowed as an argument is (section 7.5): a variable or field directly, a
temporary held to the end of the statement. So `command(&["GET", key,
n.toStr()])` passes three views without copying. Such a literal may be
passed to a call, but not kept in a `let`, because its temporaries do not
outlive the statement. A literal passed where a `&[]T` is expected takes `T` as its
element type, so `f([])` needs no annotation.

### 4.2a Slices

`&[T]` is a read-only view of a run of elements, and `mut &[T]` a writable one:
a pointer and a length. A slice is a borrow (section 4.5), with the same second
class rules; its root is the root of the array it views. It differs from
`&[]T`/`mut &[]T`, which borrow the array itself: a slice cannot grow, and
`append` and `pop` do not take one.

- `xs[a..b]` on an array place or a slice makes a slice of elements `a` to
  `b - 1` (`a..` and `..b` as for strings). It is `mut &[T]` when the place is
  mutable (section 10, rule 6) and used where a `mut &[T]` is expected, and
  `&[T]` otherwise. Bounds are checked when the slice is made (exit 3). As with
  other borrows (section 7.5), `&xs[a..b]` and `mut &xs[a..b]` are the same
  slice spelled explicitly.
- An array borrow converts where a slice is expected: `&xs` or a `&[]T` passes
  as `&[T]`, and `mut &xs` or a `mut &[]T` as `mut &[T]`. So
  `sort(mut &xs)` and `sort(mut &xs[2..10])` call the same function.
- A slice supports `len`, indexing (element places, checked), assignment to
  elements and `swap` when it is `mut`, `for x in s`, and slicing again.
- For rule 3 of section 10, a slice of an array overlaps every other borrow of
  that array and of its elements, so two `mut` slices of disjoint ranges of
  one array cannot be passed to one call.
- A slice of a global array is an error, like any borrow of a global (constant
  tables are already slices). A slice of a temporary array may be passed to a
  call but not kept in a `let`.
- A range is a `mut &[T]` only where one is expected (a parameter, a typed
  `let`, `swap`) or when written `mut &xs[a..b]`.

### 4.2b Fixed arrays (hosted locals)

`[N]T` is an inline, by-value array, distinct from a growable `[]T` or a
slice. In the current hosted implementation it is only a local `let` or `var`
type. `T` must be an integer type, `bool`, or `float`; `N` is a compile-time
`int` constant from 0 to 4096. The element type and length together identify
the type.

Use `[e; N]` as a local initializer or as the right side of assignment to a
fixed-array local. The expression `e` is evaluated once, even when `N` is zero.
Its value is copied into every slot. The element type is inferred from `e`
when there is no annotation. Comma-list literals still construct growable
arrays, not fixed arrays. A fixed-array local can be copied to another local
of the same type; subsequent writes do not affect the copy. `len(a)` is `N`,
and `a[i]` is checked (exit 3 on an out-of-range index). The elements of a
`var` can be assigned individually.

Whole fixed-array borrows, slices, iteration over a fixed array, closure
captures, and use of whole fixed arrays in calls, returns, fields, or globals
are not supported yet. The freestanding target does not support fixed arrays.

### 4.3 Records

```lxl
type Point = value record { x: int; y: int }     // inline, copied
type Node = record { name: str; kids: []Node }   // boxed, owned
```

- A `record` lives on the heap; a variable holds a pointer to it. It is
  always owned. A record type may refer to itself.
- A `value record` is stored inline in variables, fields and elements. It is a
  copy type when every field is a copy type, and otherwise an owned type that
  is moved like a record. A value record may not contain itself.
- An `extern value record` has the same Lexell semantics as a `value record`,
  but guarantees declaration-order fields, natural field alignment, and
  trailing padding as in a System V AMD64 C struct on Linux x86-64. Use fields
  with matching C representations when sharing data with C or assembly.
  An empty record has one byte of storage. This modifier does not change
  the rules for passing values to `extern` functions.

Fields are private to the module unless marked `pub`. A record literal
names every field: `Point{x: 1, y: 2}`. The field values are evaluated in the
order they are written.

### 4.4 Closed types

```lxl
type Option[T] = value closed { Some(T); None }
type Expr = closed {
    Num(int)
    Add(Expr, Expr)
    Call { name: str; args: []Expr }
}
```

A closed type has a fixed set of variants. `closed` is boxed and may be
recursive; `value closed` is inline, and its size is that of its largest
variant plus a tag. Copy and owned follow the same rule as records.

Variant names belong to their type and are always written qualified by it:
`Expr.Num(1)`, `Expr.Add(a, b)`, `Rounding.HALF_EVEN`, and from another module
`ast.Expr.Num(1)`. This holds in expressions and in `match` arms. Two closed
types may use the same variant names. The one exception is the prelude:
`Some`, `None`, `Ok` and `Err` may be written bare (and also qualified, as
`Option.Some`), and no other module may declare a top-level name that clashes
with them. A user type may have variants with those names; they are always
written qualified. An alias names the variants of the type it aliases, and a
generic one may leave out its type arguments, which are then inferred like
the type's own: with `type R[T] = Result[T, str]`, `R.Ok(3)` is
`Result[int, str].Ok(3)`, and `R.Ok(v)` is a `match` arm.

A variant with positional fields is built like a call, `Expr.Num(3)`,
`Option.None` or `None`; one with named fields like a record,
`Expr.Call{name: "f", args: []}`.

### 4.5 Borrows

`&T` borrows a `T` for reading; `mut &T` borrows it for writing. A borrow is
second class (section 10): it can be the type of a parameter, a receiver, a
`let`, a shared-borrow `var` (rule 7), a function result, a field of a record
or closed type (boxed or value), an array element, or a type argument of a
parameter declared `borrow` (section 6.1). Such a record, closed type or array
*holds borrows*, and is second class too. Section 10 has the rules.

A borrow is never rebound. Reading a borrow reads the value it points to;
assigning to a `mut &T` variable writes through it, and so does assigning to
a field or element reached through it. Assigning to a field or element *of*
borrow type stores a new borrow there; it does not write through the old one.

### 4.6 Function values

`fn(A, B): R` is the type of a pointer to a top-level, non-generic function or
an instance of a generic one (`sortBy(xs, byAge)`, `apply(parse[int])`). It is a
copy type. Inside generic code the instance may depend on the type parameters
(`mergeBy[T]` inside `sortStable[T]`).

`&fn(A, B): R` is the type of a **closure**: a function that may use the local
variables around it. A closure is a borrow (section 4.5) and is second class
in the same way: it can be a parameter or a `let`, and it cannot be stored,
returned or used as a type argument. It costs no allocation.

```lxl
fn sortBy[T](xs: mut &[T], cmp: &fn(&T, &T): int) { ... }

let minAge = 18
sortBy(mut &people, fn(a, b) { return a.age.cmp(&b.age) })
let adults = count(&people, fn(p: &Person): bool { return p.age >= minAge })
```

- A closure expression `fn(params) { ... }` uses the enclosing function's
  locals and parameters by borrow. A variable it assigns, or borrows mutably,
  is captured mutably and must be a `var`; every other one is captured as a
  shared borrow. A closure cannot move a captured variable, and cannot use a
  global by borrow.
- The parameter and result types may be left out when the expected type is a
  closure type. `return` inside the closure returns from the closure.
- The captures are borrows of their variables' roots for section 10: while the
  closure is in scope (a `let`) or while its call runs (an argument), the
  captured roots are frozen (rule 4), or held (rule 3) for an argument, with
  mutable captures counted as `mut &`.
- A plain function value or a named function converts to a closure type, so a
  parameter of type `&fn(...)` accepts both.
- A closure is called like a function: `cmp(&a, &b)`.
- A closure's parameters and locals may not shadow a variable of the enclosing
  function, and a closure may not return a borrow. A `mut &` variable that the
  closure writes through is a mutable capture without being a `var`.
- Types are inferred for a closure argument once the callee's type arguments
  are known from the arguments before it; otherwise write them.

`box fn(A, B): R` is the type of an **escaping closure**: an owned, first-class
closure with a heap-allocated environment that can be stored in records, arrays,
maps and options, and returned from functions.

- A closure expression `fn(params) { ... }` becomes an escaping closure when its
  expected type is `box fn(...)`; writing `box fn(params) { ... }` makes an
  escaping closure explicitly without an expected type.
- Escaping closures cannot capture borrows or borrow-class values. Owned
  captures are moved into the closure's environment and dropped when the
  `box fn` is dropped. Copy captures that are only read are copied; a mutable
  `var` capture that the closure mutates is moved into the environment so
  subsequent uses outside are rejected.
- Zero-capture escaping closures and plain function pointers coerced to
  `box fn(...)` do not allocate on the heap.
- Calling a `box fn(...)` borrows it (it may be called repeatedly) and freezes
  it for the duration of the call. A `box fn(...)` or `&box fn(...)` coerces to
  `&fn(...)` so it can be passed to any function expecting a borrowed closure.

### 4.7 Copy types and owned types

A type is a **copy type** if it has no `drop` method and it is a primitive
other than `str`, a function type, a `value record` or `value closed` whose
fields are all copy types, or a type parameter constrained by `copy`. Every
other type is **owned**, `str` and `task.Shared` handles included (before
design/owned-str.md both were copy types, counted in the runtime).

`x.clone()` makes a second owner of `x` (std's `Clone` interface). A type
that declares a `clone` method uses it. Otherwise the compiler provides a deep
copy for a type that is **cloneable**:
- a copy type;
- `str`, where the clone is an independent string;
- an array whose elements are cloneable;
- a record or closed type without a `drop` method, holding no borrows, whose
  fields are each cloneable.

A `task.Shared[T]` is not cloneable, nor is a type that holds one (outside an
`rc`), unless it declares `clone`: a clone is an independent copy, and a
second handle to the same changing value is not one. `sh.share()` makes
another handle, and a type that is a handle (a pool, a client, a store)
declares `share()` the same way (design/consistency.md, finding 1).

A type that contains itself is cloneable when the rest of it is
(`type Node = record { name: str; kids: []Node }`). Such a type satisfies
`Clone` without a method of its own. A type with a `drop` method holds a
resource, and is cloneable only through a `clone` method it declares.
`x.clone()` on a type that is not cloneable is an error that names the part
that blocks it.

### 4.8 Type identity and aliases

Types are nominal: two declarations make two types even with the same fields.
`type A = B` declares an alias; `A` and `B` are then the same type. Generic
types are equal when their declarations and arguments are equal.


### 4.9 Counted handles: rc T

`rc T` is a counted handle to a value of type `T` that does not change while
it may be shared (design/owned-str.md). It is std's `Rc[T]`, a boxed record
holding the count and the value. `rc` is a keyword only where a type is
expected, so a variable may still be named `rc`.

- **Making one.** `rc(v)` moves `v` into a new box and returns the first
  handle.
- **Handles are owned.** A handle is moved like any owned value.
  `r.share()` returns another handle to the same box in O(1), and
  `r.clone()` does the same: the value cannot change, so a deep copy could
  not be told apart from it. The value is dropped, and the box freed, with
  the last handle.
- **Reading is transparent.** All of these read the value:
  - `r.f`, a field of it;
  - `r.m()`, a method of it (one not declared on `Rc` itself);
  - `r[i]`, `r[a..b]` and `len(r)`;
  - operators, so `r == "x"` and `r + "!"` work when `r` is an `rc str`;
  - `for x in r`;
  - a handle passed, returned or bound where a `&T` is expected, which lends
    the value;
  - a handle passed to a value parameter of a copy type, which reads the
    value (an intrinsic's or extern's string parameter is a `&T` one:
    `strByte(r, 0)`).
  These reads are places rooted at the handle, so a borrow of the value
  keeps the handle alive (section 10).
- **The value is immutable through a handle.** Assigning to it, mutably
  borrowing it, or moving out of it is an error.
- **Changing it.** `r.unshare()`, on a handle in a variable or field that may
  be changed, returns `mut &T`. When `r` is the only handle, it lends the
  value in place. Otherwise `r` gives up its share and gets a new box holding
  a clone of the value (so `T` must be cloneable, section 4.7), and the other
  handles keep the old value.
- **Forwarded interfaces.** `==`, `cmp`, `hash` and `toStr` on handles forward
  to the value when `T` has them.

A buffer that several readers walk is a natural `rc`: the TDS and TNS clients
keep a reply in an `rc str` and their cursors share it (`Cur{s: r.share(),
pos: p}`), so making a cursor costs a count, not a copy.

Because no `rc` handle can change its value, `rc` handles alone cannot form
cycles: values are built bottom-up. A `task.Shared` can change, so it could
close one; the compiler therefore refuses a `task.Shared[T]` whose `T` can
reach that same `Shared[T]` (through fields, variants, elements, `rc` and
other `Shared`s: `type Node = record { next: Option[task.Shared[Node]] }` is
an error once `Shared[Node]` is used). A link back is made with a weak
handle, `task.Weak[T]` (section 16), which the check does not follow. So
counted values are always freed with their last handle.
Every box is freed with its last handle, without a collector. Counts are not
atomic, so a `par.map` closure may read through a handle but not share or
drop one: the kernel check refuses it (design/parallel.md).

### 4.10 SIMD vectors: vector[T]

`vector[T]` is a 256-bit AVX2 SIMD vector type for `T` in `float` (4 lanes),
`int` (4 lanes), `i32` (8 lanes), or `byte` (32 lanes). Vectors are copy types
and may appear as locals, parameters, and return types; using `vector[T]` in a
field, array, slice, global, borrow, `box`, or generic type argument is a
compile error.

- **Associated constants and constructors.** `V.lanes` is the lane count (`int`).
  `V.zero()` returns all-zero lanes; `V.splat(x)` broadcasts scalar `x` to all
  lanes; `V.load(p, i)` loads `V.lanes` elements from an array, slice, or
  `&str` (`vector[byte]`) starting at checked index `i` (exit 3 if fewer than
  `V.lanes` elements remain); `V.loadPartial(p, i, fill)` loads up to `V.lanes`
  remaining elements from `i` and fills trailing lanes with `fill`;
  `V.tailMask(n)` returns a `u64` bitmask with the low `clamp(n, 0, V.lanes)`
  bits set.
- **Widening loads.** `vector[int]` and `vector[i32]` provide `loadU8(p, i)`,
  `loadU16(p, i)`, and `loadI16(p, i)` over `[]byte`/`&[byte]`/`&str`, and
  `vector[int]` provides `loadU32(p, i)` and `loadI32(p, i)`.
- **Vector loops.** `for v in V.chunks(xs)` and `for v in V.chunks(xs, mut &i)`
  iterate over full `V.lanes`-element chunks of `xs` (starting at `0` or `i`,
  advancing `i` by `V.lanes` per iteration so `i` holds the tail offset after
  the loop) while freezing `xs` (and `i`) for the loop body.
- **Operators and methods.**
  - `vector[float]` supports `+`, `-`, `*`, `/`, unary `-`, `fma(b, c)`,
    `sqrt()`, and `abs()`.
  - `vector[int]`, `vector[i32]`, and `vector[byte]` support wrapping `+%` and
    `-%`, `*%` (`vector[i32]` only), bitwise `& | ^ ~`, and `<< >>` by an `int`
    shift count (arithmetic right shift for `int`/`i32`, logical for `byte`).
  - Comparisons (`== != < <= > >=`) yield a mask vector (`vector[int]` for
    `vector[float]`, otherwise the same vector type) with all-ones or all-zeros
    lanes, supporting `.bitmask(): u64`, `.any(): bool`, `.all(): bool`, and (on
    integer/byte masks) `.select(whenTrue, whenFalse)`.
  - All vector types support `store(mut dst, i)`, `storePartial(mut dst, i)`,
    `lane(k)` (bounds-checked), `sum()`, `reduceMin()`, `reduceMax()`,
    `min(other)`, and `max(other)`; `vector[byte]` also provides `shuffle(idx)`
    (16-byte in-lane table lookup, `vpshufb`).

## 5. Declarations and modules

### 5.1 Modules

A module is one source file. `import "path/name"` makes the public names of
`name.lxl` available as `name.x`; `as other` renames the qualifier. A path that
starts with `./` or `../` is relative to the importing file (`import "./ast"`).
Any other path is looked up only in the library roots given to the compiler
(`import "strings"`), so a local file never shadows a library module, and a
library module never shadows a local one. Imports may not form a cycle. The module `std` is imported into every
module implicitly and its public names are visible unqualified.

Within a module the order of declarations does not matter. Every top-level
name is visible throughout its module; `pub` makes it visible to importers.

### 5.2 Constants and globals

`const` names a compile-time value: an integer, float, bool, string or
fractional literal, or an operator expression over constants. A global `var`
has a copy type, or an owned type with value-only access (below), and a
constant initializer (constants, and value record or variant literals of
constants). A constant expression that overflows is a
compile error. A constant is folded in the arithmetic of its type: a typed
constant that does not fit its type is an error, and `const C: u32 = ~0` is
`0xffffffff`. A global may not be borrowed
(`&g` is an error; a method call that needs a borrow of a global works on a
temporary copy; a `mut &Self` method on a global is an error).

**Constant tables.** A `const` may also be an array literal of constants, or a
value record or variant literal of constants, of a copy type or of strings
and values built from them (static data, read as views or as new owned
values):
`const POW10: []u128 = [1, 10, 100]`. A constant table lives in read-only
static data; it is never freed and never changes. Using its name gives a
`&[T]` slice (section 4.2a), so `POW10[i]`, `len(POW10)` and `for p in POW10`
work, and it can be passed wherever a `&[T]` is expected. It cannot be
appended to or assigned. A shared borrow of a record or variant constant
(`&PLAIN`, an argument to a `&T` parameter, `s == PLAIN` with an
`eq(&Style)` method) borrows a temporary copy of it, which lives to the end of
the statement (so `let r = &PLAIN` is an error, as for any temporary). A `mut`
borrow of a constant is an error. Global `var`s keep the rule above.

**Set-once globals.** `var CONFIG: once Config` declares a global of any type,
owned or copy, that starts empty and is set at most once:

- `CONFIG.set(v)` moves `v` in. Setting it a second time stops the program
  (exit 12).
- `CONFIG.get()` returns a `&Config` borrow. Reading it before it is set
  stops the program (exit 12). `CONFIG.isSet()` tells which.
- `CONFIG.getOrSet(f)`, with `f` a function or closure taking nothing and
  returning a `Config`, returns `CONFIG.get()`, first setting it to `f()` if
  it is empty. This is the way to set one lazily from tasks: `if
  !CONFIG.isSet() { CONFIG.set(load()) }` stops the program when `load`
  suspends (I/O, `sleep`) and another task meanwhile finds it empty and sets
  it first. With `getOrSet`, a task that reaches an empty global while
  another's `f` is suspended runs `f` too; the first value stored is kept,
  and the others are dropped as their calls finish. So `f` may run more
  than once, and should have no effects but its value.
- Once set, the value never changes and is not freed until the program ends,
  so a borrow from `get()` is valid everywhere and freezes nothing. A
  function may return it, even one without borrowed parameters
  (`fn utc(): &Zone { return UTC.get() }`).
- When `main` returns, the set-once globals are dropped (section 9.4). Each
  is first marked dropped, which makes it empty again: `isSet()` is false, and
  `get()` or `set(v)` from then on (in a drop method, including its own) stops
  the program (exit 12).

**Globals of any type** that holds no borrows are allowed (design/owned-str.md,
issue 8; design/consistency.md, finding 3), with **value-only access**:
- A global whose initializer is constant and whose type has a constant form
  (a copy type, a `str`, a value record or value closed type built from
  them) is static data, as before. Any other (an array, a boxed type, an
  owned type, or an initializer that calls a function) is **initialized on
  first use**: its initializer runs when the program first reaches the
  global, wherever that is. An initializer that reaches its own global
  stops the program (exit 12). It is dropped at exit if it was initialized
  (with the set-once globals, module by module), and using it after that
  stops the program (exit 12).
- A built-in operation that runs no code of the program may read the global
  in place: `len(g)`, `g[i]`, `g + x` and comparisons on strings.
- `g.clone()` reads a copy.
- `g = v` stores, dropping the old value.
- `g.with(fn(x: mut &T) { ... })` lends the global mutably to the function:
  the way to change a `Map`, an array or a record held in a global in place.
  While it runs the global is open: another `g.with`, or an assignment to
  `g` (when `g` holds heap data), stops the program (exit 13), since the
  lent value would be freed or aliased.
- No other borrow of the global may outlive such an operation. Passing it
  to a function or method (`f(g)`, `g.m()`), moving it out (`return g`),
  `&g`, and `for x in g` are errors; write `g.clone()` or use `g.with`.

Because no borrow of the global outlives a built-in operation, and a `with`
is checked at run time, no code can free what is lent. Set-once globals
remain the form for a value set once and lent everywhere (`get()`); state
that the program's parts share can also belong to `main`, or a context
record it creates, and be passed down by borrow.

### 5.3 Functions and methods

```lxl
fn gcd(a: int, b: int): int { ... }
fn (p: &Point) norm2(): int { return p.x * p.x + p.y * p.y }
fn (m: mut &HashMap[K, V, H]) put(k: K, v: V) { ... }
fn (USD) code(): str { return "USD" }        // associated function
fn (Decimal) parse(s: str): Result[Decimal, str] { ... }
```

- A receiver is a value (`p: T`), a borrow (`p: &T`) or a mutable borrow
  (`p: mut &T`). A receiver with no name declares an associated function,
  called as `T.name(...)` or, on a type parameter, `C.name(...)`.
- The type parameters of a generic receiver type (`HashMap[K, V, H]`) are declared
  by the receiver and are in scope in the method. The receiver may add
  constraints for that method only: `fn (m: &HashMap[K, V: copy, H]) get(k: &K): Option[V]`
  exists only on instances whose `V` is a copy type.
- Methods may be declared only in the module that declares the type. `std`
  declares the methods of the primitive types.
- `var` before a by-value parameter or a by-value receiver
  (`fn (var p: Point) moved(dx: int): Point`) makes it assignable, and mutably
  borrowable, in the body; it changes nothing for the caller, which passes a
  copy or moves the argument as usual. `var` on a borrow parameter or receiver,
  a slice or a closure parameter is an error.
- A method named `drop`, with receiver `mut &T` and no other parameters, is
  the type's destructor (section 9.4). It cannot be called directly.
- A function without a result type returns nothing.
- A function whose result type is `never` does not return: every path through
  its body must end in a call to another `never` function (`panic`, `exit` are
  `never`) or a loop with no `break`. A call to a `never` function ends its
  path like `return` (section 8 and the joins of 9.1). `never` may appear only
  as a result type.
- `var` on a borrow or closure parameter (`&T`, `&[T]`, `&fn()`) is an error:
  a borrow is never rebound.

### 5.4 Interfaces

```lxl
type Ord = interface { fn (&Self) cmp(other: &Self): int }
type Currency = interface { fn code(): str; fn scale(): int }
```

An interface is a list of method and associated-function signatures over
`Self`. A type **satisfies** an interface when it has, for each member, a
method or associated function of the same name with the same parameter and
result types (with `Self` replaced by the type) and the same receiver mode. A
by-value receiver on a copy type also satisfies `&Self`. Satisfaction is
structural: there is no `impl` declaration.

**Interface values** (`box I`, `&I`, `mut &I`) provide dynamic dispatch for any
object-safe interface `I` (one whose members all take `&Self` or `mut &Self`
and do not mention `Self` in their parameter or return types):

- `box I` is an owned, move-only heap-boxed value holding a data pointer and a
  vtable pointer; dropping it dispatches to the concrete type's destructor on
  the runtime's iterative drop stack. Any non-borrow value satisfying `I`
  coerces to `box I`.
- `&I` and `mut &I` are zero-allocation borrowed fat pointers subject to the
  ordinary borrow rules (section 10). `&T` / `mut &T` (for `T` satisfying `I`)
  and `&box I` / `mut &box I` coerce to `&I` / `mut &I`; `mut &I` coerces to
  `&I`. Calling a `mut &Self` method requires a `mut &I`, `mut &box I`, or
  mutable `var` `box I`.
- `box I` and `&I` / `mut &I` satisfy any interface `J` whose methods are a
  subset of `I`'s (respecting `&Self` vs `mut &Self`), so `box Show` and
  `&Show` can be passed to generic `T: Show` functions and used in `$"..."`.

`std` defines `Eq` (`eq`), `Ord` (`cmp`), `Hash` (`hash`), `FastHash` (`fastHash`),
`KeyHash[K]` (`hashKey`), `Map[K, V]` (the common map interface satisfied by
`FastMap`, `SecureMap`, and `HashMap`), `Show` (`toStr`),
`Error` (`toStr`), and `WrappedError` (a context message, call-site `Where`,
and optional `Option[box Error]` cause), and implements the comparison, hashing
and display interfaces for the primitive types.

## 6. Generics

### 6.1 Parameters and constraints

Functions and types take type parameters: `fn max[T: Ord + copy](a: T, b: T): T`,
`type FastMap[K: Eq + FastHash, V] = HashMap[K, V, FastHasher[K]]`. A constraint
is an interface, possibly generic (`T: Into[str]`), `copy`, or `borrow`.

`borrow` (`type Option[T: borrow]`) lets the parameter take a type argument
that holds borrows (section 10): `Option[&str]`, or `[]Token` with
`Token = value record { text: &str; kind: int }`. Only a parameter declared
`borrow` takes one. In the body a value of such a parameter is treated as
holding borrows, and a type with such a parameter as one that may: it follows
the rules of section 10 and cannot have a `drop` method. `std`'s `Option` and
`Result` take `borrow` parameters; its heap containers (`FastMap`, `SecureMap`,
`HashMap`, `Set`, `Heap`) and `task.Scope.start` do not. A `borrow` parameter may also be constrained
by an interface (`I: borrow + Iter[X]`), so adapters over iterators can be
written; a type argument named only in another parameter's constraint is not
inferred. A method on a generic type inherits `borrow` for any bare receiver
type parameter (`fn (r: &Result[T, E])`), and narrows it to owned when the
method writes constraints without `borrow` (`fn (r: Result[T, E: Error])`);
methods that want both a constraint and `borrow` write `T: borrow + Eq`.

A type argument is a type: `never` and "no result" are not, so neither can be
a type argument, written or inferred (`call(fn(): never { exit(3) })` with
`fn call[R](f: &fn(): R): R` is an error, and so is `call(hi)` with a `hi`
that returns nothing).

### 6.2 Checking at the definition

A generic body is checked once, with each type parameter as an opaque type:

- A type parameter is owned unless it is constrained by `copy`. It is moved,
  dropped and borrowed by the ownership rules for owned values, whatever it is
  later instantiated with.
- Its methods, associated functions and operators are exactly those of its
  constraints. `a < b` on a `T: Ord` calls `cmp`; on an unconstrained `T` it is
  an error at the definition.
- A generic type's field types are checked with the same rules, and the
  methods of a generic type see the constraints its declaration gives.

An instance therefore cannot fail to compile when its type arguments satisfy
the constraints. Each use names or infers the type arguments and the compiler
checks the constraints there.

### 6.3 Inference

Type arguments of a call are inferred from the argument types, then from the
expected type (`var m: FastMap[str, int] = newFastMap()`). Type arguments that cannot
be inferred must be written: `parse[int](s)`. Type arguments of a record or
variant literal are inferred from the field values and the expected type
(`None` needs an expected type).

### 6.4 Instances

Each distinct instance of a generic function or type is compiled once per
program, with its own code and drop glue. Instantiation must terminate: a
generic function that instantiates itself with a larger type (`f[T]` calling
`f[Option[T]]`) is an error.

## 7. Expressions

### 7.1 Integer arithmetic

`u16` is an unsigned copy type with two bytes of storage, alignment two,
and values from 0 to 65535. Its C ABI type is `uint16_t`.

- `+ - *` on integer types stop the program on overflow. `+% -% *%` wrap.
- `/` and `%` stop the program when the divisor is zero, and on `MIN / -1`.
  Division truncates towards zero; `%` has the sign of the dividend.
  The library's `checkedAdd` ... `checkedRem` methods return `None` where the
  operator would stop, for operands that come from input.
- `<< >>` take a shift count of type `int`; a count outside 0 to width-1
  stops the program. `>>` is arithmetic on signed types. Bits shifted out of
  `<<` are lost.
- `& | ^ ~` are bitwise. `int`, `u64`, `i32`, and `u32` also provide
  `trailingZeros(): int`, `leadingZeros(): int`, and `countOnes(): int`.
- Both operands of a binary operator must have the same type; there are no
  implicit conversions. An integer literal takes the type its context expects,
  or `int`, and must fit it. In a binary operator, a literal operand takes the
  type of the other operand (`x + 1` with `x: i32` is `i32`; `f * 2` with
  `f: float` is `float`; `f * 2.0f` too).

### 7.2 Conversions

A primitive type name called like a function converts: `byte(n)`, `int(b)`,
`float(n)`, `i128(n)`, `u16(n)`. An integer conversion stops the program when the value
does not fit. `int(f)` truncates a float and stops the program on NaN or out
of range. There are no other conversions.

### 7.3 Fractional literals

A fractional literal has a suffix (section 2), and the suffix, not the context,
says what it is.

An `f` literal is a `float` in every context (using it where another type is
expected is a type error: `let d: Decimal = 1.5f` does not compile). Its value
is the nearest double to the decimal text, ties to even, as `strtod` reads it
(`0.1f` is 0x3FB999999999999A, `9007199254740993f` is 9007199254740992). The
compiler computes the bits itself, once, and both backends use the same
double: the C backend writes the shortest decimal text that reads back as
exactly those bits, and the native backend the bits. A literal too large for a
double (`1e309f`) is a compile error (`float literal 1e309 is out of range
(overflow)`), never infinity. One too small to be a nonzero double rounds to
zero (`1e-400f` is `0`), as it does for `strtod`. There are no infinity or NaN
literals (use `math.inf()`).

An `m` literal is written as `units × 10^-scale`, where `units` is its digits
without the point as an `i128` and `scale` is the number of digits after the
point minus the exponent (so `1.50m` is `(150, 2)`, `1.5e3m` is `(15, -2)`,
`2e-7m` is `(2, 7)` and `1m` is `(1, 0)`; the trailing zeros of `1.50m` are
kept, so its scale is 2). It is then the call `T.fromFraction(units, scale)`
when the expected type `T` has an associated function `fromFraction(i128,
int)`, and the call `fromFraction(units, scale)` of the function in scope
otherwise (std's makes a `Decimal`, so `int(1.5m)` is an error, and `let x:
float = 1.5m` is a type error). A literal whose digits do not fit an `i128`, or
whose scale does not fit an `int`, is a compile error.
This is one of the lang items.

An integer literal without a suffix is not affected: `1` is an `int`, or the
integer type its context expects, and also a `float` where a `float` is
expected (`let x: float = 1`, `f * 2`), but never a `Decimal`. Constants follow
the same rules: `const H = 0.5f` is a float constant and `const P = 2.50m` a
Decimal constant; a Decimal constant is never converted to a float.

### 7.4 Operators on other types

For operands that are not primitive, an operator is a method call:

| Expression | Means |
|---|---|
| `a + b`, `a - b`, `a * b`, `a / b`, `a % b` | `a.add(b)`, `.sub`, `.mul`, `.div`, `.rem` |
| `-a` | `a.neg()` |
| `a == b`, `a != b` | `a.eq(&b)`, `!a.eq(&b)` |
| `a < b` etc. | `a.cmp(&b) < 0` etc. |

`str` has built-in `+` (concatenation), `==` and the comparisons (bytewise).
`bool` has `== != && || !`. A closed type all of whose variants have no fields
(`type Sort = value closed { Name; Size }`) has built-in `==` and `!=`, which
compare the variants, when it declares no `eq` method; when it declares one,
`==` calls it, except inside that `eq` itself, where `==` on the type
compares the variants (so `eq` may be written `return a == b` without calling
itself). Both operands have that type (or are borrows of it).

**Derived methods.** A record or closed type that declares no `eq`, `hash`,
`fastHash`, `toStr`, `toData` or `fromData` method has one derived, as it has `clone`
(section 4.7), when it has no `drop` method, holds no borrows, and each of its
fields has that method, declared or derived (a type that contains itself has it
when the rest does; a type parameter has it when its constraints give it;
arrays `[]T` also derive `toData` and `fromData` when `T` does):
- `eq` compares the variants, then the fields in declaration order;
- `hash` and `fastHash` combine the variant and the fields' hashes (`hash` / `fastHash`);
- `toStr` gives `P{x: 1, name: "a"}` for a record, `E.V` for a variant
  without fields, `E.V(1, 2)` for positional fields and `E.V{w: 2}` for named
  ones; strings are quoted;
- `toData` and `fromData` convert between the type and `std`'s format-agnostic
  `Data` (`Serialize` / `Deserialize`, used by `json.encode`/`decode` and
  `yaml.encode`/`decode`): records map to objects of their fields in
  declaration order (missing keys for `Option[T]` fields decode as `None`),
  unit variants to their name string, single-field positional variants to
  `{"V": payload}`, multi-field positional variants to `{"V": [...]}` and
  named-field variants to `{"V": {...}}`. A declared method always wins.

So such a type satisfies `Eq`, `Hash`, `FastHash`, `Show`, `Serialize`, and
`Deserialize`, can be a `FastMap`/`SecureMap` key, can be serialized, and can
be printed. A shared borrow `&U` satisfies the interfaces `U` satisfies,
except one whose methods take `mut &Self`: its methods are `U`'s, on the
borrowed value (so a `[]&str` can be sorted with `sort`). A declared method always wins. `cmp` is not derived: an order by
declaration is not always meaningful, so `<` and the other comparisons still
need `cmp`. A compound assignment `a += b` means `a = a + b`
with `a` evaluated once: the index expressions in `a` run once, before `b`, and,
as in `a = a + b`, the value is stored to the place they name after `b` has run
(so `xs[i] += f(mut &xs)` is allowed, and `i` is checked again when it is
stored to). The left operand of the operator is read like any operand: a value
of a copy type is copied before `b` runs (`n += f(mut &n)` is allowed), and a
value of an owned type is borrowed until the operator has run, so
`s += f(mut &s)` is a borrow conflict (rule 3 of section 10) once `str` is an
owned type (design/owned-str.md, issue 7). Write `let t = f(mut &s); s += t`.

### 7.5 Calls and method calls

Arguments are evaluated left to right. A method call `x.m(...)` borrows,
mutably borrows, copies or moves `x` as the receiver declares; the receiver
must be a place or a temporary for a borrow, and a mutable place or a
temporary for a mutable borrow (a temporary lives to the end of the statement,
section 7.7, so `make().name()` is allowed). A method call on a borrow uses what
it points to. A direct call of a library function whose last
parameter is a `std.Where` may leave that argument out: the compiler passes
the call's location (section 15).

An argument that already has a borrow type is passed to a parameter of a
borrow type as it is: `f(r)` and `f(&r)` both pass the borrow `r`. An argument
that is not a borrow, passed to a shared borrow parameter `&T`, is borrowed
as if written `&x`: `show(name)` borrows `name`, and `show(make())` borrows a
temporary that lives to the end of the statement. A `mut &T` parameter still
needs `mut &x` written, because a mutable borrow changes what the caller may
do with `x`. `print`, `println`, `eprint` and `eprintln` take `&T`. A `mut &T`
may be passed where `&T` is expected. A copy-type argument is copied when it is
evaluated, so `f(mut &n, n.v)` does not conflict (rule 10.3 concerns borrows
and moves only).

**Borrows are taken at the call.** A borrow argument `&p` or `mut &p` (or a
borrow variable passed as it is), and the implicit borrow of a method
receiver `p`, whose place `p` is made only of a local variable or parameter
(a borrow one is dereferenced), fields and indexes into arrays, is *taken*
when the call is made, after all its arguments have been evaluated. The index
expressions in `p` still run in their position, left to right; when the call
is made the place is found again and its indexes are checked again (exit 3),
for several such borrows in the order of the arguments.
So `p.node(K, p.block())` with `p: mut &Parser`, `xs[i].push(f(mut &xs))` and
`c.emit(c.T(t) + ";")` are allowed. The same holds for the first argument of
`append` and `replace`, taken after the value. A borrow reached through a
slice or through a borrow returned by a call, a slice argument and a closure
argument are taken in their position, as before. A borrow taken at the call
needs its root: if a later argument moved it, that is an error (use after
move). Rule 3 of section 10 applies between the borrows as taken.

### 7.6 try

`try e` requires `e` to have a closed type with variants `Ok(T)` and `Err(E)`
(the second lang item). It yields the `Ok` value, or returns `Err(e)` from the
enclosing function, whose result type must be a closed type with an `Err(F)`
variant where either `E` is the same type as `F`, or `F` is a boxed interface
`box I` and `E` is an owned (non-borrow-class) type satisfying `I` (in which
case `e` is automatically boxed as `box I`, e.g. `Result[U, box Error]`).
`try` may appear anywhere in an expression; owned values already built for the
statement are dropped before the return.

### 7.7 Temporaries

A value produced inside a statement and not stored lives until the end of
that statement and is then dropped: `println(makeBox(3).v)` is allowed.
For a `for` loop the statement is the whole loop, and for a `match`
statement the whole match: the temporaries of the header or scrutinee live
until the loop or match ends, so the body may keep views of them in its own
variables (`for p in strings.split(&io.read(f).unwrap(), "\n") { let kv =
strings.cut(p, "=") ... }`), but nowhere that outlives the statement
(section 10, rule 2). A `match` expression's arms cannot give views of its
scrutinee temporary, since its value outlives the arms.

### 7.8 Conditional and match expressions

```lxl
let sign = if x > 0 { 1 } else if x < 0 { -1 } else { 0 }
let name = match e { Expr.Num(n) { n.toStr() } Expr.Call(f, _) { f } else { "?" } }
```

- `if c { a } else { b }` in expression position is a value; `else` is
  required and `else if` chains. `match e { ... }` in expression position is
  a value; its arms cover the scrutinee as for the match statement (section
  8). Each branch or arm body is exactly one expression.
- Only the chosen branch or arm runs. Its temporaries are dropped when it
  ends, after its value is taken; the value is a temporary of the statement.
- All branches have the same type; the expected type flows into each, and an
  integer literal branch takes the type of the others. A branch whose type is
  `never` (a call to a `never` function) takes the type of the others.
- Ownership is as for the statements: moves are joined across the branches
  (section 9.1; a variable one branch moves is dropped by the others), and a
  match binds, borrows and consumes its scrutinee as in section 9.3.
  Operands to the left of an if or match expression are evaluated (and copy
  values copied, section 7.5) before it runs, so none of them reads a variable
  it drops.
- A branch or arm may be `return`, `return e`, `break` or `continue` as its
  whole body (not inside a larger expression, and not followed by
  statements): `let n = match r { Ok(v) { v } Err(e) { return Err(e) } }`. Its
  type is `never`, so it takes the type of the others; it does what the
  statement does, in the middle of the enclosing statement. The parts of the
  statement evaluated before it (operands to its left, earlier arguments, record
  fields and array items, a consumed scrutinee) are evaluated first, and on that
  path every temporary they made is dropped once, values not yet moved stay
  with their variables (which are dropped as for the statement), and nothing
  after it is evaluated: the call, record or array being built is never made.
  Moves made earlier in the statement hold (`f(move(x), if c { return x }
  else { 0 })` is an error). `break` and `continue` refer to the innermost
  loop around the statement and cannot appear in a `while` condition; in a
  closure, `return` leaves the closure. A move on such a path is allowed even
  inside `&&`, `||` or a `while` condition, since the path leaves.
- The result is a value, copy or owned, or a borrow; it may not be a closure.
  It is a **borrow** (or a slice) when the expected type is one, or, with no
  expected type, when a branch is written `&p` or `mut &p` (or is itself such
  an if or match expression): `let v: &str = if c { "none" } else { &s }`,
  `if c { &a } else { &b }`. Every branch must then be a borrow of that type;
  a string literal branch is a view of static bytes (section 4.1). The result
  has the roots of all branches (a literal adds none; section 10, rule 2),
  which it freezes while it is used (rule 4) and which a call holds while its
  later arguments run (rule 3). A `mut &` result must borrow the same variable
  in every branch. Otherwise a borrow branch is read: `if c { r } else { 0 }`
  with `r: &int` is an `int`, and a field bound as a borrow by a match arm can
  be read but not be the result when it is owned (moving out of a borrow).
  The result may also hold borrows (`if c { Some(&a) } else { None }` as an
  `Option[&str]`), with the roots of all branches in the same way.
- A branch or arm cannot give a borrow of a temporary (the branch drops its
  temporaries when it ends: bind it to a variable before the expression), and
  an arm cannot give a borrow of a variable it binds (dropped when the arm
  ends), whether as the borrow itself or held in a value.

## 8. Statements

- `let x = e` binds a name that cannot be assigned again or borrowed
  mutably. `var x = e` binds one that can. Every variable is initialised.
- `if`, `while` and `break`/`continue` are as usual; conditions are `bool`.
- `for i in a..b` counts from `a` up to `b - 1` over `int`; `b` is evaluated
  once. `for x in xs` walks an array: `x` is a copy of each element when the
  element type is a copy type, and a `&T` borrow of it otherwise. The array is
  borrowed for the whole loop. A temporary array of an owned element type (a
  call's result, an array literal, or `move(xs)`), or a local array variable
  of one that is not used after the loop (nor in its body, nor in a loop
  around it that it is declared outside of; as for `match`, section 9.3), is
  **consumed**: `x` owns
  each element in turn, and may move it (`for x in split(s, ",") {
  append(mut &out, x) }` needs no copy). Each element is dropped at the end of
  its turn unless the body moved it. On `break`, `return` or `try`, the
  current element is dropped first (innermost first), then the elements not
  yet taken, with the array, last to first.
- `for x in e`, when `e` is not a range, an array or a slice, **iterates**:
  `e` is moved (or copied) into a hidden variable `it`, and the loop runs as
  `{ var it = e; while true { match it.next() { Some(x) { body } None { break } } } }`.
  `next` must take `mut &Self` and return an `Option`. When the iterator holds
  borrows, each `x` has the iterator's roots (section 10, rule 5), so the body
  may keep `x` after the next call to `next`; an item never borrows the
  iterator itself. `e` may be a record literal (`for t in Lexer{src: &s,
  pos: 0} { ... }`): in a `for` header, a name followed by `{` and `field:`
  is a literal, not the loop body.
- `match e { ... }` takes a closed value. An arm names a variant and binds its
  positional fields (`Expr.Add(l, r)`) or named fields in declaration order; `_`
  ignores one. An arm may instead name several variants of the type, binding
  no fields (`Sort.Size, Sort.Modified { ... }`); it is taken when the value is
  any of them. A variant may be named once in the whole match, alone or in a
  list. Arms must cover every variant or end with `else`. `match` on an
  integer, `byte` or `str` takes literal arms and requires `else`. Such an arm
  may also name a constant (`K` or `mod.K`, section 5.2), alone or in a list
  with literals (`N_INT, N_FRAC, 7 { ... }`), when `x == K` would type-check:
  the constant has the scrutinee's type, or is an untyped integer constant
  that fits it. Constant tables and globals cannot be arms. Two arms or items
  with the same value are an error.
- `return e` returns. A function with a result type must return on every
  path; falling off the end is an error. A `match` or `if`/`else` whose every arm returns
  counts as returning.
- A local name may not be declared again while another local or parameter of
  the same name is in scope (no shadowing within a function). It may shadow a
  top-level name.
- `p = e` evaluates `e` first, then drops the old value at `p`, then stores.
- A statement after `return`, `break`, `continue`, `panic(...)` or `exit(...)`
  in the same block is an error: it cannot be reached.

## 9. Ownership

### 9.1 Moves

Using an owned value where a value is expected (initialising a variable,
passing a by-value argument, returning, storing in a field or element) moves
it. The source then has no value until it is assigned again.

- `let P{a, b: x, c: _} = e` takes a record apart: each named field is moved
  (or copied) into a new variable (`a` binds field `a`, `b: x` binds field `b`
  as `x`), fields bound to `_` or not named are dropped, and the record itself
  is freed without dropping the moved fields. `e` must be a value, not a place
  (use `move(x)` for a local), unless the record is a copy type. A record type
  with a `drop` method cannot be taken apart, and private fields can be named
  only in the record's module. `var P{...} = e` makes the variables
  assignable. Unbound fields are dropped at once, in reverse declaration
  order; the bound ones are bound in the order of the pattern.
- Only a whole local variable or by-value parameter can be moved out of,
  with two exceptions. A field of a temporary record (`make().name`): that
  temporary is taken apart as by `let P{name} = make()`: the field is moved
  out, the other fields are dropped at once, and the temporary is not dropped
  again at the end of the statement. And a field of a local record variable
  without a `drop` method that is not used afterwards (`let s = h.name`,
  `f(h.name)`, `return h.name`, with `h` used nowhere else in the statement
  or after it, nor in a loop around it that it is declared outside of): it is
  taken apart the same way, as `move(h).name` would be, and `h` is moved.
  Moving out of a field of any other variable, an element, a borrow or a
  global is an error; use `replace`, `swap` or `pop`.
- Where the paths of an `if` (with or without `else`), a `match`, or an `if` or
  `match` expression join, a variable moved on some of the paths that reach the
  join but not on others is dropped at the end of each path that did not move
  it (after that path's own variables, and in an expression after its value is
  taken), and is moved after the join: using it before assigning it again is an
  error. There are no runtime drop flags. For a type with a `drop` method this
  runs the drop earlier than the end of the scope, on those paths.
- The state of every variable must agree at the end of a loop body (for the
  next iteration) and where a loop's `break`s and its exit join: a variable
  declared outside a loop and moved in one iteration but not assigned again
  before the next is an error, as is one moved before some `break`s only.
- Moves are not allowed inside `&&` and `||` operands or a `while` condition.

### 9.2 Drops

An owned value is dropped when its owner goes out of scope or is assigned a new
value, and owned temporaries are dropped at the end of their statement.
Variables are dropped in reverse order of declaration. Dropping a value drops
everything it owns: fields in reverse declaration order, then array elements
from first to last.

### 9.3 match and ownership

`match` on a place (a variable, field, element or borrow) borrows it: positional
or named fields of owned types are bound as `&T`, and of copy types as copies.
Through a shared borrow (the scrutinee is a `&T`), a `str` field is bound as a
view, `&str`, rooted where the scrutinee is: uncounted, and returnable through
a borrowed parameter (`fn name(e: &E): &str { match e { E.S(s) { return s }
... } }`). Matching a variable directly binds a `str` field as a borrow too
(it is owned, section 4.1); the arm writes `s.clone()` to keep a copy.
A `match` directly on a local variable of an owned closed type without a
`drop` method, where the variable is not used again (not in the arms, the
rest of the statement, a later statement, or a loop around the match that it
is declared outside of), consumes it as `match move(x)` would. In the same
way, `match h.f`, where `h` is such an unused local of a record type without
a `drop` method and `f` is of an owned closed type without one, consumes
`h.f` as `match move(h).f` would: `h`'s other fields are dropped there
(section 9.1).
`match` on any other expression (a call result, `move(x)`) consumes it: the
bindings own the fields, and fields not bound (or bound to `_`) are dropped at
the start of the arm, before its body runs; an arm naming several variants, like
`else`, drops the whole value there.

A path that ends in `return`, `break`, `continue`, `panic` or `exit` does not
take part in the join of section 9.1 (it drops nothing there).

### 9.4 Destructors

If a type has a `drop` method, dropping a value of that type first calls
`drop` with a mutable borrow, then drops the fields. This is how a wrapper
closes a C resource. A `drop` method may not move out of `self` or assign the
whole of `self`, and no interface member can be satisfied by it. A type that
holds borrows, or has a type parameter declared `borrow`, cannot have one.

Dropping a long chain of boxed values (a linked list) does not use stack depth
proportional to its length. This includes a chain whose `drop` method detaches
the rest of the chain into a local variable or a temporary
(`let c = replace(mut &self.next, None)`): what the method still owns when it
returns is dropped then, before the fields, as section 9.2 says, and without
nesting. It does not include a method that drops the rest of the chain before
its last statement (in an inner block, or by passing it to another function
that drops it): the rest of its body must run after that drop, so each node
needs a stack frame, and a long enough chain overflows the stack (exit 4).

Globals are dropped when `main` returns (not after `exit`). The set-once
globals of a module are dropped before those of the modules it imports
(directly or not; `std` last), and within a module in reverse order of
declaration; each is marked dropped before its value is dropped (section 5.2).
Copy globals are dropped after all of them, which runs no code (a copy type
has no `drop` method), so a drop method never reads a freed global.

## 10. Borrows

A borrow points into a value that is owned elsewhere. The compiler enforces
that a borrow is never used after what it points to is freed, with the
following rules, all checked within one function at a time.

A type *holds borrows* when it is a borrow or a slice, an array whose element
holds borrows, a value record or value closed type with a field that holds
borrows, an instance whose argument for a `borrow` type parameter holds
borrows, or a type parameter declared `borrow` (section 6.1).

1. **Second class.** A borrow, and any value of a type that holds borrows,
   may be a parameter, receiver, `let`, function result, field of a record
   or closed type (boxed or value: a recursive syntax tree may hold `&str`
   views of its source), array element, or type argument of a `borrow` type
   parameter; a value that holds borrows but is not itself a borrow may also
   be a `var` (rule 7). None may be a global, a constant, a closure's result
   (a closure may capture one), a task's argument or result, or a type
   argument of another type parameter.
2. **Roots.** Every borrow expression `&p` or `mut &p` has a root: the local
   variable or parameter that the place `p` starts from. Borrowing a global or
   a temporary that does not outlive the statement into a `let` is an error.
   What a `for` loop or a `match` statement binds from its own temporaries is
   rooted at the loop or match (section 7.7). A value built from both a
   temporary and variables keeps the variables as roots.
   A value that holds borrows has the roots of the borrows it holds: a value
   built from parts (a literal, an `append`, the branches of an `if` or
   `match` expression) has the roots of all of them; a borrow read from a
   field or element of such a value has that value's roots. Inside a
   function, what a parameter that holds borrows (or borrows such a value)
   holds is a root of its own, which messages call "what 'p' borrows".
   A string literal or `str` constant used as a `&str` has no root (section
   4.1): it adds none to a join and satisfies every rule below.
3. **Calls.** While a call's arguments are evaluated, the places it has
   already borrowed, or will move, are held, and so are the roots of a value
   holding borrows that it was already passed: a later argument, at any depth of
   nesting, may not mutably borrow, assign or move a place that overlaps a held
   one. `use(first(&xs), pop(mut &xs))` is an error. A borrow taken at the call
   (section 7.5) is not held while the arguments run; when it is taken it is
   held, and may not overlap another borrow or move of the same call unless
   both are shared. A shared read of a place
   held by a mutable borrow of an enclosing call is allowed
   (`m.put(k, m.get(&k)...)`). Two places overlap when one is a prefix of the
   other; any two indexes into the same array overlap. The same holding covers
   an operator's left operand and an index expression's array.
4. **Frozen roots.** While a `let` borrow, or a variable, parameter, `for`
   or `match` binding of a type that holds borrows, is live, its roots are
   frozen: they may not be assigned, moved, or mutably borrowed, and nothing
   under them may be assigned. A `let r = mut &p`, or a value holding a
   `mut &`, freezes its roots against any other use as well, except through
   it. A `for x in xs` loop freezes `xs` the same way for the loop body, and
   an iterating `for` freezes the iterator's roots.
   A `let` borrow of a place, and a `for` loop over one, freeze only that
   place: while `let s = &d.f` is live, `d.g` may be assigned or mutably
   borrowed, but `d.f`, anything under it, and `d` itself may not (places
   overlap as in rule 3). A `let` of a borrow given by an `if` or `match`
   expression freezes each place a branch borrows in the same way
   (`let to = if c { &cur.at } else { hi }` leaves `cur.started` writable); a
   branch that borrows through another borrow freezes that borrow's roots
   whole. Other freezes cover the whole root.
   A local variable is live from its declaration to its last use: while its
   name occurs later in its block (in a statement after the current one, or
   in the rest of the current statement; the right side of a plain
   assignment `p = e` no longer counts once `e` is evaluated), anywhere in a
   loop around the current point that it is declared outside of, or while
   something live borrows it (a `let q = &x`, a closure capturing it, a `for`
   loop over it). The other branches of an `if` or `match` statement do not
   count. Parameters, closures, `for` loops and their iterators freeze until
   the end of their scope.
5. **Results.** A function whose result holds borrows has as its *sources*
   the parameters (and receiver) that are or hold borrows. A result that is a
   plain borrow has at most one, and a `mut &` result exactly one, a `mut &`
   parameter. A function with several borrowed parameters whose result is a
   shared borrow has all of them as sources, as for a result holding borrows
   (`fn longer(a: &str, b: &str): &str`: the result borrows both arguments).
   A method whose receiver is a borrow and that returns a plain borrow has
   its receiver as its one source, whatever else it borrows: its other
   borrowed parameters are only read (`m.at(&k)` borrows `m`, not `k`). A function without sources may return only static borrows
   (string literals, constants, and the values of set-once globals, section
   5.2), and its result has no root. Every `return` (and every `try` that
   returns an `Err` holding borrows) must be rooted at its
   sources: at a borrowed parameter itself, written `return &p.f` or
   `return mut &p.f` (or a borrow returned by such a call), or, when that
   parameter holds borrows or borrows a value that does, at what it holds,
   never at the parameter itself. At the call site the result has the roots
   of the arguments passed for the sources (for the second kind, the roots of
   what they hold), and rule 4 applies to them while the result is in scope.
6. **Mutation.** Assigning through `p` or calling a `mut &Self` method on `p`
   requires `p` to be a `var`, a `var` parameter, or rooted at a `mut &`
   borrow.
7. **Variables.** A `var` of a type that holds borrows has one set of roots
   for its whole scope, given by the first value stored in it that holds
   borrows; every later store must have roots among them, and the roots must
   be declared before the variable, in its block or around it. The first such
   store inside a loop that the variable is declared outside of may not take a
   `var` as a root. A `var` may also have a shared borrow type (`var best:
   &str = &xs[0]`), with the same rule: the first value stored in it that
   borrows something (its initializer, or a later store if the initializer is
   static, such as `""`) gives its roots, every later store must borrow from
   them or be static, and while the `var` is live its roots are frozen whole
   (not just the place first borrowed). A `var` of a `mut &` type is an
   error.

A `match` on a place of an owned type whose arm binds a field as a borrow
freezes the place's root (rule 4) while the binding is live.

Rule 4 is not lexical: a borrow freezes its root until its last use, not
until the end of its block (`let parts = strings.split(&s, ","); use(parts);
s = next()` is allowed). Liveness is by name and statement, so it is
conservative: a later use in a branch that cannot run, or of another variable
of the same name, still counts.

## 11. Built-in functions

These are the only functions the compiler implements. Their names are
reserved, except `withCapacity`: declaring a top-level name that is one of the
others is an error (a module's own `withCapacity` is called instead of it). Everything else,
including `print`, `println`, string formatting and parsing, is in `std`.

| Function | Meaning |
|---|---|
| `len(a)` | length of an array or string, `int` |
| `append(mut &a, v)` | add `v` (moved) at the end of `a` |
| `pop(mut &a)` | remove and return the last element; stops the program if empty |
| `swap(mut &a, i, j)` | swap two elements of an array |
| `replace(mut &p, v)` | store `v` at place `p` and return the old value |
| `move(x)` | the value of local `x`, which is then moved |
| `array(n, v)` | `n` copies of `v`: copies of a copy value, clones of an owned one (section 4.7) |
| `withCapacity(n)` | an empty array with room for `n` elements before it grows (`n` rounded up to a power of two; negative stops the program, exit 2); its type is the array type expected where it is used (`var rows: []&str = withCapacity(n)`), so its elements may be views or of any type |
| `panic(msg)` | print `Lexell: panic: msg` and stop with exit code 12 |
| `assert(c)` | `panic("assertion failed")` with the line, when `c` is false |
| `exit(code)` | stop the program with `code`, without drops (and without the `LXL_CHECK` leak check) |
| `bytesGrow(mut &b, n)` | add `n` zero bytes to the end of the byte array `b`, with one check of its capacity, and return the index of the first (the length before); for writing a value of known size by index (`binary.setU32BE(b, bytesGrow(b, 4), v)`). Negative `n` stops the program, exit 2 |
| `strStatic(s)` | a copy of `s` whose bytes are never freed, like a literal's: copies and clones of it share them. For strings that live until the program exits (a compiler's names); it is not a leak for `LXL_CHECK` |

String and runtime intrinsics used by `std` (`strByte`, `strSlice`,
`strFromBytes`, `strToBytes`, `appendStr`, `intToStr`, `floatToStr`, `parseFloat`,
`writeFd`, `readFile`, `args`, `getenv`) are built-ins too; they are listed
with `std`, not here, because ordinary code calls the `std` wrappers. They are
not reserved: a module's own declaration of the same name wins. The two
library-only intrinsics, `intoPtr` and `fromPtr`, are in section 15.

## 12. C interop

```lxl
extern "sqlite3" fn sqlite3_open(path: &str, out: mut &ptr): i32
extern "c" fn getpid(): i32
```

An `extern` declaration names a C function and the library that provides it
(`"c"` for libc). `as "c_name"` gives the C name when the Lexell name differs:
`extern "c" fn cAbs(x: i32): i32 as "abs"`. An extern is always private to
the module that declares it (`pub extern` is an error): a module that needs C
exposes safe wrappers, such as an owned type with a `drop` method, never the
raw C function. Two extern declarations in a program with the same C name must have
the same parameter and result types; otherwise it is a compile error.
The C name (given by `as`, or the Lexell name) may not be one the program's own
C code defines: `main`, a name that starts with `rt_` or `lxl_` (the runtime;
its documented `lxl_` helpers for the library, such as `lxl_errno`, may be
named), or a name of the form the compiler generates (`f1_x`, `g1_x`, `k1_x`,
`gl1_x`, `S1_x`, `bk1_x`, `sl1`, `fn1`: a prefix, digits, and for the first six
an underscore).

Parameter and result types are limited to integers, `float`, `bool`, `ptr`,
`mut &ptr` and `mut &int`, a `&str` parameter and a `str` result; a parameter
may also be an array or a slice
of integers, `float` or `ptr` (`&[]T`, `mut &[]T`, `&[T]`, `mut &[T]`; `bool`
elements read-only), passed as a pointer to the elements and borrowed as for
any call (section 10): the pointer is valid during the call only, C gets no
length (pass `len(a)` as another argument), and with `mut` C may write the
elements. An empty array or slice passes a valid pointer, never NULL, to no
elements. A `str` result copies a NUL-terminated
`char *` the C function returns (a NULL result gives `""`); the C memory is
not freed. C only reads a string it is given, so a string parameter is
`&str` (a `str` parameter is an error: C cannot take ownership of a Lexell
string), borrowed as for any `&T` parameter (`f(s)` lends `s`). It is passed as
a NUL-terminated pointer valid for the call (the runtime copies the bytes
when the string is a substring without a NUL after it), and stops the program if it
contains a NUL byte (exit code 12). `strFromC(p: ptr): str` copies a
NUL-terminated C string. `ptr` is an ordinary copy type (a wrapper record may
hold one), but the only operations on it are `==`, `!=` and the built-in
`isNull(p)`; only extern functions and the built-in `nullPtr()`, which gives
the null pointer, create one. Neither `isNull` nor `nullPtr` is reserved: a
module's own declaration of the name wins.
Calls to extern functions are unchecked: wrap each in a function or a type
with a `drop` method that makes its use safe.

**Varargs.** `...` after the parameters declares a C variadic function:

```lxl
extern "c" fn printf(fmt: &str, ...): i32
printf("%s has %d items, %.2f each\n", name, i32(n), 2.5f)
```

A call passes the parameters, then any number of extra arguments of
integer types (not `i128` or `u128`), `float`, `bool`, `ptr` or `str`; a
borrow passes its value. An extra argument has its own type (an integer
literal is an `int`, a 64-bit `long` to C, so `%d` needs `i32(n)`; a
fractional literal must be an `f` literal, a `float`: `2.5f`); C's default argument promotions apply
(`byte`, `bool` and other integers narrower than `int` are passed as `int`,
`float` is a `double`); a `str` is a NUL-terminated copy as for a parameter.
The C format string is not checked. `...` is allowed only in an extern
declaration, after at least one parameter. Lexell's own output is buffered (and
flushed at the end of `main`, before C's at exit; output after that, from a
callback C calls at exit, is written at once): call `io.flushStdout()`
before C writes to stdout and `fflush` after, to keep the order of the lines.

**Callbacks.** An extern parameter of type `extern fn(T1, ...): R` is a C
function pointer:

```lxl
extern "c" fn qsort(base: ptr, n: int, size: int, cmp: extern fn(ptr, ptr): i32)
fn byByte(a: ptr, b: ptr): i32 { ... }
qsort(buf, n, 1, byByte)
```

Its parameter and result types are integers, `float`, `bool` and `ptr` (the
result may be left out); `extern fn` is allowed nowhere else. The argument is a
function value of type `fn(T1, ...): R`, the same types: a top-level
function (or a generic one's instance), not a closure and not an extern. C
calls it with the C calling convention while the extern call runs (or later,
if the C library keeps the pointer: a function value is valid for the whole
run). User data travels as a `ptr` argument, for C APIs that take one. A
callback may do anything a function may, call C included (the NUL-terminated
copies of `str` arguments are per call), and assign a global whose `str` the
extern call was passed (the call holds that value until it returns); a
`panic`, a runtime error or `exit` in it ends the program as anywhere else,
without returning to C. A callback
cannot reach the caller's locals: only arguments and globals, and a global
cannot be borrowed (section 5.2).

**Pure calls.** `pure` at the end of an extern declaration (like
`blocking`, not a keyword; the two may not be combined) is the declarer's
promise that the C function does no I/O, shares no state with anything (no
globals, no static buffers, no locale or `errno` it relies on afterwards) and
makes no callbacks: what it computes depends only on its arguments. A
`par.map` kernel may call such a function (section 16; otherwise kernels may
call only the C maths and the runtime's own helpers). The compiler cannot
check the promise.

```lxl
extern "c" fn labs(x: int): int pure
```

**Optional symbols.** `optional` at the end of an extern declaration (not a
keyword; may be combined with `blocking` or `pure`) marks a C function that may
be missing from the target library at compile/link time. In the native backend,
a missing optional symbol emits a warning instead of failing the build and
traps at runtime (exit code 12) if called; in the C backend it emits a weak
declaration and traps at runtime if the symbol resolves to `NULL`. When two
declarations name the same C function and one omits `optional`, the symbol is
required.

```lxl
extern "ssl" fn SSL_set_quic_tls_cbs(s: ptr, d: ptr, arg: ptr): i32 optional
```

**Blocking calls.** `blocking` at the end of an extern declaration, after
`as` (it is not a keyword), marks a C function that may take long: a query,
a file system call, a name lookup, a sleep:

```lxl
extern "sqlite3" fn sqlite3_step(st: ptr): i32 blocking
extern "c" fn usleepB(us: u32): i32 as "usleep" blocking
```

A call is written and typed like any extern call, and the C function gets
the same arguments; what changes is the thread it runs on (section 16).
While another task could run (one is runnable, or waits for a socket, a
timer or another blocking call), the calling task parks and the call runs
on a helper thread; otherwise it runs at once on the program's thread, as
an ordinary extern call does. Either way it is a call that can park: inside
`Shared.with` it stops the program with exit 13, at the call. The rules:

- A blocking extern takes no C function pointer (`extern fn` parameter) and
  is not variadic: C would call Lexell code on a helper thread, and Lexell code
  runs on the program's thread only. Both are compile errors. Two
  declarations of the same C function may differ in `blocking`.
- The arguments are the same as for any call, and they stay valid for the
  whole call although the task parks: they are values (integers, `float`,
  `bool`, `ptr`) copied for the call, or pointers into memory the call holds
  (a `str` argument's NUL-terminated copy, freed after the call; the
  elements of an array or slice argument, and the variable of a `mut &int`
  or `mut &ptr` argument, which the caller borrows for the call, as section
  10 requires of any call, so no task can move, resize or free them while
  it is parked). The C function's result is converted as for any call,
  after it returns, on the program's thread (a `str` result is copied there).
- `errno` is the calling task's: the helper thread starts the call with the
  task's `errno` and its `errno` after the call is the task's after it
  (`lxl_errno()` reads it).
- A blocking call is not a cancellation point: a task cancelled, or whose
  deadline passes, while its C function runs waits for the function to
  return (C code cannot be stopped safely), gets its result, and sees the
  cancellation at its next call that can park. A program can make the
  function return early: while a `task.onCancelCall(f, arg)` registration
  of the task lives (section 16), a cancellation or a passed deadline
  during the call makes the runtime call `f(arg)` once, on the program's
  thread, while the C function goes on running on its helper; `f` is one
  that the library documents as safe to call at the same time
  (`sqlite3_interrupt`, ODBC's `SQLCancel`), and the C function then
  returns with its own error. The task still waits for that return.
- The helper threads run only C code: the C function and a generated
  thunk that reads its arguments and stores its result. The C function must
  be safe to call from another thread than the one that made its other
  calls (most libraries allow that for an object used by one thread at a
  time; the task waits for each call, so its objects are).

## 13. Not in draft 1

Each of these is planned and is left out of draft 1 to keep the first
compiler small. None of them needs a change to the rules above.

- **Handles** (`^T`): generation-checked non-owning pointers.
- **Effects**: per-function summaries of what a call may free, which allow
  owned globals and borrows of them.
- **Templates** (sql, html): to be a desugaring onto a library protocol.
- **Concurrency beyond tasks**: tasks, futures, promises and shared values
  inside a process, parking sockets and timers, C calls on helper threads
  (`blocking`, section 12), and multi-process workers (`task.workers`) are in
  section 16 ([design/concurrency.md](design/concurrency.md)).
  Lexell code has no threads (the helper threads run only C) but for
  `par.map`'s pool, whose threads run only closures the compiler has proved
  pure (section 16): a shared-nothing decision, for safety and for
  performance.

## 14. Runtime errors

A stopped program prints `Lexell: <message> at <file>:<line>` to stderr and
exits with:

| Code | Cause |
|---:|---|
| 2 | out of memory, or a negative array length |
| 3 | index out of range (array or string), or `pop` on an empty array |
| 4 | stack overflow (too deep a recursion) |
| 5 | with `LXL_CHECK=1`: live objects at exit (a leak) |
| 10 | integer overflow, division by zero, bad shift count, lossy conversion |
| 12 | `panic` or `assert` |
| 13 | a task parked inside `Shared.with`, or a nested `with` on the same value (section 16) |
| 14 | deadlock: every task is parked, with no socket waited on and no timer pending (section 16) |
| 15 | `task.workers` cannot fork safely: the helper pool has started, another task exists, or the event loop holds a registration (section 16) |
| 16 | the CPU is not x86-64-v3: it lacks AVX2, BMI1, BMI2, FMA3, F16C, LZCNT, MOVBE, AVX or SSE4.1 (checked once at startup; the message names the feature and is the only output) |

Lexell programs run on x86-64-v3 CPUs: AVX2, BMI1, BMI2, FMA3, F16C, LZCNT and MOVBE, with SSE4.1 and AVX (Intel Haswell, 2013, AMD Excavator, 2015, or later). Both backends may use any of these instructions. The runtime checks the CPU once at startup (CPUID leaves 0, 1, 7 and 0x80000001; XGETBV for the OS's YMM state) and stops with code 16 and a line naming the missing feature.

For codes 13, 14 and 15 the location is the program's call of a `task`
function (its call site, section 15), and for code 13 the open `with` is
named as well:

    Lexell: a task parked inside Shared.with (the with at a.lxl:37) at a.lxl:41
    Lexell: Shared.with on a value whose with is already open (the with at a.lxl:30) at a.lxl:35
    Lexell: deadlock: every task is parked at a.lxl:41
    Lexell: task.workers while other tasks exist at a.lxl:52

In the first, 41 is the call that would park (`wait`, `task.all`,
`task.any`, `task.yield`, `task.sleep`, a `net` call that can park:
`accept`, `connect`, `read`, `write`, `writeStr`; or `task.scope` and
`task.scoped`, which park at their end) and 37 the innermost open `with`. In the second, 35 is the new
`with` and 30 the open one on the same value. In the third, 41 is the call
whose park found no runnable task; when the last runnable task finishes
instead, it is the call where that task's scope owner is parked.

## 15. Lang items

The compiler knows these names from the library: `fromFraction` (section
7.3), the variant names `Ok` and `Err` (section 7.6), and the four prelude
variants that may be written bare (`Some`, `None`, `Ok`, `Err`, section 4.4).
It knows two types from the library. `Shared` in the library module `task`
(section 16), declared there as `value record { p: ptr }`: a value of an
instance of it is an owned handle: `share()` or `clone()` calls the
runtime's `rt_sh_dup` on `p`, and dropping it `rt_sh_drop`, so that the value
is dropped with the last handle. It also knows `Rc` in `std`, what `rc T`
names (section 4.9). Everything else about tasks is library code.

`Where` in `std`, declared there as `value record { p: ptr }`, is a call
site: `p` points to the text `"file:line"` (the file's name and the line of
a call) in the program's static data, valid for the whole run; `w.toStr()`
gives the text and `w.cstr()` the pointer. A function or method declared in
a module loaded from a library root (the rule of the intrinsics below) whose
last parameter has type `Where` gets that argument implicitly: a direct call
of it (`f(...)`, `m.f(...)`, `x.method(...)`, `T.f(...)`, generic or not)
that writes one argument fewer than it declares passes the location of the
call expression. A call may also pass a `Where` explicitly, which is how a
library function hands its caller's location on (`task.all` calls
`f.wait(w)`). A call through a function value, a closure, an interface or a
type parameter's constraint cannot supply it (the call has no declaration to look at): it must pass it,
for example `here()`. `std.here(): Where` is such a function: it returns the
location of its own call, or the `Where` passed to it. A function of the
program (not a library) with a last parameter of type `Where` is an ordinary
function, so a program passes its own caller's location on by taking a
`Where` and calling `f.wait(w)`. Only `std` can build a `Where` (its field is
private); a program may use the type freely, as with the intrinsics.

Two intrinsics exist only in modules loaded from a library root (`std` and
modules imported by a bare name, not `./` or `../`); elsewhere their names
are ordinary identifiers, and a call of them is an error. Like an extern call
they are unchecked: a module that uses them takes responsibility for what
happens, as with an extern call (section 12), and no further restriction is
planned:

| Intrinsic | Meaning |
|---|---|
| `intoPtr(r)` | gives up the boxed record or closed value `r` (moved) as its pointer, a `ptr` |
| `fromPtr(p)` | takes ownership of the boxed value at `p`; its type is the expected type, a boxed record or closed type (`let c: Cell[T] = fromPtr(p)`) |

`task` keeps a task's argument and result and a `Shared` value in runtime
structures with them.

## 16. Tasks

The library module `task` (`lib/task.lxl`; `lib/README.md` lists its API)
runs concurrent tasks on one thread, as stackful coroutines scheduled
cooperatively (design/concurrency.md, stages C1a and C1b), with an event
loop for sockets (`net`) and timers. The rules the language relies on:

- Every task is started on a `task.Scope`, and `task.scope(f)` returns only
  when every task started on its scope has finished. `main` itself is the
  first task; no task outlives the call that opened its scope.
- `s.start(f, arg)` (and `s.spawn(f, arg)`, the same with no future) takes a
  plain function value `f: fn(A): T` and an owned
  argument `arg: A`. A `&fn` (a closure) and a borrow are rejected by the
  ordinary rules: a closure is not a `fn` value (section 4.6), and a borrow
  type, or a type that holds borrows, is not a type argument of `start`
  (section 10, rule 1). So a task reaches nothing of its starter's
  but what was moved into it: its own `Shared` handles, and `rc` handles
  (section 4.9) to values that never change.
- A task runs until it parks: it waits for an unfinished future (`wait`,
  `task.all`, `task.any`), calls `task.yield()` or `task.sleep(ms)`, makes a
  socket call that would block (`net`: it parks on `EAGAIN` until the socket
  is ready), or ends a scope with tasks still running. Each of these functions, and `with`, has a last parameter of
  type `Where` that a call leaves out (section 15): the stops below report the
  program's own lines with it (section 14). Then the next runnable task runs, first in, first out. A
  started task is runnable at once; it first runs when its starter parks.
  When no task is runnable, the scheduler waits (`epoll_wait`) until a
  socket is ready or the nearest timer is due, and makes the tasks waiting
  for them runnable; while tasks are runnable it also checks the sockets
  and timers, without waiting, every 64 switches. `main` parks like any
  task: a program needs no special mode to use sockets or timers. A task
  that never parks keeps every other task (and every socket) waiting.
- A call of a blocking extern (section 12) parks its task while the C
  function runs on one of a pool of helper threads, when another task could
  run meanwhile (one is runnable, or waits for a socket, a timer or another
  blocking call); otherwise the call runs on the program's thread. The pool
  starts with the first call that needs it: `LXL_HELPERS` threads (default
  4, at most 64; `0`: every call runs on the program's thread). More calls
  than helpers wait in a queue, first in, first out. A finished call wakes
  its task through the event loop. A task parked in a blocking call is not a
  deadlock: the program waits for the call. The helper threads end with the
  program; a call still running then is abandoned with them.
- The library's calls that reach the file system are blocking calls of the
  runtime's own helpers: `fs`'s `list`, `stat`, `lstat`, `exists`, `isDir`,
  `isFile`, `readlink`, `mkdir`, `remove`, `rename`, `symlink` and `chmod`
  (and what is built on them: `walk`, `mkdirAll`, `removeAll`, `realpath`),
  and `io`'s `read`, `write`, `appendTo`, opening a `Reader` or a `Writer`,
  and a `Reader`'s reads. So a slow disk or a network mount parks the one
  task, and each of these is a call that can park (not inside `with`). A
  `Writer`'s flush is not: a `Writer` flushes when it is dropped, which may
  be inside `with`. A blocking call of the runtime's helpers does not make a
  native program dynamically linked; a static program has no helper threads
  and runs them on the program's thread.
- Two switches of the native backend's event loop (design/lexdb.md 9.57 to
  9.65). io_uring, by default: socket reads (`net`'s `read`) and `fs`'s
  positioned file I/O go through a ring: each parked read queues a receive
  or a file operation, and the loop's wait is one `io_uring_enter` that
  submits them all. `LXL_URING=0`, or a kernel that does not set the ring
  up (before Linux 6.1, or io_uring disabled), gives epoll and the helper
  pool instead. Polling before sleeping: when the loop would sleep with
  tasks waiting for I/O, it first looks without waiting (never past the
  nearest timer), for a window that adapts to how soon events have come
  (up to 50 us, none when they come late; it stops when a blocking call
  finishes); `LXL_SPIN_US=N` polls a fixed N
  microseconds, `0` never, `aN` adapts up to N. Observable behaviour is the
  same either way; only CPU time and latency change.
- `par.map(xs, f)` (`lib/par.lxl`; design/parallel.md) gives what a loop of
  `f` over `xs` would, in order, computed on a pool of `LXL_PAR` threads
  (`par.threads()` returns the thread count it will use).
  The calling task parks until the items are done, and is not cancellable
  meanwhile. `f` must be written at the call (a closure or a named
  function) and may not change what it captures. Everything `f` can reach,
  after instantiation, must be a kernel: no I/O, no park, no `var` or
  `once` global, and no extern other than the maths functions, float
  bit-casts, and those declared `pure` (section 12). A call
  through a function value counts every function of its type whose address
  is taken. A function whose result is `never` may write to stderr and exit.
  Otherwise the call is a compile error naming the chain of calls. A trap in
  `f` stops the program as it would in a loop.
- `Future[T]` is owned (one place waits for it). Dropping it without
  waiting cancels its task; its scope still waits for the task to finish,
  and its result is dropped then.
- Cancellation is cooperative. A cancelled task runs on until it next parks
  or waits: every wait then gives `Err(Cancelled.Cancelled)` (`yield`
  included) unless what it waits for has already finished. `task.sleep` and
  the `net` calls of a cancelled task do nothing and return the error at
  once (`ECANCELED` for `net`), even when they would not park, so a loop of
  socket calls ends under load too. Cancelling a task
  cancels the tasks of the scopes it has open, and a task started by a
  cancelled task starts cancelled. Ending a scope is not cancellable: it
  waits for its tasks. A task is never stopped from outside, so its drops
  always run.
- A `Promise[T]` dropped without `complete` makes its future's `wait` give
  `Err(Cancelled.Abandoned)`. `complete` never parks.
- Deadlines: `task.within(ms, f)` runs `f` with a deadline `ms`
  milliseconds from now (the earlier one wins when it is nested; it is
  restored when `f` returns). Every call in `f` that can park, and in the
  tasks started during `f` (they inherit it), returns
  `Err(Cancelled.Timeout)` (`ETIMEDOUT` for `net`) once the deadline has
  passed: at once if it has passed, else by waking at the deadline. Like
  cancellation, an expired task's `sleep` and `net` calls do nothing, while
  a `wait` on a finished task still gives its result. A deadline is the
  task's, not a cancellation: the task's later calls outside `within` work
  again, and the work in `f` ends through its `Result`s. `within` itself
  does not park. The clock is `CLOCK_MONOTONIC`; timers fire in the order of
  their time, and those with the same time in the order they were set.
- `Shared[T]` is a counted handle to one value, which is dropped with the
  last handle. A handle is owned: `sh.share()` makes another (`clone()` does
  not apply: section 4.7), and passing one to a task moves it
  (design/owned-str.md). Tasks share one thread, so a `Shared` is for state
  that several tasks change, not for threads (`par.map` kernels may not use
  one). `sh.weak()` makes a `Weak[T]`, a handle that does not keep the value:
  `w.upgrade()` gives `Some(Shared[T])` while a `Shared` handle exists and
  `None` once the value was dropped; `w.share()` makes another weak handle.
  A `Weak` is how a value points back at what holds it (a parent, an owner,
  a master store) without a cycle of handles (section 4.9). `sh.with(f)`
  lends the value to `f` as `mut &T`, and is the only access. No other task runs during `with`: an operation that can park,
  called while any `with` is open, stops the program with exit 13 (the check
  is made whether or not the call would have parked), and so does a `with`
  on a value whose `with` is already open. `with` on different values may
  nest.
- A panic or any other runtime error in a task stops the program, as in
  `main`. Stack overflow in a task is exit 4: each task has its own 256 KiB
  stack with a guard page. `task.stackLeft()` gives the bytes the running
  task has left (main's: down to the process's stack limit), so that code
  that recurses as deep as its input can fail with an error of its own
  first. If every task is parked and no socket is waited
  on and no timer is pending, nothing can wake any of them: the program
  stops with a deadlock report, exit 14. A task parked in `sleep` or on a
  socket is not a deadlock, even when nothing will ever arrive; nor is a
  program with a signal bound to cancellation (`task.cancelOn`,
  `task.cancellable`), which is waiting for that signal.
- A write to a socket whose peer has closed is an error (`EPIPE` or
  `ECONNRESET`), never `SIGPIPE`.
- `task.onCancelCall(f: fn(ptr), arg: ptr): CancelCall` registers `f` for
  the calling task until the result is dropped. If the task is cancelled,
  or the deadline of an enclosing `within` passes, while it is parked in a
  blocking extern call (section 12), the task wakes, calls `f(arg)` once on
  the program's thread, and goes on waiting for the call, which is still
  running on its helper. `f` must be safe to run at the same time as that
  call and must not park. Registrations nest: the innermost of the task's
  counts. While a task has a registration and a deadline, its blocking
  calls run on a helper even when nothing else could run, so that the
  deadline can be seen.
- Signals (stage C2): `task.watchSignals(sigs)` takes the signals `sigs`
  (`SIGHUP`, `SIGINT`, `SIGQUIT`, `SIGUSR1`, `SIGUSR2`, `SIGTERM`, or any
  other from 1 to 64 that a program may handle -- the mask is 64 bits, so
  Linux's real-time signals (SIGRTMIN to SIGRTMAX: 34 to 64 under glibc) are
  included -- and one it may not, such as `SIGKILL` or `SIGSEGV`, is a
  panic) from their default action for good:
  from then on an arrival is an event of the loop. `task.waitSignal(sigs)`
  (which watches them too) parks until one of them arrives and gives its
  number; `task.terminated()` is `waitSignal` of `SIGTERM` and `SIGINT`. An
  arrival goes to every task waiting for that signal at the time; when none
  is, it is kept for the next wait (two arrivals before a wait are one). A
  task parked in `waitSignal` is not a deadlock. Cancellation and deadlines
  apply as to any park (`Err(Cancelled)`). The watched signals are blocked
  on the program's thread and read from a `signalfd` in the event loop; the
  helper threads block every signal.
- Signals as cancellation and an inbox (design/signals.md). No Lexell code
  runs in a signal handler; a signal is cancellation, an inbox message, or
  not needed (a child's end and a timer are waits).
  - `task.cancelOn(sigs)`: each of `sigs` cancels the root task from then
    on. When main then returns, the runtime restores the signal's default
    action and raises it after the drops have run, so the process dies of it
    (a parent sees "killed by"); an explicit `os.quit(code)` keeps its code.
    A second arrival of the signal while unwinding takes the default action
    at once. `task.cancelledBy()` is the signal, or 0.
  - `task.cancellable(sigs, f)`: while `f` runs, each of `sigs` cancels the
    running task's parks and the tasks of the scopes opened inside `f`, not
    the root; it gives `Err(Interrupted{sig})` once `f` returns, else
    `Ok(f())`, and the task is no longer cancelled afterwards (unless it was
    cancelled otherwise meanwhile). Calls nest; the innermost binding of a
    signal wins.
  - `task.checkpoint()`: `Err(Cancelled)` when the task is cancelled or past
    its deadline; it reads the signalfd without waiting at most once a
    millisecond, so a loop that never parks sees a signal.
  - `task.signals(sigs)`: an inbox (`recv` parks, `tryRecv` does not, `mask`
    for `io.poll`); arrivals of one signal before it is received merge, the
    lowest-numbered pending signal comes first; its drop restores the
    default actions. A signal has one owner: an inbox for a signal bound by
    `cancelOn` or another inbox, or `cancelOn` of an inbox's signal, panics.
  - `task.ignore(sig)` (SIG_IGN, kept across exec) and
    `task.defaultAction(sig)` end any watch of `sig`. `task.stopSelf()`
    stops the process as SIGTSTP's default action and returns after
    SIGCONT; `task.dieBySignal(sig)` flushes and dies of `sig`.
  - `io.waitReadable(fd)`, `io.waitWritable(fd)` and `io.poll(fds, ms,
    sigMask)` park on descriptors (and an inbox's signals), cancellably.
    `proc.adopt(pid)` makes a `Child` of a process the program forked
    itself. In such a child, `proc.afterFork()` (first) gives it its own
    event loop, so nothing it does changes the parent's epoll set or
    signalfd (the signal calls, `io.poll` and descriptor waits do it
    themselves on a new pid), and `proc.prepareExec()` (before exec) gives
    the watched signals their default action and unblocks every signal;
    other ignored signals stay ignored, for `proc.start` too.
    `Child.pidfd()`, `tryWait()` and `release()` serve daemons.
- Worker processes (stage C2): `task.workers(n, f)` forks `n` processes;
  process `i` runs `f(i)` (`f: &fn(int)`, a closure: it may capture what
  the program made before) and then ends with exit 0, or with the code of
  the runtime error that stopped it (a panic is 12, and so on). The calling
  process is their supervisor until all have ended, and runs no task
  meanwhile. Before the first fork the program's output is flushed, so
  nothing written before is written twice. A worker shares no memory with
  the supervisor or the other workers: each has a copy of what existed at
  its fork (copy on write). `task.workers` stops the program with exit 15
  (section 14) when it cannot fork safely: the helper pool or the par pool
  has started (threads exist), another task exists, or the event loop holds a
  registration (a socket that has been waited on, or a signal watch). A
  listener made before the call and not yet used is not a registration: it
  joins each worker's own event loop at its first `accept`, so the workers
  share one accept queue (the kernel wakes one of them per connection,
  `EPOLLEXCLUSIVE`). The supervisor (`task.workersWith(n, policy, f)` sets
  its `WorkerPolicy`):
  - does not restart a worker that exits with the policy's `fatalCode` (when
    not 0) before it called `task.workerReady()`: a refusal to start, not a
    crash. The others get `SIGTERM` and `Err(GaveUp)` is returned at once;
  - restarts a worker that crashed (ended by a signal, or with a code other
    than 0) after a backoff (100 ms, doubled for each crash in a row of that
    worker, at most 5 s); once more than `maxCrashes` (5) crashes happen
    within `windowMs` (10 s) it starts none again, sends the others
    `SIGTERM`, and returns `Err(GaveUp)` when they have ended. Only crashes
    of a worker that had not called `task.workerReady()` count toward
    `maxCrashes`: one that crashes after it marked itself ready is
    restarted with the same backoff, however often, so that a request that
    kills a server's worker cannot stop the server. `workerReady()` is
    false, and does nothing, outside a worker; the mark is the process's,
    and a restarted worker starts unready;
  - forwards `SIGTERM` and `SIGINT` to every worker and starts none again
    (a drain: a worker that watches them finishes its work; one that does
    not is ended by the signal). A second such signal from outside, or
    `drainMs` (default 0: no limit), sends `SIGKILL` to the workers left.
    A worker asks for the drain with `task.stopWorkers()`, which signals
    the supervisor; that request is never the second signal;
  - returns `Ok` with a `WorkerEnd` per worker (index, pid of its last
    process, exit code or signal, whether it ended in a drain, restarts).
  A worker dies with `SIGTERM` when its supervisor dies (`PR_SET_PDEATHSIG`).
  At its end a worker drops the program's globals, as the end of `main`
  does (set-once globals with their drop methods, then the others). With
  `LXL_CHECK=1` it then checks that the objects it made are freed (exit 5
  otherwise): the live objects must not be more than at its fork, whose
  objects are the supervisor's.
