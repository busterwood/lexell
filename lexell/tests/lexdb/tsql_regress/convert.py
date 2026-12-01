#!/usr/bin/env python3
"""Translates core SQL tests from PostgreSQL's src/test/regress into T-SQL scripts.

Reads PostgreSQL's src/test/regress/sql/*.sql and data/*.data and writes:
  <out>/sql/<test>.sql   GO-separated T-SQL batches
  <out>/schedule.txt     test order (test_setup first, then parallel_schedule order)
  <out>/convert_stats.tsv per-test statement counts (kept / skipped)

The goal is a high-signal, SQL-Server-valid SQL regression suite derived from
PostgreSQL's battle-tested edge-case queries (types, arithmetic, strings, joins,
subqueries, aggregates, grouping sets, window functions, CTEs, DML, MERGE,
constraints, foreign keys, views, identity, computed columns, transactions,
temp tables, sequences, alter table, JSON).
"""
import argparse
import os
import re
import sys

CORE_TESTS = [
    # Setup fixtures
    'test_setup',
    # Scalar types & expressions
    'boolean', 'char', 'varchar', 'text', 'int2', 'int4', 'int8',
    'float4', 'float8', 'bit', 'numeric', 'uuid', 'money',
    'strings', 'numerology', 'date', 'time', 'timestamp', 'timestamptz',
    'expressions', 'comments',
    # DDL & constraints
    'insert', 'create_table', 'create_index', 'create_view', 'create_schema',
    'create_procedure', 'create_function_sql', 'constraints', 'triggers',
    'drop_if_exists', 'updatable_views',
    # Query engine
    'select', 'select_into', 'select_distinct', 'select_implicit', 'select_having',
    'subselect', 'union', 'case', 'join', 'join_hash', 'aggregates', 'groupingsets',
    'window', 'with', 'limit', 'update', 'delete', 'merge', 'returning',
    # Transactions, locks, identity, computed cols, FK, temp, alter, sequences, JSON
    'transactions', 'lock', 'identity', 'generated_stored', 'generated_virtual',
    'select_views', 'foreign_key', 'temp', 'truncate', 'alter_table', 'sequence',
    'collate', 'misc_functions',
    'json', 'sqljson', 'sqljson_queryfuncs', 'sqljson_jsontable',
]

# ---------- SQL Lexer ----------

TOKEN_RE = re.compile(
    r"""(?P<WS>\s+)
      | (?P<LCOMMENT>--[^\n]*)
      | (?P<BCOMMENT>/\*)
      | (?P<ESTR>[Ee]'(?:''|\\.|[^'\\])*')
      | (?P<BSTR>[BbXx]'(?:''|[^'])*')
      | (?P<STR>'(?:''|[^'])*')
      | (?P<QIDENT>"(?:""|[^"])*")
      | (?P<DOLLAR>\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$)
      | (?P<OP>::|\|\||!=|<>|<=|>=|->|->>|\#>|\#>>|@>|<@|\?\||\?&|<<|>>|&&|\^\^|~\*|!~\*|!~|~)
      | (?P<NUM>(?:0[xX][0-9A-Fa-f_]+|0[oO][0-7_]+|0[bB][01_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d[\d_]*)?|\.\d[\d_]*(?:[eE][+-]?\d[\d_]*)?))
      | (?P<IDENT>[A-Za-z_][A-Za-z0-9_$]*)
      | (?P<SYM>.)
    """,
    re.VERBOSE,
)


def tokenize(sql):
    """Lex PostgreSQL SQL into (kind, text) tokens, handling nested /* */ and $$...$$."""
    tokens = []
    pos = 0
    n = len(sql)
    while pos < n:
        m = TOKEN_RE.match(sql, pos)
        if not m:
            tokens.append(('SYM', sql[pos]))
            pos += 1
            continue
        kind = m.lastgroup
        text = m.group()
        pos = m.end()
        if kind == 'BCOMMENT':
            depth = 1
            start = pos - 2
            while pos < n and depth > 0:
                if sql[pos:pos + 2] == '/*':
                    depth += 1
                    pos += 2
                elif sql[pos:pos + 2] == '*/':
                    depth -= 1
                    pos += 2
                else:
                    pos += 1
            tokens.append(('COMMENT', sql[start:pos]))
        elif kind == 'LCOMMENT':
            tokens.append(('COMMENT', text))
        elif kind == 'DOLLAR':
            end = sql.find(text, pos)
            if end == -1:
                tokens.append(('STR', sql[pos - len(text):]))
                pos = n
            else:
                body = sql[pos:end]
                pos = end + len(text)
                tokens.append(('DOLLAR_STR', (text, body)))
        else:
            tokens.append((kind, text))
    return tokens


def detokenize(tokens):
    out = []
    for k, v in tokens:
        if k == 'DOLLAR_STR':
            _, body = v
            out.append("'" + body.replace("'", "''") + "'")
        else:
            out.append(v)
    return ''.join(out)


def strip_leading_comments(sql):
    """Strip leading whitespace and SQL comments so regexes match the statement keyword."""
    toks = tokenize(sql)
    i = 0
    while i < len(toks) and toks[i][0] in ('WS', 'COMMENT'):
        i += 1
    return detokenize(toks[i:]).strip()


# ---------- Statement Splitter ----------

def parse_pg_file(path, regress_dir):
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = f.readlines()

    items = []
    vars_map = {'abs_srcdir': regress_dir}
    buf = []
    in_squote = False
    dollar_tag = None
    bcomment_depth = 0
    i = 0
    n = len(lines)

    def flush_buf():
        nonlocal buf
        s = ''.join(buf).strip()
        buf = []
        if not s:
            return
        toks = tokenize(s)
        if not any(k not in ('WS', 'COMMENT') and v != ';' for k, v in toks):
            return
        s_clean = strip_leading_comments(s)
        m = re.match(
            r"^\s*COPY\s+([^\s(]+)\s*(\([^)]*\))?\s+FROM\s+(?::'([^']+)'|'([^']+)')(?:\s+(.*))?;?\s*$",
            s_clean, re.I | re.S,
        )
        if m:
            tbl = m.group(1)
            cols = m.group(2)
            vname = m.group(3)
            lit = m.group(4)
            opts = m.group(5) or ''
            fpath = vars_map.get(vname, '') if vname else lit
            delim = '\t'
            dm = re.search(r"DELIMITER\s+'([^']*)'", opts, re.I)
            if dm:
                delim = dm.group(1)
            items.append(('copy_file', tbl, cols, fpath, delim))
            return
        items.append(('stmt', s))

    while i < n:
        line = lines[i]
        i += 1
        stripped = line.lstrip()
        if not in_squote and dollar_tag is None and bcomment_depth == 0 and stripped.startswith('\\'):
            m = re.match(r"^\\set\s+(\w+)\s+(.*)$", stripped.strip())
            if m:
                vname, expr = m.group(1), m.group(2)
                parts = re.findall(r":(\w+)|'([^']*)'", expr)
                val = ''.join(vars_map.get(v, '') if v else lit for v, lit in parts)
                if val:
                    vars_map[vname] = val
            if stripped.startswith(('\\g', '\\crosstabview')):
                buf = []
            continue

        j = 0
        ln = len(line)
        start = 0
        while j < ln:
            ch = line[j]
            if bcomment_depth > 0:
                if line[j:j + 2] == '/*':
                    bcomment_depth += 1
                    j += 2
                elif line[j:j + 2] == '*/':
                    bcomment_depth -= 1
                    j += 2
                else:
                    j += 1
                continue
            if dollar_tag is not None:
                if line.startswith(dollar_tag, j):
                    j += len(dollar_tag)
                    dollar_tag = None
                else:
                    j += 1
                continue
            if in_squote:
                if ch == "'":
                    if j + 1 < ln and line[j + 1] == "'":
                        j += 2
                    else:
                        in_squote = False
                        j += 1
                else:
                    j += 1
                continue
            if line[j:j + 2] == '--':
                break
            if line[j:j + 2] == '/*':
                bcomment_depth = 1
                j += 2
                continue
            if ch == "'":
                in_squote = True
                j += 1
                continue
            if ch == '$':
                dm = re.match(r'\$(?:[A-Za-z_][A-Za-z0-9_]*)?\$', line[j:])
                if dm:
                    dollar_tag = dm.group()
                    j += len(dollar_tag)
                    continue
            if ch == ';':
                buf.append(line[start:j + 1])
                stmt_so_far = strip_leading_comments(''.join(buf))
                cm = re.match(
                    r"^\s*COPY\s+([^\s(]+)\s*(\([^)]*\))?\s+FROM\s+stdin(?:\s+(.*))?;\s*$",
                    stmt_so_far, re.I | re.S,
                )
                if cm:
                    tbl, cols, opts = cm.group(1), cm.group(2), cm.group(3) or ''
                    delim = '\t'
                    dm2 = re.search(r"DELIMITER\s+'([^']*)'", opts, re.I)
                    if dm2:
                        delim = dm2.group(1)
                    buf = []
                    data_lines = []
                    while i < n:
                        dl = lines[i]
                        i += 1
                        if dl.rstrip('\r\n') == '\\.':
                            break
                        data_lines.append(dl.rstrip('\r\n'))
                    items.append(('copy_inline', tbl, cols, data_lines, delim))
                    start = ln
                    break
                flush_buf()
                start = j + 1
                j += 1
                continue
            j += 1
        if start < ln:
            buf.append(line[start:])

    flush_buf()
    return items


