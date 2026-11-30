<#
.SYNOPSIS
    听书（epub_listener）Windows 安装包一键打包。

.DESCRIPTION
    1. 从 pubspec.yaml 读取 version（形如 0.1.0+19），拆成版本号与 build 号；
    2. 可选先跑 flutter build windows --release；
    3. 调用 Inno Setup 的 ISCC.exe 编译 installer/epub_listener.iss；
    4. 把生成的安装包复制到桌面，命名：听书-v0.1.0-v19-Setup.exe。

.PARAMETER SkipFlutterBuild
    跳过 Flutter 编译，直接用已有的 build\windows\x64\runner\Release 产物打包。
    适合刚构建过、只想重打安装包的场景。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build_windows_installer.ps1
    完整流程：先编译 Flutter，再打安装包。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build_windows_installer.ps1 -SkipFlutterBuild
    跳过 Flutter 编译，直接打包现有 Release 产物。
#>

param(
    [switch]$SkipFlutterBuild
)

$ErrorActionPreference = 'Stop'

# ---------- 路径 ----------
$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptDir
$PubspecPath = Join-Path $ProjectRoot 'pubspec.yaml'
$IssPath     = Join-Path $ProjectRoot 'installer\epub_listener.iss'
$ReleaseDir  = Join-Path $ProjectRoot 'build\windows\x64\runner\Release'
$OutputDir   = Join-Path $ProjectRoot 'installer\output'
$DesktopDir  = [Environment]::GetFolderPath('Desktop')

Write-Host '========== 听书 Windows 安装包打包 ==========' -ForegroundColor Cyan

# ---------- 1. 读取版本号 ----------
if (-not (Test-Path -LiteralPath $PubspecPath)) {
    throw "找不到 pubspec.yaml: $PubspecPath"
}
$versionLine = Get-Content -LiteralPath $PubspecPath -Encoding UTF8 |
    Where-Object { $_ -match '^\s*version:\s*(\d+\.\d+\.\d+)\+(\d+)' } |
    Select-Object -First 1
if (-not $versionLine -or $Matches.Count -lt 3) {
    throw 'pubspec.yaml 中未找到形如 version: 0.1.0+19 的版本号'
}
$AppVersion = $Matches[1]
$AppBuild   = $Matches[2]
Write-Host "版本: $AppVersion (build $AppBuild)" -ForegroundColor Green

# ---------- 2. 定位 ISCC.exe ----------
$IsccCandidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe'
)
$Iscc = $null
foreach ($c in $IsccCandidates) {
    if ($c -and (Test-Path -LiteralPath $c)) { $Iscc = $c; break }
}
if (-not $Iscc) {
    throw '未找到 ISCC.exe。请先安装 Inno Setup 6：winget install -e --id JRSoftware.InnoSetup --silent'
}
Write-Host "ISCC: $Iscc" -ForegroundColor Green

# ---------- 3. 可选：编译 Flutter ----------
if ($SkipFlutterBuild) {
    Write-Host '[跳过] Flutter 编译（使用已有 Release 产物）' -ForegroundColor Yellow
} else {
    Write-Host '[1/3] 编译 Flutter Windows Release ...' -ForegroundColor Cyan
    Push-Location -LiteralPath $ProjectRoot
    try {
        & flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw "flutter build windows 失败，退出码 $LASTEXITCODE" }
    } finally {
        Pop-Location
    }
}

# ---------- 4. 检查 Release 产物并补齐 VC++ 运行库 ----------
if (-not (Test-Path -LiteralPath (Join-Path $ReleaseDir 'epub_listener.exe'))) {
    throw "Release 产物缺失: $ReleaseDir\epub_listener.exe`n请先去掉 -SkipFlutterBuild 重新运行。"
}

# Flutter 不会把 VC++ 运行库拷进 Release，而目标电脑未必装了 Redist。
# 每次打包都从 System32 补齐这 6 个 DLL，保证安装包开箱即用。
$VcRuntimeDlls = @(
    'msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
    'vcruntime140.dll', 'vcruntime140_1.dll', 'concrt140.dll'
)
$copied = 0
foreach ($dll in $VcRuntimeDlls) {
    $srcDll = Join-Path $env:WINDIR 'System32' | Join-Path -ChildPath $dll
    $dstDll = Join-Path $ReleaseDir $dll
    if ((Test-Path -LiteralPath $srcDll) -and -not (Test-Path -LiteralPath $dstDll)) {
        Copy-Item -LiteralPath $srcDll -Destination $dstDll -Force
        $copied++
    }
}
if ($copied -gt 0) { Write-Host "已补齐 VC++ 运行库: $copied 个 DLL" -ForegroundColor Yellow }

$releaseFiles = (Get-ChildItem -LiteralPath $ReleaseDir -Recurse -File | Measure-Object).Count
Write-Host "Release 产物: $releaseFiles 个文件" -ForegroundColor Green

# ---------- 5. 编译安装包 ----------
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir | Out-Null
}
$SetupName = "听书-v$AppVersion-v$AppBuild-Setup.exe"
Write-Host "[2/3] Inno Setup 编译中 ..." -ForegroundColor Cyan
Write-Host "  输出: $OutputDir\$SetupName" -ForegroundColor DarkGray

$issArgs = @(
    "/DMyAppVersion=$AppVersion",
    "/DMyAppBuild=$AppBuild",
    "$IssPath"
)
& $Iscc @issArgs
if ($LASTEXITCODE -ne 0) {
    throw "ISCC 编译失败，退出码 $LASTEXITCODE"
}

$builtSetup = Join-Path $OutputDir $SetupName
if (-not (Test-Path -LiteralPath $builtSetup)) {
    # 兼容 ISCC 对中文 OutputBaseFilename 的处理差异：取 output 下唯一的 exe
    $fallback = Get-ChildItem -LiteralPath $OutputDir -Filter '*.exe' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($fallback) { $builtSetup = $fallback.FullName }
    else { throw 'ISCC 报告成功但未生成安装包' }
}

# ---------- 6. 复制到桌面 ----------
$desktopTarget = Join-Path $DesktopDir $SetupName
Copy-Item -LiteralPath $builtSetup -Destination $desktopTarget -Force
$sizeMB = [math]::Round((Get-Item -LiteralPath $desktopTarget).Length / 1MB, 1)
Write-Host '[3/3] 完成' -ForegroundColor Cyan
Write-Host "安装包: $desktopTarget" -ForegroundColor Green
Write-Host "大小:   $sizeMB MB" -ForegroundColor Green
