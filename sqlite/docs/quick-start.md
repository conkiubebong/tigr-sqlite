# Quick start

## Install

```
daomai install tigr-sqlite
```

On Linux, first add the `sqlite_sys.tg` file described in [platforms](platforms.md).

## A database that stays on disk

This program creates `notes.db` in the current directory if it is missing, adds a row and prints every row. Run it twice and the second run shows two rows.

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open("notes.db")
    db.execute_batch("CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY, body TEXT)")
    db.execute("INSERT INTO notes (body) VALUES (?)", [sqlite.text("hello")])

    st: sqlite.Statement = db.prepare("SELECT id, body FROM notes ORDER BY id")
    empty: list[sqlite.Value] = []
    rows: sqlite.Rows = st.query(empty)
    while rows.next():
        print(rows.get_int(0), rows.get_text(1))
    st.finalize()
    db.close()

main()
```

Always pass data through `?` parameters; do not build SQL text from it.

Next: [connections](connections.md), [statements and rows](statements.md).
