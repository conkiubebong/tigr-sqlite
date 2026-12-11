# tigr-sqlite

SQLite for Tigr: a binding to the SQLite library that is already on the machine, with a safe API in the spirit of Rust `rusqlite` and Go `database/sql` + `modernc.org/sqlite`. It opens real database files (WAL, transactions, backup, `VACUUM INTO`, `serialize`) and keeps them across runs, which `tigr-minidb` (in memory) does not.

```python
import sqlite

db: sqlite.Connection = sqlite.open("router.db")
db.pragma_set("journal_mode", "WAL")
db.pragma_set("synchronous", "NORMAL")
db.busy_timeout(5000)
db.execute_batch("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v BLOB, n INTEGER)")

db.begin()
db.execute("INSERT OR REPLACE INTO kv VALUES (?, ?, ?)", [sqlite.text("héllo"), sqlite.blob_of([0, 255]), sqlite.integer(9223372036854775807)])
db.commit()

st: sqlite.Statement = db.prepare("SELECT k, n FROM kv WHERE n > ?")
rows: sqlite.Rows = st.query([sqlite.integer(0)])
while rows.next():
    print(rows.get_text(0), rows.get_int(1))
st.finalize()
db.close()
```

## Install

```sh
daomai install tigr-sqlite
```

Imports: `sqlite` (the API) and `sqlite_sys` (the selection of the system layer, see "Targets"). A Windows program needs nothing else (`winsqlite3.dll` is part of Windows 10 1809 and later). A **Linux program needs one extra file** next to its entry file, named `sqlite_sys.tg`, with one line:

```python
from sqlite._sys_linux import *
```

and is built with `daomai build app.tg --target linux-x64 -o app` (the machine needs `libsqlite3.so.0`, Debian package `libsqlite3-0`).

## Targets

| target | library | status |
| --- | --- | --- |
| windows-x64 | `winsqlite3.dll` from System32 (SQLite 3.43.2 here); default | verified: all tests, native build |
| windows-x64, bundled | official `sqlite3.dll` next to the program (`sqlite_sys.tg`: `from sqlite._sys_windll import *`) | verified with SQLite 3.55.0 from sqlite.org: API test and both differential scenarios |
| linux-x64 | `libsqlite3.so.0` (Debian 13: 3.46.1) | verified in WSL2 Debian 13: all tests, `--target linux-x64` build |
| linux-x64, shipped library | your own `libsqlite3.so.0` found through `LD_LIBRARY_PATH` | verified with a 3.55.0 library built from the official amalgamation |
| macOS, Android | `libsqlite3.dylib` / `libsqlite3.so` | not tried (no system layer yet) |

Library version: tested with 3.43.2, 3.46.1 and 3.55.0. Every entry point used exists since SQLite 3.23; older libraries are untested.

### How a program finds or ships the library

- **Windows.** `dll="winsqlite3.dll"` is an import-table entry: the loader finds the copy in System32 (present since Windows 10 1809 / Server 2019; absent on older systems, where the program ends at start with status `0xC0000135` and no message). To ship SQLite instead, copy the official `sqlite3.dll` (public domain, `sqlite-dll-win-x64-*.zip` from sqlite.org) next to the executable and select `_sys_windll`; the loader looks in the application directory first.
- **Linux.** The generated ELF has `NEEDED libsqlite3.so.0` and no RUNPATH, so ld.so searches `LD_LIBRARY_PATH`, the system directories and the cache. A missing library is the loader's message `error while loading shared libraries: libsqlite3.so.0: cannot open shared object file` (status 127). To ship a copy, put `libsqlite3.so.0` beside the program and start it with `LD_LIBRARY_PATH=. ./app` (a wrapper script or a systemd `Environment=`). DaoMai 0.2.4 cannot `dlopen` a library at run time and call into it (no indirect calls on Linux), so there is no search-and-fallback inside the program.
- **Licence.** SQLite is in the public domain; there is nothing to attribute or to open-source when a program ships `sqlite3.dll` or `libsqlite3.so.0`. This module contains no SQLite code.

## Design

### Decision: a binding over FFI, tested by experiment

(a) was tried first and works on both targets, so (b) is not needed. What the experiments showed (details with minimal reproductions in `work/ecosystem/compiler-gaps-sqlite.md` of the Tigr repository):

