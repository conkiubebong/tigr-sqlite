# Runs the three benchmark programs (tigr-sqlite, rusqlite, modernc.org/sqlite) and prints a table of
# operations per second, best of -Runs runs, on Windows and (-Linux) linux-x64 in WSL.
# Every program runs the same operations on a fresh database file in a fresh directory.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/bench/run_bench.ps1 [-Runs 3] [-Linux]
param([int]$Runs = 3, [switch]$Linux, [string]$Daomai = 'e:\github\Tigr\work\release\v0.2.4\payload\daomai.exe')
$ErrorActionPreference = 'Continue'
$here = $PSScriptRoot
$root = Split-Path -Parent (Split-Path -Parent $here)
$diff = Join-Path $root 'tests\diff'
$work = Join-Path $env:TEMP 'tigr_sqlite_bench'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
function To-Wsl($p) { '/mnt/' + $p.Substring(0, 1).ToLower() + $p.Substring(2).Replace('\', '/') }

$env:RUSTUP_HOME = 'e:\github\Tigr\work\rust\rustup'; $env:CARGO_HOME = 'e:\github\Tigr\work\rust\cargo'
$env:PATH = "e:\github\Tigr\work\rust\cargo\bin;E:\github\stream_version_2_AI\.toolchain\mingw\bin;$env:PATH"
Push-Location (Join-Path $diff 'rust'); try { cargo build --release 2>$null | Out-Null } finally { Pop-Location }
$rustExe = Join-Path $diff 'rust\target\release\bench.exe'
$goExe = Join-Path $work 'bench-go.exe'
Push-Location (Join-Path $diff 'go'); try { go build -o $goExe ./bench; $env:GOOS = 'linux'; $env:GOARCH = 'amd64'; go build -o (Join-Path $work 'bench-go-linux') ./bench } finally { Remove-Item Env:GOOS; Remove-Item Env:GOARCH; Pop-Location }
$tigrExe = Join-Path $work 'bench-tigr.exe'
& $Daomai build (Join-Path $here 'bench.tg') -o $tigrExe --path $root | Out-Null
if ($Linux) {
  $stage = Join-Path $work 'stage'; New-Item -ItemType Directory $stage | Out-Null
  Copy-Item (Join-Path $here 'bench.tg') $stage; Copy-Item (Join-Path $root 'tests\linux\sqlite_sys.tg') $stage
  & $Daomai build (Join-Path $stage 'bench.tg') -o (Join-Path $work 'bench-tigr-linux') --path $root --target linux-x64 | Out-Null
}

$results = @{}   # "<label>|<phase>" -> best microseconds ; phase ops kept separately
$ops = @{}
$sums = @{}
function Record($label, $lines) {
  foreach ($l in $lines) {
    $p = $l -split ' '
    if ($p.Count -lt 4) { continue }
    $k = "$label|$($p[0])"
    $us = [int64]$p[2]
    if (-not $results.ContainsKey($k) -or $us -lt $results[$k]) { $results[$k] = $us }
    $ops[$p[0]] = [int64]$p[1]
    $sums["$label|$($p[0])"] = $p[3]
  }
}
for ($r = 1; $r -le $Runs; $r++) {
  foreach ($t in @(@('tigr-windows', $tigrExe), @('rusqlite-windows', $rustExe), @('modernc-windows', $goExe))) {
    $d = Join-Path $work "run-$($t[0])-$r"; New-Item -ItemType Directory $d | Out-Null
    Push-Location $d; try { Record $t[0] (& $t[1]) } finally { Pop-Location }
  }
  if ($Linux) {
    foreach ($t in @(@('tigr-linux', 'bench-tigr-linux'), @('modernc-linux', 'bench-go-linux'))) {
      $d = Join-Path $work "run-$($t[0])-$r"; New-Item -ItemType Directory $d | Out-Null
      $sh = "set -e`nx=`$(mktemp -d)`ncp '$(To-Wsl $work)/$($t[1])' `$x/b`nchmod +x `$x/b`ncd `$x`n./b > '$(To-Wsl $d)/out.txt'`nrm -rf `$x`n"
      [IO.File]::WriteAllText((Join-Path $d 'run.sh'), $sh)
      wsl -d Debian -- sh "$(To-Wsl $d)/run.sh"
      Record $t[0] ([IO.File]::ReadAllLines((Join-Path $d 'out.txt')))
    }
  }
}
$labels = @('tigr-windows', 'rusqlite-windows', 'modernc-windows')
if ($Linux) { $labels += @('tigr-linux', 'modernc-linux') }
$phases = @('insert_in_transaction', 'select_by_rowid', 'select_by_key', 'insert_autocommit', 'scan')
Write-Host ("| operations per second (best of $Runs) | " + ($labels -join ' | ') + ' |')
Write-Host ('| --- |' + (' ---: |' * $labels.Count))
foreach ($ph in $phases) {
  $cells = foreach ($lb in $labels) { $us = $results["$lb|$ph"]; if ($us) { '{0:N0}' -f ($ops[$ph] * 1000000.0 / $us) } else { 'n/a' } }
  Write-Host ("| $ph | " + ($cells -join ' | ') + ' |')
}
# the checksums must agree between all programs
foreach ($ph in $phases) {
  $u = $labels | ForEach-Object { $sums["$_|$ph"] } | Sort-Object -Unique
  if (@($u).Count -ne 1) { Write-Host "CHECKSUM MISMATCH in $ph : $($u -join ', ')" }
}
