# crossxcodebuild Windows installer
# Usage:
#   iwr https://crossswift.github.io/install.ps1 -UseBasicParsing | iex
#   $env:CROSSXCODEBUILD_VERSION="0.0.1"; iwr https://crossswift.github.io/install.ps1 -UseBasicParsing | iex
#   $env:GITHUB_TOKEN="ghp_xxx"; iwr https://crossswift.github.io/install.ps1 -UseBasicParsing | iex

$ErrorActionPreference = 'Stop'

$Repo       = "crossswift/crossswift"
$BinaryName = "crossxcodebuild"
$InstallDir = if ($env:CROSSXCODEBUILD_INSTALL_DIR) { $env:CROSSXCODEBUILD_INSTALL_DIR } else { "$env:LOCALAPPDATA\crossxcodebuild\bin" }

# ── Helpers ───────────────────────────────────────────────────────────────────
function Write-Info    { param($msg) Write-Host "info  $msg" -ForegroundColor Cyan }
function Write-Success { param($msg) Write-Host "✓     $msg" -ForegroundColor Green }
function Write-Warn    { param($msg) Write-Host "warn  $msg" -ForegroundColor Yellow }
function Write-Fail    { param($msg) Write-Host "error $msg" -ForegroundColor Red; exit 1 }

# ── Detect architecture ───────────────────────────────────────────────────────
function Get-Arch {
  $arch = $env:PROCESSOR_ARCHITECTURE
  switch ($arch) {
    "AMD64" { return "x86_64" }
    default { Write-Fail "Unsupported architecture: $arch (only x86_64 / AMD64 prebuilt binaries are available)" }
  }
}

# ── Map architecture to release archive name ──────────────────────────────────
function Get-Target {
  param($arch)
  switch ($arch) {
    "x86_64" { return "windows-x86_64" }
    default  { Write-Fail "No prebuilt binary available for architecture: $arch" }
  }
}

# ── Build common API request headers ─────────────────────────────────────────
function Get-GitHubToken {
  if ($env:GITHUB_TOKEN) {
    return $env:GITHUB_TOKEN
  }
  if (Get-Command gh -ErrorAction SilentlyContinue) {
    try {
      $token = (& gh auth token 2>$null)
      if ($LASTEXITCODE -eq 0 -and $token) {
        return $token.Trim()
      }
    } catch {
      # Ignore gh errors and proceed anonymously
    }
  }
  return $null
}

function Get-ApiHeaders {
  $headers = @{ "User-Agent" = "crossxcodebuild-installer" }
  $token = Get-GitHubToken
  if ($token) {
    $headers["Authorization"] = "Bearer $token"
  }
  return $headers
}

# ── Resolve latest tag via GitHub web redirect (avoids API rate limits) ───────
function Resolve-LatestTagFromRedirect {
  $latestUrl = "https://github.com/$Repo/releases/latest"
  try {
    $req = [System.Net.HttpWebRequest]::Create($latestUrl)
    $req.Method = "HEAD"
    $req.AllowAutoRedirect = $false
    $req.UserAgent = "crossxcodebuild-installer"
    $resp = $req.GetResponse()
    $location = $resp.Headers["Location"]
    $resp.Close()
    if ($location -and $location -match '/releases/tag/([^/?#]+)') {
      return $Matches[1]
    }
  } catch {
    # Ignore and fall back to GitHub API
  }
  return $null
}

# ── Resolve version + download URL ───────────────────────────────────────────
function Resolve-Release {
  param($target)

  $archiveName = "$BinaryName-$target.zip"

  if ($env:CROSSXCODEBUILD_VERSION) {
    $version     = $env:CROSSXCODEBUILD_VERSION -replace '^v', ''
    $downloadUrl = "https://github.com/$Repo/releases/download/v$version/$archiveName"
    Write-Info "Using specified version: $version"
    return @{ Version = $version; ArchiveName = $archiveName; DownloadUrl = $downloadUrl }
  }

  Write-Info "Fetching latest release version..."

  if (-not $env:GITHUB_TOKEN) {
    $latestTag = Resolve-LatestTagFromRedirect
    if ($latestTag) {
      $version     = $latestTag -replace '^v', ''
      $downloadUrl = "https://github.com/$Repo/releases/download/$latestTag/$archiveName"
      Write-Info "Latest version: $version"
      return @{ Version = $version; ArchiveName = $archiveName; DownloadUrl = $downloadUrl }
    }
  }

  try {
    $headers  = Get-ApiHeaders
    $releases = Invoke-RestMethod `
      -Uri "https://api.github.com/repos/$Repo/releases?per_page=100" `
      -Headers $headers
  } catch {
    Write-Fail "Failed to fetch releases from GitHub: $_`nSet `$env:CROSSXCODEBUILD_VERSION to specify a version manually."
  }

  $matchedRelease = $releases |
    Where-Object { -not $_.draft -and -not $_.prerelease } |
    Where-Object { $_.assets | Where-Object { $_.name -eq $archiveName } } |
    Select-Object -First 1

  if (-not $matchedRelease) {
    Write-Fail "No published release provides a prebuilt binary for '$target'.`nSet `$env:CROSSXCODEBUILD_VERSION to specify a version manually."
  }

  $asset = $matchedRelease.assets | Where-Object { $_.name -eq $archiveName } | Select-Object -First 1
  $version = $matchedRelease.tag_name -replace '^v', ''

  Write-Info "Latest version: $version"
  return @{ Version = $version; ArchiveName = $archiveName; DownloadUrl = $asset.browser_download_url }
}