| fact (DaoMai 0.2.4) | consequence in this module |
| --- | --- |
| `@extern` cannot pass or return `double` on any target (docs/ffi.md says Windows can) | a REAL travels as the bit pattern of its IEEE-754 double in an `int` and goes in and out through an `sqlite3_value` (`bind_value`, `column_value`; the double is the first 8 bytes of the value). `real_selftest()` checks that on the loaded library, `open` runs it once, and REAL binding or reading raises `SQLITE_MISUSE` when it fails. Passed on 3.43.2, 3.46.1, 3.55.0 |
| Linux back end: no float, no list or `str` arguments to `@extern`, no indirect calls, `mem.alloc` crashes, no module `global`, no virtual calls | the Linux layer uses ints only and `calloc`; strings and blobs are copied byte by byte; module state lives in one-element lists; no class hierarchy; `SqliteError` has `describe()`, not `__str__` |
| no target conditionals, `dll=` is a literal | a one-file selection (`sqlite_sys.tg`), the same convention as `tigr-net` |
| `list[u8]` is not packed; text needs `decode_utf8`/`encode_utf8z` | every TEXT read costs about 2 microseconds (see Performance) |

A sans-IO core does not fit here: the library does the I/O. The shape is a platform-independent core (`sqlite/_core.tg`, about 900 lines) over a 60-function system layer generated from one table (`tools/gen_sys.ps1` writes `sqlite/_sys_win.tg`, `_sys_windll.tg`, `_sys_linux.tg`), so the three layers cannot drift apart.

### API choices

- **Errors are exceptions** (`SqliteError` with `code` (primary), `extended`, `message`, `sql`; `error_name(code)`); Go's `(value, error)` and rusqlite's `Result` have no counterpart in Tigr. The messages are those of `sqlite3_errmsg`, byte for byte what rusqlite reports.
- **Values are explicit** (`sqlite.integer(1)`, `sqlite.text("x")`, `sqlite.blob_of([1, 2])`, `sqlite.null()`, `sqlite.real_bits(bits)`), because Tigr has no `any`. Reading is either by column (`get_int`, `get_text`, `get_blob`, `get_real_bits`, `is_null`, `column_type`) or as `Value`s (`get_value`, `get_row`, `query_all`).
- **INTEGER is the full signed 64-bit `int`.** No conversion happens in either direction.
- **TEXT is UTF-8.** `get_text` returns a `str`; bytes that are not valid UTF-8 come back as U+FFFD, so use `get_blob` (the stored bytes) when the exact bytes matter. A NUL inside a text is kept in both directions (`decode_utf8` alone would stop at it).
- **REAL**: `real_bits` / `get_real_bits` everywhere; `real(f)` / `get_real(i)` for programs that can use `float` (Windows; on Linux the compiler cannot build float code).
- **Prepared statements are explicit** (`prepare`, `query`/`execute` reuse one, `finalize`), no hidden statement cache, so a long-running program has no cache to size. `execute` discards result rows (as Go's `Exec` does; rusqlite's `execute` refuses a statement that returns rows).
- **No connection pool.** A Tigr program has one thread; the router's own store pins `database/sql` to one connection for the same reason. Several `Connection`s on one file work (busy and WAL behaviour are SQLite's, see the tests).
- **Pragmas** through `pragma_get(name)` and `pragma_set(name, value)`; the name and the value are checked (`[A-Za-z0-9_.]`, a number or a quoted literal) because `PRAGMA` takes no parameters. modernc's DSN extras (`_pragma=...`, `_txlock=...`) are not SQLite and are not supported: call `busy_timeout` and `pragma_set`. `file:` URIs (`file:x.db?mode=ro`) are SQLite's and work.
- **Backup and snapshots**: `backup_to(path)` (online backup API), `vacuum_into(path)`, `serialize()` (the database as bytes), `wal_checkpoint(mode)`.
- Not provided: user-defined SQL functions and collations (they need C callbacks with `double` or text arguments; the Linux back end has no callbacks with these), hooks, blob streaming, extension loading, `deserialize`. Nobody in the router needs them.

## API

