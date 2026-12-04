param(
  [string]$WinAppSdkDir = "",
  [string]$WinAppSdkVersion = "1.6.250602001",
  [string]$WebView2Version = "1.0.2651.64",
  [string]$Configuration = "Release",
  [string]$BuildDir = "build/winui3-host",
  [string]$OutDir = "",
  [switch]$NoDownload
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SourceDir = Join-Path $RepoRoot "Sources/WinUIHost"
$FullBuildDir = Join-Path $RepoRoot $BuildDir
$NugetRoot = Join-Path $env:USERPROFILE ".nuget\packages"

function Ensure-NuGetPackage {
  param(
    [string]$PackageId,
    [string]$Version,
    [string]$ExpectedRelativePath
  )
  $lowerId = $PackageId.ToLowerInvariant()
  $pkgDir = Join-Path $NugetRoot "$lowerId\$Version"
  $expectedFile = Join-Path $pkgDir $ExpectedRelativePath
  if (Test-Path $expectedFile) {
    return $pkgDir
  }
  if ($NoDownload) {
    return ""
  }
  Write-Host "Downloading $PackageId $Version from NuGet..."
  New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
  $tempZip = Join-Path $env:TEMP "$lowerId.$Version.$PID.zip"
  try {
    $uri = "https://api.nuget.org/v3-flatcontainer/$lowerId/$Version/$lowerId.$Version.nupkg"
    Invoke-WebRequest -Uri $uri -OutFile $tempZip
    Expand-Archive -Path $tempZip -DestinationPath $pkgDir -Force
  } finally {
    if (Test-Path $tempZip) {
      Remove-Item -Force $tempZip -ErrorAction SilentlyContinue
    }
  }
  if (-not (Test-Path $expectedFile)) {
    throw "Downloaded $PackageId $Version but expected file was not found: $expectedFile"
  }
  return $pkgDir
}

# Locate or download Microsoft.WindowsAppSDK if not explicitly provided.
if ($WinAppSdkDir -eq "") {
  $existingWasdk = Get-ChildItem -Path (Join-Path $NugetRoot "microsoft.windowsappsdk") -Directory -ErrorAction SilentlyContinue |
    Where-Object {
      ($_.Name -like "1.6.*" -or $_.Name -like "1.7.*") -and
      (Test-Path (Join-Path $_.FullName "lib\uap10.0\Microsoft.UI.Xaml.winmd")) -and
      (Test-Path (Join-Path $_.FullName "lib\win10-x64\Microsoft.WindowsAppRuntime.Bootstrap.lib"))
    } |
    Sort-Object Name -Descending |
    Select-Object -First 1
  if ($existingWasdk) {
    $WinAppSdkDir = $existingWasdk.FullName
  } else {
    $WinAppSdkDir = Ensure-NuGetPackage -PackageId "Microsoft.WindowsAppSDK" -Version $WinAppSdkVersion -ExpectedRelativePath "lib\uap10.0\Microsoft.UI.Xaml.winmd"
  }
}

# Locate or download Microsoft.Web.WebView2 (required by cppwinrt for Microsoft.UI.Xaml.winmd).
$existingWv2 = Get-ChildItem -Path (Join-Path $NugetRoot "microsoft.web.webview2") -Directory -ErrorAction SilentlyContinue |
  Where-Object { Test-Path (Join-Path $_.FullName "lib\Microsoft.Web.WebView2.Core.winmd") } |
  Sort-Object Name -Descending |
  Select-Object -First 1
if (-not $existingWv2) {
  $null = Ensure-NuGetPackage -PackageId "Microsoft.Web.WebView2" -Version $WebView2Version -ExpectedRelativePath "lib\Microsoft.Web.WebView2.Core.winmd"
}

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
