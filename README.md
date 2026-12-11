# tigr-sqlite

SQLite3 bindings for Tigr over the system library (`winsqlite3.dll`, `libsqlite3.so.0`). Open databases, execute SQL, use prepared statements, bind parameters, iterate rows, manage transactions, run pragmas, back up and serialize. Works on Windows x64 and Linux x64.

## Install

```
daomai install tigr-sqlite
```

## Quick start

```tigr
import sqlite

db = sqlite.open(":memory:")

db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)")
db.execute("INSERT INTO users (name) VALUES (?)", [sqlite.text("Alice")])
db.execute("INSERT INTO users (name) VALUES (?)", [sqlite.text("Bob")])

rows = db.query_all("SELECT id, name FROM users ORDER BY id", [])
for row in rows:
    print(row[0].i, row[1].text)

db.close()
```

## API

### `open(path: str) -> Connection`
Open (create if missing) a read-write database. `":memory:"` gives a private in-memory database.

### `open_memory() -> Connection`
New private in-memory database.

### `open_readonly(path: str) -> Connection`
Open an existing database read-only.

### `Connection`
An open database.

### `Connection.execute(sql: str, params: list[Value]) -> int`
Run one statement, return the number of rows changed.

### `Connection.execute_batch(sql: str) -> None`
Run any number of `;`-separated statements without parameters.

### `Connection.prepare(sql: str) -> Statement`
Compile one statement. Call `finalize()` when done.

### `Connection.query_all(sql: str, params: list[Value]) -> list[list[Value]]`
Run a query and return all rows.

### `Connection.query_row(sql: str, params: list[Value]) -> list[Value]`
Return the first row, or `[]` when the query returns no rows.

### `Connection.scalar_int(sql: str, params: list[Value], default: int) -> int`
Return the first column of the first row as an integer.

### `Connection.scalar_text(sql: str, params: list[Value], default: str) -> str`
Return the first column of the first row as text.

### `Connection.begin() / commit() / rollback()`
Transaction control. Also: `begin_immediate()`, `begin_exclusive()`, `savepoint()`, `release()`, `rollback_to()`.

### `Connection.last_insert_rowid() -> int`
Rowid of the last successful INSERT.

### `Connection.busy_timeout(ms: int) -> None`
Wait up to `ms` milliseconds for a locked connection before raising `SQLITE_BUSY`.

### `Connection.backup_to(path: str) -> None`
Copy the database to `path` using the online backup API.

### `Connection.serialize() -> list[u8]`
Return the database as bytes (what the file would hold).

### `Statement`
A prepared statement. Methods: `bind(index, value)`, `bind_named(name, value)`, `bind_all(params)`, `step()`, `execute(params)`, `query(params)`, `reset()`, `finalize()`. Column access: `get_int(i)`, `get_text(i)`, `get_blob(i)`, `get_value(i)`, `get_row()`, `is_null(i)`.

### `Rows`
Cursor from `Statement.query()`. Call `next()` to advance; `get_int(i)`, `get_text(i)`, `get_blob(i)`, `get_value(i)`, `get_row()`. Call `close()` to stop early.

### `Value`
An SQLite value. Build with `null()`, `integer(v)`, `text(s)`, `blob(data)`, `real_bits(bits)`, `boolean(v)`. Read `kind`, `i`, `text`, `blob`.

### `null() / integer(v) / text(s) / blob(data) / boolean(v) -> Value`
Value constructors.

### `SqliteError`
Raised on SQLite failures. Fields: `message`, `code`, `extended`, `sql`. Method: `describe() -> str`.

### `library_version() -> str`
Version of the loaded SQLite library, e.g. `"3.46.1"`.

## Platform support

| Platform | Status |
|----------|--------|
| Windows x64 | ✅ |
| Linux x64 | ✅ |
| Android ARM64 | ❌ |

## License
MIT or Apache-2.0 — see LICENSE files.
