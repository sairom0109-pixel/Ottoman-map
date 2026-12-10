# OttomanMap siyasi atlas karşılaştırması

Atlas koyu lacivert deniz, sahiplikten türetilen mat kara renkleri ve Georgia serif yazıyla çiziliyor. Kalın ülke adları, ince bölge adları, noktalı şehir adları ve italik su adları farklı düzeylerde okunuyor. İki boğaz ve Marmara yakın görünümde her iki dönemde adlandırılıyor. Seçim kartı ile üzerine gelme kartındaki yer adları aynı serif ailesini kullanıyor.

Yerleşim aynı öncelikteki geçerli konumları küçük panlarda koruyor. Yeni adlar görüş alanının kenarından biraz içeride yerleşmeye başlıyor. Yakınlaştırma şehir ve iç çizgi katmanlarını mevcut 200 km geçişiyle açıyor. Kara dolgusunun rengi sahiplik değiştiğinde güncelleniyor. Deniz ton geçişi, başlangıçta üretilen tek bir dünya dokusunda tutuluyor. Kara renkleri opak ve düz.

## Görsel çiftler

Her çiftte pencere 1100 × 680 pt ve başlangıçta seçim yok. Koordinatlar boylam ve enlem sırasındadır. 500 km örneklerinin kamera hedefi 500,5 km. 198 ve 202 km, ayrıntı eşiğinin iki yanıdır. [Kamera, ölçek ve hareket tarifi](REPORT.md#kameralar-ve-hareketler) · [Yeni konum kayıtları](atlas-after/offscreen/poses.csv)

| Sahne | Merkez ve ölçek | Önce | Sonra |
|---|---|---|---|
| 1877 Rumeli–Ege | 26,5° D · 40° K, 500 km | [500 km](offscreen/1877-rumeli-ege-anadolu-500km-offscreen.png) | [500 km](atlas-after/offscreen/1877-rumeli-ege-anadolu-500km-offscreen.png) |
| 1877 Rumeli–Ege | Aynı merkez, 202 / 198 / 115 km | [202](offscreen/1877-rumeli-ege-anadolu-202km-offscreen.png) · [198](offscreen/1877-rumeli-ege-anadolu-198km-offscreen.png) · [115](offscreen/1877-rumeli-ege-anadolu-115km-offscreen.png) | [202](atlas-after/offscreen/1877-rumeli-ege-anadolu-202km-offscreen.png) · [198](atlas-after/offscreen/1877-rumeli-ege-anadolu-198km-offscreen.png) · [115](atlas-after/offscreen/1877-rumeli-ege-anadolu-115km-offscreen.png) |
| İstanbul ve Çanakkale | 28° D · 40,7° K, 95 km | [1877](atlas-before/historical-bogazlar-95km-offscreen.png) · [Günümüz](atlas-before/modern-bogazlar-95km-offscreen.png) | [1877](atlas-after/details/historical-bogazlar-95km-offscreen.png) · [Günümüz](atlas-after/details/modern-bogazlar-95km-offscreen.png) |
| Anadolu–İran | 44,5° D · 38,3° K, 115 km | [1877](atlas-before/historical-anadolu-iran-115km-offscreen.png) · [Günümüz](atlas-before/modern-anadolu-iran-115km-offscreen.png) | [1877](atlas-after/details/historical-anadolu-iran-115km-offscreen.png) · [Günümüz](atlas-after/details/modern-anadolu-iran-115km-offscreen.png) |
| Mısır–Sina | 33° D · 29,5° K, 115 km | [1877](atlas-before/historical-sina-115km-offscreen.png) · [Günümüz](atlas-before/modern-sina-115km-offscreen.png) | [1877](atlas-after/details/historical-sina-115km-offscreen.png) · [Günümüz](atlas-after/details/modern-sina-115km-offscreen.png) |
| Günümüz Benelüks–Ren | 6° D · 49,3° K, 500 / 115 km | [500](offscreen/2026-benelux-rhein-500km-offscreen.png) · [115](offscreen/2026-benelux-rhein-115km-offscreen.png) | [500](atlas-after/offscreen/2026-benelux-rhein-500km-offscreen.png) · [115](atlas-after/offscreen/2026-benelux-rhein-115km-offscreen.png) |

Ekran dışı harita görselleri Core Graphics parçaları, Core Text etiketleri, düz deniz temel rengi ve rozet plakası içeriyor. Yerel SpriteKit deniz geçişi, bayrak sprite’ları ve ekrana sunulan kareler bu PNG’lerde ölçülemiyor. Başlangıçta görülen ince parça çizgileri bu birleştirmede de gözleniyor. Canlı penceredeki durum açık.

İki 95 km boğaz görüntüsünde İstanbul ve Çanakkale adları okunuyor. 1877 örneğinde ordu rozeti Dersaadet şehir adının konumuna denk geliyor. Anadolu–İran örneğinde Van ve Tebriz iki tarafın farklı dolgu renkleri üzerinde okunuyor. Mısır–Sina yakınında Kahire, Süveyş ve İskenderiye farklı önceliklerle yerleşiyor. Ege adalarının ve Nil Deltası’nın kıyı biçimleri görsel çiftlerde eşleşiyor.

## Geometri ve giriş

- 1877 ve Günümüz’de 500,5, 198 ve 115 km hedeflerinde dolgu, kıyı ve siyasi çizgi yollarına ait 18 CSV satırının tamamı aynı. Özetler CGPath elemanlarının tiplerini ve koordinatlarını içeriyor. [Önce](atlas-before/geometry.csv) · [Sonra](atlas-after/details/geometry.csv)
- Midilli, Sakız, Ege suyu, boğaz çevreleri, Van, Hoy, Kahire, Süveyş ve sahipsiz arazi dahil 15 koordinat iki dönem ve üç ölçekte yeniden seçildi. 90 karşılaştırmada bölge ve sahip değerleri eşleşti. Her dönemde örneklenen rengin RGB değeri sahip başına üç ölçekte aynı kaldı. [Önce](atlas-before/probes.csv) · [Sonra](atlas-after/details/probes.csv)
- Sınır birleşmesi, sahipsiz arazi, harita odağı ve yabancı ordu gizliliği mevcut ekran dışı testlerden geçiyor. Yeni test küçük panlarda görünür kalan etiketi ve 200 km kapısını denetliyor. Georgia’nın kullanılan üç kesiti `ÇĞİÖŞÜçğıöşü` gliflerinin tümünü içeriyor.
- 12 kamera kaydında merkez, ölçek, LOD ve iç çizgi alfası eşleşti. Alfa 500,5 ve 202 km’de sıfır, 198 km’de 0,002782 ve 115 km’de tam görünür. 456 pt genişlikte iki dönemin HUD PNG’leri ve ferman PNG’si başlangıçla bayt düzeyinde aynı. [Önce](offscreen/poses.csv) · [Sonra](atlas-after/offscreen/poses.csv)

## Ölçümü yineleme

Kamera girdileri ve örnek sırası başlangıç raporuyla aynı. Karşılaştırma aynı M1 makinede SwiftPM Debug ile çalışıyor. Her sahne ve iş yükü için ilk 30 adım ısınma, sonraki 180 adım ölçüm. CPU süresi ana iş parçacığında kamera girdisi ve `MapScene.update` çevresinden alınıyor. Gerçek kare sunumu, GPU ve ayrı kuyruktaki raster çizimi ölçümün dışında. [Başlangıç yöntemi](REPORT.md#ölçüm-ve-tekrar)

```sh
OTTOMAN_ATLAS_DETAILS="$PWD/GraphicsBaseline/recheck/details" \
  swift test -c debug --filter atlasDetails
OTTOMAN_GRAPHICS_BASELINE="$PWD/GraphicsBaseline/recheck/offscreen" \
  swift test -c debug --filter graphicsBaseline
```

Makinede yalnızca Command Line Tools kuruluysa başlangıç raporundaki önbellek ve Swift Testing çerçeve yollarını aynı komutlara ekle. Ayrı işlemlerle çalıştırmak çizim örneklerinin başka testlerle kaynak paylaşmasını önlüyor.

## Ekran dışı CPU sonuçları

Süreler milisaniye ve her hücrede ortanca / p95 sırasındadır. Her koşu 2.160 CPU örneği içeriyor. [Başlangıç](offscreen/cpu-summary.csv) · [Sonra 1](atlas-after/offscreen/cpu-summary.csv) · [Sonra 2](atlas-after/offscreen/cpu-summary-repeat.csv)

| Sahne | Hareket | Önce | Sonra 1 | Sonra 2 |
|---|---|---:|---:|---:|
| Rumeli–Ege–Anadolu | Sabit | 0,021 / 0,035 | 0,015 / 0,026 | 0,018 / 0,032 |
| Rumeli–Ege–Anadolu | Pan | 2,752 / 3,435 | 1,488 / 2,863 | 2,615 / 3,246 |
| Rumeli–Ege–Anadolu | Zoom | 1,484 / 2,507 | 0,992 / 2,738 | 1,445 / 2,728 |
| Rumeli–Ege–Anadolu | Yürüyüş | 0,087 / 0,153 | 0,072 / 0,105 | 0,086 / 0,129 |
| Mısır–Sina | Sabit | 0,020 / 0,039 | 0,019 / 0,032 | 0,020 / 0,038 |
| Mısır–Sina | Pan | 1,676 / 2,680 | 1,299 / 1,864 | 1,456 / 1,929 |
| Mısır–Sina | Zoom | 1,391 / 2,754 | 0,867 / 2,421 | 1,141 / 2,482 |
| Mısır–Sina | Yürüyüş | 0,072 / 0,115 | 0,060 / 0,095 | 0,069 / 0,107 |
| Benelüks–Ren | Sabit | 0,023 / 0,040 | 0,017 / 0,034 | 0,021 / 0,035 |
| Benelüks–Ren | Pan | 4,487 / 5,284 | 4,019 / 7,835 | 4,354 / 5,112 |
| Benelüks–Ren | Zoom | 3,405 / 5,842 | 3,196 / 5,976 | 3,638 / 6,391 |
| Benelüks–Ren | Yürüyüş | 0,079 / 0,133 | 0,078 / 0,123 | 0,072 / 0,110 |

- 1877’de 200 km altına geçişin 42. ve 162. zoom örnekleri başlangıçta 38,73–59,37 ms, iki yeni koşuda 0,64–1,32 ms sürdü. Bu örnekler aynı kamerayla yeniden alındı. Rumeli zoom p95’i 2,51 ms’den 2,73–2,74 ms’ye çıktı. [Önce ham CPU](offscreen/cpu-samples.csv) · [Sonra 1 ham CPU](atlas-after/offscreen/cpu-samples.csv) · [Sonra 2 ham CPU](atlas-after/offscreen/cpu-samples-repeat.csv)
- Pan sırasında etiketin görünmesi veya gizlenmesi Rumeli’de 289’dan 268’e, Mısır’da 122’den 104’e ve Benelüks’te 181’den 164’e indi. İki yeni koşuda toplamlar aynı. Önceki Rumeli panının 14–17. örneklerindeki dört Edirne geçişi yeni kayıtta görülmedi. [Önce etiket geçişleri](offscreen/label-changes.tsv) · [Sonra etiket geçişleri](atlas-after/offscreen/label-changes.tsv)
- Benelüks pan p95’i başlangıçta 5,28 ms, yeni koşularda 7,84 ve 5,11 ms. İlk p95 artışı ikinci çalışmada tekrarlanmadı. İki yeni Benelüks koşusunda da pan ve zoom birer kez 16,667 ms CPU bütçesini aştı. Başlangıçta yalnız zoom bir kez aştı. Aşımlar farklı örneklerde görüldü. [Ham CPU 1](atlas-after/offscreen/cpu-samples.csv) · [Ham CPU 2](atlas-after/offscreen/cpu-samples-repeat.csv)

`swift build` tamamlandı. Normal Swift Testing koşusu 21 test bildirdi. İsteğe bağlı görsel karşılaştırma ve zamanlama testleri ayrıca çıktı yolları verilerek çalıştırıldı. Bu oturumda AppKit erişilebilir ekran bildirmedi. Canlı SpriteKit penceresinde kamera etkileşimi, deniz ton geçişi, rozet bayrakları, HUD ve gerçek FPS doğrulaması açık.

## 1877 şehir çizgileri

Şehir katmanı 200 km ve üzerinde kapanır. 200–110 km arasında yumuşak bir eğriyle belirginleşir ve 110 km altında aynı görünürlüğü korur. Şehir ve başkent etiketleri 170–100 km aralığında açılır. Etiket yerleşimi mevcut ülke önceliklerini, kenar payını ve küçük panlarda önceki geçerli konumu koruyan atlas kuralını kullanır.

Ortak şehir çizgisi 0,58 pt, 1877 vilayet çizgisi 0,68 pt. Kıyının nominal çizgisi 0,82 pt ve siyasi sınır 0,87 pt. Şehir ve vilayet kalınlığı kameranın ölçeğiyle telafi edilir. Şehir tonu, açık dolguda atlas mürekkebinden ve koyu dolguda mevcut iç çizginin sıcak renginden alınır. Karışım opak kara dolgusuna karşı sRGB uzayında yapılır. Aynı rengin birleşim noktasında yeniden çizilmesi saydam bir kat daha eklemez.

Çizgiler yayımlanan şehir poligonlarının kara içindeki ortak bölümlerinden gelir. Boyları farklı biçimde parçalanmış eş doğrultulu çizgiler birleştirilir. Çakışan eski idari, vilayet ve dış sınır parçaları daha yüksek öncelikteki katmana bırakılır. Görüş alanı çizgileri yalnızca gizler veya gösterir. Kıyıda, denizde ve döşeme kenarlarında kapatma kenarı eklenmez. Seçim şekli ile isabet testi aynı paketli şehir halkalarını kullanır.

Sınır yolları atlas açılırken hazırlanır. Yakınlaştırma sırasında mevcut yolların görünürlüğü, tonu ve ekran kalınlığı güncellenir. Ülke sahipliği değiştiğinde vilayet sınır önceliği ve kara rengi ilgili harita güncellemesinde yenilenir.

1100 × 680 pt sahnede her satırın kamera merkezi sabit. Ölçekler 116 pt ölçek referansının temsil ettiği kara mesafesidir.

| Sahne | Merkez | Uzak | Geçiş | Yakın | Yakın 2× |
|---|---|---|---|---|---|
| Rumeli–Ege | 26,5° D · 40° K | [420 km](CityBoundaries/rumeli-ege-420km.png) | [155 km](CityBoundaries/rumeli-ege-155km.png) | [100 km](CityBoundaries/rumeli-ege-100km.png) | [100 km](CityBoundaries/rumeli-ege-100km-2x.png) |
| İstanbul–Çanakkale | 28° D · 40,7° K | [420 km](CityBoundaries/istanbul-canakkale-420km.png) | [155 km](CityBoundaries/istanbul-canakkale-155km.png) | [100 km](CityBoundaries/istanbul-canakkale-100km.png) | [100 km](CityBoundaries/istanbul-canakkale-100km-2x.png) |
| Anadolu–İran | 44,5° D · 38,3° K | [420 km](CityBoundaries/anadolu-iran-420km.png) | [155 km](CityBoundaries/anadolu-iran-155km.png) | [100 km](CityBoundaries/anadolu-iran-100km.png) | [100 km](CityBoundaries/anadolu-iran-100km-2x.png) |
| Sırbistan | 20,8° D · 44,1° K | [420 km](CityBoundaries/sirbistan-420km.png) | [155 km](CityBoundaries/sirbistan-155km.png) | [100 km](CityBoundaries/sirbistan-100km.png) | [100 km](CityBoundaries/sirbistan-100km-2x.png) |
| ABD · Denver | 104,99° B · 39,74° K | [420 km](CityBoundaries/abd-denver-420km.png) | [155 km](CityBoundaries/abd-denver-155km.png) | [100 km](CityBoundaries/abd-denver-100km.png) | [100 km](CityBoundaries/abd-denver-100km-2x.png) |

Rumeli yakın görüntüsünde 0,50, 0,58 ve 0,75 pt denendi. 0,50 pt çizgi bazı düşük kontrastlı kara parçalarında fazla soluk kaldı. 0,75 pt çizgi vilayet çizgisine fazla yaklaştı. 0,58 pt seçildi. Görüntü tabanı atlasın raster çizicisiyle tek seferde işlendi. Böylece ekran dışı görüntü birleştiricisinin döşeme izleri coğrafya çizgisi gibi görünmüyor. Eski şematik geometride birbirine değmeyen çizgi uçları bazı yakın görüntülerde görülebiliyor. [0,50 pt](CityBoundaries/rumeli-kalinlik-50-2x.png) · [0,58 pt](CityBoundaries/rumeli-kalinlik-58-2x.png) · [0,75 pt](CityBoundaries/rumeli-kalinlik-75-2x.png)

Her sahnede 200 km eşiği çevresindeki üç ileri–geri döngünün toplam 30 CPU örneği kaydedildi. İlk sütun ilk 199,9 km güncellemesidir. Sürelere kamera girdisi ve ana iş parçacığındaki sahne güncellemesi dahildir. Ayrı raster kuyruğu ve GPU kare sunumu dahil değildir.

| Sahne | İlk 199,9 km geçişi, ms | En uzun örnek, ms |
|---|---:|---:|
| Rumeli–Ege | 2,21 | 2,58 |
| İstanbul–Çanakkale | 2,06 | 45,39 |
| Anadolu–İran | 1,71 | 1,71 |
| Sırbistan | 1,58 | 1,75 |
| ABD · Denver | 0,87 | 1,00 |

[Kamera kayıtları](CityBoundaries/kameralar.csv) · [150 ham eşik örneği](CityBoundaries/esik-cpu.csv)

İlgili Swift Testing koşusu geçti. Görsel ve eşik koşusu ayrı çalıştırıldı. Kurulu SwiftPM, llbuild sembolü eksik olduğu için başlatılamadı. Uygulama swiftc ile derlendi. Canlı pencere denemesi AppKit servis bağlantısında durdu.

İlk koşudaki 45,39 ms örneği İstanbul–Çanakkale'de ilk geçişten bir adım sonra, 198 km'de alındı. Ayrı tekrarda en uzun ilk geçiş 1.93 ms, 150 örneğin en uzunu 41.01 ms oldu. [Tekrar ölçümü](CityBoundaries/esik-cpu-tekrar.csv)

Şehir atlasının sonraki kabul koşusunda 500, 202, 198 ve 115 km sabit kareleri, 95 km boğaz örneği, 620 ve 1100 pt hareket kayıtları ve şehir geometrisi kontrolleri yeniden alındı. [Son kalite kontrolü](CityQA/QA.md)
