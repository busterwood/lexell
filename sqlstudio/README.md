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

## Tests

```sh
lexell/compiler/out/lxlc sqlstudio/test_engine.lxl -o /tmp/sqlstudio_test_engine
LXL_CHECK=1 /tmp/sqlstudio_test_engine
node sqlstudio/test_e2e.mjs
```
