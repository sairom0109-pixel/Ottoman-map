#!/bin/sh
# SwiftPM bu makinede llbuild uyumsuzluğu yüzünden çalışmıyor; swiftc ile derler.
#   tools/build.sh          oyunu derler  -> .build/direct/OttomanMap
#   tools/build.sh test [--filter Ad]   testleri derleyip çalıştırır
set -e
cd "$(dirname "$0")/.."
# Command Line Tools 6.1 derleyicisi, varsayılan 26.x SDK ile uyumsuz.
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX15.5.sdk
[ -d "$sdk" ] && export SDKROOT="${SDKROOT:-$sdk}"
out=.build/direct
bundle="$out/OttomanMap_OttomanMap.bundle"
mkdir -p "$bundle" "$out/modules"
sed -n '/resources:/,/]/p' Package.swift | grep -o '\.copy("[^"]*")' | cut -d'"' -f2 |
    while read -r file; do cp -R "$file" "$bundle/"; done
cat > "$out/resource_bundle_accessor.swift" <<'SWIFT'
import Foundation

extension Foundation.Bundle {
    static let module: Bundle = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[0])
        .deletingLastPathComponent().appendingPathComponent("OttomanMap_OttomanMap.bundle"))!
}
SWIFT
common="-swift-version 5 -module-cache-path $out/modules -j 8"
if [ "$1" != "test" ]; then
    swiftc $common -O -wmo -module-name OttomanMap Sources/*.swift "$out/resource_bundle_accessor.swift" -o "$out/OttomanMap"
    echo "Hazır: $out/OttomanMap"
    exit 0
fi
shift
dev="$(xcode-select -p)/Library/Developer"
# Testler için uygulamayı başlatan üst düzey satırlar çıkarılır.
sed '/^let app = NSApplication/,$d' Sources/main.swift > "$out/AppDelegate.swift"
swiftc $common -O -D DEBUG -enable-testing -wmo -module-name OttomanMap \
    -emit-library -static -emit-module -emit-module-path "$out/OttomanMap.swiftmodule" \
    $(ls Sources/*.swift | grep -v '/main.swift') "$out/AppDelegate.swift" "$out/resource_bundle_accessor.swift" \
    -o "$out/libOttomanMap.a"
cat > "$out/runner.swift" <<'SWIFT'
import Testing

@main struct Runner {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
SWIFT
swiftc $common -O -D DEBUG -parse-as-library -wmo -module-name CampaignTests -Xfrontend -disable-cross-import-overlays Tests/*.swift "$out/runner.swift" \
    -I "$out" -L "$out" -lOttomanMap -F "$dev/Frameworks" \
    -plugin-path "$(xcode-select -p)/usr/lib/swift/host/plugins" \
    -Xlinker -rpath -Xlinker "$dev/Frameworks" -Xlinker -rpath -Xlinker "$dev/usr/lib" \
    -o "$out/Tests"
exec "$out/Tests" "$@"