# ---------- COPY data -> batched INSERTs ----------

def sql_lit_from_copy(val):
    if val == '\\N':
        return 'NULL'
    val = val.replace('\\t', '\t').replace('\\n', '\n').replace('\\r', '\r').replace('\\\\', '\\')
    return "'" + val.replace("'", "''") + "'"


def copy_lines_to_inserts(table, cols, data_lines, delim='\t', batch_size=500):
    col_part = f' {cols}' if cols else ''
    stmts = []
    chunk = []
    for raw in data_lines:
        if not raw:
            continue
        fields = raw.split(delim)
        row_sql = '(' + ', '.join(sql_lit_from_copy(f) for f in fields) + ')'
        chunk.append(row_sql)
        if len(chunk) >= batch_size:
            stmts.append(f'INSERT INTO {table}{col_part} VALUES\n' + ',\n'.join(chunk) + ';')
            chunk = []
    if chunk:
        stmts.append(f'INSERT INTO {table}{col_part} VALUES\n' + ',\n'.join(chunk) + ';')
    return stmts


# ---------- Custom test_setup.sql for SQL Server ----------

def build_test_setup(regress_dir):
    batches = []

    def add(sql):
        batches.append(sql.strip())

    def load_data(table, filename, cols=None, batch_size=500):
        p = os.path.join(regress_dir, 'data', filename)
        with open(p, encoding='utf-8', errors='replace') as f:
            lines = [l.rstrip('\r\n') for l in f]
        for ins in copy_lines_to_inserts(table, cols, lines, '\t', batch_size):
            add(ins)

    add("CREATE TABLE CHAR_TBL (f1 char(4));")
    add("INSERT INTO CHAR_TBL (f1) VALUES ('a'), ('ab'), ('abcd'), ('abcd    ');")

    add("CREATE TABLE FLOAT8_TBL (f1 float);")
    add("""INSERT INTO FLOAT8_TBL (f1) VALUES
  (0.0), (-34.84), (-1004.30), (-1.2345678901234e+200), (-1.2345678901234e-200);""")

    add("CREATE TABLE INT2_TBL (f1 smallint);")
    add("INSERT INTO INT2_TBL (f1) VALUES (0), (1234), (-1234), (32767), (-32767);")

    add("CREATE TABLE INT4_TBL (f1 int);")
    add("INSERT INTO INT4_TBL (f1) VALUES (0), (123456), (-123456), (2147483647), (-2147483647);")

    add("CREATE TABLE INT8_TBL (q1 bigint, q2 bigint);")
    add("""INSERT INTO INT8_TBL (q1, q2) VALUES
  (123, 456),
  (123, 4567890123456789),
  (4567890123456789, 123),
  (4567890123456789, 4567890123456789),
  (4567890123456789, -4567890123456789);""")

    add("CREATE TABLE TEXT_TBL (f1 varchar(400));")
    add("INSERT INTO TEXT_TBL (f1) VALUES ('doh!'), ('hi de ho neighbor');")

    add("CREATE TABLE VARCHAR_TBL (f1 varchar(4));")
    add("INSERT INTO VARCHAR_TBL (f1) VALUES ('a'), ('ab'), ('abcd'), ('abcd    ');")

    add("""CREATE TABLE onek (
    unique1 int, unique2 int, two int, four int, ten int, twenty int,
    hundred int, thousand int, twothousand int, fivethous int, tenthous int,
    odd int, even int, stringu1 varchar(128), stringu2 varchar(128), string4 varchar(128)
);""")
    load_data('onek', 'onek.data', batch_size=500)
    add("SELECT * INTO onek2 FROM onek;")

    add("""CREATE TABLE tenk1 (
    unique1 int, unique2 int, two int, four int, ten int, twenty int,
    hundred int, thousand int, twothousand int, fivethous int, tenthous int,
    odd int, even int, stringu1 varchar(128), stringu2 varchar(128), string4 varchar(128)
);""")
    load_data('tenk1', 'tenk.data', batch_size=500)
    add("SELECT * INTO tenk2 FROM tenk1;")

    add("CREATE INDEX onek_unique1 ON onek (unique1);")
    add("CREATE INDEX onek_unique2 ON onek (unique2);")
    add("CREATE INDEX onek_hundred ON onek (hundred);")
    add("CREATE INDEX tenk1_unique1 ON tenk1 (unique1);")
    add("CREATE INDEX tenk1_unique2 ON tenk1 (unique2);")
    add("CREATE INDEX tenk1_hundred ON tenk1 (hundred);")
    add("CREATE INDEX tenk2_unique1 ON tenk2 (unique1);")
    add("CREATE INDEX tenk2_unique2 ON tenk2 (unique2);")
    add("CREATE INDEX tenk2_hundred ON tenk2 (hundred);")

    add("CREATE TABLE person (name varchar(128), age int, location varchar(200));")
    load_data('person', 'person.data', batch_size=500)

    add("CREATE TABLE emp (name varchar(128), age int, location varchar(200), salary int, manager varchar(128));")
    load_data('emp', 'emp.data', batch_size=500)

    add("CREATE TABLE student (name varchar(128), age int, location varchar(200), gpa float);")
    load_data('student', 'student.data', batch_size=500)

    add("CREATE TABLE stud_emp (name varchar(128), age int, location varchar(200), salary int, manager varchar(128), gpa float, [percent] int);")
    load_data('stud_emp', 'stud_emp.data', batch_size=500)

    add("CREATE TABLE road (name varchar(200), thepath varchar(max));")
    load_data('road', 'streets.data', batch_size=200)

    add("SELECT name, thepath INTO ihighway FROM road WHERE name LIKE 'I- %';")
    add("SELECT name, thepath, CAST('asphalt' AS varchar(128)) AS surface INTO shighway FROM road WHERE name LIKE 'State Hwy%';")

    add("CREATE TABLE aggtest (a smallint, b real);")
    load_data('aggtest', 'agg.data', batch_size=500)

    add("CREATE TABLE real_city (pop int, cname varchar(128), outline varchar(400));")
    load_data('real_city', 'real_city.data', batch_size=500)

    return batches


# ---------- Statement Filter & PG -> T-SQL Rewriter ----------

