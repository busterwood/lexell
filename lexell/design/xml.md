# XML for Lexell

Status: design & implementation, 2026-12-09 (branch `feat/xml`). The library is
`lib/xml.lxl` ([user guide](../docs/lib/xml.md)), tested by
`lib/tests/run/xml_*.lxl` and `tests/xmlsuite.py`, and benchmarked by
`bench/xml/bench.py`. No language change was needed.

## 0. Goal

`import "xml"` provides strict **XML 1.0 (5th Edition)** and **XML Namespaces
1.0** parsing, navigation, construction, and streaming serialization.

Instead of copying Go's `encoding/xml` (v1) — whose loose parsing, struct-tag
namespace fragility, manual token-depth boilerplate, and missing prefix
control led Go toward a v2 `xmltext` redesign — Lexell's XML module takes its
core ideas from Rust's XML ecosystem (`roxmltree`, `quick-xml`, `xmlparser`),
adapted to Lexell's ownership and borrow-class value types:

1. **Streaming pull `Parser`** (`quick-xml` `NsReader` / `xmltext`-style):
   consumer-driven `next()`, automatic lexical `xmlns` scope tracking, plus
   `readText()` and `skipElement()` helpers that eliminate manual depth state
   machines.
2. **Flat arena read-only DOM (`Doc` + borrow-class `Node`)**
   (`roxmltree`-style): contiguous `i32`-indexed `[]RawNode`, `[]RawAttr`,
   `[]NsDecl`, and deduplicated `[]QName` arenas with zero-allocation `Node` handles (`value record { doc: &Doc; id: int }`)
   and zero-copy traversal iterators (`children`, `elementChildren`,
   `descendants`, `ancestors`).
3. **Copy-on-write `Element` builder & streaming `Writer[W: Sink]`**:
   fluent construction (`element`, `withAttr`, `withNs`, `withChild`,
   `withText`), `doc.toElement(node)` for round-trip editing, and automatic
   escaping / CDATA `]]>` splitting / comment `--` sanitization.
4. **Secure by default** (`defusedxml` / `roxmltree` lesson): external entities
   (XXE) are never resolved, `parseNoDtd()` forbids `<!DOCTYPE>` outright,
   internal entity expansions are bounded by depth/count/byte budgets (blocking
   Billion Laughs and cycles), and element depth, attribute count, and node
   count are bounded.

```lxl
import "xml"

let doc = try xml.parse(`<catalog><book id="1"><title>Lexell</title></book></catalog>`)
let root = doc.root().unwrap()
println(root.path(&["book", "title"]).unwrap().text())  // Lexell

let el = (xml.element("server")
    .withNs("", "urn:cfg")
    .withAttr("env", "prod")
    .withChild(xml.element("port").withText("8080")))
println(el.pretty())
```

## 1. Layers and Data Model

### Layer 1: Streaming Pull `Parser`
- `xml.parser(src: &str)` / `xml.parserWith(src: &str, opts: &ParseOptions)`
- `Event` (`Decl`, `DocType`, `StartElement`, `EmptyElement`, `EndElement`,
  `Text`, `CData`, `Comment`, `PI`) with `QName { ns, prefix, local, raw }`,
  `attrs: []Attr`, `nsDecls: []NsDecl`, and `Span { line, col, offset }`.
- `readText()` consumes character data and CDATA inside the active
  `StartElement` up to its matching `EndElement` (rejecting nested child
  elements). `skipElement()` skips a subtree while keeping the tag and
  namespace stacks balanced. `resolvePrefix(prefix)` resolves active bindings.

### Layer 2: Arena DOM (`Doc` & `Node`)
- `Doc` stores `nodes: []RawNode`, `attrs: []RawAttr`, `nsDecls: []NsDecl`, and
  deduplicated `qnames: []QName` in flat contiguous arrays (`node 0` is `NodeKind.Root`).
