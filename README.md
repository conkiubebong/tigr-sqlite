# tigr_sqlite

SQLite3 bindings for Tigr over the system library (`winsqlite3.dll`, `libsqlite3.so.0`). Open databases, execute SQL, use prepared statements, bind parameters, iterate rows, manage transactions, run pragmas, back up and serialize. Tested on Windows x64 and Linux x64.

## Install

```
daomai install tigr_sqlite
```

A Windows program needs nothing else. A Linux program needs one extra file next to its entry file: see [platforms](sqlite/docs/platforms.md).

## Quick start

```tigr
import sqlite

db: sqlite.Connection = sqlite.open(":memory:")

db.execute_batch("CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT)")
db.execute("INSERT INTO users (name) VALUES (?)", [sqlite.text("Alice")])
db.execute("INSERT INTO users (name) VALUES (?)", [sqlite.text("Bob")])

empty: list[sqlite.Value] = []
for row in db.query_all("SELECT id, name FROM users ORDER BY id", empty):
    print(row[0].i, row[1].text)

db.close()
```

## Imports

| Import | Gives | Page |
|---|---|---|
| `sqlite` | `Connection`, `Statement`, `Rows`, `Value`, `SqliteError` and the functions around them | [documentation index](sqlite/docs/README.md) |
| `sqlite_sys` | the choice of SQLite library; a program overrides it with a file of the same name | [platforms](sqlite/docs/platforms.md) |

Licence: MIT or Apache-2.0. See the licence files in [sqlite/](sqlite/).
