# tigr_sqlite documentation

SQLite for Tigr, as a binding to an SQLite library on the machine. The module contains no SQLite code.

- [Quick start](quick-start.md): install and a first program with a database file.
- [Connections](connections.md): opening, transactions, pragmas, busy timeout.
- [Statements and rows](statements.md): running SQL, parameters, reading results.
- [Values and types](values.md): INTEGER, REAL, TEXT, BLOB and NULL.
- [Errors](errors.md): `SqliteError` and result codes.
- [Backup and snapshots](backup.md): `backup_to`, `vacuum_into`, `serialize`, WAL checkpoint.
- [Platforms](platforms.md): which library is used, Linux, shipping your own copy.
- [Troubleshooting](troubleshooting.md): common failures.
- [Architecture and tests](developers.md): for people changing the module.

The [module map](../MODULE_MAP.md) lists each file and its public names.

## Not provided

User-defined SQL functions and collations, hooks, incremental blob I/O, extension loading and `deserialize`.
