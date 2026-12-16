#!/bin/sh
# Steam'e yüklenecek Mac paketini kurar:
#   tools/package.sh            -> dist/Osmanli 1877.app  ve  dist/Osmanli1877-mac-<sürüm>.zip
# - Universal: Intel (x86_64) ve Apple Silicon (arm64), en az macOS 14 (Sonoma).
# - Kaynak paketi (harita, görseller, yazı tipleri) Contents/MacOS içinde, oyunun beklediği yerde.
# - Simge menu_cover.jpg'den üretilir. İmza şimdilik yerel (ad-hoc); Steam sürümünde Developer ID ile imzalanıp
#   notarize edilecek (plan Faz 2.8).
set -e
cd "$(dirname "$0")/.."
version="${VERSION:-0.1.0}"
name="Osmanli 1877"
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX15.5.sdk
[ -d "$sdk" ] && export SDKROOT="${SDKROOT:-$sdk}"
out=.build/package
app="dist/$name.app"
rm -rf "$out" "$app"
mkdir -p "$out/modules" "$app/Contents/MacOS" "$app/Contents/Resources"

# Kaynak paketi: Package.swift'teki .copy listesi.
bundle="$app/Contents/MacOS/OttomanMap_OttomanMap.bundle"
mkdir -p "$bundle"
sed -n '/resources:/,/]/p' Package.swift | grep -o '\.copy("[^"]*")' | cut -d'"' -f2 |
    while read -r file; do cp -R "$file" "$bundle/"; done
cp .build/direct/resource_bundle_accessor.swift "$out/" 2>/dev/null || cat > "$out/resource_bundle_accessor.swift" <<'SWIFT'
import Foundation

extension Foundation.Bundle {
    static let module: Bundle = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[0])
        .deletingLastPathComponent().appendingPathComponent("OttomanMap_OttomanMap.bundle"))!
}
SWIFT

cores=$(sysctl -n hw.ncpu 2>/dev/null || echo 8)
for arch in x86_64 arm64; do
    echo "Derleniyor: $arch"
    swiftc -swift-version 5 -module-cache-path "$out/modules-$arch" -j "$cores" -num-threads "$cores" \
        -O -wmo -target "$arch-apple-macos14.0" -module-name OttomanMap \
        Sources/*.swift "$out/resource_bundle_accessor.swift" -o "$out/OttomanMap-$arch"
done
lipo -create "$out/OttomanMap-x86_64" "$out/OttomanMap-arm64" -output "$app/Contents/MacOS/OttomanMap"

# Simge: kapak resminin ortasından kare kesit.
iconset="$out/AppIcon.iconset"
mkdir -p "$iconset"
side=$(sips -g pixelHeight menu_cover.jpg | awk '/pixelHeight/ {print $2}')
sips -c "$side" "$side" menu_cover.jpg --out "$out/square.png" -s format png >/dev/null
for size in 16 32 128 256 512; do
    sips -z $size $size "$out/square.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double "$out/square.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleExecutable</key><string>OttomanMap</string>
    <key>CFBundleIdentifier</key><string>com.osmanli1877.game</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>tr</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.strategy-games</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$app"
zip="dist/Osmanli1877-mac-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "Paket: $app ($(du -sh "$app" | cut -f1))"
echo "İndirme: $zip ($(du -sh "$zip" | cut -f1))"
lipo -info "$app/Contents/MacOS/OttomanMap"
