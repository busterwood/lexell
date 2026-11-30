# PostgreSQL door: SQL reference

The PostgreSQL door takes PostgreSQL's SQL. lexdb follows PostgreSQL 18, with some of PostgreSQL 19 (`WAIT FOR
LSN`, `ON CONFLICT DO SELECT`), and reports itself as server version 16.0. Each page names what lexdb lacks or does
differently.

This index lists everything the door takes today. Pages not written yet are listed without a link.

## Statements

### Queries

| Statement | What it does |
|---|---|
| [SELECT](select.md) | Queries: [joins](select-join.md), `LATERAL`, [grouping and `GROUPING SETS`](select-group-by.md), [windows](over.md), `DISTINCT ON`, `LIMIT`/`OFFSET`/`FETCH`, `FOR UPDATE`, set operations, [`MATCH_RECOGNIZE`](match-recognize.md), [`GRAPH_TABLE`](graph-table.md). `SELECT ... INTO` makes a table. lexdb's [`WAIT n SECONDS`](select-wait.md) suffix waits for rows. |
| [VALUES](values.md) | A table of literal rows. |
| [WITH](with.md) | Common table expressions, `WITH RECURSIVE`, before `SELECT`, `INSERT`, `UPDATE`, `DELETE` or `MERGE`. |
| [EXPLAIN](explain.md) | The plan of a `SELECT`, `UPDATE`, `DELETE` or `MERGE`; `EXPLAIN ANALYZE` of a `SELECT`. |

### Changing data

| Statement | What it does |
|---|---|
| [INSERT](insert.md) | Adds rows; `ON CONFLICT`, `RETURNING`. |
| [UPDATE](update.md) | Changes rows; `FROM`, `RETURNING`, lexdb's `WITH (batch_rows n)`. |
| [DELETE](delete.md) | Removes rows; `USING`, `RETURNING`, `WITH (batch_rows n)`. |
| [MERGE](merge.md) | Inserts, updates or deletes by a join. |
| [TRUNCATE](truncate.md) | Empties tables; `RESTART IDENTITY`, `CASCADE`. |
| [COPY](copy.md) | Bulk load and unload, text and CSV: see also [bulk loading](../../bulk-load.md#postgresql-copy). |

### Tables, indexes and other objects

| Statement | What it does |
|---|---|
| [CREATE TABLE](create-table.md) | Tables: temporary and unlogged, constraints (`NOT VALID`, `NOT ENFORCED`), identity, serial and generated columns. |
| [CREATE TABLE AS](create-table-as.md) | A table from a query. |
| [ALTER TABLE](alter-table.md) | Columns, constraints (`VALIDATE`, `ALTER CONSTRAINT [NOT] ENFORCED`), types, defaults, identity, renames, `SET SCHEMA`, `OWNER TO`. |
| [DROP TABLE](drop-table.md) | |
| [CREATE INDEX](create-index.md) | B-tree indexes, unique, on expressions, partial, `CONCURRENTLY`. |
| [ALTER INDEX](alter-index.md), [DROP INDEX](drop-index.md) | Rename; drop. |
| [CREATE VIEW](create-view.md), [ALTER VIEW](alter-view.md), [DROP VIEW](drop-view.md) | Views (read-only). |
| [CREATE MATERIALIZED VIEW](create-materialized-view.md) | `REFRESH [CONCURRENTLY]`, `WITH [NO] DATA`, `ALTER` / `DROP MATERIALIZED VIEW`, incremental `FAST ON COMMIT` / `ON STATEMENT`, `pg_matviews`. |
| [CREATE SEQUENCE](create-sequence.md), [ALTER SEQUENCE](alter-sequence.md), [DROP SEQUENCE](drop-sequence.md) | Sequences. |
| [CREATE DATABASE](create-database.md), [ALTER DATABASE](alter-database.md), [DROP DATABASE](drop-database.md) | Databases; `TEMPLATE` forks one, `RESET` puts a fork back, `lexdb_fork`. |
| [CREATE SCHEMA](create-schema.md), [ALTER SCHEMA](alter-schema.md), [DROP SCHEMA](drop-schema.md) | Schemas. |
| [CREATE TYPE](create-type.md), [ALTER TYPE](alter-type.md), [DROP TYPE](drop-type.md) | Enum types. |
| [CREATE ASSERTION](create-assertion.md), [DROP ASSERTION](drop-assertion.md) | The SQL standard's constraint across tables; lexdb's own here (PostgreSQL has none); `DEFERRABLE`. |
| [CREATE PROPERTY GRAPH](create-property-graph.md), [DROP PROPERTY GRAPH](drop-property-graph.md) | SQL:2023 property graphs (SQL/PGQ; PostgreSQL has none), queried with [`GRAPH_TABLE`](graph-table.md). |
| [CREATE FUNCTION](create-function.md), [CREATE PROCEDURE](create-procedure.md), [DROP FUNCTION, DROP PROCEDURE](drop-function.md) | Routines in `LANGUAGE sql` (`AS '...'`, `BEGIN ATOMIC`, `RETURN`). |
| [CALL](call.md) | Calls a procedure. |

### Roles and privileges

| Statement | What it does |
|---|---|
| [CREATE ROLE, CREATE USER](create-role.md) | Roles, with `LOGIN`, `SUPERUSER`, `PASSWORD`. |
| [ALTER ROLE, ALTER USER](alter-role.md), [DROP ROLE, DROP USER](drop-role.md) | |
| [GRANT](grant.md), [REVOKE](revoke.md) | Table, view, sequence, schema, function and database privileges, `ON ALL TABLES IN SCHEMA`; role membership. |
| [SET ROLE, SET SESSION AUTHORIZATION](set-role.md) | |

### Transactions

| Statement | What it does |
|---|---|
| [BEGIN, START TRANSACTION](begin.md) | `READ ONLY`, `READ WRITE`, `ISOLATION LEVEL` (read committed unless `SERIALIZABLE` is asked for). |
| [COMMIT, END](commit.md) | |
| [ROLLBACK, ABORT](rollback.md) | |
| [SAVEPOINT](savepoint.md), [RELEASE SAVEPOINT](release-savepoint.md), [ROLLBACK TO SAVEPOINT](rollback-to-savepoint.md) | |
| [SET CONSTRAINTS](set-constraints.md) | Foreign keys and assertions: deferred or immediate. |

### Session and server

| Statement | What it does |
|---|---|
| [SET](set.md), [RESET](reset.md), [SHOW](show.md) | Settings; `SET TIME ZONE`, `SET search_path`. |
| [DISCARD, DEALLOCATE](discard.md) | |
| [WAIT FOR LSN](wait-for-lsn.md) | Waits on a replica for a commit (PostgreSQL 19). See [replicas](../../replicas.md). |
| [ANALYZE](analyze.md) | Gathers the planner's statistics. |
| [VACUUM](vacuum.md), [CHECKPOINT](checkpoint.md), [REINDEX](reindex.md), [CLUSTER](cluster.md) | `CHECKPOINT` writes one; `VACUUM` rewrites row leaves as column leaves; `REINDEX` and `CLUSTER` are checked and do nothing. |

### Not in this door

`COMMENT ON` (a syntax error; `obj_description` gives nothing), `DO`, PL/pgSQL (functions in any language but `sql`:
42704), triggers, `LOCK TABLE`, SQL-level `PREPARE` and `EXECUTE` (the protocol's prepared statements work), cursors
(`DECLARE`, `FETCH`), `LISTEN`/`NOTIFY`, domains, extensions, `CREATE DATABASE`.

## Data types

| Type | Names |
|---|---|
| [Integers](data-types-numeric.md) | `smallint` (`int2`), `integer` (`int`, `int4`), `bigint` (`int8`), `smallserial`, `serial`, `bigserial` |
| [Exact numbers](data-types-numeric.md) | `numeric(p, s)`, `decimal(p, s)`: precision up to 38 |
| [Floating point](data-types-numeric.md) | `real` (`float4`), `double precision` (`float8`), `float(p)` |
| [Text](data-types-character.md) | `text`, `varchar(n)` (`character varying`), `char(n)` (`character`, `bpchar`), `"char"`, `name` |
| [Binary](data-types-binary.md) | `bytea` |
| [Boolean](data-types-boolean.md) | `boolean` (`bool`) |
| [Date and time](data-types-datetime.md) | `date`, `time(p)`, `timestamp(p)`, `timestamptz`, `interval`. No `time with time zone`. |
| [UUID](data-types-uuid.md) | `uuid` |
| [Arrays](data-types-arrays.md) | `type[]` of the types above (one dimension) |
| [Enums](data-types-enum.md) | `CREATE TYPE ... AS ENUM` |
| [JSON](functions-json.md) | `json`, `jsonb` (`json[]`, `jsonb[]`) |
| [System](data-types-system.md) | `oid`, `regclass`, `regtype`, `regnamespace`, `regproc`, `regprocedure`, `regrole`, `int2vector`, `oidvector` |

Not available: `xml`, `money`, `bit`, network and geometric types, ranges, domains, composite types.

Casts, typed constants and the common type of mixed values: [type conversion](type-conversion.md).

## Functions

| Family | Functions |
|---|---|
| [String](functions-string.md), [conversion](functions-string-convert.md) | `lower`, `upper`, `initcap`, `length`, `char_length`, `octet_length`, `substr`, `substring`, `position`, `strpos`, `overlay`, `trim`, `btrim`, `ltrim`, `rtrim`, `lpad`, `rpad`, `left`, `right`, `repeat`, `replace`, `translate`, `reverse`, `split_part`, `concat`, `concat_ws`, `format`, `chr`, `ascii`, `quote_literal`, `quote_nullable`, `quote_ident`, `starts_with`, `md5`, `encode`, `decode`, `to_hex`, `to_bin`, `to_oct`, `unistr`, `casefold`, `string_to_array`, `string_to_table` |
| [Pattern matching](functions-pattern.md) | `LIKE`, `ILIKE`, `SIMILAR TO`, `~` and its forms, `regexp_replace`, `regexp_match`, `regexp_matches`, `regexp_like`, `regexp_count`, `regexp_instr`, `regexp_substr`, `regexp_split_to_table`, `regexp_split_to_array` |
| [Mathematical](functions-math.md) | `abs`, `sign`, `ceil`, `ceiling`, `floor`, `round`, `trunc`, `div`, `mod`, `gcd`, `lcm`, `power`, `sqrt`, `cbrt`, `exp`, `ln`, `log`, `log10`, `pi`, `degrees`, `radians`, `random`, `width_bucket`, `scale`, `min_scale`, `trim_scale`, `num_nulls`, `num_nonnulls`, `bit_count`, `erf`, `erfc`, `gamma`, `lgamma`, `crc32`, `crc32c` |
| [Trigonometric](functions-trig.md) | `sin`, `cos`, `tan`, `cot`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, and the degree forms `sind` ... `atan2d` |
| [Date and time](functions-datetime.md) | `now`, `current_date`, `current_time`, `current_timestamp`, `localtime`, `localtimestamp`, `transaction_timestamp`, `statement_timestamp`, `clock_timestamp`, `date_part`, `EXTRACT`, `date_trunc`, `date_bin`, `age`, `make_date`, `make_interval`, `make_timestamp`, `make_timestamptz`, `to_timestamp`, `isfinite`, `date_add`, `date_subtract`, `AT TIME ZONE` |
| [Formatting](functions-formatting.md) | `to_char`, `to_number`, `to_date`, `to_timestamp` |
| [Conditional](functions-conditional.md) | `CASE`, `coalesce`, `nullif`, `greatest`, `least`, `error_on_null` |
| [Arrays](functions-array.md) | `array_append`, `array_prepend`, `array_cat`, `array_remove`, `array_replace`, `array_position`, `array_positions`, `array_to_string`, `array_length`, `array_lower`, `array_upper`, `array_ndims`, `array_dims`, `cardinality`, `trim_array`, `array_reverse`, `array_shuffle`, `array_sample`, `unnest`, `generate_subscripts` |
| [UUID](functions-uuid.md) | `gen_random_uuid`, `uuidv4`, `uuidv7`, `uuid_extract_version`, `uuid_extract_timestamp` |
| [JSON](functions-json.md) | `json` / `jsonb` operators (`->`, `->>`, `#>`, `#>>`, `@>`, `<@`, `?`, `?|`, `?&`, `||`, `-`, `#-`, `@?`, `@@`), `to_json`/`to_jsonb`, `array_to_json`, `json_build_*`, `json_typeof`, `json_array_length`, `json_extract_path*`, `json_strip_nulls`, `jsonb_set`, `jsonb_insert`, `jsonb_pretty`, `jsonb_path_*`, `json_each*`, `json_array_elements*`, `json_object_keys`, `json_agg`, `json_object_agg`, and SQL/JSON (`IS JSON`, `JSON`, `JSON_SCALAR`, `JSON_SERIALIZE`, `JSON_VALUE`, `JSON_QUERY`, `JSON_EXISTS`, `JSON_OBJECT`, `JSON_ARRAY`, `JSON_ARRAYAGG`, `JSON_OBJECTAGG`, `JSON_TABLE`) |
| [Aggregate](functions-aggregate.md) | `count`, `sum`, `avg`, `min`, `max`, `string_agg`, `array_agg`, `bool_and`, `bool_or`, `every`, `bit_and`, `bit_or`, `bit_xor`, `any_value`, `stddev`, `stddev_samp`, `stddev_pop`, `variance`, `var_samp`, `var_pop`, `percentile_cont`, `percentile_disc` |
| [Window](functions-window.md) | `row_number`, `rank`, `dense_rank`, `percent_rank`, `cume_dist`, `ntile`, `lag`, `lead`, `first_value`, `last_value`, `nth_value` (with `IGNORE NULLS`), and every aggregate with `OVER` |
| [Set-returning](functions-srf.md) | `generate_series`, `unnest [WITH ORDINALITY]`, `regexp_matches`, `regexp_split_to_table`, `string_to_table` |
| [Sequences](functions-sequence.md) | `nextval`, `currval`, `setval`, `lastval` |
| [Session](functions-session.md) | `current_user`, `session_user`, `current_role`, `current_schema`, `current_database`, `version`, `current_setting`, `set_config`, `pg_backend_pid`, `txid_current`, `pg_current_xact_id`, `pg_typeof` |
| [Replication](functions-replication.md) | `pg_is_in_recovery`, `pg_current_wal_lsn`, `pg_current_wal_insert_lsn`, `pg_current_wal_flush_lsn`, `pg_last_wal_replay_lsn`, `pg_last_wal_receive_lsn` |
| [Advisory locks](functions-advisory-lock.md) | `pg_advisory_lock`, `pg_try_advisory_lock`, `pg_advisory_xact_lock`, `pg_try_advisory_xact_lock`, `pg_advisory_unlock`, `pg_advisory_unlock_all`, and their `_shared` forms |
| [Catalog](functions-catalog.md) | `pg_get_userbyid`, `pg_table_is_visible`, `pg_type_is_visible`, `pg_function_is_visible`, `pg_get_expr`, `pg_get_constraintdef`, `pg_get_indexdef`, `pg_get_viewdef`, `pg_get_functiondef`, `pg_get_function_arguments`, `pg_get_function_result`, `pg_get_serial_sequence`, `to_regclass`, `to_regtype`, `to_regnamespace`, `obj_description`, `col_description`, `has_table_privilege`, `has_schema_privilege`, `has_database_privilege`, `has_sequence_privilege`, `has_function_privilege`, `has_any_column_privilege`, `pg_relation_size`, `pg_total_relation_size`, `pg_table_size`, `pg_indexes_size`, `pg_database_size`, `pg_size_pretty`, `format_type`, `pg_encoding_to_char` |

