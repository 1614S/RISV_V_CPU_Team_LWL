<#
.SYNOPSIS
    Run the dmem random differential test.

.DESCRIPTION
    Compiles only rtl/dmem.v and sim/tb_dmem_random.v, runs the test on
    Vivado XSim, and writes the XSim log to report/仿真结果/regression/.

    Default seed is 20261215 (inside tb_dmem_random.v). The test is
    self-contained and does not modify sim/tb_dmem.v or any other TB.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File sim\run_dmem_random.ps1
    powershell -ExecutionPolicy Bypass -File sim\run_dmem_random.ps1 -VivadoBin "D:\Vivado\Vivado_Installer\2026.1\Vivado\bin"
#>
[CmdletBinding()]
param(
    [string] $ProjectRoot = '',
    [string] $VivadoBin = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Split-Path -Parent $PSScriptRoot
}
if (-not (Test-Path -LiteralPath $ProjectRoot)) {
    Write-Host "ERROR: project root not found: $ProjectRoot" -ForegroundColor Red
    exit 2
}
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path

if ([string]::IsNullOrWhiteSpace($VivadoBin)) {
    $candidates = @()
    if ($env:VIVADO_BIN) { $candidates += $env:VIVADO_BIN }
    if ($env:XILINX_VIVADO) { $candidates += (Join-Path $env:XILINX_VIVADO 'bin') }
    $cmd = Get-Command 'xvlog.bat' -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += (Split-Path -Parent $cmd.Source) }
    $candidates += @(
        'D:\Vivado\Vivado_Installer\2026.1\Vivado\bin',
        'E:\vivado\Vivado\2018.3\bin',
        'D:\XLink\Vivado\2018.3\bin',
        'D:\Xilinx\Vivado\2018.3\bin',
        'C:\Xilinx\Vivado\2018.3\bin'
    )
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'xvlog.bat'))) {
            $VivadoBin = $c
            break
        }
    }
}
if ([string]::IsNullOrWhiteSpace($VivadoBin) -or
    -not (Test-Path -LiteralPath (Join-Path $VivadoBin 'xvlog.bat'))) {
    Write-Host "ERROR: xvlog.bat not found. Use -VivadoBin or set VIVADO_BIN." -ForegroundColor Red
    exit 2
}

$rtl = Join-Path $ProjectRoot 'rtl\dmem.v'
$tb  = Join-Path $ProjectRoot 'sim\tb_dmem_random.v'
if (-not (Test-Path -LiteralPath $rtl)) { Write-Host "ERROR: missing $rtl" -ForegroundColor Red; exit 2 }
if (-not (Test-Path -LiteralPath $tb))  { Write-Host "ERROR: missing $tb" -ForegroundColor Red; exit 2 }

$build = Join-Path $ProjectRoot 'sim\build_dmem_random'
if (Test-Path -LiteralPath $build) {
    Remove-Item -LiteralPath $build -Recurse -Force
}
New-Item -ItemType Directory -Path $build -Force | Out-Null

$logDir = Join-Path $ProjectRoot 'report\仿真结果\regression'
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$log = Join-Path $logDir 'tb_dmem_random_20261215_xsim.txt'

Copy-Item -LiteralPath $rtl -Destination (Join-Path $build 'dmem.v') -Force
Copy-Item -LiteralPath $tb  -Destination (Join-Path $build 'tb_dmem_random.v') -Force

$xvlog = Join-Path $VivadoBin 'xvlog.bat'
$xelab = Join-Path $VivadoBin 'xelab.bat'
$xsim  = Join-Path $VivadoBin 'xsim.bat'

Write-Host "ProjectRoot : $ProjectRoot"
Write-Host "VivadoBin   : $VivadoBin"
Write-Host "Test        : tb_dmem_random (seed 20261215 by default)"
Write-Host ""

$allLines = New-Object System.Collections.Generic.List[string]
Push-Location -LiteralPath $build
try {
    $out = & $xvlog 'dmem.v' 'tb_dmem_random.v' 2>&1
    $code = $LASTEXITCODE
    $out | ForEach-Object { $allLines.Add([string]$_) }
    if ($code -ne 0) {
        Write-Host "xvlog FAILED (exit $code)" -ForegroundColor Red
        $allLines | Set-Content -LiteralPath $log -Encoding UTF8
        exit 1
    }

    $out = & $xelab 'tb_dmem_random' '-s' 'dmem_rand_sim' '--timescale' '1ns/1ps' 2>&1
    $code = $LASTEXITCODE
    $out | ForEach-Object { $allLines.Add([string]$_) }
    if ($code -ne 0) {
        Write-Host "xelab FAILED (exit $code)" -ForegroundColor Red
        $allLines | Set-Content -LiteralPath $log -Encoding UTF8
        exit 1
    }

    $out = & $xsim 'dmem_rand_sim' '-runall' 2>&1
    $code = $LASTEXITCODE
    $out | ForEach-Object { $allLines.Add([string]$_) }
    $allLines | Set-Content -LiteralPath $log -Encoding UTF8

    $text = $out -join "`n"
    $summary = $out | Where-Object { $_ -match '^(RANDOM |COUNT |RESULT:)' }
    $summary | ForEach-Object { Write-Host $_ }
    if ($code -ne 0 -or $text -notmatch '(?m)^RESULT: PASS\s*$') {
        Write-Host "FAILED (xsim exit $code). Log: $log" -ForegroundColor Red
        exit 1
    }
    Write-Host ""
    Write-Host "PASS. Log: $log" -ForegroundColor Green
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $build) {
        Remove-Item -LiteralPath $build -Recurse -Force -ErrorAction SilentlyContinue
    }
}
exit 0
