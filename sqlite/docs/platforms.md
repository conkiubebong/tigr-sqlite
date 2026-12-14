# Platforms

| Target | Library | Selection |
|---|---|---|
| Windows x64 | `winsqlite3.dll`, part of Windows 10 1809 and later | the default |
| Windows x64 | your own `sqlite3.dll` next to the program | `from sqlite._sys_windll import *` |
| Linux x64 | `libsqlite3.so.0` (Debian package `libsqlite3-0`) | `from sqlite._sys_linux import *` |

macOS and Android have no system layer and are not supported.

`tests/run_tests.ps1` covers `winsqlite3.dll` and `libsqlite3.so.0`, not your own `sqlite3.dll`. Run your program against the exact DLL you plan to ship: with one third-party build (3.49.2) the program crashed with an access violation in the check that `open` performs on REAL values.

## Selecting the library

The module imports `sqlite_sys`. Its default, shipped with the module, selects `winsqlite3.dll`. To choose another library, put a file named `sqlite_sys.tg` next to your program's entry file; a local file wins over the installed one.

For Linux the whole file is:

```text
from sqlite._sys_linux import *
```

Then build with:

```
daomai build app.tg --target linux-x64 -o app
```

Without this file a Linux program stops with `trap: native DLL calls (@extern) are not supported on Linux`.

For an official `sqlite3.dll` on Windows the file is:

```text
from sqlite._sys_windll import *
```

`system_layer()` tells which layer a program was built with. `library_version()`, `library_version_number()` and `source_id()` describe the library that was loaded.

```tigr
import sqlite

def main() -> None:
    print(sqlite.system_layer())
    print(sqlite.library_version(), sqlite.library_version_number())
    print(sqlite.source_id())

main()
```

## Shipping a copy on Linux

The program searches the standard library paths. To use a copy placed beside it, start it with `LD_LIBRARY_PATH=. ./app`.

## Licence of SQLite

SQLite is in the public domain. This module contains no SQLite code; see [LICENSE-UPSTREAM](../LICENSE-UPSTREAM).
