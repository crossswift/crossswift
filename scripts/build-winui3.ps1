param(
  [string]$WinAppSdkDir = "",
  [string]$Configuration = "Release",
  [string]$BuildDir = "build/winui3-host",
  [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SourceDir = Join-Path $RepoRoot "Sources/WinUIHost"
$FullBuildDir = Join-Path $RepoRoot $BuildDir

$cmakeArgs = @("-S", $SourceDir, "-B", $FullBuildDir, "-A", "x64")
if ($WinAppSdkDir -ne "") {
  $cmakeArgs += "-DWINAPPSDK_DIR=$WinAppSdkDir"
}

Write-Host "Configuring CrossSwiftUIWinUI ($Configuration)..."
& cmake @cmakeArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Building CrossSwiftUIWinUI.dll..."
& cmake --build $FullBuildDir --config $Configuration --parallel
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$dllPath = Join-Path $FullBuildDir "$Configuration/CrossSwiftUIWinUI.dll"
if (-not (Test-Path $dllPath)) {
  throw "Expected DLL not found at $dllPath"
}

if ($OutDir -ne "") {
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
  Copy-Item -Force $dllPath $OutDir
  $bootstrapDll = Join-Path $FullBuildDir "$Configuration/Microsoft.WindowsAppRuntime.Bootstrap.dll"
  if (Test-Path $bootstrapDll) {
    Copy-Item -Force $bootstrapDll $OutDir
  }
  Write-Host "Copied WinUI 3 host DLLs to $OutDir"
}

Write-Host "Built: $dllPath"
