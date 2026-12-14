# Statements and rows

## One-call helpers on a connection

| Method | Result |
|---|---|
| `execute(sql, params)` | runs one statement, discards any rows, returns the number of rows changed |
| `execute_batch(sql)` | runs any number of `;`-separated statements, no parameters; stops at the first error, and earlier statements stay applied unless you are in a transaction |
| `query_all(sql, params)` | every row, as `list[list[Value]]` |
| `query_row(sql, params)` | the first row, or an empty list when there is none |
| `scalar_int(sql, params, default)` | first column of the first row, or `default` when there is no row or it is not an INTEGER |
| `scalar_text(sql, params, default)` | the same for TEXT |
| `last_insert_rowid()` | rowid of the last successful INSERT |
| `changes()`, `total_changes()` | rows changed by the last statement, and since the connection was opened |

`params` must hold exactly one [value](values.md) for each parameter. An empty list needs a type: `empty: list[sqlite.Value] = []`.

## Prepared statements

`prepare(sql)` compiles the first statement of `sql`; text after it is ignored, and an empty text raises `SqliteError`. Call `finalize()` when done (twice is harmless).

| Method of `Statement` | Meaning |
|---|---|
| `bind(index, value)` | bind parameter `index`, counting from 1 |
| `bind_named(name, value)` | bind `:a`, `@a` or `$a`; the prefix is part of the name |
| `bind_all(params)` | reset, clear and bind all parameters |
| `step()` | `True` for a row, `False` when done; an error is raised and the statement reset |
| `execute(params)` | bind, run to the end, return the number of rows changed |
| `query(params)` | bind and return a `Rows` cursor |
| `reset()` | run again from the start; parameters stay bound |
| `parameter_count()`, `parameter_index(name)`, `parameter_name(i)` | about parameters; the index is 0 for an unknown name |
| `column_count()`, `column_name(i)`, `column_names()` | about result columns, counting from 0 |
| `is_readonly()` | the statement does not write to the database |

## Reading a row

After `step()` returned `True`, or `Rows.next()` returned `True`:

`get_int(i)`, `get_text(i)`, `get_blob(i)`, `get_real_bits(i)`, `get_real(i)`, `get_value(i)`, `get_row()`, `is_null(i)`, `column_type(i)`.

`Rows` also has `next()`, `close()` (stop early and reset the statement), `column_count()` and `column_name(i)`.

## Example

```tigr
import sqlite

def main() -> None:
    db: sqlite.Connection = sqlite.open_memory()
    db.execute_batch("CREATE TABLE t (name TEXT, score INTEGER)")

    add: sqlite.Statement = db.prepare("INSERT INTO t VALUES (:name, :score)")
    for i in range(3):
        add.reset()
        add.bind_named(":name", sqlite.text("player" + str(i)))
        add.bind_named(":score", sqlite.integer(i * 10))
        add.step()
    add.finalize()

    find: sqlite.Statement = db.prepare("SELECT name, score FROM t WHERE score >= ? ORDER BY score")
    rows: sqlite.Rows = find.query([sqlite.integer(10)])
    while rows.next():
        print(rows.get_text(0), rows.get_int(1))
    find.finalize()
    db.close()

main()
```
