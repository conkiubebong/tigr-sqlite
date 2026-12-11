# Writes tests/diff/scenario.txt (see PROTOCOL.md). The scenario is data: every runner (Tigr, Rust
# rusqlite, Go modernc.org/sqlite) reads the same file and must print the same result stream.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests/diff/make_scenario.ps1
$out = New-Object System.Collections.Generic.List[string]
$enc = New-Object System.Text.UTF8Encoding($false)

function HexOf([byte[]]$b) { -join ($b | ForEach-Object { $_.ToString('x2') }) }
function vT([string]$s) { 't:' + (HexOf $enc.GetBytes($s)) }
function vI($n) { 'i:' + $n }
function vR([double]$d) { 'r:' + ([BitConverter]::DoubleToInt64Bits($d)).ToString('x16') }
function vRB([string]$hex) { 'r:' + $hex }
function vB([byte[]]$b) { 'b:' + (HexOf $b) }
function Add-Line([string]$cmd, [string]$sql, [string[]]$params) {
  $l = "$cmd $sql"
  if ($params -and $params.Count -gt 0) { $l += ' ||| ' + ($params -join ' ') }
  $out.Add($l)
}
function C([string]$text) { $out.Add("# $text") }
function BATCH($sql) { Add-Line 'BATCH' $sql @() }
function EXEC($sql, $p) { Add-Line 'EXEC' $sql $p }
function DML($sql, $p) { Add-Line 'DML' $sql $p }
function QUERY($sql, $p) { Add-Line 'QUERY' $sql $p }
function RAW($line) { $out.Add($line) }

# ---------------------------------------------------------------- types and extremes
C 'storage classes, int64 extremes, REAL bit patterns, Unicode text, BLOBs'
RAW 'OPEN a :memory:'
BATCH 'CREATE TABLE t(id INTEGER PRIMARY KEY, i INTEGER, r REAL, s TEXT, b BLOB, n)'
$ins = 'INSERT INTO t(i, r, s, b, n) VALUES (?, ?, ?, ?, ?)'
DML $ins @((vI 9223372036854775807), (vR 0.1), (vT 'héllo'), (vB @(0, 255, 1)), 'n')
DML $ins @((vI '-9223372036854775808'), (vR -0.0), (vT '日本語のテキスト'), (vB @()), (vI 1))
DML $ins @((vI 0), (vR 1e308), (vT ''), (vB @(0)), (vR 2.5))
DML $ins @((vI -1), (vR 5e-324), (vT '😀 emoji 🎉'), (vB (0..255 | ForEach-Object { [byte]$_ })), (vT 'x'))
DML $ins @((vI 1), (vR 1.7976931348623157e308), (vT "e$([char]0x301) combining"), (vB @(255, 255, 255, 0, 0, 0)), (vB @(1)))
DML $ins @((vI 4611686018427387904), (vR -1.5), (vT "it's ""quoted"" \ back"), 'n', 'n')
DML $ins @((vI 2147483648), (vR 3.0), (vT "line1`nline2`r`nline3`ttab"), 'n', 'n')
DML $ins @((vI -2147483649), (vR 9007199254740993), (vT 'a'), 'n', 'n')
DML $ins @((vI 4294967296), (vRB '7ff0000000000000'), (vT 'inf'), 'n', 'n')
DML $ins @((vI 255), (vRB 'fff0000000000000'), (vT '-inf'), 'n', 'n')
DML $ins @('n', (vRB '7ff8000000000000'), (vT "nul$([char]0)inside"), 'n', 'n')
DML $ins @('n', 'n', 'n', 'n', 'n')
QUERY 'SELECT id, i, r, s, b, n FROM t ORDER BY id' @()
QUERY 'SELECT id, typeof(i), typeof(r), typeof(s), typeof(b), typeof(n), length(s), length(b) FROM t ORDER BY id' @()
QUERY 'SELECT i, ?, ?, ?, ? FROM t WHERE id = 1' @((vI 9223372036854775807), (vR 0.1), (vT 'ü'), (vB @(7, 8)))
QUERY 'SELECT id FROM t WHERE i = ? ORDER BY id' @((vI '-9223372036854775808'))
QUERY 'SELECT id FROM t WHERE s = ? ORDER BY id' @((vT '😀 emoji 🎉'))
QUERY 'SELECT id FROM t WHERE b = ? ORDER BY id' @((vB @(0)))
QUERY 'SELECT id FROM t WHERE r = ? ORDER BY id' @((vR 0.1))
QUERY 'SELECT id FROM t WHERE n IS NULL ORDER BY id' @()
QUERY 'SELECT count(*), sum(i), min(i), max(i), total(r) FROM t WHERE id < 8' @()