DROP_START_RE = re.compile(
    r"""^\s*(?:
        VACUUM\b
      | ANALYZE\b
      | EXPLAIN\b
      | SET\s+(?!TRANSACTION\b|IDENTITY_INSERT\b|NOCOUNT\b|LOCK_TIMEOUT\b|ANSI_NULLS\b|QUOTED_IDENTIFIER\b|DATEFORMAT\b|IMPLICIT_TRANSACTIONS\b|XACT_ABORT\b)
      | RESET\b
      | SHOW\b
      | LISTEN\b
      | NOTIFY\b
      | UNLISTEN\b
      | LOAD\b
      | DISCARD\b
      | REINDEX\b
      | CLUSTER\b
      | COMMENT\s+ON\b
      | SECURITY\s+LABEL\b
      | PREPARE\b
      | DEALLOCATE\b
      | DO\s+\$
      | CREATE\s+(?:OR\s+REPLACE\s+)?(?:OPERATOR|AGGREGATE|RULE|DOMAIN|CAST|EXTENSION|TABLESPACE|ACCESS\s+METHOD|POLICY|PUBLICATION|SUBSCRIPTION|FOREIGN|EVENT\s+TRIGGER|STATISTICS|CONVERSION|TEXT\s+SEARCH|COLLATION|LANGUAGE|TRANSFORM|SERVER|USER\s+MAPPING|TYPE|TRIGGER|CONSTRAINT\s+TRIGGER)\b
      | ALTER\s+(?:OPERATOR|AGGREGATE|RULE|DOMAIN|CAST|EXTENSION|TABLESPACE|ACCESS\s+METHOD|POLICY|PUBLICATION|SUBSCRIPTION|FOREIGN|EVENT\s+TRIGGER|STATISTICS|CONVERSION|TEXT\s+SEARCH|COLLATION|LANGUAGE|SERVER|USER\s+MAPPING|TYPE|SYSTEM|DEFAULT\s+PRIVILEGES|ROLE|GROUP|ROUTINE|TRIGGER)\b
      | DROP\s+(?:OPERATOR|AGGREGATE|RULE|DOMAIN|CAST|EXTENSION|TABLESPACE|ACCESS\s+METHOD|POLICY|PUBLICATION|SUBSCRIPTION|FOREIGN|EVENT\s+TRIGGER|STATISTICS|CONVERSION|TEXT\s+SEARCH|COLLATION|LANGUAGE|TRANSFORM|SERVER|USER\s+MAPPING|TYPE|OWNED|ROLE|GROUP|ROUTINE|TRIGGER)\b
      | REASSIGN\s+OWNED\b
      | REFRESH\s+MATERIALIZED\s+VIEW\b
      | CREATE\s+MATERIALIZED\s+VIEW\b
      | DROP\s+MATERIALIZED\s+VIEW\b
      | DECLARE\s+\w+\s+(?:BINARY\s+|INSENSITIVE\s+|NO\s+SCROLL\s+|SCROLL\s+)*CURSOR\b
      | FETCH\b
      | MOVE\b
      | CLOSE\b
      | LOCK\s+(?:TABLE\s+)?
      | RELEASE\s+(?:SAVEPOINT\s+)?
      | CHECKPOINT\b
      | CREATE\s+USER\b
      | DROP\s+USER\b
      | CREATE\s+ROLE\b
      | ALTER\s+USER\b
      | GRANT\b
      | REVOKE\b
      | CREATE\s+(?:OR\s+REPLACE\s+)?RECURSIVE\s+VIEW\b
    )""",
    re.I | re.VERBOSE,
)

PG_ONLY_REF_RE = re.compile(
    r"""\b(?:
        pg_class|pg_type|pg_proc|pg_attribute|pg_namespace|pg_catalog|pg_index|
        pg_constraint|pg_trigger|pg_depend|pg_description|pg_roles|pg_settings|
        pg_tablespace|pg_stat_\w+|pg_locks|pg_database|pg_am|pg_operator|pg_cast|
        pg_rewrite|pg_views|pg_tables|pg_indexes|pg_sequences|pg_user|pg_authid|
        pg_input_is_valid|pg_input_error_info|pg_typeof|pg_column_size|
        pg_size_pretty|pg_relation_size|pg_total_relation_size|pg_sleep|
        pg_backend_pid|pg_advisory_\w+|pg_try_advisory_\w+|pg_get_\w+|
        pg_describe_object|pg_identify_object|pg_identify_object_as_address|
        pg_collation_actual_version|pg_import_system_collations|
        pg_partition_\w+|pg_nextoid|pg_lsn|pg_snapshot|txid_current|
        ctid|tableoid|xmin|xmax|cmin|cmax|
        regclass|regtype|regproc|regprocedure|regoper|regoperator|regnamespace|regrole|
        int4range|int8range|numrange|tsrange|tstzrange|daterange|
        int4multirange|int8multirange|nummultirange|
        tsvector|tsquery|to_tsvector|to_tsquery|
        point_tbl|lseg|polygon|circle|path|macaddr|macaddr8|inet|cidr|
        regresslib|regress_tblspace|regress_\w+|
        anyelement|anyarray|anynonarray|anyenum|anycompatible\w*|
        OVERRIDING\s+(?:SYSTEM|USER)\s+VALUE|
        ON\s+CONFLICT\b|
        INHERITS\s*\(|
        PARTITION\s+OF\b|
        PARTITION\s+BY\b|
        ATTACH\s+PARTITION\b|
        DETACH\s+PARTITION\b|
        USING\s+(?:gist|gin|hash|brin|spgist)\b|
        LANGUAGE\s+(?:plpgsql|c|internal)\b|
        ARRAY\s*\[|
        ROWS\s+FROM\s*\(|
        TABLESAMPLE\b|
        DISTINCT\s+ON\s*\(|
        LATERAL\b|
        EXCLUDE\s+USING\b|
        WITH\s+ORDINALITY\b|
        VARIADIC\b|
        SET\s+WITH\s+OIDS\b|
        SET\s+WITHOUT\s+OIDS\b|
        INCLUDING\s+ALL\b
    )\b""",
    re.I | re.VERBOSE,
)

TYPE_MAP = {
    'int2': 'smallint',
    'int4': 'int',
    'int8': 'bigint',
    'integer': 'int',
    'float4': 'real',
    'float8': 'float',
    'bool': 'bit',
    'boolean': 'bit',
    'text': 'varchar(400)',
    'bpchar': 'char',
    'bytea': 'varbinary(max)',
    'name': 'varchar(128)',
    'timestamptz': 'datetimeoffset',
    'timetz': 'time',
    'uuid': 'uniqueidentifier',
    'json': 'nvarchar(max)',
    'jsonb': 'nvarchar(max)',
    'serial': 'int IDENTITY(1,1)',
    'serial4': 'int IDENTITY(1,1)',
    'bigserial': 'bigint IDENTITY(1,1)',
    'serial8': 'bigint IDENTITY(1,1)',
    'smallserial': 'smallint IDENTITY(1,1)',
    'serial2': 'smallint IDENTITY(1,1)',
}

TYPED_LIT_TYPES = {
    'int2', 'int4', 'int8', 'smallint', 'int', 'integer', 'bigint',
    'float4', 'float8', 'real', 'float', 'numeric', 'decimal',
    'text', 'varchar', 'char', 'bpchar', 'name',
    'date', 'time', 'timestamp', 'timestamptz', 'uuid', 'money', 'bit', 'bool', 'boolean',
    'json', 'jsonb',
}

EXTRACT_PART_MAP = {
    'year': 'year', 'years': 'year',
    'quarter': 'quarter',
    'month': 'month', 'months': 'month',
    'week': 'week',
    'day': 'day', 'days': 'day',
    'doy': 'dayofyear',
    'dow': 'weekday',
    'hour': 'hour', 'hours': 'hour',
    'minute': 'minute', 'minutes': 'minute',
    'second': 'second', 'seconds': 'second',
    'millisecond': 'millisecond', 'milliseconds': 'millisecond',
    'microsecond': 'microsecond', 'microseconds': 'microsecond',
}


