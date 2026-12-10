# OttomanMap grafik başlangıç ölçümü

29 Kasım 2026. Apple M1, MacBookPro17,1, 8 GB bellek, arm64, macOS 26.7.1 (25G241), Apple Swift 6.3.3 ve SwiftPM Debug yapılandırması. Üretim penceresinin hedefi 60 Hz. Ölçüm süreci Aqua oturumu içinde sıfır erişilebilir ekran bildirdi. Canlı kare süresi, FPS ve GPU takılmaları açık bırakıldı.

## Harita ve arayüzün çizim akışı

| Öğe | Çizildiği işlev ve kaynak |
|---|---|
| Deniz | `MapScene.prepareMap()`, `MapArtwork.oceanNode(size:)` ile deniz sprite’ını ekler. Dokuyu `MapArtwork.makeTexture` üretir. |
| Kara, dolgu ve sahipsiz alan | `MapScene.prepareMap()` Günümüz için `map_data.json` okur. `loadHistoricalGeography()` 1877 bölgelerini ve sahipsiz araziyi `historical_shapes_1877.json` dosyasından alır. `renderPlan(at:)` sınır ve dolgu yollarını hazırlar. `MapArtwork.countryColor` ve `updateOwnerPalette` renkleri belirler. Segmentlerin `SKShapeNode` nesneleri hit testi ve etiket yerleşiminde kullanılır. Piksel dolguyu `MapRasterSurface.render` çizer. |
| Kıyı ve siyasi sınır | `MapScene.politicalMap(at:)` sahiplik ve ayrıntı düzeyini `MapBorderGeometry.politicalMap` işlevine verir. Aynı sahibin bölgeleri birleştirilir. `makeTiles` tekrarlanan kenarları ayıklar. 1877 kıyısı ayrı çizgi kümesidir. `excludingOverlaps` birincil çizgiyle çakışan parçaları ayırır. `MapRasterSurface.render` katı kara dolgusunu ve çizgileri tek Core Graphics parçasına yazar. `sprite` iki piksellik kenar payını kesip parçayı bir `SKSpriteNode` olarak sunar. |
| İdari ve şehir detayı | `MapScene.updateMapDetail()` kameranın gösterdiği kilometreyi `MapProjection.detailOpacity(for:)` işlevine verir. `updateAdministrativeLayer` çizgileri vektör düğümleri olarak bağlar. `loadHistoricalGeography()`, `configureMapLabels()` ve `MapLabels.addCities/addCity` dönem şehirlerini ve Günümüz başkentlerini hazırlar. `addCity` bir nokta ile bir `SKLabelNode` ekler. |
| Ülke etiketi | `MapScene.configureMapLabels()` kaynak etiketleri, `updatePoliticalLabels` ise sahiplik birleşimlerinden doğan etiketleri hazırlar. `MapLabels.addCountry` ve `MapArtwork.text` tipografiyi üretir. `MapLabels.update` eşik, görüş alanı, poligon içine sığma ve kaplanan alanla yerleşimi seçer. `avoidMarkerFrames` rozetlerle kesişen etiketleri gizler. |
| Ordu rozeti | `MapScene.updateMilitary()`, `MilitaryMarkers.rebuild` ile oyuncunun birliklerinden ve oyuncunun taraf olduğu çatışmalardan rozetler oluşturur. `addBadge` plaka, metin ve bayrak sprite’ını yerleştirir. `MapScene.update`, `interpolate` ile yürüyüşü ilerletir. `layout` görünürlük ve çakışma kararını verir. |
| HUD ve ferman | `MapView.addStrategyHUD` (`main.swift`) SwiftUI bileşenlerini `NSHostingView` ile SpriteKit görünümünün üstüne yerleştirir. `StrategyBar.body/content` yatay `ViewThatFits` ile gösterim boyutunu seçer. `letterButton` ferman popover’ını açar. `FirmanReveal.body` mühür ve açılma hareketini, `firmanPaper()` kâğıt dokusunu, `NoticeFirman.body` ise haber metnini çizer. |

SwiftPM, atlası, dört Günümüz ayrıntı dosyasını, ferman kâğıdını ve diğer oyun kaynaklarını `Package.swift` üzerinden kopyalar. Günümüz `MapScene.loadDetailPaths()` işlevi ayrı bir kuyrukta dosyaları hazırlar. Kamera veya ayrıntı düzeyi değişince `updateMapDetail()` parça ve etiket yerleşimini yeniler. Sahiplik değişince `updateMilitary()` siyasi geometriyi ve raster planlarını geçersiz kılar. `MapRasterSurface.layout` anahtarı ayrıntı düzeyi, örnekleme dilimi ve parça koordinatıyla kurar. `schedule/publish` raster işlerini kuyruklar ve hazır parçaları bağlar.

