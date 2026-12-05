# HotspotDrop - one-click Windows build (run on your Dell laptop)
#
# What it does:
#   1. Makes sure Flutter is installed (via winget if missing)
#   2. Runs `flutter pub get` in this project folder
#   3. Runs `flutter build windows --release`
#   4. Zips the whole Release folder into HotspotDrop-Windows.zip on your Desktop
#
# How to run:
#   - Copy this whole project folder to your Dell (e.g. C:\HotspotDrop)
#   - Right-click this file -> "Run with PowerShell"
#   - First run needs internet (Flutter + package downloads, a few minutes)
#
# Prerequisites (one-time, the script checks and tells you):
#   - Visual Studio 2022 with "Desktop development with C++" workload.
#     Install it free from https://visualstudio.microsoft.com/downloads/
#     (Community edition is fine). Without it, `flutter build windows`
#     cannot compile the .exe.
#
# Honest note: Flutter does NOT produce a single lone .exe. The build makes
# a folder (build\windows\x64\runner\Release\) with hotspotdrop.exe plus
# flutter_windows.dll, plugin DLLs and a data\ folder. The .exe will not
# start without those files next to it - so the deliverable is the ZIP of
# the whole folder. Unzip it anywhere, keep the contents together, and run
# HotspotDrop.exe inside. Windows SmartScreen may show
# "More info -> Run anyway" on first run (unsigned build).

$ErrorActionPreference = "Stop"

$ProjectDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectDir
Write-Host "HotspotDrop Windows build - project folder: $ProjectDir" -ForegroundColor Cyan

# --- 1. Visual Studio C++ check (Build Tools is enough - no full VS IDE) --
$vsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
function Test-CppTools {
    if (-not (Test-Path $vsWhere)) { return $false }
    $cpp = & $vsWhere -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    return [bool]$cpp
}
if (-not (Test-CppTools)) {
    Write-Host "C++ build tools not found - installing the small Build Tools package (not the full Visual Studio IDE)..." -ForegroundColor Yellow
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        winget install -e --id Microsoft.VisualStudio.2022.BuildTools --accept-source-agreements --accept-package-agreements --override "--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
        Write-Host "Build Tools install finished - checking again..." -ForegroundColor Cyan
    }
}
if (-not (Test-CppTools)) {
    Write-Host ""
    Write-Host "STOP: C++ build tools are still not installed." -ForegroundColor Red
    Write-Host "Run this ONE command in an Administrator PowerShell, then run this script again:"
    Write-Host "  winget install -e --id Microsoft.VisualStudio.2022.BuildTools --override \"--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended\""
    Read-Host "Press Enter to close"
    exit 1
}
Write-Host "OK: C++ build tools found." -ForegroundColor Green

# --- 2. Flutter ------------------------------------------------------------
$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    Write-Host "Flutter not found - trying to install it with winget..." -ForegroundColor Yellow
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        winget install -e --id Google.Flutter --accept-source-agreements --accept-package-agreements
        # Refresh PATH for this session so `flutter` is found right away.
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")
    }
    $flutter = Get-Command flutter -ErrorAction SilentlyContinue
    if (-not $flutter) {
        Write-Host ""
        Write-Host "Could not install Flutter automatically." -ForegroundColor Red
        Write-Host "Install it once by hand, then run this script again:"
        Write-Host "  1. Go to https://docs.flutter.dev/get-started/install/windows"
        Write-Host "  2. Download the stable Flutter ZIP, extract it to C:\src\flutter"
        Write-Host "  3. Add C:\src\flutter\bin to your PATH (or just re-run this script after step 2 - it picks it up)"
        Read-Host "Press Enter to close"
        exit 1
    }
    Write-Host "Flutter installed." -ForegroundColor Green
}
flutter --version

# --- 3. Packages + build ---------------------------------------------------
Write-Host "Fetching packages (flutter pub get)..." -ForegroundColor Cyan
flutter pub get

Write-Host "Building Windows release (first build takes a few minutes)..." -ForegroundColor Cyan
flutter build windows --release

# --- 4. Package the Release folder -----------------------------------------
$release = "build\windows\x64\runner\Release"
if (-not (Test-Path $release)) {
    Write-Host "Build failed: Release folder not found at $release" -ForegroundColor Red
    Read-Host "Press Enter to close"
    exit 1
}

$exe = Get-ChildItem -Path $release -Filter *.exe | Select-Object -First 1
if (-not $exe) {
    Write-Host "Build failed: no .exe in $release" -ForegroundColor Red
    Read-Host "Press Enter to close"
    exit 1
}
if ($exe.Name -ne "HotspotDrop.exe") {
    Rename-Item -Path $exe.FullName -NewName "HotspotDrop.exe"
}

$desktop = [Environment]::GetFolderPath("Desktop")
$zipPath = Join-Path $desktop "HotspotDrop-Windows.zip"
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path "$release\*" -DestinationPath $zipPath -CompressionLevel Optimal

Write-Host ""
Write-Host "DONE - HotspotDrop-Windows.zip is on your Desktop." -ForegroundColor Green
Write-Host "Unzip it anywhere, keep all files together, and run HotspotDrop.exe inside."
Read-Host "Press Enter to close"
