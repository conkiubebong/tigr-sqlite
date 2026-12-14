# Troubleshooting

## `trap: native DLL calls (@extern) are not supported on Linux`

The program was built for Linux with the default Windows library selection. Add `sqlite_sys.tg` next to the program: see [platforms](platforms.md).

## A Linux program reports that `libsqlite3.so.0` cannot be opened

Install the library (Debian: `libsqlite3-0`) or set `LD_LIBRARY_PATH` to the folder that holds it.

## A Windows program ends at start without a message

The DLL it was built for is missing: `winsqlite3.dll` does not exist before Windows 10 1809, and the `_sys_windll` selection needs `sqlite3.dll` next to the executable.

## `SQLITE_BUSY`

Another connection holds a lock. Call `busy_timeout(ms)` on each connection, keep transactions short, and use `begin_immediate()` for transactions that will write.

## `parameter count mismatch`

The list given to `execute` or `query` must hold exactly one value per parameter in the statement.

## Text looks damaged

`get_text` replaces bytes that are not UTF-8 with U+FFFD. Read such data with `get_blob`.

## Scans of large text columns are slow

Every TEXT value is copied byte by byte and decoded. Select only the columns you need, or read bytes with `get_blob` to skip the decoding.
