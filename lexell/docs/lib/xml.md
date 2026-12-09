# `xml`: XML 1.0 and Namespaces 1.0

`import "xml"` provides strict **XML 1.0 (5th Edition)** and **XML Namespaces 1.0** parsing, traversal, construction, and streaming serialization.

The module is organized around three complementary layers inspired by Rust's `roxmltree` and `quick-xml` (and Go's `xmltext` v2 redesign rather than Go's `encoding/xml` v1):

1. **Arena DOM (`Doc` and borrow-class `Node`)** — `parse` and `parseWith` store nodes, attributes, and namespace declarations in flat contiguous arrays and expose lightweight, zero-allocation `Node` handles (`value record { doc: &Doc; id: int }`) with zero-copy traversal iterators.
2. **Streaming Pull `Parser`** — `parser` and `parserWith` yield `Event`s on demand with automatic lexical `xmlns` scope tracking, plus `readText()` and `skipElement()` helpers so consumers never write manual depth-counting state machines.
3. **Copy-on-Write `Element` Builder & Streaming `Writer[W: Sink]`** — fluent in-memory XML construction (`element`, `withAttr`, `withNs`, `withChild`, `withText`, `doc.toElement`) and streaming serialization over `io.Writer` or `xml.Buf`.

---

## Quick start (Arena DOM)

```lxl
import "xml"

fn main() {
    let src = `<catalog>
        <book id="1"><title>Lexell &amp; Systems</title><price>29.99</price></book>
        <book id="2"><title>XML in Practice</title><price>19.50</price></book>
    </catalog>`

    let doc = xml.parse(src).unwrap()
    let root = doc.root().unwrap()
    for book in root.elementChildren() {
        let id = book.attr("id").unwrap()
        let title = book.child("title").unwrap().text()
        let price = book.child("price").unwrap().text()
        println($"{id}: {title} (${price})")
    }
}
// expect: 1: Lexell & Systems ($29.99)
// expect: 2: XML in Practice ($19.50)
```

### Arena DOM types and methods

- **`xml.parse(src: &str): Result[Doc, Error]`** / **`xml.parseWith(src: &str, opts: &ParseOptions): Result[Doc, Error]`**
- **`doc.root(): Option[Node]`** returns the document's root element; **`doc.document(): Node`** returns the synthetic document root (`NodeKind.Root`) so top-level comments and processing instructions are also reachable. **`doc.nodeCount(): int`** returns the total nodes in the arena.
- **`Node`** (borrow-class `value record` — copyable, zero heap allocations):
  - **Kind & position:** `id()`, `kind()` (`Root`, `Element`, `Text`, `Comment`, `PI`), `isRoot()`, `isElement()`, `isText()`, `isComment()`, `isPI()`, `span()`.
  - **Names & namespaces:** `tag()` (local name), `rawTag()` (qualified name as written), `prefix()`, `ns()` (resolved namespace URI), `qname()`, `target()` (PI target), `hasTag(local)`, `hasTagNs(ns, local)`, `lookupNs(prefix)` (walks ancestors), `nsDecls()`.
  - **Attributes:** `attrs()`, `attrCount()`, `attr(name)` (matches raw name or unnamespaced local name), `attrNs(ns, local)`, `hasAttr(name)`.
  - **Text:**
    - `rawText(): Option[&str]` — borrowed zero-copy view for a `Text`/`Comment`/`PI` node, or an `Element` with a single `Text` child.
    - `ownText(): str` — concatenated direct `Text` children only.
    - `text(): str` — concatenated text of all descendant `Text` nodes.
  - **Navigation & queries:** `parent()`, `firstChild()`, `lastChild()`, `firstElementChild()`, `lastElementChild()`, `prevSibling()`, `nextSibling()`, `prevElementSibling()`, `nextElementSibling()`, `children()`, `elementChildren()`, `descendants()`, `ancestors()`, `child(tag)`, `childNs(ns, local)`, `childrenNamed(tag)`, `find(tag)`, `findNs(ns, local)`, `findAll(tag)`, `path(&["a", "b", "c"])`.

---

## XML Namespaces 1.0

Namespaces are enabled by default (`ParseOptions.namespaces = true`):

- Default namespaces (`xmlns="urn:..."`) bind elements (`ns()`), and `xmlns=""` unbinds the default namespace for its subtree.
- **Unprefixed attributes never inherit the default namespace** (`attr.name.ns == ""`), per XML Namespaces 1.0.
- The `xml` prefix is implicitly bound to `xml.XML_NS` (`http://www.w3.org/XML/1998/namespace`), and `xmlns` declarations carry `xml.XMLNS_NS`.
- Unbound prefixes (`UnboundPrefix`), invalid `xml`/`xmlns` rebindings (`InvalidNamespace`), and duplicate expanded `(ns, local)` attributes (`DuplicateAttr`) are rejected.
- Set `opts.namespaces = false` to parse colons as literal characters in raw tag and attribute names.

```lxl
import "xml"

fn main() {
    let src = `<feed xmlns="http://www.w3.org/2005/Atom" xmlns:m="urn:meta">
        <entry xml:lang="en"><m:score value="99"/></entry>
    </feed>`

    let doc = xml.parse(src).unwrap()
    let root = doc.root().unwrap()
    let entry = root.childNs("http://www.w3.org/2005/Atom", "entry").unwrap()
    let score = entry.childNs("urn:meta", "score").unwrap()
    println(entry.attrNs(xml.XML_NS, "lang").unwrap())
    println(score.attr("value").unwrap())
}
// expect: en
// expect: 99
```