def find_matching_paren(tokens, open_idx):
    depth = 0
    for i in range(open_idx, len(tokens)):
        if tokens[i] == ('SYM', '('):
            depth += 1
        elif tokens[i] == ('SYM', ')'):
            depth -= 1
            if depth == 0:
                return i
    return -1


def find_matching_paren_back(tokens, close_idx):
    depth = 0
    for i in range(close_idx, -1, -1):
        if tokens[i] == ('SYM', ')'):
            depth += 1
        elif tokens[i] == ('SYM', '('):
            depth -= 1
            if depth == 0:
                return i
    return -1


def clamp_numeric_args(args_str):
    """Clamp numeric/decimal(p[, s]) precision to SQL Server max 38."""
    m = re.match(r'^\(\s*(\d+)\s*(?:,\s*(\d+)\s*)?\)$', args_str.strip())
    if not m:
        return args_str
    p = int(m.group(1))
    s = int(m.group(2)) if m.group(2) is not None else None
    if p <= 38:
        return args_str
    p = 38
    if s is None:
        return f'({p})'
    s = min(s, 10)
    return f'({p},{s})'


def map_type_name(tname, has_parens=False):
    low = tname.lower()
    if low == 'varchar' and not has_parens:
        return 'varchar(400)'
    if low == 'timestamp':
        return 'datetime2'
    if low in TYPE_MAP:
        return TYPE_MAP[low]
    return tname


def rewrite_pg_casts(tokens):
    """Rewrite PostgreSQL `expr::type[(args)]` into `CAST(expr AS mapped_type[(args)])`."""
    toks = list(tokens)
    limit = 200
    while limit > 0:
        limit -= 1
        idx = -1
        for i, (k, v) in enumerate(toks):
            if k == 'OP' and v == '::':
                idx = i
                break
        if idx == -1:
            break

        r = idx + 1
        while r < len(toks) and toks[r][0] in ('WS', 'COMMENT'):
            r += 1
        if r >= len(toks):
            break

        type_end = r
        twords = []
        type_args = ''
        if toks[r][0] in ('IDENT', 'QIDENT'):
            twords.append(toks[r][1].strip('"'))
            type_end = r + 1

            def peek_word(p):
                while p < len(toks) and toks[p][0] in ('WS', 'COMMENT'):
                    p += 1
                if p < len(toks) and toks[p][0] == 'IDENT':
                    return p, toks[p][1].lower()
                return -1, ''

            # Optional `(p)` right after `timestamp`/`time` before `with/without time zone`
            p_opt = type_end
            while p_opt < len(toks) and toks[p_opt][0] in ('WS', 'COMMENT'):
                p_opt += 1
            if twords[0].lower() in ('timestamp', 'time') and p_opt < len(toks) and toks[p_opt] == ('SYM', '('):
                p_cl = find_matching_paren(toks, p_opt)
                if p_cl != -1:
                    type_args = detokenize(toks[p_opt:p_cl + 1])
                    type_end = p_cl + 1

            w0 = twords[0].lower()
            p1, w1 = peek_word(type_end)
            if w0 == 'double' and w1 == 'precision':
                twords.append('precision')
                type_end = p1 + 1
            elif w0 == 'character' and w1 == 'varying':
                twords.append('varying')
                type_end = p1 + 1
            elif w0 in ('timestamp', 'time') and w1 in ('with', 'without'):
                p2, w2 = peek_word(p1 + 1)
                p3, w3 = peek_word(p2 + 1) if p2 != -1 else (-1, '')
                if w2 == 'time' and w3 == 'zone':
                    twords.extend([w1, 'time', 'zone'])
                    type_end = p3 + 1
        else:
            break

        if not type_args:
            p_open = type_end
            while p_open < len(toks) and toks[p_open][0] in ('WS', 'COMMENT'):
                p_open += 1
            if p_open < len(toks) and toks[p_open] == ('SYM', '('):
                p_close = find_matching_paren(toks, p_open)
                if p_close != -1:
                    type_args = detokenize(toks[p_open:p_close + 1])
                    type_end = p_close + 1

        # Reject array cast `::type[]`
        p_arr = type_end
        while p_arr < len(toks) and toks[p_arr][0] in ('WS', 'COMMENT'):
            p_arr += 1
        if p_arr < len(toks) and toks[p_arr] == ('SYM', '['):
            return None

        joined_t = ' '.join(twords).lower()
        if joined_t == 'double precision':
            mapped = 'float'
        elif joined_t == 'character varying':
            mapped = 'varchar' + (type_args if type_args else '(400)')
        elif joined_t == 'timestamp with time zone':
            mapped = 'datetimeoffset' + type_args
        elif joined_t == 'timestamp without time zone':
            mapped = 'datetime2' + type_args
        elif joined_t in ('time with time zone', 'time without time zone'):
            mapped = 'time' + type_args
        else:
            base = map_type_name(twords[0], has_parens=bool(type_args))
            if base.lower() in ('numeric', 'decimal') and type_args:
                type_args = clamp_numeric_args(type_args)
            mapped = base + type_args

        l = idx - 1
        while l >= 0 and toks[l][0] in ('WS', 'COMMENT'):
            l -= 1
        if l < 0:
            break

        atom_start = l
        if toks[l] == ('SYM', ')'):
            po = find_matching_paren_back(toks, l)
            if po == -1:
                break
            atom_start = po
            k_prev = po - 1
            while k_prev >= 0 and toks[k_prev][0] in ('WS', 'COMMENT'):
                k_prev -= 1
            if k_prev >= 0 and toks[k_prev][0] in ('IDENT', 'QIDENT'):
                kw = toks[k_prev][1].lower()
                if kw not in ('in', 'not', 'and', 'or', 'where', 'having', 'when', 'then', 'else', 'case', 'select', 'from', 'values', 'return', 'returns', 'as', 'over', 'filter', 'on', 'using'):
                    atom_start = k_prev
                    while atom_start >= 2 and toks[atom_start - 1] == ('SYM', '.') and toks[atom_start - 2][0] in ('IDENT', 'QIDENT'):
                        atom_start -= 2
        elif toks[l][0] in ('IDENT', 'QIDENT'):
            while atom_start >= 2 and toks[atom_start - 1] == ('SYM', '.') and toks[atom_start - 2][0] in ('IDENT', 'QIDENT'):
                atom_start -= 2
        elif toks[l][0] in ('NUM', 'STR', 'ESTR', 'BSTR', 'DOLLAR_STR'):
            atom_start = l
        else:
            break

        lhs_sql = detokenize(toks[atom_start:idx]).strip()
        replacement = tokenize(f'CAST({lhs_sql} AS {mapped})')
        toks = toks[:atom_start] + replacement + toks[type_end:]

    return toks


def rewrite_typed_literals(tokens):
    toks = list(tokens)
    out = []
    i = 0
    n = len(toks)
    prev_sig = None
    while i < n:
        k, v = toks[i]
        if k == 'IDENT' and v.lower() in TYPED_LIT_TYPES:
            j = i + 1
            while j < n and toks[j][0] == 'WS':
                j += 1
            if j < n and toks[j][0] == 'STR' and prev_sig != ('SYM', '.'):
                mapped = map_type_name(v, has_parens=False)
                out.extend(tokenize(f'CAST({toks[j][1]} AS {mapped})'))
                prev_sig = ('SYM', ')')
                i = j + 1
                continue
            if v.lower() in ('timestamp', 'time'):
                ws = []
                p = i + 1
                while p < n and len(ws) < 4:
                    if toks[p][0] == 'WS':
                        p += 1
                        continue
                    ws.append((p, toks[p]))
                    p += 1
                if len(ws) == 4 and ws[0][1][0] == 'IDENT' and ws[0][1][1].lower() in ('with', 'without') \
                        and ws[1][1][0] == 'IDENT' and ws[1][1][1].lower() == 'time' \
                        and ws[2][1][0] == 'IDENT' and ws[2][1][1].lower() == 'zone' \
                        and ws[3][1][0] == 'STR':
                    mapped = 'datetimeoffset' if (v.lower() == 'timestamp' and ws[0][1][1].lower() == 'with') else ('datetime2' if v.lower() == 'timestamp' else 'time')
                    out.extend(tokenize(f'CAST({ws[3][1][1]} AS {mapped})'))
                    prev_sig = ('SYM', ')')
                    i = ws[3][0] + 1
                    continue
        out.append((k, v))
        if k not in ('WS', 'COMMENT'):
            prev_sig = (k, v)
        i += 1
    return out


