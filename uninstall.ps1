# crossxcodebuild Windows uninstaller
# Usage:
#   iwr https://crossswift.github.io/uninstall.ps1 -UseBasicParsing | iex

$ErrorActionPreference = 'Stop'

$BinaryName = "crossxcodebuild"
$InstallDir = if ($env:CROSSXCODEBUILD_INSTALL_DIR) { $env:CROSSXCODEBUILD_INSTALL_DIR } else { "$env:LOCALAPPDATA\crossxcodebuild\bin" }

# ── Helpers ───────────────────────────────────────────────────────────────────
function Write-Info    { param($msg) Write-Host "info  $msg" -ForegroundColor Cyan }
function Write-Success { param($msg) Write-Host "✓     $msg" -ForegroundColor Green }
function Write-Warn    { param($msg) Write-Host "warn  $msg" -ForegroundColor Yellow }
function Write-Fail    { param($msg) Write-Host "error $msg" -ForegroundColor Red; exit 1 }

# ── Remove binary ─────────────────────────────────────────────────────────────
function Remove-Binary {
  $exePath = Join-Path $InstallDir "$BinaryName.exe"

  if (-not (Test-Path $exePath)) {
    Write-Warn "$BinaryName not found at $exePath. Nothing to uninstall."
    exit 0
  }

  try {
    $v = ((& $exePath -version 2>$null) -join ' ').Trim()
    Write-Info "Found: $v at $exePath"
  } catch {
    Write-Info "Found: $exePath"
  }

  Remove-Item -Path $exePath -Force
  Write-Success "Removed $exePath"
}

# ── Remove install dir from PATH ──────────────────────────────────────────────
function Remove-FromUserPath {
  $currentPath = [System.Environment]::GetEnvironmentVariable("PATH", "User")
  $entries = if ($currentPath) { $currentPath -split ';' | Where-Object { $_ } } else { @() }
  if ($entries -contains $InstallDir) {
    Write-Info "Removing $InstallDir from user PATH..."
    $newPath = ($entries | Where-Object { $_ -ne $InstallDir }) -join ';'
    [System.Environment]::SetEnvironmentVariable("PATH", $newPath, "User")
    $env:PATH = (($env:PATH -split ';' | Where-Object { $_ -and $_ -ne $InstallDir }) -join ';')
    Write-Success "PATH updated. Restart your terminal to apply changes."
  } else {
    Write-Info "$InstallDir was not found in your PATH."
  }
}

# ── Remove install dir if empty ───────────────────────────────────────────────
function Remove-InstallDirIfEmpty {
  if ((Test-Path $InstallDir) -and -not (Get-ChildItem -Path $InstallDir -ErrorAction SilentlyContinue)) {
    Remove-Item -Path $InstallDir -Force -Recurse -ErrorAction SilentlyContinue
    Write-Info "Removed empty directory: $InstallDir"
  }
}

# ── Main ──────────────────────────────────────────────────────────────────────
function Main {
  Write-Host ""
  Write-Host "crossxcodebuild uninstaller" -ForegroundColor White -BackgroundColor DarkRed
  Write-Host ""

  Remove-Binary
  Remove-FromUserPath
  Remove-InstallDirIfEmpty

  Write-Host ""
  Write-Host "crossxcodebuild uninstalled successfully." -ForegroundColor Green
  Write-Host ""
}

Main
