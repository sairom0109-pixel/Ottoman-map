#!/bin/sh
# SwiftPM bu makinede llbuild uyumsuzluğu yüzünden çalışmıyor; swiftc ile derler.
#   tools/build.sh                      oyunu derler  -> .build/direct/OttomanMap
#   tools/build.sh test                 bütün testleri paralel çalıştırır, atlanan test olmadığını doğrular
#   tools/build.sh test --filter Ad     yalnız seçilen testleri tek işlemde çalıştırır
#   TEST_JOBS=3 tools/build.sh test     paralel işlem sayısı (varsayılan 4)
# Oyun ve testler ayrı klasörlerde derlenir (.build/direct, .build/test): test sürerken oyunu derlemek testleri bozmaz.
# Kaynaklar değişmediyse derleme atlanır. Özet; kaynakların adını ve içeriğini, derleyici sürümünü, SDK'yı
# ve bu betiğin kendisini kapsar. Kaynak paketi (JSON, görseller) her çalıştırmada sıfırdan kurulur.
set -e
script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$script")/.."
mode=app
[ "$1" = "test" ] && mode=test
# Aynı anda iki oyun derlemesi veya iki test çalıştırması aynı klasörü bozmasın: sırayla çalışırlar.
if [ -z "$BUILD_SH_LOCKED" ]; then
    mkdir -p .build
    BUILD_SH_LOCKED=1 exec lockf -t 7200 ".build/$mode.lock" sh "$script" "$@"
fi
# Command Line Tools 6.1 derleyicisi, varsayılan 26.x SDK ile uyumsuz.
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX15.5.sdk
[ -d "$sdk" ] && export SDKROOT="${SDKROOT:-$sdk}"
if [ $mode = test ]; then out=.build/test; else out=.build/direct; fi
bundle="$out/OttomanMap_OttomanMap.bundle"
# Paket her seferinde sıfırdan: projeden çıkarılmış bir dosya eski kopyasıyla testi yanıltmasın.
rm -rf "$bundle"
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
cores=$(sysctl -n hw.ncpu 2>/dev/null || echo 8)
# -num-threads: tek modül (wmo) derlemesinde kod üretimini çekirdeklere dağıtır.
common="-swift-version 5 -module-cache-path $out/modules -j $cores -num-threads $cores"
compiler=$(swiftc --version 2>&1)
# Özet: derleyici, SDK, bayraklar, bu betik ve her girdinin adı ile içeriği.
digest() {
    { echo "$compiler $SDKROOT $common"; cat "$script"; for file in "$@"; do echo "== $file"; cat "$file"; done; } | shasum | cut -d' ' -f1
}
# Girdiler değişmediyse ve çıktı duruyorsa derlemeyi atla.
fresh() { # fresh <çıktı> <özet dosyası> <girdiler...>
    target=$1; stamp=$2; shift 2
    [ -f "$target" ] && [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$(digest "$@")" ]
}
remember() { stamp=$1; shift; digest "$@" > "$stamp"; }
if [ $mode = app ]; then
    if ! fresh "$out/OttomanMap" "$out/app.hash" Sources/*.swift; then
        rm -f "$out/app.hash"
        swiftc $common -O -wmo -module-name OttomanMap Sources/*.swift "$out/resource_bundle_accessor.swift" -o "$out/OttomanMap"
        remember "$out/app.hash" Sources/*.swift
    fi
    echo "Hazır: $out/OttomanMap"
    exit 0
fi
shift
dev="$(xcode-select -p)/Library/Developer"
# Testler için uygulamayı başlatan üst düzey satırlar çıkarılır.
sed '/^let app = NSApplication/,$d' Sources/main.swift > "$out/AppDelegate.swift"
sources="$(ls Sources/*.swift | grep -v '/main.swift') $out/AppDelegate.swift"
if ! fresh "$out/libOttomanMap.a" "$out/lib.hash" $sources; then
    # Yarıda kalan derleme eski özetle eşleşmesin diye özetler önce silinir.
    rm -f "$out/lib.hash" "$out/tests.hash"
    swiftc $common -O -D DEBUG -enable-testing -wmo -module-name OttomanMap \
        -emit-library -static -emit-module -emit-module-path "$out/OttomanMap.swiftmodule" \
        $sources "$out/resource_bundle_accessor.swift" \
        -o "$out/libOttomanMap.a"
    remember "$out/lib.hash" $sources
fi
cat > "$out/runner.swift" <<'SWIFT'
import Testing

@main struct Runner {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
SWIFT
if ! fresh "$out/Tests" "$out/tests.hash" Tests/*.swift "$out/lib.hash"; then
    rm -f "$out/tests.hash"
    swiftc $common -O -D DEBUG -parse-as-library -wmo -module-name CampaignTests -Xfrontend -disable-cross-import-overlays Tests/*.swift "$out/runner.swift" \
        -I "$out" -L "$out" -lOttomanMap -F "$dev/Frameworks" \
        -plugin-path "$(xcode-select -p)/usr/lib/swift/host/plugins" \
        -Xlinker -rpath -Xlinker "$dev/Frameworks" -Xlinker -rpath -Xlinker "$dev/usr/lib" \
        -o "$out/Tests"
    remember "$out/tests.hash" Tests/*.swift "$out/lib.hash"
fi
if [ $# -eq 0 ]; then
    exec python3 -I tools/parallel_tests.py "$out/Tests" "${TEST_JOBS:-4}"
fi
exec "$out/Tests" "$@"