## Kameralar ve hareketler

Harita içeriği 1100 × 680 pt, seçim yok, etiketler açık, askerî panel kapalı ve başlangıç günü 0. Sahiplik oyun başındaki dağılımdır. Ölçümde 1877’nin paketli idari sınırları kullanıldı. Günümüz için paketli kıyı, ülke ve şehir verileri kullanıldı ve isteğe bağlı ağdan gelen idari katman devreye alınmadı.

| Sahne | Senaryo | Merkez boylam ve enlem | Oyuncu ve yürüyüş |
|---|---|---|---|
| Rumeli–Ege–Anadolu | 1877 | 26,5° D · 40,0° K | Osmanlı · Rumeli → Anadolu |
| Mısır–Sina | 1877 | 33,0° D · 29,5° K | Osmanlı · Mısır → Suriye ve Levant |
| Benelüks–Ren | Günümüz 2026 | 6,0° D · 49,3° K | Fransa · Fransa → Almanya |

Her sahne için hedef mesafeler 500,5 · 202 · 198 · 115 km. İlk hedef çubukta 500 km gösterimini sınırın yuvarlama payıyla sabitler. 202 ve 198 gerçek detay eşiğinin iki yanıdır. Çubuğun etiketi ayrı yuvarlandığı için `poses.csv` hem hedefi hem gösterilen değeri kaydeder. Kamera dünya noktası `(boylam × 4, enlem × 4)`. Kamera ölçeği `hedef km / (MapProjection.kilometersPerUnit(at: merkez) × 116)`. Kayıt yakınlaştırması, sığdırma ölçeğinin bu ölçeğe oranıdır. CSV’de uygulamanın tuttuğu kamera ölçeği, yakınlaştırma, LOD, idari katman alfası, etiket/rozet sayısı ve raster parça durumu yer alır.

| Hareket | Aynı girdiyi üretme |
|---|---|
| Sabit | Merkez sabit, hedef 198 km, simülasyon duraklatılmış. |
| Sürekli pan | 198 km. Dünya noktasına `(24 sin(φ), 14 sin(2φ))` ekle. Her örnekte yeni merkezden kamera ölçeğini hesapla. |
| Sürekli zoom | Merkez sabit, hedef `320 + 205 sin(φ)` km. |
| Hareketli ordu | 198 km ve sabit merkez. Oyuncunun ilk ordusunu tablodaki çıkış bölgesine al. Son alayı ayrı bir birlik yap ve iki birliğe aynı varış emrini ver. Günümüz örneğinde yol emri için önce Fransa–Almanya savaşı ilan edilir. Dört saniyelik günün ilk %87’si örneklenir ve gün kapanmaz. |

Pan ve zoom için `φ = 2π × adım / 120`. Her koşu adım 0’da başlar. İlk 30 adım ısınma, sonraki 180 adım ölçümdür. Model zamanı `adım / 60` saniyedir. Harita başına sıra dört sabit görüntü, iki HUD görüntüsü, sabit ölçüm, pan, zoom ve yürüyüştür. Bir iş yükünden çıkan raster önbelleği aynı sahnenin sonraki iş yükünde kalır.

## Ölçüm ve tekrar

Zamanlayıcı `DispatchTime.uptimeNanoseconds` ile ana iş parçacığında kamera girdisi ve `MapScene.update` çevresindeki geçen süreyi aldı. Ortanca ve p95 sıralanmış örneklerde en yakın sıra yöntemiyle hesaplandı. 16,667 ms üstü sütunu 60 Hz CPU bütçesini aşan örnek sayısıdır. Parça bağlama ve işçi kuyruğundaki raster üretimi ana süre örneğinin dışında kaldı. Sayaçlar ölçüm sırasında çağrılan raster yerleşimlerini, kuyruğa giren işi, bağlanan parçaları ve sıfırlamayı ayrı verir. Görünür düğüm sayısı sahne ağacındaki bağlı, gizlenmemiş düğümleri sayar. GPU çizim çağrısı ve gerçek ekrana sunum süresi ayrı ölçümlerdir.

