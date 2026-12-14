# Backup and snapshots

| Method | Effect |
|---|---|
| `backup_to(path)` | copies the database to `path` with the online backup API, in one step |
| `vacuum_into(path)` | writes a compacted copy with `VACUUM INTO`; raises inside a transaction |
| `serialize()` | the main database as `list[u8]`, what the file would hold |
| `wal_checkpoint(mode)` | `0` PASSIVE, `1` FULL, `2` RESTART, `3` TRUNCATE |

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open("main.db")
    db.pragma_set("journal_mode", "WAL")
    db.execute_batch("CREATE TABLE IF NOT EXISTS t (v INTEGER); INSERT INTO t VALUES (1)")

    db.wal_checkpoint(3)
    db.backup_to("backup.db")
    image: list[u8] = db.serialize()
    print(len(image))
    db.vacuum_into("compact_" + str(sqlite.monotonic_us()) + ".db")    # the target must not exist
    db.close()

main()
```

`monotonic_us()` is a monotonic clock in microseconds, used here only to make a new file name.