def has_top_level_order_by(sql):
    """True if SQL contains ORDER BY at parenthesis depth 0 (not inside OVER(...) or subquery)."""
    toks = tokenize(sql)
    depth = 0
    n = len(toks)
    for i, (k, v) in enumerate(toks):
        if (k, v) == ('SYM', '('):
            depth += 1
        elif (k, v) == ('SYM', ')'):
            depth = max(0, depth - 1)
        elif depth == 0 and k == 'IDENT' and v.lower() == 'order':
            j = i + 1
            while j < n and toks[j][0] in ('WS', 'COMMENT'):
                j += 1
            if j < n and toks[j][0] == 'IDENT' and toks[j][1].lower() == 'by':
                return True
    return False


def split_top_args(tokens):
    args = []
    cur = []
    depth = 0
    for t in tokens:
        if t == ('SYM', '('):
            depth += 1
        elif t == ('SYM', ')'):
            depth -= 1
        elif t == ('SYM', ',') and depth == 0:
            args.append(detokenize(cur))
            cur = []
            continue
        cur.append(t)
    if cur:
        args.append(detokenize(cur))
    return args


def rewrite_limit_offset(sql):
    m = re.search(r'\bLIMIT\s+(\d+|ALL)\s+OFFSET\s+(\d+)\s*$', sql, re.I)
    if m:
        lim, off = m.group(1), m.group(2)
        head = sql[:m.start()].rstrip()
        if not has_top_level_order_by(head):
            head += ' ORDER BY (SELECT NULL)'
        if lim.upper() == 'ALL':
            return f'{head} OFFSET {off} ROWS'
        return f'{head} OFFSET {off} ROWS FETCH NEXT {lim} ROWS ONLY'

    m = re.search(r'\bOFFSET\s+(\d+)\s+LIMIT\s+(\d+|ALL)\s*$', sql, re.I)
    if m:
        off, lim = m.group(1), m.group(2)
        head = sql[:m.start()].rstrip()
        if not has_top_level_order_by(head):
            head += ' ORDER BY (SELECT NULL)'
        if lim.upper() == 'ALL':
            return f'{head} OFFSET {off} ROWS'
        return f'{head} OFFSET {off} ROWS FETCH NEXT {lim} ROWS ONLY'

    m = re.search(r'\bLIMIT\s+(\d+|ALL)\s*$', sql, re.I)
    if m:
        lim = m.group(1)
        head = sql[:m.start()].rstrip()
        if lim.upper() == 'ALL':
            return head
        if has_top_level_order_by(head):
            return f'{head} OFFSET 0 ROWS FETCH NEXT {lim} ROWS ONLY'
        ms = re.match(r'^(\s*SELECT\s+(?:DISTINCT\s+)?)', head, re.I)
        if ms:
            return ms.group(1) + f'TOP ({lim}) ' + head[ms.end():]
        return f'{head} ORDER BY (SELECT NULL) OFFSET 0 ROWS FETCH NEXT {lim} ROWS ONLY'

    m = re.search(r'\bOFFSET\s+(\d+)\s*$', sql, re.I)
    if m:
        off = m.group(1)
        head = sql[:m.start()].rstrip()
        if not has_top_level_order_by(head):
            head += ' ORDER BY (SELECT NULL)'
        return f'{head} OFFSET {off} ROWS'

    return sql


def rewrite_returning(sql):
    """Best-effort rewrite of simple `INSERT/DELETE/UPDATE ... RETURNING ...` -> T-SQL `OUTPUT`."""
    m = re.search(r'\bRETURNING\s+(.*)$', sql, re.I | re.S)
    if not m:
        return sql
    head = sql[:m.start()].rstrip()
    ret_expr = m.group(1).strip()
    # PG 18 `RETURNING WITH (OLD AS ..., NEW AS ...)` has no direct T-SQL equivalent
    if re.match(r'^WITH\s*\(', ret_expr, re.I):
        return sql

    # INSERT INTO tbl [(cols)] VALUES (...) / SELECT ...
    mi = re.match(r'^(INSERT\s+INTO\s+\S+(?:\s*\([^)]*\))?)\s+((?:VALUES|SELECT|DEFAULT\s+VALUES)\b.*)$', head, re.I | re.S)
    if mi:
        out_expr = re.sub(r'(?<![.\w])\*', 'INSERTED.*', ret_expr)
        if out_expr == ret_expr and re.match(r'^[\w,\s]+$', out_expr):
            cols = [c.strip() for c in out_expr.split(',') if c.strip()]
            out_expr = ', '.join('INSERTED.' + c for c in cols)
        return f'{mi.group(1)} OUTPUT {out_expr} {mi.group(2)}'

    # DELETE FROM tbl [WHERE ...]
    md = re.match(r'^(DELETE\s+FROM\s+\S+)(.*)$', head, re.I | re.S)
    if md:
        out_expr = re.sub(r'(?<![.\w])\*', 'DELETED.*', ret_expr)
        if out_expr == ret_expr and re.match(r'^[\w,\s]+$', out_expr):
            cols = [c.strip() for c in out_expr.split(',') if c.strip()]
            out_expr = ', '.join('DELETED.' + c for c in cols)
        return f'{md.group(1)} OUTPUT {out_expr}{md.group(2)}'

    # UPDATE tbl SET ... [WHERE ...]
    mu = re.match(r'^(UPDATE\s+\S+\s+SET\s+.*?)(?:\s+(WHERE\b.*))?$', head, re.I | re.S)
    if mu and not re.search(r'\bFROM\b', mu.group(1), re.I):
        out_expr = re.sub(r'(?<![.\w])\*', 'INSERTED.*', ret_expr)
        if out_expr == ret_expr and re.match(r'^[\w,\s]+$', out_expr):
            cols = [c.strip() for c in out_expr.split(',') if c.strip()]
            out_expr = ', '.join('INSERTED.' + c for c in cols)
        where_part = (' ' + mu.group(2)) if mu.group(2) else ''
        return f'{mu.group(1)} OUTPUT {out_expr}{where_part}'

    return sql