---

## Streaming Pull `Parser`

For multi-megabyte documents or selective subtree skipping without building a DOM, use `xml.parser(src)` or `xml.parserWith(src, &opts)`:

```lxl
import "xml"

fn main() {
    let src = `<items xmlns:x="urn:x">
        <ignored><deep><nested/></deep></ignored>
        <item id="7">hello <![CDATA[world]]></item>
    </items>`

    var p = xml.parser(src)
    while true {
        match p.next().unwrap() {
            None { break }
            Some(ev) {
                if ev.kind == xml.EventKind.StartElement {
                    if ev.name.local == "ignored" {
                        p.skipElement().unwrap()
                    } else if ev.name.local == "item" {
                        println(p.readText().unwrap())
                    }
                }
            }
        }
    }
}
// expect: hello world
```

- **`EventKind`**: `Decl`, `DocType`, `StartElement`, `EmptyElement`, `EndElement`, `Text`, `CData`, `Comment`, `PI`.
- **`p.readText()`**: consumes character data and CDATA inside the current open `StartElement` until its matching `EndElement` (skipping comments/PIs and rejecting nested child elements).
- **`p.skipElement()`**: skips the current open element and all descendants while keeping the tag and namespace stacks balanced.
- **`p.resolvePrefix(prefix)`**: looks up a namespace prefix in the active lexical scope.

---

## Building and Writing XML (`Element` & `Writer[W: Sink]`)

`Element` is a copy-on-write tree builder backed by `rc ElementBox`. `clone()` shares in O(1) and mutations (`setAttr`, `removeAttr`, `addElement`, `addText`, ...) call `unshare()`. For zero-DOM streaming output to `io.Writer` or `xml.Buf`, use `xml.writer` / `xml.writerWith`.

```lxl
import "xml"

fn main() {
    let el = (xml.element("server")
        .withNs("", "urn:cfg")
        .withAttr("env", "prod")
        .withChild(xml.element("port").withText("8080"))
        .withChild(xml.element("note").withCData("a]]>b")))
    println(el.toStr())

    var w = xml.writerWith(xml.newBuf(), &xml.compact())
    w.writeDecl("1.0", "UTF-8", None)
    w.openAttrs("list", &[xml.attr("n", "1")])
    w.elem("item", "A & B")
    w.closeAll()
    println(w.sink().toStr())
}
// expect: <server xmlns="urn:cfg" env="prod"><port>8080</port><note><![CDATA[a]]]]><![CDATA[>b]]></note></server>
// expect: <?xml version="1.0" encoding="UTF-8"?><list n="1"><item>A &amp; B</item></list>
```

- **`doc.toElement(node)`**: converts any `Element` node from a parsed `Doc` into a mutable copy-on-write `Element` for editing and re-serialization (`writeElement` / `writeElementTo`).
- **Write presets:** `xml.writeDefaults()` / `xml.pretty()` (2-space indent, `selfClose: true`), `xml.compact()` (no extra whitespace), `xml.writeWithDecl()` (adds `<?xml version="1.0" encoding="UTF-8"?>`).
- **Safe emission:** escapes `&`, `<`, `"`, `\n`, `\r`, `\t` in attributes, escapes `&`, `<`, and `]]>` in text, splits `]]>` across adjacent CDATA sections, and sanitizes `--` / trailing `-` in comments.

---

## Encodings, Normalization, and Security Defaults

- **Character encodings:** UTF-8 (with optional BOM stripping), UTF-16LE/BE BOM auto-detection and decoding, plus `ISO-8859-1` and `Windows-1252` when declared in `<?xml encoding="..."?>` (BOM/declaration conflicts are rejected).
- **Line & attribute normalization:** `\r\n` and standalone `\r` normalize to `\n` (§2.11); literal whitespace in attribute values normalizes to `' '` while character references (`&#10;`, `&#x9;`) preserve literal characters; non-CDATA attributes declared in `<!ATTLIST>` normalize leading/trailing/repeated spaces (§3.3.3).
- **Security by default:**
  - External entities (`SYSTEM` / `PUBLIC`) are **never fetched or resolved** (`ErrorKind.ExternalEntity`).
  - Use **`xml.parseNoDtd()`** to reject `<!DOCTYPE ...>` declarations outright (`defusedxml`-style).
  - Internal `<!ENTITY>` expansions enforce cycle detection (`CyclicEntity`), §4.3.2 balanced-tag checks, and default budgets (`maxEntityDepth: 8`, `maxEntityExpansions: 10000`, `maxExpandedBytes: 1048576`), blocking Billion Laughs and quadratic expansion bombs.
  - Structural limits guard against resource exhaustion: `maxDepth` (256), `maxAttrs` (4096), `maxNodes` (10,000,000), `maxNameLen` (65,536).

---

## Conformance and Design

- **Tests:** [lib/tests/run/xml_*.lxl](../../lib/tests/run/xml_parse.lxl) and [tests/xmlsuite.py](../../tests/xmlsuite.py) (W3C / OASIS XML Conformance Test Suite).
- **Design rationale & benchmarks:** [design/xml.md](../../design/xml.md) and [bench/xml/bench.py](../../bench/xml/bench.py).
