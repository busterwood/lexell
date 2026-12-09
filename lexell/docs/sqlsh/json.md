# SQL/JSON reference

`sqlsh` supports full SQL/JSON querying over `read_json(path)`, `read_jsonl(path)`, text columns from `lines`/`grep`/`read_csv`/`exec`, or literal JSON strings — combining PostgreSQL-style operators, SQL:2016/2023 constructors & extractors, `JSON_TABLE`, JSONPath, and JSON aggregates.

---

## 1. Reading JSON & JSONL files

| Function | Input shape | Output |
|---|---|---|
| `read_json(path)` | JSON object `{...}` | 1 row with one column per top-level key |
| `read_json(path)` | JSON array of objects `[{...}, ...]` | N rows with union of keys across elements |
| `read_jsonl(path)` | Newline-delimited JSON objects | N rows (one per line) |

Nested objects and arrays remain JSON text values so you can drill into them with `->`, `->>`, `JSON_VALUE`, `JSON_QUERY`, or expand them with `JSON_TABLE` / `json_array_elements`.

---

## 2. Operators & `IS JSON` predicates

| Operator / Predicate | Meaning | Example |
|---|---|---|
| `doc -> 'key'` / `doc -> 0` | Extract JSON field or array element (returns JSON) | `meta -> 'tags' -> 0` |
| `doc ->> 'key'` / `doc ->> 0` | Extract JSON field or array element as text | `scripts ->> 'test'` |
| `doc #> '{a,b,0}'` | Extract nested path as JSON | `cfg #> '{db,host}'` |
| `doc #>> '{a,b,0}'` | Extract nested path as text | `cfg #>> '{db,host}'` |
| `a @> b` | JSON containment (`a` contains `b`) | `tags @> '["linux"]'` |
| `doc ? 'key'` | Key exists in object (or string element exists in array) | `meta ? 'deprecated'` |
| `expr IS [NOT] JSON [VALUE \| OBJECT \| ARRAY \| SCALAR] [WITH UNIQUE KEYS]` | Validate JSON syntax, kind, and key uniqueness | `line IS JSON OBJECT WITH UNIQUE KEYS` |

---

## 3. SQL:2016/2023 JSON functions

### `JSON_VALUE`, `JSON_QUERY`, `JSON_EXISTS`

```text
JSON_VALUE( doc, path [ PASSING expr AS name [, ...] ]
            [ RETURNING type ]
            [ { NULL | ERROR | DEFAULT expr } ON EMPTY ]
            [ { NULL | ERROR | DEFAULT expr } ON ERROR ] )

JSON_QUERY( doc, path [ PASSING expr AS name [, ...] ]
            [ RETURNING type ]
            [ { WITHOUT | WITH [ CONDITIONAL | UNCONDITIONAL ] } [ ARRAY ] WRAPPER ]
            [ { KEEP | OMIT } QUOTES [ ON SCALAR STRING ] ]
            [ { NULL | ERROR | EMPTY ARRAY | EMPTY OBJECT | DEFAULT expr } ON EMPTY ]
            [ { NULL | ERROR | EMPTY ARRAY | EMPTY OBJECT | DEFAULT expr } ON ERROR ] )

JSON_EXISTS( doc, path [ PASSING expr AS name [, ...] ]
             [ { FALSE | TRUE | ERROR } ON ERROR ] )
```

```sql
FROM read_jsonl('events.jsonl')
WHERE JSON_EXISTS(payload, '$.metrics[*] ? (@.latency > $lim)' PASSING 250 AS lim)
SELECT id,
       JSON_VALUE(payload, '$.service' RETURNING text) AS svc,
       JSON_VALUE(payload, '$.status' RETURNING int DEFAULT 0 ON EMPTY) AS code,
       JSON_QUERY(payload, '$.tags[*]' WITH ARRAY WRAPPER) AS tags;
```

### `JSON_OBJECT` and `JSON_ARRAY`

```text
JSON_OBJECT( [ KEY ] k VALUE v [, ...] [ { NULL | ABSENT } ON NULL ] [ WITH UNIQUE KEYS ] )
JSON_ARRAY( [ expr [, ...] ] [ { NULL | ABSENT } ON NULL ] )
```