def rewrite_sql_statement(sql, temp_tables):
    """Rewrite one PostgreSQL statement into T-SQL. Returns None if statement should be skipped."""
    # Always strip leading comments first so statement-level regexes match reliably!
    raw = strip_leading_comments(sql)
    if not raw:
        return None
    if raw.endswith(';'):
        raw = raw[:-1].strip()
    if not raw:
        return None

    if DROP_START_RE.match(raw):
        return None
    if PG_ONLY_REF_RE.search(raw):
        return None

    # Transaction control shortcuts
    low0 = re.sub(r'\s+', ' ', raw).strip().lower()
    if low0 in ('begin', 'begin work', 'begin transaction'):
        return 'BEGIN TRANSACTION;'
    if low0 in ('abort', 'abort work', 'abort transaction', 'rollback', 'rollback work', 'rollback transaction'):
        return 'ROLLBACK TRANSACTION;'
    if low0 in ('commit', 'commit work', 'commit transaction', 'end', 'end work', 'end transaction'):
        return 'COMMIT TRANSACTION;'
    m = re.match(r'^SAVEPOINT\s+(\w+)$', raw, re.I)
    if m:
        return f'SAVE TRANSACTION {m.group(1)};'
    m = re.match(r'^ROLLBACK\s+(?:WORK\s+|TRANSACTION\s+)?TO\s+(?:SAVEPOINT\s+)?(\w+)$', raw, re.I)
    if m:
        return f'ROLLBACK TRANSACTION {m.group(1)};'

    # Strip PG `CREATE [TEMP] TABLE` storage options `WITH (autovacuum_enabled=...)`
    raw = re.sub(r'\bWITH\s*\(\s*(?:autovacuum_enabled|fillfactor|oids|toast\.\w+|parallel_workers)\s*=[^)]*\)', '', raw, flags=re.I)

    # `CREATE UNLOGGED TABLE` -> `CREATE TABLE`
    raw = re.sub(r'^CREATE\s+UNLOGGED\s+TABLE\b', 'CREATE TABLE', raw, flags=re.I)

    # `CREATE [LOCAL|GLOBAL] TEMP[ORARY] TABLE [IF NOT EXISTS] name ...` -> `#name`
    m_tmp = re.match(r'^CREATE\s+(?:(?:LOCAL|GLOBAL)\s+)?TEMP(?:ORARY)?\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(\w+)\b(.*)$', raw, re.I | re.S)
    if m_tmp:
        tname = m_tmp.group(1)
        temp_tables.add(tname.lower())
        rest = m_tmp.group(2)
        rest = re.sub(r'\bON\s+COMMIT\s+(?:PRESERVE\s+ROWS|DELETE\s+ROWS|DROP)\b', '', rest, flags=re.I)
        raw = f'CREATE TABLE #{tname}{rest}'

    # `CREATE [OR REPLACE] VIEW/FUNCTION/PROCEDURE` -> `CREATE OR ALTER`
    raw = re.sub(r'^CREATE\s+OR\s+REPLACE\s+(VIEW|FUNCTION|PROCEDURE)\b', r'CREATE OR ALTER \1', raw, flags=re.I)

    # `WITH RECURSIVE` -> `WITH`
    raw = re.sub(r'\bWITH\s+RECURSIVE\b', 'WITH', raw, flags=re.I)

    # `CREATE TABLE t AS SELECT ...` -> `SELECT ... INTO t`
    m_ctas = re.match(r'^CREATE\s+TABLE\s+(#?\w+)\s+AS\s+(SELECT\b.*)$', raw, re.I | re.S)
    if m_ctas:
        tname, sel = m_ctas.group(1), m_ctas.group(2).strip()
        no_data = bool(re.search(r'\bWITH\s+NO\s+DATA\s*$', sel, re.I))
        sel = re.sub(r'\bWITH\s+(?:NO\s+)?DATA\s*$', '', sel, flags=re.I).strip()
        if no_data:
            raw = f'SELECT * INTO {tname} FROM ({sel}) AS _ctas WHERE 1 = 0'
        else:
            raw = f'SELECT * INTO {tname} FROM ({sel}) AS _ctas'

    # Strip `DEFERRABLE` / `NOT DEFERRABLE` / `INITIALLY DEFERRED` / `INITIALLY IMMEDIATE`
    raw = re.sub(r'\b(?:NOT\s+)?DEFERRABLE\b', '', raw, flags=re.I)
    raw = re.sub(r'\bINITIALLY\s+(?:DEFERRED|IMMEDIATE)\b', '', raw, flags=re.I)

    # `ALTER TABLE t ADD COLUMN ...` -> `ALTER TABLE t ADD ...`
    raw = re.sub(r'\b(ALTER\s+TABLE\s+\S+\s+)ADD\s+COLUMN\b', r'\1ADD', raw, flags=re.I)
    # `ALTER TABLE t RENAME TO newname` -> `EXEC sp_rename 't', 'newname'`
    m_ren = re.match(r'^ALTER\s+TABLE\s+(?:IF\s+EXISTS\s+)?(\w+)\s+RENAME\s+TO\s+(\w+)\s*$', raw, re.I)
    if m_ren and m_ren.group(1).lower() not in temp_tables:
        return f"EXEC sp_rename '{m_ren.group(1)}', '{m_ren.group(2)}';"
    # `ALTER TABLE t ALTER [COLUMN] col [SET DATA] TYPE newtype` (without USING) -> `ALTER TABLE t ALTER COLUMN col newtype`
    if re.match(r'^ALTER\s+TABLE\b', raw, re.I) and not re.search(r'\bUSING\b', raw, re.I):
        raw = re.sub(r'\bALTER\s+(?:COLUMN\s+)?(\w+)\s+(?:SET\s+DATA\s+)?TYPE\b', r'ALTER COLUMN \1', raw, flags=re.I)
    # `ALTER TABLE t ADD CONSTRAINT ... NOT VALID` -> `ALTER TABLE t WITH NOCHECK ADD CONSTRAINT ...`
    if re.search(r'\bALTER\s+TABLE\b.*\bADD\s+CONSTRAINT\b.*\bNOT\s+VALID\s*$', raw, re.I | re.S):
        raw = re.sub(r'\bADD\s+CONSTRAINT\b', 'WITH NOCHECK ADD CONSTRAINT', raw, count=1, flags=re.I)
        raw = re.sub(r'\s+NOT\s+VALID\s*$', '', raw, flags=re.I)

    # `CREATE TABLE ...` computed column: PG writes `col type GENERATED ALWAYS AS (expr) STORED/VIRTUAL`,
    # whereas SQL Server writes `col AS (expr) [PERSISTED]` (NO data type before AS!).
    raw = re.sub(
        r'(\b\w+)\s+(?:(?:int2|int4|int8|smallint|int|integer|bigint|float4|float8|real|float|numeric(?:\([^)]*\))?|decimal(?:\([^)]*\))?|varchar(?:\([^)]*\))?|char(?:\([^)]*\))?|text|bool|boolean|bit|date|time|timestamp|double\s+precision)\s+)GENERATED\s+ALWAYS\s+AS\s*(\([^)]*\))\s*STORED\b',
        r'\1 AS \2 PERSISTED',
        raw,
        flags=re.I,
    )
    raw = re.sub(
        r'(\b\w+)\s+(?:(?:int2|int4|int8|smallint|int|integer|bigint|float4|float8|real|float|numeric(?:\([^)]*\))?|decimal(?:\([^)]*\))?|varchar(?:\([^)]*\))?|char(?:\([^)]*\))?|text|bool|boolean|bit|date|time|timestamp|double\s+precision)\s+)GENERATED\s+ALWAYS\s+AS\s*(\([^)]*\))\s*VIRTUAL\b',
        r'\1 AS \2',
        raw,
        flags=re.I,
    )

    # Tokenize
    toks = tokenize(raw)

    cleaned = []
    for k, v in toks:
        if k == 'ESTR':
            inner = v[2:-1]
            inner = inner.replace("\\'", "''").replace('\\n', '\n').replace('\\r', '\r').replace('\\t', '\t').replace('\\\\', '\\')
            cleaned.append(('STR', "'" + inner + "'"))
        elif k == 'BSTR':
            if v[0] in 'xX':
                cleaned.append(('NUM', '0x' + v[2:-1]))
            else:
                cleaned.append(('STR', v[1:]))
        elif k == 'OP' and v == '||':
            cleaned.append(('OP', '+'))
        elif k == 'OP' and v in ('~', '!~', '~*', '!~*', '@>', '<@', '->', '->>', '#>', '#>>', '?|', '?&', '&&'):
            return None
        elif k == 'IDENT' and v.lower() == 'ilike':
            cleaned.append(('IDENT', 'LIKE'))
        elif k == 'NUM' and '_' in v:
            cleaned.append(('NUM', v.replace('_', '')))
        else:
            cleaned.append((k, v))
    toks = cleaned

    toks = rewrite_pg_casts(toks)
    if toks is None:
        return None
    toks = rewrite_typed_literals(toks)

    out = []
    i = 0
    n = len(toks)
    is_ddl = bool(re.match(r'^(?:CREATE|ALTER)\s+(?:TABLE|VIEW|PROCEDURE|FUNCTION|INDEX)\b', raw, re.I))

    def next_sig(idx):
        p = idx + 1
        while p < n and toks[p][0] in ('WS', 'COMMENT'):
            p += 1
        return p if p < n else -1

    while i < n:
        k, v = toks[i]
        low = v.lower() if k == 'IDENT' else ''

        # `double precision` -> `float`
        if k == 'IDENT' and low == 'double':
            p1 = next_sig(i)
            if p1 != -1 and toks[p1][0] == 'IDENT' and toks[p1][1].lower() == 'precision':
                out.append(('IDENT', 'float'))
                i = p1 + 1
                continue

        # `character varying` -> `varchar`
        if k == 'IDENT' and low == 'character':
            p1 = next_sig(i)
            if p1 != -1 and toks[p1][0] == 'IDENT' and toks[p1][1].lower() == 'varying':
                p2 = next_sig(p1)
                has_p = p2 != -1 and toks[p2] == ('SYM', '(')
                out.append(('IDENT', 'varchar' if has_p else 'varchar(400)'))
                i = p1 + 1
                continue

        # `numeric(p, s)` / `decimal(p, s)` -> clamp precision <= 38
        if k == 'IDENT' and low in ('numeric', 'decimal'):
            p1 = next_sig(i)
            if p1 != -1 and toks[p1] == ('SYM', '('):
                p_cl = find_matching_paren(toks, p1)
                if p_cl != -1:
                    args_str = detokenize(toks[p1:p_cl + 1])
                    clamped = clamp_numeric_args(args_str)
                    out.append(('IDENT', v))
                    out.extend(tokenize(clamped))
                    i = p_cl + 1
                    continue

        # `timestamp[(p)] [with|without time zone]` and `time[(p)] [with|without time zone]`
        if k == 'IDENT' and low in ('timestamp', 'time'):
            p_after = i + 1
            prec = ''
            p_opt = next_sig(i)
            if p_opt != -1 and toks[p_opt] == ('SYM', '('):
                p_cl = find_matching_paren(toks, p_opt)
                if p_cl != -1:
                    prec = detokenize(toks[p_opt:p_cl + 1])
                    p_after = p_cl + 1
            p1 = next_sig(p_after - 1)
            if p1 != -1 and toks[p1][0] == 'IDENT' and toks[p1][1].lower() in ('with', 'without'):
                p2 = next_sig(p1)
                p3 = next_sig(p2) if p2 != -1 else -1
                if p2 != -1 and p3 != -1 and toks[p2][1].lower() == 'time' and toks[p3][1].lower() == 'zone':
                    if low == 'timestamp' and toks[p1][1].lower() == 'with':
                        out.extend(tokenize('datetimeoffset' + prec))
                    elif low == 'timestamp':
                        out.extend(tokenize('datetime2' + prec))
                    else:
                        out.extend(tokenize('time' + prec))
                    i = p3 + 1
                    continue
            if low == 'timestamp':
                p_prev = len(out) - 1
                while p_prev >= 0 and out[p_prev][0] in ('WS', 'COMMENT'):
                    p_prev -= 1
                if is_ddl or (p_prev >= 0 and out[p_prev][0] == 'IDENT' and out[p_prev][1].lower() == 'as'):
                    out.extend(tokenize('datetime2' + prec))
                    i = p_after if prec else i + 1
                    continue

        # `GENERATED ALWAYS/BY DEFAULT AS IDENTITY` -> `IDENTITY(1,1)`
        if k == 'IDENT' and low == 'generated':
            p1 = next_sig(i)
            if p1 != -1 and toks[p1][0] == 'IDENT' and toks[p1][1].lower() in ('always', 'by'):
                if toks[p1][1].lower() == 'by':
                    p_def = next_sig(p1)
                    p_as = next_sig(p_def) if (p_def != -1 and toks[p_def][1].lower() == 'default') else -1
                else:
                    p_as = next_sig(p1)
                if p_as != -1 and toks[p_as][1].lower() == 'as':
                    p_after = next_sig(p_as)
                    if p_after != -1 and toks[p_after][1].lower() == 'identity':
                        out.append(('IDENT', 'IDENTITY(1,1)'))
                        i = p_after + 1
                        continue

        # Map PG scalar types
        if k == 'IDENT' and low in TYPE_MAP:
            p_next = next_sig(i)
            is_fn_call = (p_next != -1 and toks[p_next] == ('SYM', '('))
            if low in ('name', 'text', 'bool', 'boolean'):
                p_prev = len(out) - 1
                while p_prev >= 0 and out[p_prev][0] in ('WS', 'COMMENT'):
                    p_prev -= 1
                prev_tok = out[p_prev] if p_prev >= 0 else None
                in_cast = (prev_tok is not None and prev_tok[0] == 'IDENT' and prev_tok[1].lower() == 'as')
                in_col_def = (is_ddl and prev_tok is not None and prev_tok[0] in ('IDENT', 'QIDENT')
                              and prev_tok[1].lower() not in ('table', 'column', 'select', 'from', 'where', 'on', 'by', 'as', 'and', 'or', 'not', 'in', 'into', 'set', 'values', 'constraint', 'index', 'view', 'schema', 'key', 'references', 'default', 'check', 'unique', 'primary', 'foreign', 'add', 'drop', 'alter'))
                if (in_cast or in_col_def) and not is_fn_call:
                    out.append(('IDENT', TYPE_MAP[low]))
                    i += 1
                    continue
            elif not is_fn_call:
                out.append(('IDENT', TYPE_MAP[low]))
                i += 1
                continue

        # Bare `varchar` without length -> `varchar(400)`
        if k == 'IDENT' and low == 'varchar':
            p_next = next_sig(i)
            if p_next == -1 or toks[p_next] != ('SYM', '('):
                out.append(('IDENT', 'varchar(400)'))
                i += 1
                continue

        # Functions
        if k == 'IDENT':
            p_next = next_sig(i)
            if p_next != -1 and toks[p_next] == ('SYM', '('):
                # date_trunc('part', expr) -> DATETRUNC(part, expr) (SQL Server 2022)
                if low == 'date_trunc':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        args = split_top_args(toks[p_next + 1:p_cl])
                        if len(args) == 2:
                            pm = re.match(r"^'([a-zA-Z]+)'$", args[0].strip())
                            if pm and pm.group(1).lower() in EXTRACT_PART_MAP:
                                dp = EXTRACT_PART_MAP[pm.group(1).lower()]
                                out.extend(tokenize(f'DATETRUNC({dp}, {args[1].strip()})'))
                                i = p_cl + 1
                                continue
                # EXTRACT(part FROM expr) -> DATEPART(part, expr)
                if low == 'extract':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        inner = detokenize(toks[p_next + 1:p_cl]).strip()
                        em = re.match(r'^(\w+)\s+FROM\s+(.*)$', inner, re.I | re.S)
                        if em and em.group(1).lower() in EXTRACT_PART_MAP:
                            dp = EXTRACT_PART_MAP[em.group(1).lower()]
                            out.extend(tokenize(f'DATEPART({dp}, {em.group(2).strip()})'))
                            i = p_cl + 1
                            continue
                # nextval('seq') -> NEXT VALUE FOR seq
                if low == 'nextval':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        inner = detokenize(toks[p_next + 1:p_cl]).strip()
                        nm = re.match(r"^'([^']+)'$", inner)
                        if nm:
                            out.extend(tokenize(f'NEXT VALUE FOR {nm.group(1)}'))
                            i = p_cl + 1
                            continue
                # strpos(a, b) -> CHARINDEX(b, a)
                if low == 'strpos':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        args = split_top_args(toks[p_next + 1:p_cl])
                        if len(args) == 2:
                            out.extend(tokenize(f'CHARINDEX({args[1].strip()}, {args[0].strip()})'))
                            i = p_cl + 1
                            continue
                # mod(a, b) -> ((a) % (b))
                if low == 'mod':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        args = split_top_args(toks[p_next + 1:p_cl])
                        if len(args) == 2:
                            out.extend(tokenize(f'(({args[0].strip()}) % ({args[1].strip()}))'))
                            i = p_cl + 1
                            continue
                # trunc(x[, n]) -> ROUND(x, n, 1)
                if low == 'trunc':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        args = split_top_args(toks[p_next + 1:p_cl])
                        if len(args) == 1:
                            out.extend(tokenize(f'ROUND({args[0].strip()}, 0, 1)'))
                            i = p_cl + 1
                            continue
                        if len(args) == 2:
                            out.extend(tokenize(f'ROUND({args[0].strip()}, {args[1].strip()}, 1)'))
                            i = p_cl + 1
                            continue
                # 2-arg substr(a, b) -> SUBSTRING(a, b, LEN(a) + 1)
                if low == 'substr':
                    p_cl = find_matching_paren(toks, p_next)
                    if p_cl != -1:
                        args = split_top_args(toks[p_next + 1:p_cl])
                        if len(args) == 2:
                            a0, a1 = args[0].strip(), args[1].strip()
                            out.extend(tokenize(f'SUBSTRING({a0}, {a1}, LEN({a0}) + 1)'))
                            i = p_cl + 1
                            continue
                fn_map = {
                    'length': 'LEN',
                    'char_length': 'LEN',
                    'character_length': 'LEN',
                    'octet_length': 'DATALENGTH',
                    'btrim': 'TRIM',
                    'repeat': 'REPLICATE',
                    'ceil': 'CEILING',
                    'ln': 'LOG',
                    'random': 'RAND',
                    'stddev': 'STDEV',
                    'stddev_samp': 'STDEV',
                    'stddev_pop': 'STDEVP',
                    'variance': 'VAR',
                    'var_samp': 'VAR',
                    'var_pop': 'VARP',
                    'now': 'SYSDATETIME',
                    'substr': 'SUBSTRING',
                    'chr': 'CHAR',
                }
                if low in fn_map:
                    out.append(('IDENT', fn_map[low]))
                    i += 1
                    continue

        # Temp table references -> `#name`
        if k == 'IDENT' and low in temp_tables:
            p_prev = len(out) - 1
            while p_prev >= 0 and out[p_prev][0] in ('WS', 'COMMENT'):
                p_prev -= 1
            prev_word = out[p_prev][1].lower() if (p_prev >= 0 and out[p_prev][0] == 'IDENT') else ''
            if prev_word in ('from', 'join', 'into', 'update', 'table', 'truncate', 'exists') or (p_prev >= 0 and out[p_prev] == ('SYM', ',')):
                out.append(('IDENT', '#' + v))
                i += 1
                continue

        out.append((k, v))
        i += 1

    res = detokenize(out).strip()

    # Post-token cleanups
    res = re.sub(r'\bUSING\s+btree\b', '', res, flags=re.I)

    if re.match(r'^DROP\b', res, re.I):
        res = re.sub(r'\s+(?:CASCADE|RESTRICT)\s*$', '', res, flags=re.I)

    res = re.sub(r'\bCREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\b', 'CREATE TABLE', res, flags=re.I)
    res = re.sub(r'\bCREATE\s+(UNIQUE\s+)?INDEX\s+IF\s+NOT\s+EXISTS\b', r'CREATE \1INDEX', res, flags=re.I)

    # Rewrite `RETURNING` -> `OUTPUT` for simple INSERT/DELETE
    res = rewrite_returning(res)

    # Rewrite trailing LIMIT / OFFSET (paren-depth aware for ORDER BY!)
    res = rewrite_limit_offset(res)

    # Rewrite `IS TRUE` / `IS FALSE`
    res = re.sub(r'\bIS\s+TRUE\b', '= 1', res, flags=re.I)
    res = re.sub(r'\bIS\s+FALSE\b', '= 0', res, flags=re.I)

    # Strip row locking clause at end of SELECT
    res = re.sub(r'\s+FOR\s+(?:NO\s+KEY\s+)?(?:UPDATE|SHARE|KEY\s+SHARE)(?:\s+OF\s+[\w,\s]+)?(?:\s+(?:NOWAIT|SKIP\s+LOCKED))?\s*$', '', res, flags=re.I)

    # Strip NULLS FIRST / NULLS LAST
    res = re.sub(r'\bNULLS\s+(?:FIRST|LAST)\b', '', res, flags=re.I)

    # Strip `ONLY` table modifier
    res = re.sub(r'\b(FROM|UPDATE|DELETE\s+FROM|ALTER\s+TABLE)\s+ONLY\s+', r'\1 ', res, flags=re.I)

    # Simple `t1 [INNER|LEFT|RIGHT|FULL [OUTER]] JOIN t2 USING (col)` -> `ON t1.col = t2.col`
    res = re.sub(
        r'\b(\w+)\s+((?:(?:INNER|LEFT|RIGHT|FULL)(?:\s+OUTER)?\s+)?JOIN)\s+(\w+)\s+USING\s*\(\s*(\w+)\s*\)',
        r'\1 \2 \3 ON \1.\4 = \3.\4',
        res,
        flags=re.I,
    )

    return res.strip() + ';'