- `Node` is a 16-byte borrow-class `value record { doc: &Doc; id: int }`,
  giving `children()`, `elementChildren()`, `descendants()`, `ancestors()`,
  `child(tag)`, `childNs(ns, local)`, `find(tag)`, `findAll(tag)`, `path(&[...])`,
  `attr(name)`, `attrNs(ns, local)`, `lookupNs(prefix)`, `rawText()` (zero-copy
  view when a single `Text` node), `ownText()`, and `text()`.

### Layer 3: Copy-on-Write `Element` & `Writer[W: Sink]`
- `Element` wraps `rc ElementBox`, so `clone()` is O(1) and mutators
  (`setAttr`, `removeAttr`, `addElement`, `addText`, ...) call `unshare()`.
- `Writer[W: Sink]` accepts `io.Writer` or `xml.Buf` (`newBuf()`), tracking open
  tags (`open`, `openAttrs`, `empty`, `elem`, `close`, `closeAll`) and writing
  `Doc`, `Node`, and `Element` values in compact or indented form.

## 2. XML 1.0 & Encoding Compliance

- **Encodings:** UTF-8 (with optional BOM stripping), UTF-16LE/BE BOM
  auto-detection and decoding, plus `ISO-8859-1` and `Windows-1252` via
  `codepage`. BOM vs `<?xml encoding="..."?>` mismatches are rejected.
- **Characters & Names:** Enforces XML 1.0 §2.2 `Char` ranges (rejecting NUL,
  disallowed C0 controls, surrogates, `U+FFFE`/`U+FFFF`, and invalid UTF-8
  both literally and in `&#...;` references) and XML 1.0 5th Edition §2.3
  `NameStartChar` / `NameChar`.
- **Normalization:** `\r\n` and standalone `\r` normalize to `\n` (§2.11);
  attribute whitespace (`\t`, `\n`, `\r`) normalizes to `' '` while preserving
  character references like `&#10;`; non-CDATA attributes declared in
  `<!ATTLIST>` normalize leading/trailing/repeated spaces (§3.3.3).
- **Internal DTD Subset:** Parses `<!ENTITY>`, `<!ELEMENT>`, `<!ATTLIST>`, and
  `<!NOTATION>` syntax cleanly; expands internal general entities with cycle
  detection, §4.3.2 balanced-entity checks, and strict anti-bomb limits; rejects
  external entity references (`ErrorKind.ExternalEntity`).

## 3. Tests

- `lib/tests/run/xml_parse.lxl`: XML 1.0 grammar, prolog/epilog, BOM &
  encodings, CR/CRLF & attribute normalization, internal DTD entities (including
  markup entities), Unicode names, and well-formedness error cases.
- `lib/tests/run/xml_dom_ns.lxl`: arena DOM traversal/queries, XML Namespaces
  1.0 (`xmlns`, `xmlns=""`, `xml` reserved prefix, unprefixed attributes,
  expanded duplicate attributes, `namespaces: false`).
- `lib/tests/run/xml_stream_write.lxl`: pull `Parser` (`readText`,
  `skipElement`, `resolvePrefix`), copy-on-write `Element`, `doc.toElement`,
  streaming `Writer[W: Sink]`, CDATA `]]>` splitting, and round-trips.
- `lib/tests/run/xml_security.lxl`: Billion Laughs, cyclic entities, XXE
  (`SYSTEM`/`PUBLIC` in content and attributes), `parseNoDtd()`, unbalanced
  entity expansions, disallowed characters, and depth/attr/node limits.
- `tests/xmlsuite.py`: runs against the official **W3C / OASIS XML Conformance
  Test Suite (`xmlconf`)**:
  - **Result (native, `LXL_CHECK=1`):** **1,488 / 1,488 passed** (0 failed, 0
    crashed; 939 external-entity / non-5th-edition / XML 1.1 / `invalid` /
    `error` cases skipped).
