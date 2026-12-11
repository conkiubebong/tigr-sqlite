# Runs every test of tigr-sqlite from a clean checkout:
#   1. tests/test_api.tg     API behaviour (Windows native build; with -Linux also a linux-x64 build run in WSL)
#   2. tests/diff/run_diff.ps1   differential scenarios against rusqlite and modernc.org/sqlite, from the
#                                committed golden outputs (needs neither cargo nor go)
# Usage:  powershell -NoProfile -ExecutionPolicy Bypass -File tests/run_tests.ps1 [-Linux] [-Daomai <path>]
# Exit status 0 when everything passes.
param([switch]$Linux, [string]$Daomai = 'e:\github\Tigr\work\release\v0.2.4\payload\daomai.exe')
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:TEMP 'tigr_sqlite_tests'
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work | Out-Null
$failed = 0

function To-Wsl($p) { '/mnt/' + $p.Substring(0, 1).ToLower() + $p.Substring(2).Replace('\', '/') }

# 1a. API test, Windows
$exe = Join-Path $work 'api.exe'
& $Daomai build (Join-Path $PSScriptRoot 'test_api.tg') -o $exe --path $root | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL build of test_api.tg'; exit 1 }
$run = Join-Path $work 'run-win'; New-Item -ItemType Directory $run | Out-Null
Push-Location $run; $o = & $exe; $rc = $LASTEXITCODE; Pop-Location
$o | ForEach-Object { Write-Host "  windows: $_" }
if ($rc -ne 0 -or ($o -notcontains 'PASS')) { $failed++ }

# 1b. API test, Linux
if ($Linux) {
  $stage = Join-Path $work 'stage'; New-Item -ItemType Directory $stage | Out-Null
  Copy-Item (Join-Path $PSScriptRoot 'test_api.tg') $stage
  Copy-Item (Join-Path $PSScriptRoot 'linux\sqlite_sys.tg') $stage
  & $Daomai build (Join-Path $stage 'test_api.tg') -o (Join-Path $stage 'api') --path $root --target linux-x64 | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL linux build of test_api.tg'; exit 1 }
  $sh = "set -e`nd=`$(mktemp -d)`ncp '$(To-Wsl $stage)/api' `$d/api`nchmod +x `$d/api`ncd `$d`n./api > '$(To-Wsl $work)/linux.out' || true`nrm -rf `$d`n"
  [IO.File]::WriteAllText((Join-Path $work 'linux.sh'), $sh)
  wsl -d Debian -- sh "$(To-Wsl $work)/linux.sh"
  $o = [IO.File]::ReadAllLines((Join-Path $work 'linux.out'))
  $o | ForEach-Object { Write-Host "  linux:   $_" }
  if ($o -notcontains 'PASS') { $failed++ }
}

# 2. differential scenarios
$args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'diff\run_diff.ps1'), '-Daomai', $Daomai)
if ($Linux) { $args2 += '-Linux' }
powershell @args2
if ($LASTEXITCODE -ne 0) { $failed++ }

if ($failed -gt 0) { Write-Host "$failed test group(s) failed"; exit 1 }
Write-Host 'all tests passed'