PNG’lerde üretimle aynı Core Graphics raster işlevi, gerçek kamera ve gerçek yerleşim düğümleri kullanıldı. Birleştirme ekran dışında yapıldı. Harita PNG’leri düz deniz rengi, Core Text ile yazılmış etiketler ve bayrak resmi katmanı olmadan rozet plakaları içerir. Üst bar ve ferman PNG’leri SwiftUI `ImageRenderer` çıktılarıdır. Canlı karşılaştırmada pencere, ekrana sunum ve gerçek bayrak sprite’ı ayrıca yakalanmalıdır.

Aracı Debug testinde bir çıktı yolu vererek çalıştır.

```sh
OTTOMAN_GRAPHICS_BASELINE="$PWD/GraphicsBaseline/recheck" \
  swift test -c debug --filter GraphicsBaselineTests
```

Apple Command Line Tools ile XCTest bulunmadığında çerçeve ve çalışma zamanı yollarını açık ver. Bu makinede yazılabilir önbellekler kullanıldı.

```sh
export OTTOMAN_GRAPHICS_BASELINE="$PWD/GraphicsBaseline/recheck"
export CLANG_MODULE_CACHE_PATH=/private/tmp/ottomanmap-clang-cache
dev="$(xcode-select -p)/Library/Developer"
swift test --disable-sandbox --disable-xctest \
  -Xswiftc -module-cache-path -Xswiftc /private/tmp/ottomanmap-swift-cache \
  -Xswiftc -F -Xswiftc "$dev/Frameworks" \
  -Xlinker -rpath -Xlinker "$dev/Frameworks" \
  -Xlinker -rpath -Xlinker "$dev/usr/lib" \
  --filter GraphicsBaselineTests
```

Aynı makinede canlı karşılaştırma yaparken 1100 × 680 pt içerik alanı ve mevcut 60 Hz sınırını kullan. Kamera ve hareket girdilerini tablodaki sırayla sür ve Instruments’ta ekrana sunulan kare aralıklarını, CPU güncellemesini ve raster işini ayrı kaydet. Görselleri ölçüm başlamadan aynı dört kamera konumunda al. Canlı ölçümü yeni bir dosyaya yaz ve ekran dışı CPU serisini ayrı tut.

Debug ve Release derlemeleri başarılı. `swift run OttomanMap` başlatma denemesinde uygulama süreci çalıştı ve macOS arayüz servisi bağlantı uyarısı verdi. Bu oturumda canlı pencere görüntüsü alınamadı. Yalıtılmış `SKView.texture(from:crop:)` denemesi SpriteKit shader yükleme sırasında sonlandı. Saklanan PNG’ler yukarıda belirtilen Core Graphics ve SwiftUI yollarından geliyor. [Girdi sağlama toplamları](source-inputs.sha256)

## Ekran dışı CPU sonuçları

Her satır 180 örnek içerir. Toplam 2.160 ham CPU örneği ve 22 PNG saklandı. Süreler milisaniyedir. [Özet](offscreen/cpu-summary.csv) · [Ham örnekler](offscreen/cpu-samples.csv) · [Kamera ve düğüm sayıları](offscreen/poses.csv)

| Sahne | İş yükü | Ortanca | P95 | En uzun | 16,667 ms üstü | Raster yerleşimi | Kuyruğa giren parça |
|---|---|---:|---:|---:|---:|---:|---:|
| Rumeli–Ege–Anadolu | Sabit | 0,021 | 0,035 | 0,052 | 0 | 0 | 0 |
| Rumeli–Ege–Anadolu | Pan | 2,752 | 3,435 | 3,947 | 0 | 180 | 4 |
| Rumeli–Ege–Anadolu | Zoom | 1,484 | 2,507 | 44,466 | 2 | 180 | 219 |
| Rumeli–Ege–Anadolu | Yürüyüş | 0,087 | 0,153 | 0,286 | 0 | 0 | 0 |
| Mısır–Sina | Sabit | 0,020 | 0,039 | 0,117 | 0 | 0 | 0 |
| Mısır–Sina | Pan | 1,676 | 2,680 | 3,071 | 0 | 180 | 5 |
| Mısır–Sina | Zoom | 1,391 | 2,754 | 59,371 | 2 | 180 | 176 |
| Mısır–Sina | Yürüyüş | 0,072 | 0,115 | 0,409 | 0 | 0 | 0 |
| Benelüks–Ren | Sabit | 0,023 | 0,040 | 0,054 | 0 | 0 | 0 |
| Benelüks–Ren | Pan | 4,487 | 5,284 | 6,083 | 0 | 180 | 12 |
| Benelüks–Ren | Zoom | 3,405 | 5,842 | 33,750 | 1 | 180 | 236 |
| Benelüks–Ren | Yürüyüş | 0,079 | 0,133 | 0,169 | 0 | 0 | 0 |

