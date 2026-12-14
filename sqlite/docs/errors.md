# Errors

Failures raise `SqliteError`:

| Field or method | Content |
|---|---|
| `code` | primary result code, for example `SQLITE_CONSTRAINT` |
| `extended` | extended result code, for example 2067 |
| `message` | the text of `sqlite3_errmsg` |
| `sql` | the SQL that failed, when there is one |
| `describe()` | `sqlite error <name> (<extended>): <message>` |

`error_name(code)` turns a primary or extended code into its name. Constants `SQLITE_OK` to `SQLITE_WARNING`, `SQLITE_ROW` and `SQLITE_DONE` are exported for comparisons. An extended code without a known name is shown as the primary name followed by `+` and the extension number.

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open_memory()
    db.execute_batch("CREATE TABLE u (a UNIQUE)")
    db.execute("INSERT INTO u VALUES (?)", [sqlite.integer(1)])
    try:
        db.execute("INSERT INTO u VALUES (?)", [sqlite.integer(1)])
    except sqlite.SqliteError as e:
        if e.code == sqlite.SQLITE_CONSTRAINT:
            print(sqlite.error_name(e.extended))    # SQLITE_CONSTRAINT_UNIQUE
            print(e.describe())
    db.close()

main()
```

The module itself also raises `SqliteError` for a wrong parameter count or unknown parameter name (`SQLITE_RANGE`), empty SQL and invalid pragma text (`SQLITE_MISUSE`).
