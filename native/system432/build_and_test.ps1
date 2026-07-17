# Build + verify the SG 432 System Tuner plugin (sg432_vst.dll) and its test host.
# Mirrors native/audio_core/build_and_test.ps1's vcvars bootstrap.
$ErrorActionPreference = "Stop"

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$btRoot = "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools"
$vcvars = Join-Path $btRoot "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { throw "vcvars64.bat not found (C++ workload missing?): $vcvars" }

$build = Join-Path $here "build"
New-Item -ItemType Directory -Force $build | Out-Null

$inc1 = Join-Path $here "..\audio_core\third_party\signalsmith-stretch"
$inc2 = Join-Path $here "..\audio_core\third_party"
$inc3 = Join-Path $here "..\audio_core\include"
$eqCpp = Join-Path $here "..\audio_core\src\Eq.cpp"
$rvCpp = Join-Path $here "..\audio_core\src\Reverb.cpp"

$cmds = @(
  ('call "' + $vcvars + '"'),
  ('cd /d "' + $build + '"'),
  ('cl /nologo /std:c++17 /O2 /EHsc /LD "' + (Join-Path $here 'sg432_vst.cpp') + '" "' + $eqCpp + '" "' + $rvCpp + '" /I "' + $inc1 + '" /I "' + $inc2 + '" /I "' + $inc3 + '" /Fe:sg432_vst.dll || exit /b 1'),
  ('cl /nologo /std:c++17 /O2 /EHsc "' + (Join-Path $here 'test_host.cpp') + '" /Fe:sg432_test.exe || exit /b 1')
)
$tmp = Join-Path $env:TEMP "sg432_build.cmd"
Set-Content -Path $tmp -Value ($cmds -join "`r`n") -Encoding ascii
cmd /c $tmp
if ($LASTEXITCODE -ne 0) { throw "build failed ($LASTEXITCODE)" }

# Run the test as a SEPARATE process launch: executing a freshly-linked exe
# inside the same cmd session gets blocked on this machine (AV/sandbox lag).
Push-Location $build
try { & (Join-Path $build "sg432_test.exe"); if ($LASTEXITCODE -ne 0) { throw "verification failed" } }
finally { Pop-Location }
Write-Host "system432: build + verification PASS" -ForegroundColor Green