198 km konumunda Rumeli, Mısır ve Benelüks sırasıyla 131, 56 ve 83 bağlı görünür düğüm bildirdi. 202 km’de aynı değerler 38, 41 ve 49 oldu. 198 km’de ayrıntı alfası yaklaşık 0,00278 olduğundan yerleşime giren şehir etiketlerinin bir bölümü PNG’de çok soluk görünür. [Düğüm ve alfa kayıtları](offscreen/poses.csv)

## Üç öncelikli bulgu

| Gözlem | Etki | Yeniden karşılaştırma |
|---|---|---|
| 1877 zoom koşularında 42. ve 162. ölçüm örnekleri 208,35 km’den 199,50 km’ye geçti. Bu dört CPU örneği 38,73–59,37 ms sürdü. | Eşik altına girişte CPU bütçesi aşımı p95 tarafından gizleniyor. Aynı örnekte ayrıntı yerleşimi devreye girdi. Maliyetin alt işlevlere dağılımı ölçülmedi. | Aynı örnekler için `updateAdministrativeLayer`, poligon işlemleri ve etiket yerleşimini ayrı sürele. Canlı kare aralıklarını bu örneklerle eşleştir. |
| Rumeli pan koşusunda 289 etiket görünürlük geçişi kaydedildi. Örneğin Edirne 14. örnekte yerleşti, 15’te gizlendi, 16’da yerleşti ve 17’de yine gizlendi. | Kamera hareketinde yerleşim kısa aralıklarla değişiyor. Gözle algılanan titremenin derecesi etiket alfasına ve canlı çizime bağlı. | Aynı pan ve ölçekte örnek bazında gösterilen ve gizlenen adları karşılaştır. Canlı kayıtta Edirne çevresinin ardışık dört karesini kontrol et. |
| Her yürüyüş koşusunda iki rozet adayı oluştu ve ölçüm boyunca en çok bir rozet görünür kaldı. Rumeli ve Mısır’da iki birliğin ilk etap süreleri de eşitti. | Üst üste yürüyen ikinci birlik aynı görünümde ayrı bir rozetle izlenemiyor. | Aynı çıkış, varış, ölçek ve yürüyüş evresinde aday ve görünür rozet sayılarını karşılaştır. Birliklerden birini seçerek önceliğin görünürlüğe etkisini canlı olarak kontrol et. |

Benelüks zoom koşusundaki tek bütçe aşımı 116. örnekte, 518,01 km’den 520,52 km’ye geçerken oldu. O örnekte etiket görünürlüğü değişmedi. [Ham CPU örnekleri](offscreen/cpu-samples.csv) · [Etiket geçişleri](offscreen/label-changes.tsv) · [Yürüyüş kaydı](offscreen/marching.csv)

## Kıyı, etiket ve HUD görüntüleri

- Ege adalarının ve Nil Deltası’nın kıyısında ince koyu kontur görülüyor. Her üç yakın PNG’de ayrıca karada düz yatay ve dikey çizgiler var. Örneğin Benelüks yakın görüntüsünde dikey çizgiler yaklaşık x=110, 403, 696 ve 989 piksellerinde, raster parçalarının izdüşümüne denk geliyor. Bu çizgilerin canlı SpriteKit görüntüsünde de bulunup bulunmadığı açık. Aynı ekran pikselinde PNG ve yerel pencere görüntüsü karşılaştırılmalı. [Ege yakını](offscreen/1877-rumeli-ege-anadolu-115km-offscreen.png) · [Mısır yakını](offscreen/1877-misir-sina-115km-offscreen.png) · [Benelüks yakını](offscreen/2026-benelux-rhein-115km-offscreen.png)
- İncelenen sabit görüntülerde etiket harflerinde kesilme görülmedi. En hızlı değişimler adların tümünün yerleşime girip çıkması şeklinde kaydedildi. [Etiket geçişleri](offscreen/label-changes.tsv)
- 480 pt ve 1100 pt pencerelere karşılık gelen 456 pt ve 1076 pt genişliğindeki üst bar örneklerinde sayılar, tarih ve hız düğmesi sığdı. Ekran dışı SwiftUI çiziminde yerel menü sarı yer tutucuyla görünüyor. Bu alanda canlı taşma kontrolü açık. [Dar 1877 HUD](offscreen/1877-rumeli-ege-anadolu-hud-456-offscreen.png) · [Dar Günümüz HUD](offscreen/2026-benelux-rhein-hud-456-offscreen.png) · [Ferman örneği](offscreen/firman-fixture-offscreen.png)
