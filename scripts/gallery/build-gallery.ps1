$ErrorActionPreference = 'Stop'
$env:NATIVEAPI_SWIFT_PATH = "$PSScriptRoot\nativeapi\bindings\swift"
& "$env:NATIVEAPI_SWIFT_PATH\scripts\prepare-windows.ps1"
Set-Location "$PSScriptRoot\crossswift"
swift build --product crossxcodebuild --build-system native -Xcxx -D_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH
if($LASTEXITCODE) {exit $LASTEXITCODE}
$driver = "$PWD\.build\debug\crossxcodebuild.exe"
& $driver -project Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj -scheme DesktopUIGallery -configuration Release -derivedDataPath "$PSScriptRoot\derived" --scratch-path "$PSScriptRoot\s2" --crossswift-path "$PWD" --nativeapi-path "$env:NATIVEAPI_SWIFT_PATH" build
if($LASTEXITCODE) {exit $LASTEXITCODE}
$p = "$PSScriptRoot\derived\Build\Products\Release\DesktopUIGallery"
Get-FileHash "$p\DesktopUIGallery.exe"
Get-ChildItem $p | Select-Object Name,Length
