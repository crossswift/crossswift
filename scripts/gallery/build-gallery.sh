set -eu
export PATH="$HOME/.local/share/swiftly/bin:$PATH"
export NATIVEAPI_SWIFT_PATH="$PWD/nativeapi/bindings/swift"
for p in nativeapi/bindings/swift/Sources/CNativeAPI*/; do
  if [ ! -e "${p}core" ]; then ln -s ../../../../core "${p}core"; fi
done
test -f nativeapi/bindings/swift/Sources/CNativeAPIPlatformLinux/core/include/nativeapi.h
cd crossswift
swift build -j 3 --product crossxcodebuild
driver="$(swift build --show-bin-path)/crossxcodebuild"
"$driver" -project Examples/DesktopUIGallery/DesktopUIGallery.xcodeproj -scheme DesktopUIGallery -configuration Release -derivedDataPath "$PWD/../derived" --scratch-path "$PWD/../scratch" --crossswift-path "$PWD" --nativeapi-path "$NATIVEAPI_SWIFT_PATH" build
p=../derived/Build/Products/Release/DesktopUIGallery
test -x "$p/DesktopUIGallery"
file "$p/DesktopUIGallery"
sha256sum "$p/DesktopUIGallery"
du -sh "$p"
ls -al "$p"