| area | names |
| --- | --- |
| open | `open(path)`, `open_memory()`, `open_readonly(path)`, `open_with(path, flags)`, `Connection.close()` |
| run | `execute(sql, params) -> changes`, `execute_batch(sql)`, `query_all(sql, params)`, `query_row`, `scalar_int`, `scalar_text`, `prepare(sql)` |
| statement | `Statement.bind`, `bind_named`, `bind_all`, `step`, `execute`, `query -> Rows`, `reset`, `finalize`, `column_count`, `column_name(s)`, `parameter_count`, `parameter_index`, `parameter_name`, `is_readonly` |
| rows | `Rows.next`, `close`, `get_int`, `get_text`, `get_blob`, `get_real_bits`, `get_real`, `get_value`, `get_row`, `is_null`, `column_type` (the same on `Statement`) |
| values | `null`, `integer`, `real_bits`, `real`, `text`, `blob`, `blob_of`, `boolean`, `Value.kind/i/text/blob`, `text_of_bytes` |
| transactions | `begin`, `begin_immediate`, `begin_exclusive`, `commit`, `rollback`, `savepoint`, `release`, `rollback_to`, `in_transaction` |
| connection | `busy_timeout`, `interrupt`, `last_insert_rowid`, `changes`, `total_changes`, `pragma_get`, `pragma_set`, `table_exists`, `column_exists`, `wal_checkpoint`, `backup_to`, `vacuum_into`, `serialize` |
| errors | `SqliteError` (`code`, `extended`, `message`, `sql`, `describe()`), `error_name`, the `SQLITE_*` constants |
| misc | `library_version`, `library_version_number`, `source_id`, `system_layer`, `quote_ident`, `quote_literal`, `real_selftest`, `monotonic_us` |

`MODULE_MAP.md` lists the source files.

## The router's database

`E:\github\daomai-router-minios` (read only) keeps everything in one SQLite file through `modernc.org/sqlite`: 22 tables, `CREATE ... IF NOT EXISTS`, `ALTER TABLE ADD COLUMN` migrations driven by `PRAGMA table_info`, a rebuild-the-table migration (`dns_proxies`), partial unique indexes, `ON CONFLICT` upserts, foreign keys, WAL + `synchronous = NORMAL` + `busy_timeout`, `VACUUM`, `VACUUM INTO`, `wal_checkpoint(TRUNCATE)`, `sqlite3_serialize`, a second `mode=ro` connection.

To show the binding runs its migrations unchanged, `tests/router/make_corpus.ps1` copies the router's `internal/store` package to a scratch directory (the repository is not touched), puts a recording wrapper around the modernc driver and runs the router's own `go test`: 5539 lines (statements, opens, closes) on 53 connections, taken from the upgrade and migration tests (databases created by older versions, then opened by the current `Open`) and the CRUD tests of the main tables, with the schema (`sqlite_master`) dumped before each close. `tests/diff/router_store.txt` is that SQL, with its arguments; replaying it through tigr-sqlite gives exactly the result stream of rusqlite and modernc: every row, every value, every error code and extended code, on Windows and in Linux (32976 lines, `tests/diff/expected/router_store.*.out`). Nothing in the router changes: the SQL is the router's text.

What a Tigr router would write is `store.tg` over this module in the same places: `sql.Open` becomes `sqlite.open`, `db.ExecContext` becomes `execute`, a `BeginTx` block becomes `begin_immediate`/`commit` with `rollback` in the `except`, `rows.Scan` becomes the `get_*` calls.

## Tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run_tests.ps1 -Linux     # Windows, plus linux-x64 in WSL Debian
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run_tests.ps1            # Windows only
```

Result of the last run: `tests/test_api.tg` 114 of 114 checks on Windows and 114 of 114 on Linux; differential scenarios all equal. The tests need no network, cargo or go: the rusqlite and modernc results are committed (`tests/diff/expected/`). `-Daomai <path>` selects the compiler (default `work/release/v0.2.4`).

### Differential tests

`tests/diff/scenario.txt` (generated by `make_scenario.ps1`, 226 lines) and `router_store.txt` are scripts in a line protocol (`tests/diff/PROTOCOL.md`). Three runners execute the same file and print a canonical result stream: `runner.tg` (this module), `rust/` (rusqlite 0.44.0, bundled SQLite) and `go/` (modernc.org/sqlite v1.64.0 through `database/sql`). `tests/diff/run_diff.ps1 -Regen` rebuilds the Rust and Go runners (needs cargo and go) and rewrites the golden files; without `-Regen` it only checks.

The scenario covers: NULL, INTEGER (int64 maximum and minimum, 2^31 and 2^32 edges), REAL (bit patterns: 0.1, -0.0, 1e308, 5e-324, 1.797e308, infinities, a NaN that becomes NULL, whole numbers kept as REAL), TEXT (empty, Latin accents, CJK, emoji, combining marks, quotes, CR/LF/tab, an embedded NUL), BLOB (empty, NULs, all 256 byte values, zeroblob), affinity conversions, integer overflow into REAL, `typeof`, date/time and JSON functions, `changes` and `last_insert_rowid`, upsert, `RETURNING`, 42 error cases with primary and extended codes (syntax, missing objects, UNIQUE, NOT NULL, CHECK, PRIMARY KEY, FOREIGN KEY, datatype mismatch, integer overflow, TOOBIG, cannot open, not a database, BUSY, misuse of transactions and savepoints), batches that stop at their first error, a statement that fails on its second row, transactions and savepoints, DDL and `sqlite_master`, generated columns, views, triggers, `WITHOUT ROWID`, recursive CTEs, 2000-row tables, pragmas, persistence (write, close, reopen, read; also `user_version`), WAL, `VACUUM INTO` and reopening the copy, two connections to one file (BUSY, visibility after COMMIT).

| comparison | result |
| --- | --- |
| tigr-sqlite (Windows) vs rusqlite | identical: 443 lines (scenario), 32976 (router) |
| tigr-sqlite (Windows) vs modernc | identical (modernc reports a first-step error before the column names, so COLS and END lines are left out of this comparison) |
| tigr-sqlite (Linux, SQLite 3.46.1) vs rusqlite and vs modernc | identical |
| rusqlite (bundles SQLite 3.55.0) vs modernc (SQLite 3.54.1) | identical, so the scenarios hide no library-version difference |
| error messages, 42 + 12 | identical to rusqlite's (rusqlite appends the path to `unable to open database file`; modernc prefixes its `SQL logic error: ` text) |
| bundled SQLite 3.55.0 (`sqlite3.dll`; Linux `libsqlite3.so.0` built from the amalgamation) | identical to the committed streams, run by hand (see "How a program finds or ships the library") |

SQLite versions differ per library (tigr-sqlite 3.43.2 and 3.46.1, rusqlite 3.55.0, modernc 3.54.1); the scenario was written so that behaviour differences between versions do not show (for example it binds `-0.0` instead of writing the literal, which newer SQLite normalises).

## Performance

`tests/bench/run_bench.ps1 -Runs 3 -Linux` runs the same five phases in the three languages (100 000 rows, a unique index, WAL, `synchronous = NORMAL`, the checksum of every phase must agree). Best of 3, operations per second, native builds; Windows 10 x64 on an NTFS disk, Linux is WSL2 Debian 13 on its ext4 disk:

| operations per second | tigr-sqlite Windows | rusqlite Windows | modernc Windows | tigr-sqlite Linux | modernc Linux |
| --- | ---: | ---: | ---: | ---: | ---: |
| insert in one transaction | 172,095 | 343,924 | 137,261 | 207,460 | 136,346 |
| select by rowid (prepared, 3 columns read) | 49,962 | 62,713 | 33,604 | 110,535 | 60,523 |
| select by indexed text key | 41,234 | 44,031 | 23,594 | 96,665 | 42,864 |
| insert, one transaction each (autocommit) | 15,173 | 16,986 | 12,556 | 18,401 | 12,960 |
| full scan, 4 columns (rows per second) | 353,553 | 1,897,945 | 1,048,480 | 398,886 | 844,432 |

Reading: against modernc (translated C, no FFI) tigr-sqlite is 1.2 to 2.3 times faster on writes and point selects. Against rusqlite, point selects and autocommit inserts are within 25 percent on Windows (SQLite and the file system dominate) and the bulk insert runs at half the speed: each parameter is converted and copied byte by byte (Value objects, a native buffer per text). Scans are 5 times slower than rusqlite: each TEXT value is copied byte by byte out of the library and converted with `decode_utf8` (about 1.4 microseconds for 23 bytes; `encode_utf8z` 0.77) because DaoMai 0.2.4 cannot view foreign memory as a `str`. `get_blob` avoids the conversion when the bytes are enough. Measured and kept: a variant that copies eight bytes per `mem.read` was no faster, since the list and the conversion dominate, not the loop.

## Compiler gaps

Fifteen findings with reproductions are in `work/ecosystem/compiler-gaps-sqlite.md` of the Tigr repository. The ones that shape this module: no `double` in `@extern` calls on any target; the Linux back end has no float, no list/`str` extern arguments, no indirect calls, a crashing `mem.alloc`, no module `global` writes, no virtual calls; `int("-9223372036854775808")` fails; no integer clock and no stdin; `decode_utf8` stops at NUL.

## Origin

SQLite 3 (https://www.sqlite.org/), public domain, used as a system library, not copied. API after rusqlite 0.44.0 (MIT, https://github.com/rusqlite/rusqlite) and Go `database/sql` + `modernc.org/sqlite` v1.64.0 (BSD-3-Clause, https://gitlab.com/cznic/sqlite); both are run as the reference by the tests, and no code of either is copied. Their licence texts and SQLite's notice are in `LICENSE-UPSTREAM`. The module itself is under MIT or Apache-2.0 (`LICENSE-MIT`, `LICENSE-APACHE`).