## Operators

See [operators](operators.md).

Comparison (`=`, `<>`, `!=`, `<`, `<=`, `>`, `>=`), `BETWEEN [SYMMETRIC]`, `IN`, `ANY`/`SOME`/`ALL`, `EXISTS`,
`IS [NOT] NULL / TRUE / FALSE / UNKNOWN / DISTINCT FROM`; arithmetic (`+ - * / % ^`, unary `-` `+`); bitwise
(`& | # ~ << >>`); `||` for text and arrays; array `@>`, `<@`, `&&`; pattern `LIKE`, `ILIKE`, `SIMILAR TO`,
`~ ~* !~ !~*`; `::` casts, `AT TIME ZONE`, `COLLATE` (read and ignored); `AND`, `OR`, `NOT`.

## System catalog

By group: [schemas and the database](catalog-schemas.md) · [tables and columns](catalog-tables.md) ·
[constraints and indexes](catalog-constraints.md) · [views and sequences](catalog-views-sequences.md) ·
[types](catalog-types.md) · [functions and procedures](catalog-routines.md) · [roles and
privileges](catalog-roles.md) · [statistics and other relations](catalog-other.md).

- **pg_catalog**: `pg_namespace`, `pg_class`, `pg_attribute`, `pg_attrdef`, `pg_type`, `pg_index`,
  `pg_constraint`, `pg_description`, `pg_sequence`, `pg_sequences`, `pg_enum`, `pg_collation`, `pg_am`,
  `pg_opclass`, `pg_database`, `pg_proc`, `pg_roles`, `pg_user`, `pg_auth_members`, `pg_inherits`, `pg_depend`,
  `pg_tables`, `pg_views`, `pg_indexes`, `pg_matviews`, `pg_settings` (empty), `pg_stat_user_tables`, `pg_language`,
  `pg_extension`, `pg_tablespace`, `pg_trigger`, `pg_rewrite`, `pg_policy`, `pg_publication` and others psql reads
  (empty where lexdb has no such object).
