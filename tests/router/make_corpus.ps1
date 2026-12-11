# Rebuilds tests/diff/router_store.txt: the SQL that the real store of daomai-router-minios sends to
# SQLite while its own test suite runs (schema creation, every migration including the upgrade paths
# from older databases, and the CRUD statements), recorded in the scenario protocol of tests/diff.
#
# The router repository is only read: its store package is copied to a scratch directory, the two
# places that open the database are pointed at a recording wrapper of the modernc driver
# (tests/router/recorder_test.go.txt), and `go test` is run there.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/router/make_corpus.ps1 [-Router <path>]
param(
  [string]$Router = 'E:\github\daomai-router-minios\src\daomai-router',
  [string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) 'diff\router_store.txt'),
  [int]$MaxPerConnection = 400
)
$ErrorActionPreference = 'Continue'
$scratch = Join-Path $env:TEMP 'tigr_sqlite_routerrec'
if (Test-Path $scratch) { Remove-Item $scratch -Recurse -Force }
New-Item -ItemType Directory "$scratch\internal" | Out-Null
foreach ($p in 'store', 'ifacedetect', 'execx') { Copy-Item "$Router\internal\$p" "$scratch\internal\$p" -Recurse }
Copy-Item "$Router\go.sum" "$scratch\go.sum"
(Get-Content "$Router\go.mod") | Where-Object { $_ -notmatch '^toolchain' } | Set-Content "$scratch\go.mod"
$store = "$scratch\internal\store"
$f = [IO.File]::ReadAllText("$store\store.go")
[IO.File]::WriteAllText("$store\store.go", $f.Replace('sql.Open("sqlite", path)', 'sql.Open(recDriverName, path)'))
Get-ChildItem "$store\*_test.go" | ForEach-Object {
  $c = [IO.File]::ReadAllText($_.FullName)
  if ($c.Contains('sql.Open("sqlite"')) { [IO.File]::WriteAllText($_.FullName, $c.Replace('sql.Open("sqlite"', 'sql.Open(recDriverName')) }
}
Copy-Item (Join-Path $PSScriptRoot 'recorder_test.go.txt') "$store\zz_rec_test.go"
$raw = Join-Path $scratch 'rec.txt'
$env:REC_OUT = $raw; $env:GOFLAGS = '-mod=mod'
Push-Location $scratch
try { go test ./internal/store/ -count=1 2>&1 | Select-Object -Last 3 } finally { Pop-Location }

# selection: the upgrade and migration tests and the CRUD tests of the main tables, at most
# $MaxPerConnection statements per connection, repeated identical reads dropped, and a dump of the
# schema just before each CLOSE
$l = [IO.File]::ReadAllLines($raw)
$conTest = @{}; $cur = ''
foreach ($x in $l) { if ($x -like 'USE *') { $cur = $x.Substring(4) } elseif ($x -like '# test *') { $conTest[$cur] = $x.Substring(7) } }
$re = 'Upgrad|Migrat|Legacy|Carry|Widen|Heal|OldDB|Reopen|Idempot|unknown|ProxyCRUD|ClientCRUD|WANSQM|PPPoEAccountCRUD|DNSProxyCRUD|EgressCRUD|BrandLeads|Bypass'
$keep = @{}; foreach ($k in $conTest.Keys) { if ($conTest[$k] -match $re) { $keep[$k] = $true } }
$sel = New-Object Collections.Generic.List[string]; $cur = ''; $cnt = @{}; $lastq = @{}
foreach ($x in $l) {
  if ($x -like 'USE *') { $cur = $x.Substring(4); if ($keep[$cur]) { $sel.Add($x) }; continue }
  if (-not $keep[$cur]) { continue }
  if ($x -like 'CLOSE *') { $sel.Add('QUERY SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name'); $sel.Add($x); continue }
  if ($x -like 'OPEN *' -or $x -like 'TIMEOUT *' -or $x -like '#*') { $sel.Add($x); continue }
  if ($x -like 'QUERY *') { if ($lastq[$cur] -eq $x) { continue }; $lastq[$cur] = $x }
  elseif ($x -like 'DML *' -or $x -like 'BATCH *') { $lastq[$cur] = $null }
  $cnt[$cur] = 1 + [int]$cnt[$cur]
  if ($cnt[$cur] -le $MaxPerConnection) { $sel.Add($x) }
}
[IO.File]::WriteAllText($Out, (($sel -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
"wrote $($sel.Count) lines for $($keep.Count) connections to $Out"
