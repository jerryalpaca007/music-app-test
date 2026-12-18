#!/bin/zsh
# Builds Shelf and wraps it in a signed .app bundle at ./build/Shelf.app
set -e -o pipefail     # a failed build stops here instead of signing the old one
cd "${0:A:h}"
swift build -c release --arch x86_64 2>&1 | grep -E "error:|Build complete" | sort -u
APP=build/Shelf.app
rm -rf $APP; mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp .build/x86_64-apple-macosx/release/Shelf $APP/Contents/MacOS/Shelf
cp Resources/Shelf.icns $APP/Contents/Resources/Shelf.icns
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Shelf</string>
<key>CFBundleDisplayName</key><string>Shelf</string>
<key>CFBundleIdentifier</key><string>local.shelf.player</string>
<key>CFBundleExecutable</key><string>Shelf</string>
<key>CFBundleIconFile</key><string>Shelf</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>LSApplicationCategoryType</key><string>public.app-category.music</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><false/></dict>
</dict></plist>
PL
xattr -cr $APP
codesign --force --sign "MTMR Local Signing" $APP 2>/dev/null || codesign --force --sign - $APP
codesign --verify --strict $APP && echo signed-ok