- **information_schema**: `schemata`, `tables`, `columns`, `views`, `table_constraints`, `key_column_usage`,
  `referential_constraints`, `constraint_column_usage`, `check_constraints`, `sequences`, `table_privileges`,
  `role_table_grants`, `column_privileges`, `routines`, `parameters`, `routine_privileges`, `role_routine_grants`,
  `view_table_usage`, `view_column_usage`, `domains`.

## Settings

`SET` and `SHOW`: `search_path`, `TimeZone`, `statement_timeout`, `max_recursion`, `max_statement_mem`,
`max_match_steps`, `query_rewrite_enabled`, and lexdb's `lexdb_planner` (`cost` or `rules`), `lexdb_batch`, `lexdb_autoanalyze`,
`lexdb_range_delete`. `SHOW` also gives `transaction_isolation`, `transaction_read_only`, `server_version`,
`server_encoding`, `client_encoding`, `DateStyle`, `IntervalStyle`, `standard_conforming_strings`, `is_superuser`,
`in_hot_standby` and other fixed values. Other names are accepted and ignored by `SET`.

## Errors

See [error codes](errors.md) for every code, its cause, and how to see it.

Errors carry PostgreSQL's SQLSTATE codes: 23505 (unique violation), 23503 (foreign key), 23502 (not null), 23514
(check), 42P01 (undefined table), 42703 (undefined column), 42883 (undefined function), 42601 (syntax error), 22P02
(invalid text representation), 22001 (string too long), 22003 (numeric out of range), 22012 (division by zero),
25006 (read-only transaction), 40001 (serialization failure), 57014 (canceled by timeout), 0A000 (not supported by
lexdb; the message begins `lexdb:`).
