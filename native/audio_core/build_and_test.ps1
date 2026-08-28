# Build the C++ audio core with MSVC + CMake/Ninja, run the native smoke test,
# and cross-check its rendered WAVs against the numpy reference.
# Pure-ASCII on purpose (Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM).
# Run:  powershell -ExecutionPolicy Bypass -File build_and_test.ps1
$ErrorActionPreference = "Stop"
$here   = Split-Path -Parent $MyInvocation.MyCommand.Path
$btRoot = "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools"
$vcvars = Join-Path $btRoot "VC\Auxiliary\Build\vcvars64.bat"
$cmakeBin = Join-Path $btRoot "Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin"
$ninjaBin = Join-Path $btRoot "Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja"
$python = "C:\Python314\python.exe"
$build  = Join-Path $here "build"

if (-not (Test-Path $vcvars))   { throw "vcvars64.bat not found (C++ workload missing?): $vcvars" }
if (-not (Test-Path $cmakeBin)) { throw "cmake bin not found: $cmakeBin" }

# Assemble a batch script: set up MSVC env, put cmake+ninja on PATH, configure, build, run test.
$lines = @(
  '@echo off',
  ('call "' + $vcvars + '"'),
  ('set "PATH=' + $cmakeBin + ';' + $ninjaBin + ';%PATH%"'),
  ('cmake -S "' + $here + '" -B "' + $build + '" -G Ninja -DCMAKE_BUILD_TYPE=Release || exit /b 1'),
  ('cmake --build "' + $build + '" || exit /b 1'),
  ('cd /d "' + $build + '"'),
  ('.\render_wav.exe || exit /b 1'),
  ('.\file_player_test.exe || exit /b 1'),
  ('.\tune_verify_test.exe || exit /b 1'),
  ('.\real_music_tune_test.exe || exit /b 1'),
  ('.\drift_test.exe || exit /b 1'),
  ('.\voice_test.exe || exit /b 1'),
  ('.\hear_test.exe || exit /b 1'),
  ('.\scene_test.exe || exit /b 1'),
  ('.\clip_test.exe || exit /b 1'),
  ('.\mem_stress_test.exe || exit /b 1'),
  ('.\spatial3d_test.exe || exit /b 1'),
  ('.\click_test.exe || exit /b 1')
)
$tmp = Join-Path $env:TEMP "sg_build.cmd"
Set-Content -Path $tmp -Value $lines -Encoding Ascii

Write-Host "=== Building + running native test ==="
cmd /c $tmp
if ($LASTEXITCODE -ne 0) { throw "native build/test failed (exit $LASTEXITCODE)" }

Write-Host ""
Write-Host "=== Cross-checking compiled WAVs vs numpy reference ==="
& $python (Join-Path $here "verify\verify_wav.py") (Join-Path $build "out")
if ($LASTEXITCODE -ne 0) { throw "WAV parity check failed (exit $LASTEXITCODE)" }
Write-Host ""
Write-Host "OK: native core built, tested, and matches the reference."