# ── Download ──────────────────────────────────────────────────────────────────
function Download-Archive {
  param($archiveName, $downloadUrl)

  $tmpDir      = Join-Path $env:TEMP "crossxcodebuild-install-$([System.IO.Path]::GetRandomFileName())"
  $archivePath = Join-Path $tmpDir $archiveName

  New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

  Write-Info "Downloading $archiveName..."
  Write-Info "  from $downloadUrl"

  try {
    $prev = $global:ProgressPreference
    $global:ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $downloadUrl -OutFile $archivePath -UseBasicParsing
    $global:ProgressPreference = $prev
  } catch {
    Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    Write-Fail "Download failed. Check your network or verify that the release assets exist.`n$_"
  }

  Write-Success "Downloaded $archiveName"
  return @{ TmpDir = $tmpDir; ArchivePath = $archivePath }
}

# ── Install ───────────────────────────────────────────────────────────────────
function Install-Binary {
  param($tmpDir, $archivePath)

  Write-Info "Extracting archive..."
  Expand-Archive -Path $archivePath -DestinationPath $tmpDir -Force

  $binaryPath = Join-Path $tmpDir "$BinaryName.exe"
  if (-not (Test-Path $binaryPath)) {
    Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    Write-Fail "Binary not found in archive at expected path: $binaryPath"
  }

  if (-not (Test-Path $InstallDir)) {
    Write-Info "Creating install directory: $InstallDir"
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
  }

  $dest = Join-Path $InstallDir "$BinaryName.exe"
  Move-Item -Path $binaryPath -Destination $dest -Force
  Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue

  Write-Success "Installed $BinaryName to $dest"
}

# ── Update PATH ───────────────────────────────────────────────────────────────
function Update-UserPath {
  $currentPath = [System.Environment]::GetEnvironmentVariable("PATH", "User")
  $entries = if ($currentPath) { $currentPath -split ';' | Where-Object { $_ } } else { @() }
  if ($entries -notcontains $InstallDir) {
    Write-Info "Adding $InstallDir to your user PATH..."
    $newPath = if ($currentPath) { "$InstallDir;$currentPath" } else { $InstallDir }
    [System.Environment]::SetEnvironmentVariable("PATH", $newPath, "User")
    $env:PATH = "$InstallDir;$env:PATH"
    Write-Success "PATH updated. Restart your terminal to apply changes."
  } else {
    Write-Info "$InstallDir is already in your PATH."
  }
}

# ── Verify ────────────────────────────────────────────────────────────────────
function Verify-Install {
  $exePath = Join-Path $InstallDir "$BinaryName.exe"
  if (Test-Path $exePath) {
    try {
      $v = ((& $exePath -version 2>$null) -join ' ').Trim()
      Write-Success "Installation verified: $v"
    } catch {
      Write-Success "Binary installed at $exePath"
    }
  } else {
    Write-Warn "Could not verify installation. Binary not found at $exePath"
    return
  }

  $resolvedCmd = Get-Command $BinaryName -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $resolvedCmd) {
    Write-Warn "$BinaryName is not on your current PATH. Restart your terminal or add '$InstallDir' to PATH."
    return
  }

  $expectedFull = [System.IO.Path]::GetFullPath($exePath)
  $resolvedSource = if ($resolvedCmd.Source) { $resolvedCmd.Source } else { "$($resolvedCmd.CommandType) '$($resolvedCmd.Name)'" }
  $resolvedFull = try {
    if ($resolvedCmd.Source) { [System.IO.Path]::GetFullPath($resolvedCmd.Source) } else { $null }
  } catch {
    $null
  }

  if (-not $resolvedFull -or -not $resolvedFull.Equals($expectedFull, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Warn "Another '$BinaryName' at '$resolvedSource' shadows '$exePath' on your PATH."
    Write-Warn "Adjust your PATH so '$InstallDir' appears earlier, or remove the shadowing binary."
  }
}

# ── Main ──────────────────────────────────────────────────────────────────────
function Main {
  Write-Host ""
  Write-Host "crossxcodebuild installer" -ForegroundColor White -BackgroundColor DarkGreen
  Write-Host ""

  $arch    = Get-Arch
  $target  = Get-Target -arch $arch
  $release = Resolve-Release -target $target

  Write-Info "Platform : windows-$arch"
  Write-Info "Target   : $target"
  Write-Info "Version  : $($release.Version)"
  Write-Host ""

  $dl = Download-Archive -archiveName $release.ArchiveName -downloadUrl $release.DownloadUrl
  Install-Binary -tmpDir $dl.TmpDir -archivePath $dl.ArchivePath
  Update-UserPath
  Verify-Install

  Write-Host ""
  Write-Host "crossxcodebuild $($release.Version) installed successfully!" -ForegroundColor Green
  Write-Host ""
  Write-Host "Run " -NoNewline
  Write-Host "crossxcodebuild --help" -ForegroundColor Cyan -NoNewline
  Write-Host " to get started."
  Write-Host ""
}

Main
