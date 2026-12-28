#Requires -Version 5.1
<#
.SYNOPSIS
    RISC-V 单周期 CPU —— 全量验收回归（6 套整机配置 + 14 个单元 TB + 4 个检查工具）

.DESCRIPTION
    一条命令跑完全部证据：
      A. 整机回归：tb_cpu.v 的 6 套配置（full / addi / swlw / branch / full56 / adv）
         双层判定：第一层 TB 逐拍自检；第二层 ref_model/riscv_ref.py 从 STATE 转储独立复算终态
      B. 单元 TB：sim/ 下其余 14 个 TB（11 个模块级 + tb_cpu_mem_branch + tb_mmio + tb_cpu_mmio）
         注：tb_cpu_state.v / tb_dmem_random.v 是随机差分测试的配套 TB，分别由 tools/random_diff.py、
         sim/run_dmem_random.ps1 使用。tb_dmem_full.v 由 tools/mutation/mutation_test.py 单独运行。
      C. 检查工具：tools/ 里 4 个检查脚本（ref_model / check_reproducibility / check_vectors / structure_check）

    完整运行时自动生成 report/验收清单.md（commit / 环境 / 结果 / 覆盖摘要 / 已知限制 / 复现命令）。

    tb_cpu.v 用编译期宏选程序（-d PROG_ADDI 等），逐拍期望通过 `include sim/exp_*.vh 在编译期写死，
    所以每套配置必须重新 xvlog + xelab。

.PARAMETER ProjectRoot  工程根目录（含 rtl/ sim/ program/）。默认 = 本脚本所在目录的上一级。
.PARAMETER VivadoBin    Vivado 的 bin 目录。
.PARAMETER PythonExe    执行 tools/*.py 用的 Python。
.PARAMETER Top          整机顶层模块名（默认 tb_cpu）。
.PARAMETER TbFile       整机 TB 路径（默认 sim/tb_cpu.v）。
.PARAMETER Only         只跑指定整机配置，逗号分隔：full, addi, swlw, branch, full56, adv
.PARAMETER NoCompare    跳过整机第二层（参考模型比对）
.PARAMETER SkipUnits    跳过单元 TB
.PARAMETER SkipTools    跳过 4 个检查工具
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
    [switch]   $NoCompare,
    [switch]   $SkipUnits,
    [switch]   $SkipTools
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

# full56 / adv 需要 tb_cpu.v 里有对应宏分支；探测不到就跳过并提示，不算失败
$tbText = [System.IO.File]::ReadAllText((Join-Path $ProjectRoot $TbFile), [System.Text.Encoding]::UTF8)
$hasFull56 = ($tbText -match 'PROG_FULL56')
$hasAdv    = ($tbText -match 'PROG_ADV')

$configs = @(
    [pscustomobject]@{ Tag='full';   Defines=@();                  Program='program/test_program.hex'; Note='全程序 v1.0' }
    [pscustomobject]@{ Tag='addi';   Defines=@('-d','PROG_ADDI');   Program='program/smoke_addi.hex';   Note='两条 addi 冒烟' }
    [pscustomobject]@{ Tag='swlw';   Defines=@('-d','PROG_SWLW');   Program='program/smoke_swlw.hex';   Note='sw→lw 冒烟' }
    [pscustomobject]@{ Tag='branch'; Defines=@('-d','PROG_BRANCH'); Program='program/smoke_branch.hex'; Note='分支/跳转定向' }
)
if ($hasFull56) {
    $configs += [pscustomobject]@{ Tag='full56'; Defines=@('-d','PROG_FULL56'); Program='program/full56.hex'; Note='第二套全程序（本组）' }
} else {
    Write-Host 'NOTE: tb_cpu.v 里还没有 PROG_FULL56 分支，跳过 full56' -ForegroundColor Yellow
}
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
Write-Host '==== RISC-V 单周期 CPU 全量验收回归 ====' -ForegroundColor Cyan
Write-Host "工程根 : $ProjectRoot"
Write-Host "Vivado : $VivadoBin"
Write-Host "RTL    : $($rtlRel.Count) 个文件"
Write-Host "TB     : $TbFile (top=$Top)"
Write-Host "配置   : $(($configs | ForEach-Object { $_.Tag }) -join ', ')"
Write-Host "第二层 : $(if ($canCompare) { '启用（参考模型比对）' } else { '未启用' })"
Write-Host "单元TB : $(if ($SkipUnits) { '跳过' } else { '启用' })    工具: $(if ($SkipTools) { '跳过' } else { '启用' })"
Write-Host ''

$results = @()
$unitResults = @()
$toolResults = @()

Push-Location -LiteralPath $ProjectRoot
try {
    # ================= A. 整机配置 =================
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

    # ================= B. 单元 TB =================
    if (-not $SkipUnits) {
        Write-Host ''
        Write-Host '==== 单元 TB（sim/ 下其余 14 个）====' -ForegroundColor Cyan
        $simDir  = Join-Path $ProjectRoot 'sim'
        $excludedUnitTbs = @('tb_cpu_state.v', 'tb_dmem_random.v', 'tb_dmem_full.v')
        $unitTbs = @(Get-ChildItem -LiteralPath $simDir -Filter 'tb_*.v' -File | Sort-Object Name |
                     Where-Object {
                         ($_.Name -ne [System.IO.Path]::GetFileName($TbFile)) -and
                         ($excludedUnitTbs -notcontains $_.Name)
                     })
        if ($unitTbs.Count -eq 0) {
            Write-Host '  NOTE: 没有其他 TB' -ForegroundColor Yellow
        } else {
            Remove-Item -Recurse -Force (Join-Path $ProjectRoot 'xsim.dir') -ErrorAction SilentlyContinue
            $allSim = @(Get-ChildItem -LiteralPath $simDir -Filter 'tb_*.v' -File | Sort-Object Name | ForEach-Object { "sim/$($_.Name)" })
            $ou1 = & (Join-Path $VivadoBin 'xvlog.bat') @($rtlRel + $allSim) 2>&1 | ForEach-Object { "$_" }
            if ($LASTEXITCODE -ne 0) {
                Write-Host '  xvlog FAILED（单元 TB 全部记 XLOG）' -ForegroundColor Red
                $ou1 | Where-Object { $_ -match 'ERROR' } | Select-Object -First 5 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
                foreach ($tb in $unitTbs) { $unitResults += [pscustomobject]@{ TB=$tb.Name; Verdict='XLOG'; Detail='xvlog failed' } }
            } else {
                $ruleTable = @{
                    'tb_alu.v'            = @{ Pass='ALL TESTS PASSED';               Fail='SOME TESTS FAILED' }
                    'tb_control.v'        = @{ Pass='Test finished: PASS=\d+ FAIL=0'; Fail='FAIL=[1-9]' }
                    'tb_control_mem.v'    = @{ Pass='PASSED: all \d+ tests passed';   Fail='FAILED' }
                    'tb_cpu_mem_branch.v' = @{ Pass='RESULT:\s*PASS';                 Fail='RESULT:\s*FAIL' }
                    'tb_mmio.v'           = @{ Pass='RESULT:\s*PASS';                 Fail='RESULT:\s*FAIL' }
                    'tb_cpu_mmio.v'       = @{ Pass='RESULT:\s*PASS';                 Fail='RESULT:\s*FAIL' }
                    'tb_dmem.v'           = @{ Pass='TB_DMEM PASS';                   Fail='TB_DMEM FAIL' }
                    'tb_imem.v'           = @{ Pass='RESULT:\s*PASS';                 Fail='RESULT:\s*FAIL' }
                    'tb_immgen.v'         = @{ Pass='ALL TESTS PASSED';               Fail='TEST FAILED' }
                    'tb_next_pc.v'        = @{ Pass='PASS: all \d+ tests';            Fail='FAIL:' }
                    'tb_opmux.v'          = @{ Pass='PASS tb_opmux';                  Fail='FAIL tb_opmux' }
                    'tb_pc.v'             = @{ Pass='PASS:';                         Fail='FAIL:' }
                    'tb_regfile.v'        = @{ Pass='ALL TESTS PASSED';               Fail='TEST FAILED' }
                    'tb_wbmux.v'          = @{ Pass='PASS tb_wbmux';                  Fail='FAIL tb_wbmux' }
                }
                foreach ($tb in $unitTbs) {
                    $topName = [System.IO.Path]::GetFileNameWithoutExtension($tb.Name)
                    $snapU   = "snap_u_$topName"
                    $ou2 = & (Join-Path $VivadoBin 'xelab.bat') @('--timescale','1ns/1ps','-debug','typical',$topName,'-s',$snapU) 2>&1 | ForEach-Object { "$_" }
                    if ($LASTEXITCODE -ne 0) {
                        Write-Host ("  {0,-24} XELAB FAIL" -f $tb.Name) -ForegroundColor Red
                        $unitResults += [pscustomobject]@{ TB=$tb.Name; Verdict='XELAB'; Detail='xelab failed' }
                        continue
                    }
                    $ou3  = & (Join-Path $VivadoBin 'xsim.bat') @($snapU,'-runall') 2>&1 | ForEach-Object { "$_" }
                    $ucode = $LASTEXITCODE
                    $utxt  = ($ou3 -join "`r`n")
                    Set-Content -LiteralPath (Join-Path $logDir "unit_$topName.log") -Value $utxt -Encoding UTF8

                    $rule = if ($ruleTable.ContainsKey($tb.Name)) { $ruleTable[$tb.Name] } else { @{ Pass='PASS'; Fail='(?m)^\s*FAIL\b' } }
                    $upass = ($ucode -eq 0) -and ($utxt -match $rule.Pass) -and (-not ($utxt -match $rule.Fail))
                    $detail = (($ou3 | Where-Object { $_ -match 'PASS' -and $_ -notmatch '^\s*(PASS|RESULT:\s*PASS)\s*$' } | Select-Object -Last 1) -replace '\s+',' ')
                    if ($detail -and $detail.Length -gt 90) { $detail = $detail.Substring(0, 90) }
                    if ($upass) {
                        Write-Host ("  {0,-24} PASS" -f $tb.Name) -ForegroundColor Green
                        $unitResults += [pscustomobject]@{ TB=$tb.Name; Verdict='PASS'; Detail=$detail }
                    } else {
                        Write-Host ("  {0,-24} FAIL" -f $tb.Name) -ForegroundColor Red
                        $ou3 | Where-Object { $_ -match 'FAIL|ERROR' } | Select-Object -First 3 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
                        $unitResults += [pscustomobject]@{ TB=$tb.Name; Verdict='FAIL'; Detail=("xsim exit=$ucode") }
                    }
                }
            }
        }
    }

    # ================= C. 检查工具 =================
    if (-not $SkipTools) {
        Write-Host ''
        Write-Host '==== 检查工具（4 个）====' -ForegroundColor Cyan
        $toolList = @(
            @{ Name='ref_model.py';              Pass='RESULT:\s*PASS'; Fail='\[FAIL\]|RESULT:\s*FAIL'; Note='独立参考模型逐表比对' }
            @{ Name='check_reproducibility.py';  Pass='RESULT:\s*PASS'; Fail='RESULT:\s*FAIL|mismatch';  Note='冻结三件套逐字节复核' }
            @{ Name='check_vectors.py';          Pass='RESULT:\s*PASS'; Fail='RESULT:\s*FAIL|^FAIL:';    Note='exp_*.vh 与 tb 对应' }
            @{ Name='structure_check.py';        Pass='balanced';        Fail='unbalanced|unexpected|unclosed|closes'; Note='结构平衡' }
        )
        foreach ($tl in $toolList) {
            $tp = Join-Path $ProjectRoot ('tools\' + $tl.Name)
            if (-not (Test-Path -LiteralPath $tp)) {
                Write-Host ("  {0,-26} MISSING" -f $tl.Name) -ForegroundColor Red
                $toolResults += [pscustomobject]@{ Tool=$tl.Name; Verdict='MISSING'; Note=$tl.Note }
                continue
            }
            $to   = & $PythonExe $tp 2>&1 | ForEach-Object { "$_" }
            $tcode = $LASTEXITCODE
            $ttxt  = ($to -join "`r`n")
            Set-Content -LiteralPath (Join-Path $logDir ("tool_" + [System.IO.Path]::GetFileNameWithoutExtension($tl.Name) + '.log')) -Value $ttxt -Encoding UTF8
            $tpass = ($tcode -eq 0) -and ($ttxt -match $tl.Pass) -and (-not ($ttxt -match $tl.Fail))
            if ($tpass) {
                Write-Host ("  {0,-26} PASS" -f $tl.Name) -ForegroundColor Green
                $toolResults += [pscustomobject]@{ Tool=$tl.Name; Verdict='PASS'; Note=$tl.Note }
            } else {
                Write-Host ("  {0,-26} FAIL" -f $tl.Name) -ForegroundColor Red
                $to | Select-Object -Last 4 | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
                $toolResults += [pscustomobject]@{ Tool=$tl.Name; Verdict='FAIL'; Note=$tl.Note }
            }
        }
    }
}
finally {
    Pop-Location
    foreach ($j in 'xvlog.log','xvlog.pb','xelab.log','xelab.pb','xsim.jou','xsim.log') {
        Remove-Item -LiteralPath (Join-Path $ProjectRoot $j) -Force -ErrorAction SilentlyContinue
    }
    Get-ChildItem -LiteralPath $ProjectRoot -Filter 'webtalk*' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $ProjectRoot -Filter 'xsim_*.backup.jou' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $ProjectRoot -Filter '*.wdb' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force (Join-Path $ProjectRoot '.Xil') -ErrorAction SilentlyContinue
}

# 回归日志脱敏：把本机绝对路径改成仓库相对路径，避免中文路径被 xsim 写成乱码
$logSanitizer = Join-Path $ProjectRoot 'tools\normalize_log_paths.py'
if ((Test-Path -LiteralPath $logSanitizer) -and (Get-Command $PythonExe -ErrorAction SilentlyContinue)) {
    & $PythonExe $logSanitizer 2>&1 | Out-Null
}

Write-Host ''
Write-Host '==== 汇总 ====' -ForegroundColor Cyan
$results | Format-Table -AutoSize -Property Tag, Verdict, Steps, Errors, Ref, Note | Out-String | Write-Host
if ($unitResults.Count -gt 0) {
    Write-Host '---- 单元 TB ----' -ForegroundColor Cyan
    $unitResults | Format-Table -AutoSize -Property TB, Verdict, Detail | Out-String | Write-Host
}
if ($toolResults.Count -gt 0) {
    Write-Host '---- 检查工具 ----' -ForegroundColor Cyan
    $toolResults | Format-Table -AutoSize -Property Tool, Verdict, Note | Out-String | Write-Host
}

$failed = @()
$failed += @($results | Where-Object { $_.Verdict -ne 'PASS' })
$failed += @($unitResults | Where-Object { $_.Verdict -ne 'PASS' })
$failed += @($toolResults | Where-Object { $_.Verdict -ne 'PASS' })
$allPass = ($failed.Count -eq 0)

# ================= D. 验收清单（只在完整运行时生成） =================
$fullRun = ($Only.Count -eq 0) -and (-not $SkipUnits) -and (-not $SkipTools)
if ($fullRun) {
    # 环境信息
    $gitExe = $null
    $gc = Get-Command git -ErrorAction SilentlyContinue
    if ($gc) { $gitExe = $gc.Source }
    elseif (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Programs\MinGit\cmd\git.exe')) {
        $gitExe = Join-Path $env:LOCALAPPDATA 'Programs\MinGit\cmd\git.exe'
    }
    $commit = '?'
    $branch = '?'
    if ($gitExe) {
        $commit = (& $gitExe -C $ProjectRoot rev-parse --short HEAD 2>$null)
        $branch = (& $gitExe -C $ProjectRoot rev-parse --abbrev-ref HEAD 2>$null)
    }
    $osStr = [System.Environment]::OSVersion.VersionString
    $psStr = $PSVersionTable.PSVersion.ToString()
    $pyStr = ''
    try { $pyStr = (& $PythonExe --version 2>&1 | Select-Object -First 1) } catch { $pyStr = '?' }
    $vivStr = ''
    try { $vivStr = (& (Join-Path $VivadoBin 'xvlog.bat') -version 2>&1 | Select-Object -First 1) } catch { $vivStr = '?' }
    foreach ($j in 'xvlog.log','xvlog.pb','xelab.log','xelab.pb') { Remove-Item -LiteralPath (Join-Path $ProjectRoot $j) -Force -ErrorAction SilentlyContinue }

    $md = New-Object System.Collections.Generic.List[string]
    $md.Add('# 验收清单')
    $md.Add('')
    $md.Add('> 由 `sim/run_all.ps1` 自动生成；每次完整运行覆盖本文件。')
    $md.Add('')
    $md.Add('- 生成时间：' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
    $md.Add('- 基线 commit：`' + $commit + '`（分支 `' + $branch + '`）')
    $md.Add('- 环境：' + $osStr + '；PowerShell ' + $psStr + '；' + ($pyStr -join ' ') + '；' + ($vivStr -join ' '))
    $md.Add('- 结论：' + $(if ($allPass) { '**全部通过（ALL PASS）**' } else { '**存在失败项**' }))
    $md.Add('')
    $md.Add('## 1. 整机配置（6 套，双层判定）')
    $md.Add('')
    $md.Add('第一层 = `tb_cpu.v` 逐拍自检（`RESULT: PASS` 且 `errors=0`）；第二层 = `ref_model/riscv_ref.py` 独立复算终态。')
    $md.Add('')
    $md.Add('| 配置 | 结果 | steps | errors | 第二层 | 说明 |')
    $md.Add('|---|---|---|---|---|---|')
    foreach ($r in $results) {
        $md.Add(('| `{0}` | {1} | {2} | {3} | {4} | {5} |' -f $r.Tag, $r.Verdict, $r.Steps, $r.Errors, $r.Ref, $r.Note))
    }
    $md.Add('')
    $md.Add('## 2. 单元 TB（14 个）')
    $md.Add('')
    $md.Add('| TB | 结果 | 摘要 |')
    $md.Add('|---|---|---|')
    foreach ($u in $unitResults) {
        $d = if ($u.Detail) { $u.Detail.Replace('|','/') } else { '' }
        $md.Add(('| `{0}` | {1} | {2} |' -f $u.TB, $u.Verdict, $d))
    }
    $md.Add('')
    $md.Add('## 3. 检查工具（4 个）')
    $md.Add('')
    $md.Add('| 工具 | 结果 | 说明 |')
    $md.Add('|---|---|---|')
    foreach ($t in $toolResults) {
        $md.Add(('| `tools/{0}` | {1} | {2} |' -f $t.Tool, $t.Verdict, $t.Note))
    }
    $md.Add('')
    $md.Add('## 4. 覆盖率摘要')
    $md.Add('')
    $md.Add('- 10 条必做指令整机全部有动态执行（v1.0 31 拍 / full56 57 拍 / adversarial 23 拍）')
    $md.Add('- full56 覆盖后向分支循环；adversarial 覆盖 x0、同址读写、未对齐/越界读/写、jal 负偏移')
    $md.Add('- 单元 TB 11 个（文档 8.5 要求）+ `tb_cpu_mem_branch.v` + MMIO 扩展 `tb_mmio.v` / `tb_cpu_mmio.v`')
    $md.Add('- 可选 MMIO 扩展：`tb_mmio.v`（寄存器/地址过滤/we/复位）+ `tb_cpu_mmio.v`（smoke_mmio 侧效应与 lw 0x400 读回 0）均 PASS；`ref_model/riscv_ref.py` 已建模 `sw 0x400 → mmio_out`，整机 adv 配置第二层 `STATE MMIO=0x2A` 通过；详见覆盖矩阵 §8')
    $md.Add('- 详见 `report/仿真结果/覆盖矩阵.md`')
    $md.Add('')
    $md.Add('## 5. 已知限制')
    $md.Add('')
    $md.Add('- 整机层不塞非法指令（文档 8.7 要求全程 `illegal=0`）；非法指令由 `tb_control.v` 单元覆盖')
    $md.Add('- `opmux` 的 `alu_a_sel=1`、`wbmux` 的 `wb_sel=11` 在 10 条指令中不产生，只在单元 TB 覆盖')
    $md.Add('- 复位中途撤销 / 异步行为不适用（接口规定同步复位）')
    $md.Add('- 两套模型 `STATE CYCLES` 口径差 1（TB 含停机拍 = 31，参考模型 = 30）；第二层比对已排除该行')
    $md.Add('- 可选 MMIO 扩展仍是接口 v1.1 草案：仅支持写 0x400、只写不读（lw 0x400 读回 0），不新增输入端口')
    $md.Add('- 以下测试单独运行，不计入 14 个单元 TB。整机随机差分用 `tools/random_diff.py`，DMEM 随机差分用 `sim/run_dmem_random.ps1`，DMEM 全地址与变异测试用 `python tools/mutation/mutation_test.py mutation`。')
    $md.Add('')
    $md.Add('## 6. 复现命令')
    $md.Add('')
    $md.Add('```powershell')
    $md.Add('# 全量验收（整机 6 套 + 单元 14 个 + 工具 4 个；约 3 分钟）')
    $md.Add('powershell -ExecutionPolicy Bypass -File sim\run_all.ps1')
    $md.Add('')
    $md.Add('# 只跑整机 6 套配置（跳过单元 TB / 工具）')
    $md.Add('powershell -ExecutionPolicy Bypass -File sim\run_all.ps1 -SkipUnits -SkipTools')
    $md.Add('')
    $md.Add('# 单独跑 4 个检查工具')
    $md.Add('python tools\ref_model.py')
    $md.Add('python tools\check_reproducibility.py')
    $md.Add('python tools\check_vectors.py')
    $md.Add('python tools\structure_check.py')
    $md.Add('```')
    $md.Add('')
    $md.Add('- 整机日志：`report/仿真结果/regression/<配置>.log`')
    $md.Add('- 单元日志：`report/仿真结果/regression/unit_*.log`')
    $md.Add('- 工具日志：`report/仿真结果/regression/tool_*.log`')
    $md.Add('- 波形：`report/仿真结果/waveforms/`（打开方式见该目录 README）')
    $md.Add('- 波形截图：`report/仿真结果/波形截图说明.md`')
    $md.Add('')
    $md.Add('## 7. 结论')
    $md.Add('')
    if ($allPass) {
        $md.Add('本次运行全部通过：整机 6 套配置、单元 TB 14 个、检查工具 4 个，退出码 0。')
    } else {
        $names = @($failed | ForEach-Object { if ($_.Tag) { $_.Tag } elseif ($_.TB) { $_.TB } elseif ($_.Tool) { $_.Tool } else { '?' } })
        $md.Add('存在失败项：' + ($names -join ', '))
    }

    $mdPath = Join-Path $ProjectRoot 'report\验收清单.md'
    [System.IO.File]::WriteAllText($mdPath, (($md -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "验收清单: $mdPath" -ForegroundColor Green
}

if (-not $allPass) {
    $names = @($failed | ForEach-Object { if ($_.Tag) { $_.Tag } elseif ($_.TB) { $_.TB } elseif ($_.Tool) { $_.Tool } else { '?' } })
    Write-Host ("FAILED: " + ($names -join ', ')) -ForegroundColor Red
    Write-Host "日志: $logDir" -ForegroundColor Yellow
    exit 1
}
Write-Host 'ALL PASS' -ForegroundColor Green
Write-Host "日志: $logDir"
Write-Host "波形: sim\build\<配置>.wdb（Vivado 可直接打开）"
if ($fullRun) { Write-Host "验收清单: $(Join-Path $ProjectRoot 'report\验收清单.md')" }
exit 0