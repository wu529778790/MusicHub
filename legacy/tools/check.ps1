param(
    [string]$Leno = '',
    [switch]$SkipCheck,
    [switch]$SkipTests
)

# ============================================================================
# MusicHub 本地回归门禁（架构修复 2026-12-29 补）
#   1) 对所有根目录 .leno 做静态语义检查（leno --check）
#   2) 依次运行 test/*.leno（离线回归；需要真实配置目录的测试会自行备份还原）
#
# 用法（仓库根目录）：
#   powershell -ExecutionPolicy Bypass -File tools\check.ps1
#   powershell -ExecutionPolicy Bypass -File tools\check.ps1 -Leno D:\leno\leno.exe
#
# 运行时查找顺序：-Leno 参数 → ..\Leno\build\leno.exe → PATH 里的 leno
# ============================================================================

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent

if ($Leno -ne '') {
    $lenoExe = $Leno
} else {
    $cand = Join-Path $repo '..\Leno\build\leno.exe'
    if (Test-Path $cand) {
        $lenoExe = (Resolve-Path $cand).Path
    } else {
        $cmd = Get-Command leno -ErrorAction SilentlyContinue
        if ($cmd -ne $null) { $lenoExe = $cmd.Source } else { $lenoExe = '' }
    }
}
if ($lenoExe -eq '' -or -not (Test-Path $lenoExe)) {
    Write-Host '[check] FAIL: 找不到 leno.exe，请用 -Leno 指定' -ForegroundColor Red
    exit 1
}
Write-Host ("[check] leno = " + $lenoExe)

$failed = New-Object System.Collections.Generic.List[string]

Push-Location $repo
# 原生命令（leno.exe）把进度/告警写到 stderr；PS 5.1 在 Stop 下会把它当终止错误，
# 所以调用期间临时切 Continue，只看退出码。
$ErrorActionPreference = 'Continue'
try {
    if (-not $SkipCheck) {
        $files = Get-ChildItem -Path $repo -Filter *.leno -File | Sort-Object Name
        foreach ($f in $files) {
            $out = & $lenoExe --check $f.FullName
            if ($LASTEXITCODE -ne 0) {
                $failed.Add('check:' + $f.Name)
                Write-Host ("[check] FAIL --check " + $f.Name) -ForegroundColor Red
                $out | Select-Object -Last 6 | ForEach-Object { Write-Host ("        " + $_) }
            } else {
                Write-Host ("[check] ok   --check " + $f.Name)
            }
        }
    }

    if (-not $SkipTests) {
        $tests = Get-ChildItem -Path (Join-Path $repo 'test') -Filter *.leno -File | Sort-Object Name
        foreach ($t in $tests) {
            $out = & $lenoExe $t.FullName
            if ($LASTEXITCODE -ne 0) {
                $failed.Add('test:' + $t.Name)
                Write-Host ("[check] FAIL " + $t.Name) -ForegroundColor Red
                $out | Select-Object -Last 8 | ForEach-Object { Write-Host ("        " + $_) }
            } else {
                Write-Host ("[check] pass " + $t.Name)
            }
        }
    }
}
finally {
    Pop-Location
}

if ($failed.Count -gt 0) {
    Write-Host ("[check] 失败 " + $failed.Count + " 项：" + ($failed -join ', ')) -ForegroundColor Red
    exit 1
}
Write-Host '[check] 全部通过' -ForegroundColor Green