def convert_test(name, regress_dir):
    if name == 'test_setup':
        batches = build_test_setup(regress_dir)
        return batches, len(batches), 0

    path = os.path.join(regress_dir, 'sql', name + '.sql')
    items = parse_pg_file(path, regress_dir)
    temp_tables = set()
    batches = []
    skipped = 0
    for item in items:
        kind = item[0]
        if kind == 'copy_file':
            _, tbl, cols, fpath, delim = item
            if os.path.exists(fpath):
                with open(fpath, encoding='utf-8', errors='replace') as f:
                    dlines = [l.rstrip('\r\n') for l in f]
                t_name = ('#' + tbl) if tbl.lower() in temp_tables else tbl
                batches.extend(copy_lines_to_inserts(t_name, cols, dlines, delim))
            else:
                skipped += 1
        elif kind == 'copy_inline':
            _, tbl, cols, dlines, delim = item
            t_name = ('#' + tbl) if tbl.lower() in temp_tables else tbl
            batches.extend(copy_lines_to_inserts(t_name, cols, dlines, delim))
        elif kind == 'stmt':
            rw = rewrite_sql_statement(item[1], temp_tables)
            if rw is None:
                skipped += 1
            else:
                batches.append(rw)
    return batches, len(batches), skipped


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pg-src', required=True, help='PostgreSQL source tree (src/test/regress is used)')
    ap.add_argument('--out', required=True, help='Output directory for generated T-SQL files')
    ap.add_argument('--only', nargs='*', help='Convert only these tests (test_setup always included)')
    args = ap.parse_args()

    regress_dir = os.path.join(os.path.abspath(os.path.expanduser(args.pg_src)), 'src', 'test', 'regress')
    out_dir = os.path.abspath(os.path.expanduser(args.out))
    sql_dir = os.path.join(out_dir, 'sql')
    os.makedirs(sql_dir, exist_ok=True)

    tests = list(CORE_TESTS)
    if args.only:
        tests = ['test_setup'] + [t for t in args.only if t != 'test_setup']

    stats = []
    total_kept = 0
    total_skipped = 0
    for name in tests:
        batches, kept, skipped = convert_test(name, regress_dir)
        out_path = os.path.join(sql_dir, name + '.sql')
        with open(out_path, 'w', encoding='utf-8') as f:
            f.write(f'-- Translated from PostgreSQL src/test/regress/sql/{name}.sql\n')
            for b in batches:
                f.write(b + '\nGO\n')
        stats.append((name, kept, skipped))
        total_kept += kept
        total_skipped += skipped

    with open(os.path.join(out_dir, 'schedule.txt'), 'w', encoding='utf-8') as f:
        for name in tests:
            f.write(name + '\n')

    with open(os.path.join(out_dir, 'convert_stats.tsv'), 'w', encoding='utf-8') as f:
        f.write('test\tkept\tskipped\n')
        for name, kept, skipped in stats:
            f.write(f'{name}\t{kept}\t{skipped}\n')

    print(f'Converted {len(tests)} tests: {total_kept} batches kept, {total_skipped} skipped -> {out_dir}')


if __name__ == '__main__':
    main()
