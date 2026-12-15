#Requires -Version 5.1
<#
.SYNOPSIS
    RISC-V 单周期 CPU —— 整机回归（tb_cpu.v 四套配置，双层判定）
.DESCRIPTION
    tb_cpu.v 用编译期宏选程序（-d PROG_ADDI / PROG_SWLW / PROG_BRANCH，默认全程序 v1.0），
    逐拍期望值通过 `include sim/exp_*.vh 在编译期写死，所以每套配置必须重新 xvlog + xelab。

    每套配置做两层判定：
      第一层  TB 自检      —— tb_cpu.v 逐拍比对（PC / instr / 11 个控制信号 / wb_data / dmem），
                             打印 RESULT: PASS 且 errors=0
      第二层  独立比对      —— 从 TB 的 STATE 转储里取终态，交给 ref_model/riscv_ref.py
                             （纯 ISA 级参考模型，不碰 DUT 任何信号）逐项比
                             32 个寄存器 / 非零 DMEM / 最终 PC

    第二层是本组的核心职责：预期值不能只依赖一份 exp_*.vh，要有第二个独立实现背书。

.PARAMETER ProjectRoot  工程根目录（含 rtl/ sim/ program/）。默认 = 本脚本所在目录的上一级。
.PARAMETER VivadoBin    Vivado 的 bin 目录。
.PARAMETER Only         只跑指定配置，逗号分隔：full, addi, swlw, branch
.PARAMETER NoCompare    跳过第二层
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File sim\run_all.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File sim\run_all.ps1 -Only full
#>
[CmdletBinding()]
param(
    [string]   $ProjectRoot = '',
    [string]   $VivadoBin   = 'E:\vivado\Vivado\2018.3\bin',
    [string]   $PythonExe   = 'python',
    [string]   $Top         = 'tb_cpu',
    [string]   $TbFile      = 'sim/tb_cpu.v',
    [string[]] $Only        = @(),
    [switch]   $NoCompare
)

$ErrorActionPreference = 'Continue'

function Stop-Setup { param([string]$Msg) Write-Host "ERROR: $Msg" -ForegroundColor Red; exit 2 }

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) { $ProjectRoot = Split-Path -Parent $PSScriptRoot }
if (-not (Test-Path -LiteralPath $ProjectRoot)) { Stop-Setup "工程根不存在: $ProjectRoot" }
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path

foreach ($t in 'xvlog','xelab','xsim') {
    if (-not (Test-Path -LiteralPath (Join-Path $VivadoBin "$t.bat"))) { Stop-Setup "找不到 $t.bat，用 -VivadoBin 指定" }
}
if (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot $TbFile))) { Stop-Setup "找不到 testbench: $(Join-Path $ProjectRoot $TbFile)" }
$rtlDir = Join-Path $ProjectRoot 'rtl'
if (-not (Test-Path -LiteralPath $rtlDir)) { Stop-Setup "找不到 rtl 目录: $rtlDir" }

$refModel = Join-Path $ProjectRoot 'ref_model\riscv_ref.py'
$canCompare = (-not $NoCompare) -and (Test-Path -LiteralPath $refModel) -and [bool](Get-Command $PythonExe -ErrorAction SilentlyContinue)
if (-not $canCompare) { Write-Host 'NOTE: 第二层（参考模型比对）不可用，本次只做 TB 自检' -ForegroundColor Yellow }

# full56 需要 tb_cpu.v 里有 PROG_FULL56 分支（#7 待合入）。
# 探测不到就跳过并提示，不算失败 —— 补丁合入前后脚本都能跑。
$tbText = [System.IO.File]::ReadAllText((Join-Path $ProjectRoot $TbFile), [System.Text.Encoding]::UTF8)
$hasFull56 = ($tbText -match 'PROG_FULL56')

$configs = @(
    [pscustomobject]@{ Tag='full';   Defines=@();                  Program='program/test_program.hex'; Note='全程序 v1.0' }
    [pscustomobject]@{ Tag='addi';   Defines=@('-d','PROG_ADDI');   Program='program/smoke_addi.hex';   Note='两条 addi 冒烟' }
    [pscustomobject]@{ Tag='swlw';   Defines=@('-d','PROG_SWLW');   Program='program/smoke_swlw.hex';   Note='sw→lw 冒烟' }
    [pscustomobject]@{ Tag='branch'; Defines=@('-d','PROG_BRANCH'); Program='program/smoke_branch.hex'; Note='分支/跳转定向' }
)
if ($hasFull56) {
    $configs += [pscustomobject]@{ Tag='full56'; Defines=@('-d','PROG_FULL56'); Program='program/full56.hex'; Note='第二套全程序（本组）' }
} else {
    Write-Host 'NOTE: tb_cpu.v 里还没有 PROG_FULL56 分支，跳过 full56（等 #7 合入补丁）' -ForegroundColor Yellow
}

$hasAdv = ($tbText -match 'PROG_ADV')
if ($hasAdv) {
    $configs += [pscustomobject]@{ Tag='adv'; Defines=@('-d','PROG_ADV'); Program='program/adversarial.hex'; Note='对抗性用例（本组）' }
}
if ($Only.Count -gt 0) {
    $configs = @($configs | Where-Object { $Only -contains $_.Tag })
    if ($configs.Count -eq 0) { Stop-Setup "没有匹配的配置: $($Only -join ',')" }
}

$buildDir = Join-Path $ProjectRoot 'sim\build'
$logDir   = Join-Path $ProjectRoot 'report\仿真结果\regression'
New-Item -ItemType Directory -Force -Path $buildDir, $logDir | Out-Null

$rtlRel = @(Get-ChildItem -LiteralPath $rtlDir -Filter '*.v' -File | Sort-Object Name | ForEach-Object { "rtl/$($_.Name)" })
if ($rtlRel.Count -eq 0) { Stop-Setup "rtl 目录下没有 .v 文件" }

Write-Host ''
Write-Host '==== RISC-V 单周期 CPU 回归（tb_cpu.v 四套配置，双层判定）====' -ForegroundColor Cyan
Write-Host "工程根 : $ProjectRoot"
Write-Host "Vivado : $VivadoBin"
Write-Host "RTL    : $($rtlRel.Count) 个文件"
Write-Host "TB     : $TbFile (top=$Top)"
Write-Host "配置   : $(($configs | ForEach-Object { $_.Tag }) -join ', ')"
Write-Host "第二层 : $(if ($canCompare) { '启用（参考模型比对）' } else { '未启用' })"
Write-Host ''

$results = @()
Push-Location -LiteralPath $ProjectRoot
try {
    foreach ($c in $configs) {
        Write-Host ("[$($c.Tag)] $($c.Note)") -ForegroundColor Cyan

        $progPath = Join-Path $ProjectRoot ($c.Program -replace '/','\')
        if (-not (Test-Path -LiteralPath $progPath)) {
            Write-Host ("  MISSING 程序文件 $($c.Program)") -ForegroundColor Red
            $results += [pscustomobject]@{ Tag=$c.Tag; Verdict='MISSING'; Steps=''; Errors=''; Ref='-'; Note=$c.Note }
            continue
        }

        # xvlog 的输出就在 xsim.dir 里：编之前删，编完不能删
        Remove-Item -Recurse -Force (Join-Path $ProjectRoot 'xsim.dir') -ErrorAction SilentlyContinue
        $xvArgs = @() + $c.Defines + $rtlRel + @($TbFile)
        $o1 = & (Join-Path $VivadoBin 'xvlog.bat') @xvArgs 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) {
            Write-Host '  xvlog FAILED' -ForegroundColor Red
            $o1 | Where-Object { $_ -match 'ERROR' } | Select-Object -First 5 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
            $results += [pscustomobject]@{ Tag=$c.Tag; Verdict='XLOG'; Steps=''; Errors=''; Ref='-'; Note=$c.Note }
            continue
        }

        $snap = "snap_$($c.Tag)"
        $o2 = & (Join-Path $VivadoBin 'xelab.bat') @('--timescale','1ns/1ps','-debug','typical',$Top,'-s',$snap) 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) {
            Write-Host '  xelab FAILED' -ForegroundColor Red
            $o2 | Where-Object { $_ -match 'ERROR' } | Select-Object -First 5 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
            $results += [pscustomobject]@{ Tag=$c.Tag; Verdict='XELAB'; Steps=''; Errors=''; Ref='-'; Note=$c.Note }
            continue
        }

        # 用 tclbatch：先 add_wave 再 run all，这样 wdb 里才会记录波形数据
        $o3 = & (Join-Path $VivadoBin 'xsim.bat') @($snap,'-tclbatch','sim/waves_tb_cpu.tcl','-log',"sim/build/$($c.Tag).xsim.log",'-wdb',"sim/build/$($c.Tag).wdb") 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
        $txt  = ($o3 -join "`r`n")
        Set-Content -LiteralPath (Join-Path $logDir "$($c.Tag).log") -Value $txt -Encoding UTF8

        $mErr  = [regex]::Match($txt, 'errors=(\d+)')
        $mStep = [regex]::Match($txt, 'steps=(\d+)')
        $errN  = if ($mErr.Success)  { $mErr.Groups[1].Value }  else { '?' }
        $stpN  = if ($mStep.Success) { $mStep.Groups[1].Value } else { '?' }

        # ---- 第一层：TB 自检 ----
        $pass1 = ($code -eq 0) -and ($txt -match 'RESULT:\s*PASS') -and ($errN -eq '0') -and
                 -not (($txt -match 'RESULT:\s*FAIL') -or ($txt -match '(?m)^\s*ERROR\b'))

        # ---- 第二层：参考模型比对 ----
        $refVerdict = '-'
        if ($canCompare) {
            $stateLines = @($o3 | Where-Object { $_ -match '^\s*STATE\s' })
            if ($stateLines.Count -eq 0) {
                $refVerdict = 'SKIP'
            } else {
                $stateRel = "sim/build/$($c.Tag).state"
                [System.IO.File]::WriteAllLines((Join-Path $ProjectRoot ($stateRel -replace '/','\')),
                                               [string[]]$stateLines, (New-Object System.Text.UTF8Encoding($false)))
                $cr = & $PythonExe $refModel 'compare' $c.Program $stateRel 2>&1 | ForEach-Object { "$_" }
                $refVerdict = if ($LASTEXITCODE -eq 0) { 'PASS' } else { 'FAIL' }
                $cr | Where-Object { $_ -match 'COMPARE|exp=' } | Select-Object -First 5 | ForEach-Object { Write-Host "    $_" }
            }
        }

        if ($pass1 -and ($refVerdict -ne 'FAIL')) {
            Write-Host ("  PASS  steps=$stpN errors=0  第二层=$refVerdict") -ForegroundColor Green
            $results += [pscustomobject]@{ Tag=$c.Tag; Verdict='PASS'; Steps=$stpN; Errors=$errN; Ref=$refVerdict; Note=$c.Note }
        } else {
            Write-Host ("  FAIL  steps=$stpN errors=$errN  第一层=$(if($pass1){'OK'}else{'FAIL'}) 第二层=$refVerdict  (xsim exit=$code)") -ForegroundColor Red
            $o3 | Where-Object { $_ -match '^ERROR|^RESULT|^SUMMARY' } | Select-Object -First 6 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
            $results += [pscustomobject]@{ Tag=$c.Tag; Verdict='FAIL'; Steps=$stpN; Errors=$errN; Ref=$refVerdict; Note=$c.Note }
        }
    }
}
finally {
    Pop-Location
    # 清 Vivado 往工程根丢的垃圾；波形和日志已经定向写到 sim/build 与 report 里
    foreach ($j in 'xvlog.log','xvlog.pb','xelab.log','xelab.pb','xsim.jou','xsim.log') {
        Remove-Item -LiteralPath (Join-Path $ProjectRoot $j) -Force -ErrorAction SilentlyContinue
    }
    Get-ChildItem -LiteralPath $ProjectRoot -Filter 'webtalk*' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $ProjectRoot -Filter 'xsim_*.backup.jou' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $ProjectRoot -Filter '*.wdb' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force (Join-Path $ProjectRoot '.Xil') -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host '==== 汇总 ====' -ForegroundColor Cyan
$results | Format-Table -AutoSize -Property Tag, Verdict, Steps, Errors, Ref, Note | Out-String | Write-Host

$failed = @($results | Where-Object { $_.Verdict -ne 'PASS' })
if ($failed.Count -gt 0) {
    Write-Host ("FAILED: " + (($failed | ForEach-Object { $_.Tag }) -join ', ')) -ForegroundColor Red
    Write-Host "日志: $logDir" -ForegroundColor Yellow
    exit 1
}
Write-Host 'ALL PASS' -ForegroundColor Green
Write-Host "日志: $logDir"
Write-Host "波形: sim\build\<配置>.wdb（Vivado 可直接打开）"
exit 0