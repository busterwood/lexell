# Lexell SQL Studio

SSMS-styled SQL web client built with a Lexell HTTP/database server and a zero-build vanilla JS + Web Components UI (`../web-components`).

## Database Support

Connects directly over Lexell's native wire-protocol clients with cooperative task parking (no C drivers or helper threads):
- **SQL Server** (`sqlserver` / `tds`): `GO [N]` batch splitting, multi-result sets, row counts, `PRINT`/diagnostics, `USE [db]`, `SET SHOWPLAN_XML` / `SET STATISTICS XML`, and Object Explorer (`sys.databases`, `sys.objects`, `sys.columns`, `sys.indexes`).
- **PostgreSQL** (`postgres` / `pgwire`): `;` statement splitting preserving `$tag$...$tag$` and nested comments, `lastServerError()` line/position mapping, transactions, `EXPLAIN (FORMAT JSON)`, and Object Explorer (`pg_database`, `pg_namespace`, `pg_class`, `pg_attribute`).
- **Oracle** (`oracle` / `tns`): `;` SQL vs PL/SQL `/` block splitting, warnings, `EXPLAIN PLAN FOR` + `DBMS_XPLAN.DISPLAY()`, `ALTER SESSION SET CURRENT_SCHEMA`, and Object Explorer (`all_users`, `all_objects`, `all_tab_columns`, `DBMS_METADATA.GET_DDL`).

## Build & Run

From the repository root (`~/Work/lexell`):

```sh
lexell/compiler/out/lxlc -O sqlstudio/sqlstudio.lxl -o sqlstudio/sqlstudio
./sqlstudio/sqlstudio --listen 127.0.0.1:5050
```

## `psql` Meta-Language Support

Each query tab maintains persistent `MetaState` (variables, `\timing`, `\if` stack, last query buffer) across PostgreSQL, SQL Server, and Oracle:
- **Schema introspection**: `\d[+]`, `\dt[+]`, `\dv[+]`, `\di[+]`, `\ds[+]`, `\df[+]`, `\dn[+]`, `\du[+]`, `\dg[+]`, `\l[+]` translated for the active database dialect.
- **Variables & conditionals**: `\set`, `\unset`, `:var`, `:'var'`, `:"var"`, `:{?var}`, `\if` / `\elif` / `\else` / `\endif` (plus built-ins `USER`, `HOST`, `PORT`, `DBNAME`, `ROW_COUNT`, `ERROR`, `SQLSTATE`).
- **Execution & output helpers**: `\g`, `\gx`, `\gdesc`, `\gset [PREFIX]`, `\gexec`, `\gbar [COL] [WIDTH]`, `\watch [SEC] [COUNT]` (live SSE streaming via `?stream=1` with Cancel support), `\echo`, `\qecho`, `\warn`, `\timing`, `\conninfo`, `\encoding`, `\c [DBNAME]`, `\r`, `\?`, `\h`.
- Host OS/file escapes (`\!`, `\i`, `\ir`, `\w`, `\o`, `\cd`, `\getenv`, `\q`) are disabled in web server mode.

## Tests

```sh
lexell/compiler/out/lxlc sqlstudio/test_engine.lxl -o /tmp/sqlstudio_test_engine
LXL_CHECK=1 /tmp/sqlstudio_test_engine
lexell/compiler/out/lxlc sqlstudio/test_meta.lxl -o /tmp/sqlstudio_test_meta
LXL_CHECK=1 /tmp/sqlstudio_test_meta
node sqlstudio/test_e2e.mjs
lexell/compiler/out/lxlc lexell/cmd/lexdb.lxl -o /tmp/lexdb_test
node sqlstudio/test_live_lexdb.mjs
```