```sql
FROM processes
ORDER BY rss_bytes DESC
LIMIT 5
SELECT JSON_OBJECT(
    'pid'  VALUE pid,
    'comm' VALUE comm,
    'rss'  VALUE human_bytes(rss_bytes)
    ABSENT ON NULL
) AS proc_json;
```

### `JSON_TABLE`

Expands a JSON document into relational columns right in the `FROM` clause (and works as a correlated lateral source via comma or `JOIN ... ON true`):

```text
JSON_TABLE (
    doc, path [ PASSING expr AS name [, ...] ]
    COLUMNS (
        col_name FOR ORDINALITY
      | col_name type [ FORMAT JSON ] [ { WITHOUT | WITH [ CONDITIONAL | UNCONDITIONAL ] } [ ARRAY ] WRAPPER ]
          [ PATH 'jsonpath' ] [ ... ON EMPTY ] [ ... ON ERROR ]
      | col_name type EXISTS PATH 'jsonpath'
      | NESTED [ PATH ] 'jsonpath' COLUMNS ( ... )
    )
    [ { NULL | ERROR } ON ERROR ]
) [ [ AS ] alias ]
```

```sql
WITH doc AS (
    SELECT '{"team":"core","members":[{"name":"Ada","role":"lead"},{"name":"Lin","role":"dev"}]}' AS j
)
FROM doc,
     JSON_TABLE(doc.j, '$.members[*]' COLUMNS (
         idx  FOR ORDINALITY,
         name TEXT PATH '$.name',
         role TEXT PATH '$.role'
     )) jt
SELECT doc.j->>'team' AS team, jt.idx, jt.name, jt.role;
```

```text
 team │ idx │ name │ role
──────┼─────┼──────┼──────
 core │   1 │ Ada  │ lead
 core │   2 │ Lin  │ dev
(2 rows)
```

---

## 4. Set-returning, JSONPath, mutation & aggregate helpers

| Function | Kind | Description |
|---|---|---|
| `json_each(doc)` / `json_each_text(doc)` | TVF | Expand top-level object into `(key, value)` rows (`jsonb_each*` aliases) |
| `json_array_elements(doc)` / `..._text(doc)` | TVF | Expand JSON array into `(value)` rows (`jsonb_array_elements*` aliases) |
| `json_object_keys(doc)` | TVF | Top-level keys of a JSON object (`jsonb_object_keys`) |
| `jsonb_path_query(doc, path [, vars])` | TVF | One `(value)` row per JSONPath match |
| `jsonb_path_exists(doc, path [, vars])` | Scalar | Boolean whether JSONPath matches |
| `jsonb_path_match(doc, path [, vars])` | Scalar | Evaluate boolean JSONPath predicate |
| `jsonb_path_query_first(doc, path [, vars])` | Scalar | First JSONPath match (or `NULL`) |
| `jsonb_path_query_array(doc, path [, vars])` | Scalar | All JSONPath matches as a JSON array |
| `json_get(doc, k1 [, k2...])` | Scalar | Shorthand path extraction |
| `json_type(doc)` / `json_typeof(doc)` | Scalar | JSON type (`object`, `array`, `string`, `number`, `boolean`, `null`) |
| `json_array_length(doc)` | Scalar | Element count of a JSON array |
| `json_strip_nulls(doc)` | Scalar | Recursively strip `null` object fields |
| `json_pretty(doc)` | Scalar | Indented pretty-printed JSON string |
| `jsonb_set(doc, path_arr, new_val [, create_missing])` | Scalar | Return JSON with value replaced at path |
| `json_build_object(k1, v1, ...)` / `json_build_array(...)` | Scalar | Variadic constructors (`jsonb_build_*` aliases) |
| `json_agg(expr)` / `jsonb_agg(expr)` | Aggregate | Collect group/window/match values into a JSON array |
| `json_object_agg(k, v)` / `jsonb_object_agg(k, v)` | Aggregate | Collect `(key, value)` pairs into a JSON object |

**Supported JSONPath syntax:** `$` root, `@` current item, `.key`, `."quoted"`, `.*`, `[i]`, `[i to j]`, `[*]`, `..key` recursive descent, filter predicates `? (@.price > $min && @.active == true)`, and methods `.type()`, `.size()`, `.double()`, `.ceiling()`, `.floor()`, `.abs()`, `.keyvalue()`.
