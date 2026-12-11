# Scenario protocol (tests/diff)

A scenario is a UTF-8 text file with one command per line. Blank lines and lines that start with `#`
are ignored. Three programs read it and print the same result stream: `runner.tg` (tigr-sqlite),
`rust/` (rusqlite) and `go/` (database/sql + modernc.org/sqlite). Each runs in a fresh working
directory that holds one file, `notadb.bin`, 350 bytes of text. A path in `OPEN` is relative to it.

## Commands

| line | meaning |
| --- | --- |
| `OPEN name path` | open a connection called `name` on `path` (`:memory:`, a file name, or a `file:` URI) and make it current; prints `OPENED` or an error |
| `USE name` | make `name` the current connection |
| `CLOSE name` | close it; prints `CLOSED` |
| `TIMEOUT ms` | busy timeout of the current connection |
| `BATCH sql` | run all statements of `sql` (several allowed); prints `OK` or an error |
| `EXEC sql [\|\|\| params]` | run one statement, discard rows; prints `OK` or an error |
| `DML sql [\|\|\| params]` | as `EXEC`, then prints `OK changes=<n> rowid=<n>` (`sqlite3_changes`, `last_insert_rowid`) |
| `QUERY sql [\|\|\| params]` | run one statement and print its rows |

In `sql`, the two characters `\n` mean a line feed and `\\` a backslash. The parameters follow the
three characters ` ||| `, separated by single spaces:

| token | value |
| --- | --- |
| `n` | NULL |
| `i:<decimal>` | INTEGER |
| `r:<16 hex digits>` | REAL with that IEEE-754 bit pattern |
| `t:<hex>` | TEXT, the UTF-8 bytes in hex (`t:` is the empty text) |
| `b:<hex>` | BLOB (`b:` is the empty blob) |

## Output

For `QUERY`:

```
COLS <hex of each column name, separated by spaces>
ROW <value> <value> ...
END <number of rows>
```

then, if the statement failed after its first row (or at its first step), `ERR`. A value is `N`,
`I:<decimal>`, `R:<16 hex digits of the bits>`, `T:<hex of the stored bytes>` or `B:<hex>`.

An error is two lines, `ERR <primary code> <extended code>` and `MSG <hex of the message>`. The
codes are SQLite's (extended result codes are on). The messages are compared separately because
they may legitimately differ between libraries; run_diff.ps1 checks them against rusqlite's.

modernc.org/sqlite runs the first step inside `Query`, so for an error at the first step it prints
`ERR` before `COLS`; run_diff.ps1 leaves `COLS` and `END` lines out when it compares with modernc.