C 'literals and arithmetic that cross the integer/real boundary'
QUERY 'SELECT 9223372036854775807, -9223372036854775808, 9223372036854775808, 0x7fffffffffffffff, 1e3, .5, 1.0, 0.1 + 0.2' @()
QUERY 'SELECT 9223372036854775807 + 1, -9223372036854775808 - 1, 9223372036854775807 * 2, 5 / 2, 5.0 / 2, 5 % 3, -5 % 3, 1 / 0, 1.0 / 0, 0.0 / 0' @()
QUERY 'SELECT 1, 1.0, ''a'', x''ff'', NULL, 2 = 2.0, ''2'' = 2, 1 < ''a'', x''00'' > ''z''' @()
QUERY 'SELECT length(''héllo''), length(x''00ff''), upper(''ä''), lower(''Ä''), substr(''héllo'', 2, 3), hex(''é''), unicode(''€''), char(8364), quote(''it''''s''), quote(x''ab''), quote(NULL), quote(1.5)' @()
QUERY 'SELECT round(2.5), round(-0.5), round(1.005, 2), printf(''%.3f|%5d|%-5s|%x'', 1/3.0, 42, ''ab'', 255), typeof(round(3)), abs(-3), abs(-3.5), max(1, 2.5, ''a''), min(1, 2.5), coalesce(NULL, NULL, 7), nullif(1, 1), ifnull(NULL, ''z'')' @()
QUERY 'SELECT cast(''12abc'' AS INTEGER), cast(''1e2'' AS REAL), cast(3.99 AS INTEGER), cast(-3.99 AS INTEGER), cast(x''3132'' AS TEXT), cast(''12'' AS BLOB), cast(1e19 AS INTEGER), cast(-1e19 AS INTEGER)' @()
QUERY 'SELECT zeroblob(4), length(zeroblob(1000)), hex(zeroblob(0)), typeof(zeroblob(0))' @()
QUERY 'SELECT replace(''aXbXc'', ''X'', ''é''), instr(''héllo'', ''l''), trim(''  x  ''), ltrim(''xxy'', ''x''), like(''h%'', ''Héllo''), glob(''h*'', ''Héllo''), ''a'' || 1 || 2.5 || NULL' @()
QUERY 'SELECT date(''2024-02-29'', ''+1 year''), time(''12:34:56'', ''+90 seconds''), datetime(0, ''unixepoch''), strftime(''%Y-%j'', ''2000-12-31''), julianday(''2000-01-01'')' @()
QUERY 'SELECT json(''{"a":[1,2,{"b":null}]}''), json_extract(''{"a":[1,2,{"b":5}]}'', ''$.a[2].b''), json_array(1, ''x'', NULL), json_object(''k'', 1.5)' @()

C 'affinity conversions on insert'
BATCH 'CREATE TABLE aff(i INTEGER, r REAL, s TEXT, n NUMERIC, x)'
DML 'INSERT INTO aff VALUES (?, ?, ?, ?, ?)' @((vT '12'), (vI 3), (vI 5), (vT '1.50'), (vT '7'))
DML 'INSERT INTO aff VALUES (?, ?, ?, ?, ?)' @((vT '12abc'), (vT 'z'), (vR 2.5), (vT 'abc'), (vR 7.0))
DML 'INSERT INTO aff VALUES (?, ?, ?, ?, ?)' @((vR 3.0), (vI 4611686018427387904), (vB @(65)), (vI 9223372036854775807), 'n')
DML 'INSERT INTO aff VALUES (?, ?, ?, ?, ?)' @((vT '  42  '), (vT '1e2'), (vT ' 7'), (vT '9223372036854775808'), (vT '0x10'))
QUERY 'SELECT typeof(i), i, typeof(r), r, typeof(s), s, typeof(n), n, typeof(x), x FROM aff ORDER BY rowid' @()

C 'a real that is a whole number is still a real, in a REAL column and in an expression'
BATCH 'CREATE TABLE re(v REAL); INSERT INTO re VALUES (3), (1e15), (123456789012345678), (0.1)'
DML 'INSERT INTO re VALUES (?)' @((vR -0.0))
QUERY 'SELECT v, typeof(v) FROM re ORDER BY rowid' @()
QUERY 'SELECT v * 1, v + 0.0, cast(v AS INTEGER), v = 3 FROM re ORDER BY rowid' @()

# ---------------------------------------------------------------- DML counters
C 'changes and last_insert_rowid'
BATCH 'CREATE TABLE d(id INTEGER PRIMARY KEY AUTOINCREMENT, v TEXT UNIQUE, c INTEGER DEFAULT 5)'
DML 'INSERT INTO d(v) VALUES (?)' @((vT 'a'))
DML 'INSERT INTO d(v) VALUES (?)' @((vT 'b'))
DML 'INSERT INTO d(id, v) VALUES (?, ?)' @((vI 100), (vT 'c'))
DML 'INSERT INTO d(id, v) VALUES (?, ?)' @((vI 9223372036854775807), (vT 'max'))
DML 'INSERT INTO d(v) VALUES (?)' @((vT 'overflow'))
DML 'UPDATE d SET c = c + 1 WHERE id < 50' @()
DML 'UPDATE d SET c = 0 WHERE 0' @()
DML 'DELETE FROM d WHERE id >= 100' @()
DML 'INSERT OR IGNORE INTO d(v) VALUES (?)' @((vT 'a'))
DML 'INSERT OR REPLACE INTO d(id, v) VALUES (?, ?)' @((vI 1), (vT 'z'))
DML 'INSERT INTO d(v) VALUES (?) ON CONFLICT(v) DO UPDATE SET c = c + 10' @((vT 'b'))
DML 'INSERT INTO d(v) VALUES (?) ON CONFLICT(v) DO UPDATE SET c = c + 10' @((vT 'new'))
QUERY 'SELECT id, v, c FROM d ORDER BY id' @()
QUERY 'INSERT INTO d(v) VALUES (?) RETURNING id, v' @((vT 'ret'))
QUERY 'SELECT * FROM sqlite_sequence' @()

# ---------------------------------------------------------------- errors
C 'errors: primary code, extended code'
EXEC 'SELEC 1' @()
EXEC 'SELECT FROM' @()
EXEC 'CREATE TABLE' @()
EXEC 'SELECT ''unterminated' @()
QUERY 'SELECT * FROM missing_table' @()
QUERY 'SELECT nope FROM t' @()
QUERY 'SELECT nofunc(1)' @()
QUERY 'SELECT abs(1, 2)' @()
EXEC 'CREATE TABLE t(x)' @()
EXEC 'DROP TABLE missing_table' @()
EXEC 'CREATE INDEX i1 ON missing(x)' @()
DML 'INSERT INTO d(v) VALUES (?)' @((vT 'a'))
DML 'INSERT INTO d(id, v) VALUES (?, ?)' @((vI 1), (vT 'dupkey'))
BATCH 'CREATE TABLE nn(a NOT NULL, b CHECK (b > 0), c INTEGER PRIMARY KEY)'
DML 'INSERT INTO nn(a, b) VALUES (NULL, 1)' @()
DML 'INSERT INTO nn(a, b) VALUES (1, -1)' @()
DML 'INSERT INTO nn(a, b, c) VALUES (?, ?, ?)' @((vI 1), (vI 1), (vT 'text'))
DML 'INSERT INTO nn(a, b, c) VALUES (?, ?, ?)' @((vI 1), (vI 1), (vR 1.5))
QUERY 'SELECT abs(-9223372036854775807 - 1)' @()
QUERY 'SELECT sum(v) FROM (SELECT 9223372036854775807 AS v UNION ALL SELECT 1)' @()
QUERY 'SELECT abs(v) FROM (SELECT 1 AS v UNION ALL SELECT -9223372036854775807 - 1 AS v UNION ALL SELECT 3 AS v)' @()
QUERY 'SELECT zeroblob(2000000000)' @()
QUERY 'SELECT 1 WHERE' @()
BATCH 'PRAGMA foreign_keys = ON; CREATE TABLE par(id INTEGER PRIMARY KEY); CREATE TABLE chi(pid INTEGER REFERENCES par(id) ON DELETE CASCADE, v)'
DML 'INSERT INTO chi VALUES (?, ?)' @((vI 5), (vT 'orphan'))
BATCH 'INSERT INTO par VALUES (1), (2); INSERT INTO chi VALUES (1, ''a''), (1, ''b''), (2, ''c'')'
DML 'DELETE FROM par WHERE id = 1' @()
QUERY 'SELECT pid, v FROM chi ORDER BY v' @()
QUERY 'PRAGMA foreign_key_check' @()
BATCH 'PRAGMA foreign_keys = OFF'
DML 'INSERT INTO chi VALUES (?, ?)' @((vI 9), (vT 'allowed'))
QUERY 'PRAGMA foreign_key_check' @()

C 'a batch stops at its first error; earlier statements stay applied'
BATCH 'CREATE TABLE bt(x INTEGER PRIMARY KEY); INSERT INTO bt VALUES (1); INSERT INTO bt VALUES (1); INSERT INTO bt VALUES (2)'
QUERY 'SELECT x FROM bt' @()
BATCH 'INSERT INTO bt VALUES (10); -- a comment at the end'
BATCH '/* only a comment */ INSERT INTO bt VALUES (11);   '
QUERY 'SELECT x FROM bt ORDER BY x' @()

# ---------------------------------------------------------------- transactions
C 'transactions and savepoints'
BATCH 'CREATE TABLE tx(v INTEGER)'
BATCH 'BEGIN'
DML 'INSERT INTO tx VALUES (1)' @()
BATCH 'ROLLBACK'
QUERY 'SELECT count(*) FROM tx' @()
BATCH 'BEGIN'
DML 'INSERT INTO tx VALUES (2)' @()
EXEC 'BEGIN' @()
BATCH 'COMMIT'
QUERY 'SELECT v FROM tx' @()
EXEC 'COMMIT' @()
EXEC 'ROLLBACK' @()
BATCH 'BEGIN; INSERT INTO tx VALUES (3); SAVEPOINT sp1; INSERT INTO tx VALUES (4); SAVEPOINT sp2; INSERT INTO tx VALUES (5); ROLLBACK TO sp1; INSERT INTO tx VALUES (6); RELEASE sp1; COMMIT'
QUERY 'SELECT v FROM tx ORDER BY rowid' @()
BATCH 'BEGIN IMMEDIATE; INSERT INTO tx VALUES (7); ROLLBACK'
BATCH 'BEGIN EXCLUSIVE; INSERT INTO tx VALUES (8); COMMIT'
QUERY 'SELECT v FROM tx ORDER BY rowid' @()
EXEC 'RELEASE nothere' @()
EXEC 'ROLLBACK TO nothere' @()

C 'DDL changes and schema introspection'
BATCH 'CREATE TABLE sc(id INTEGER PRIMARY KEY, a TEXT NOT NULL DEFAULT ''x'', b INTEGER); CREATE UNIQUE INDEX sc_a ON sc(a) WHERE b IS NOT NULL; ALTER TABLE sc ADD COLUMN c REAL NOT NULL DEFAULT 1.5; ALTER TABLE sc ADD COLUMN d TEXT'
QUERY 'PRAGMA table_info(sc)' @()
QUERY 'PRAGMA index_list(sc)' @()
QUERY 'SELECT type, name, tbl_name, sql FROM sqlite_master WHERE tbl_name = ''sc'' ORDER BY name' @()
DML 'INSERT INTO sc(a, b) VALUES (?, ?)' @((vT 'p'), (vI 1))
DML 'INSERT INTO sc(a, b) VALUES (?, ?)' @((vT 'p'), (vI 2))
DML 'INSERT INTO sc(a, b) VALUES (?, ?)' @((vT 'p'), 'n')
QUERY 'SELECT * FROM sc ORDER BY id' @()
BATCH 'ALTER TABLE sc RENAME TO sc2; DROP INDEX sc_a'
QUERY 'SELECT name FROM sqlite_master ORDER BY name' @()
EXEC 'ALTER TABLE sc2 DROP COLUMN b' @()
QUERY 'SELECT * FROM sc2 ORDER BY id' @()

C 'an integer primary key is the rowid; WITHOUT ROWID; generated columns; views; triggers'
BATCH 'CREATE TABLE gv(a INTEGER, b INTEGER GENERATED ALWAYS AS (a * 2) VIRTUAL, c TEXT GENERATED ALWAYS AS (''v'' || a) STORED); CREATE VIEW gvv AS SELECT a, b, c FROM gv WHERE a > 1; CREATE TABLE wr(k TEXT PRIMARY KEY, v) WITHOUT ROWID; CREATE TABLE lg(msg); CREATE TRIGGER gv_ai AFTER INSERT ON gv BEGIN INSERT INTO lg VALUES (''ins '' || new.a); END'
BATCH 'INSERT INTO gv(a) VALUES (1), (2), (3); INSERT INTO wr VALUES (''k2'', 2), (''k1'', 1)'
QUERY 'SELECT * FROM gvv ORDER BY a' @()
QUERY 'SELECT * FROM wr ORDER BY k' @()
QUERY 'SELECT * FROM lg ORDER BY rowid' @()
EXEC 'INSERT INTO gv(b) VALUES (1)' @()

C 'recursive CTE and a larger table'
BATCH 'CREATE TABLE big(id INTEGER PRIMARY KEY, name TEXT, v REAL)'
BATCH 'WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < 2000) INSERT INTO big SELECT x, ''row'' || x || ''é'', x / 8.0 FROM c'
QUERY 'SELECT count(*), sum(v), min(name), max(name), avg(id) FROM big' @()
QUERY 'SELECT id, name, v FROM big WHERE id IN (1, 2, 1000, 2000, 2001) ORDER BY id' @()
QUERY 'SELECT name FROM big WHERE name LIKE ''row19%'' ORDER BY id LIMIT 5 OFFSET 2' @()
QUERY 'SELECT id % 7 AS g, count(*), sum(v) FROM big GROUP BY g ORDER BY g' @()
QUERY 'SELECT x FROM (WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x * 2 FROM c WHERE x < 1000000000000000000) SELECT x FROM c) ORDER BY x DESC LIMIT 3' @()

# ---------------------------------------------------------------- pragmas
C 'pragmas that are connection state'
QUERY 'PRAGMA encoding' @()
QUERY 'PRAGMA page_size' @()
QUERY 'PRAGMA foreign_keys' @()
QUERY 'PRAGMA user_version = 7' @()
QUERY 'PRAGMA user_version' @()
QUERY 'PRAGMA application_id = 1234567890' @()
QUERY 'PRAGMA application_id' @()
QUERY 'PRAGMA journal_mode' @()
QUERY 'PRAGMA integrity_check' @()
QUERY 'PRAGMA quick_check' @()
QUERY 'PRAGMA nosuchpragma' @()
RAW 'CLOSE a'

# ---------------------------------------------------------------- files: persistence, busy, WAL, VACUUM INTO
C 'persistence: write, close, reopen, read'
RAW 'OPEN p p1.db'
BATCH 'CREATE TABLE kv(k TEXT PRIMARY KEY, v BLOB, n INTEGER, r REAL)'
DML 'INSERT INTO kv VALUES (?, ?, ?, ?)' @((vT 'héllo'), (vB @(0, 1, 2, 255)), (vI 9223372036854775807), (vR 0.1))
DML 'INSERT INTO kv VALUES (?, ?, ?, ?)' @((vT '日本'), (vB @()), (vI '-9223372036854775808'), (vR 1e-300))
DML 'INSERT INTO kv VALUES (?, ?, ?, ?)' @((vT '😀'), 'n', (vI 0), (vR -0.0))
QUERY 'PRAGMA user_version = 99' @()
RAW 'CLOSE p'
RAW 'OPEN p p1.db'
QUERY 'SELECT k, v, n, r FROM kv ORDER BY k' @()
QUERY 'PRAGMA user_version' @()
QUERY 'PRAGMA journal_mode' @()
RAW 'CLOSE p'

C 'WAL: pragma sequence the router uses, persistence across reopen'
RAW 'OPEN w w1.db'
QUERY 'PRAGMA journal_mode = WAL' @()
QUERY 'PRAGMA synchronous = NORMAL' @()
QUERY 'PRAGMA synchronous' @()
BATCH 'CREATE TABLE w(x INTEGER PRIMARY KEY, y TEXT); INSERT INTO w VALUES (1, ''one''), (2, ''two'')'
QUERY 'PRAGMA wal_checkpoint(TRUNCATE)' @()
DML 'INSERT INTO w VALUES (?, ?)' @((vI 3), (vT 'drei'))
RAW 'CLOSE w'
RAW 'OPEN w w1.db'
QUERY 'SELECT x, y FROM w ORDER BY x' @()
QUERY 'PRAGMA journal_mode' @()
BATCH 'VACUUM'
QUERY 'VACUUM INTO ''w_copy.db''' @()
EXEC 'VACUUM INTO ''w_copy.db''' @()
RAW 'CLOSE w'
RAW 'OPEN c w_copy.db'
QUERY 'SELECT x, y FROM w ORDER BY x' @()
RAW 'CLOSE c'

