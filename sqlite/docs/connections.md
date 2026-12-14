# Connections

## Opening and closing

| Function | Opens |
|---|---|
| `open(path)` | read-write, creating the file if missing |
| `open_memory()` | a new private in-memory database (same as `open(":memory:")`) |
| `open_readonly(path)` | an existing database, read-only |
| `open_with(path, flags)` | with your own `SQLITE_OPEN_*` flags |

`open` accepts `file:` URIs, for example `file:app.db?mode=ro`. It uses the flags in `OPEN_DEFAULT`: read-write, create, URI, no per-connection mutex. The flag constants are `SQLITE_OPEN_READONLY`, `SQLITE_OPEN_READWRITE`, `SQLITE_OPEN_CREATE`, `SQLITE_OPEN_URI`, `SQLITE_OPEN_NOMUTEX`, `SQLITE_OPEN_FULLMUTEX` and `SQLITE_OPEN_EXRESCODE`. Extended result codes are always on.

`close()` may be called more than once. There is no connection pool; several `Connection` objects may open the same file.

## Transactions and savepoints

`begin()`, `begin_immediate()` (takes the write lock at once), `begin_exclusive()`, `commit()`, `rollback()`, `savepoint(name)`, `release(name)`, `rollback_to(name)` and `in_transaction()`.

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open_memory()
    db.execute_batch("CREATE TABLE t (v INTEGER)")
    empty: list[sqlite.Value] = []

    db.begin_immediate()
    try:
        db.execute("INSERT INTO t VALUES (1)", empty)
        db.savepoint("step two")
        db.execute("INSERT INTO t VALUES (2)", empty)
        db.rollback_to("step two")
        db.release("step two")
        db.commit()
    except sqlite.SqliteError as e:
        db.rollback()
        raise e

    print(db.scalar_int("SELECT sum(v) FROM t", empty, 0))    # 1
    db.close()

main()
```

## Waiting for locks

`busy_timeout(ms)` waits up to `ms` milliseconds for a lock held by another connection before `SQLITE_BUSY` is raised. `0` turns waiting off. `interrupt()` calls `sqlite3_interrupt`.

## Pragmas and schema questions

`pragma_get(name)` and `pragma_set(name, value)` return the rows of the pragma. Because `PRAGMA` takes no parameters, the text is checked first: a name may hold letters, digits, `_` and `.`; a value may hold those plus `-` and `+`, or be a literal that starts and ends with `'`. Do not pass untrusted text as a quoted value: only its first and last characters are checked.

`table_exists(name)` finds a table or view in the main schema; `column_exists(table, column)` looks at the columns of a table.

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open("app.db")
    db.pragma_set("journal_mode", "WAL")
    db.pragma_set("synchronous", "NORMAL")
    db.busy_timeout(5000)
    db.execute_batch("CREATE TABLE IF NOT EXISTS t (v INTEGER)")
    print(db.pragma_get("journal_mode")[0][0].text)    # wal
    print(db.table_exists("t"), db.column_exists("t", "v"))
    db.close()

main()
```