C 'two connections to one file: busy, visibility after commit'
RAW 'OPEN x1 busy.db'
RAW 'OPEN x2 busy.db'
RAW 'USE x1'
RAW 'TIMEOUT 0'
BATCH 'CREATE TABLE b(v INTEGER); INSERT INTO b VALUES (1)'
RAW 'USE x2'
RAW 'TIMEOUT 0'
RAW 'USE x1'
BATCH 'BEGIN IMMEDIATE'
DML 'INSERT INTO b VALUES (2)' @()
RAW 'USE x2'
EXEC 'BEGIN IMMEDIATE' @()
EXEC 'INSERT INTO b VALUES (3)' @()
QUERY 'SELECT v FROM b ORDER BY v' @()
RAW 'USE x1'
BATCH 'COMMIT'
RAW 'USE x2'
QUERY 'SELECT v FROM b ORDER BY v' @()
BATCH 'BEGIN EXCLUSIVE'
RAW 'USE x1'
QUERY 'SELECT v FROM b ORDER BY v' @()
RAW 'USE x2'
BATCH 'ROLLBACK'
RAW 'CLOSE x1'
RAW 'CLOSE x2'

C 'opening a missing directory, a non-database file, a directory'
RAW 'OPEN bad nodir/zz.db'
RAW 'OPEN bad2 notadb.bin'
QUERY 'SELECT * FROM sqlite_master' @()
RAW 'CLOSE bad2'

[IO.File]::WriteAllText("$PSScriptRoot\scenario.txt", (($out -join "`n") + "`n"), $enc)
"wrote $($out.Count) lines"
