# 1877 şehir atlası kalite kontrolü

Paket 40 ülke, 56 oyun vilayeti ve 241 şehir bölgesi içeriyor. Önce ve sonra verilerindeki şehir kimlikleri, merkezler ve seçim halkaları birebir aynı.

## Sabit kareler

Her satır aynı merkezde 500, 202, 198 ve 115 km ölçeklerini içeriyor. Boğazlar için ayrıca 95 km kaydı var. 115 km kareleri 1× ve 2× kaydedildi. Boyut 1100 × 680 pt.

| Kamera | Boylam, enlem | Önce 115 km | Sonra 115 km | Sonra 115 km 2× |
|---|---|---|---|---|
| Rumeli–Ege | 26,50 · 40,00 | [PNG](before/rumeli-ege-115km.png) | [PNG](after/rumeli-ege-115km.png) | [PNG](after/rumeli-ege-115km-2x.png) |
| İstanbul–Çanakkale | 28,00 · 40,70 | [PNG](before/istanbul-canakkale-115km.png) | [PNG](after/istanbul-canakkale-115km.png) | [PNG](after/istanbul-canakkale-115km-2x.png) |
| Anadolu–İran | 44,50 · 38,30 | [PNG](before/anadolu-iran-115km.png) | [PNG](after/anadolu-iran-115km.png) | [PNG](after/anadolu-iran-115km-2x.png) |
| Sırbistan | 20,80 · 44,10 | [PNG](before/sirbistan-115km.png) | [PNG](after/sirbistan-115km.png) | [PNG](after/sirbistan-115km-2x.png) |
| ABD · Denver | −104,99 · 39,74 | [PNG](before/abd-denver-115km.png) | [PNG](after/abd-denver-115km.png) | [PNG](after/abd-denver-115km-2x.png) |
| Midilli | 26,30 · 39,19 | [PNG](before/midilli-115km.png) | [PNG](after/midilli-115km.png) | [PNG](after/midilli-115km-2x.png) |

[Boğazlar 95 km önce](before/istanbul-canakkale-95km.png) · [Boğazlar 95 km sonra](after/istanbul-canakkale-95km.png) · [Önce kamera ve düğüm sayıları](before/kameralar.csv) · [Sonra kamera ve düğüm sayıları](after/kameralar.csv)

## Düzeltilen kusurlar

- Rumeli–Ege ve Anadolu–İran karelerinde eski şematik ve yeni şehir çizgileri aynı ağda farklı ton ve kalınlıklarla görünüyordu. Paketli şehir çizgileri artık bu iç hatları tek stilde çiziyor. Vilayet, ülke sınırı ve kıyının önceliği korunuyor.
- Üretici, halka onarımından kalan bazı kenarları şehir sınırı olarak yayımlıyordu. Kenarın orta noktasından iki yana 0,00025° gidildiğinde iki ayrı şehir kimliği bulunması şartı eklendi. Çizgi sayısı 728’den 682’ye indi. Poligonlar aynı kaldı. [Geometri doğrulaması](geometri.log) · [Bölge ölçümleri](geometri.csv)
- Ekran dışı döşeme birleştiricisi, önceden kenar yumuşatma uygulanmış döşemelerin dış dikdörtgen kenarlarını da yumuşatıyordu. Yan yana döşemeler arasındaki bu düz izler için birleştirme düzeltilip aynı kamera tekrar çekildi. [Döşemeli önce](before/rumeli-ege-115km-tiles.png) · [Döşemeli sonra](after/rumeli-ege-115km-tiles.png)

## Doğrulama ve kapsam

Dünya verisindeki 241 iç nokta, normal şehir seçiminde kullanılan geometri sorgusundan geçirildi. Beş vilayetin ortak sınırlarının iki yanı, Midilli, Çanakkale ve Ege suyu ile Perth halkasının içindeki Adelaide parçası sınandı. Paketli şehir adları benzersiz. Aynı adlı iki etiketin kimlik yönlendirmesi yapay bir örnekle sınandı.

Üreticinin boşluk, taşma ve çakışma toleransı her vilayet veya şehir çifti için 0,000010 derece². Azami boşluk 0,0000096215 derece², taşma 0,0000010451 derece², çakışma 0,0000034321 derece². Kara dışında çizgi uzunluğu sıfır ölçüldü.

Paketli kıyı atlası İstanbul Boğazı ve Süveyş çevresindeki bazı gerçek su noktalarını kara kabul ediyor. Şehir seçimi o noktalarda atlasın çizdiği kara alanını izliyor. Kıyı verisi bu koşuda yeniden çizilmedi.

## Hareket ve CPU

Her hareket türü ve pencere boyutu için 30 ısınma adımı ve 180 ölçüm var. CPU süresi kamera girdisini ve ana iş parçacığındaki `MapScene.update` çağrısını kapsıyor. Görünür düğümler bütün sahnenin alt ağacından sayıldı. GPU, raster iş kuyruğu ve kare sunumu ayrı. Çizgilerin opaklığı 202 km’de 0, 198 km’de 0,001460 ve 115 km’de 0,991084 ölçüldü.

| Pencere ve hareket | Önce p95 / en uzun, ms | Sonra p95 / en uzun, ms | En çok görünür düğüm önce → sonra |
|---|---:|---:|---:|
| 1100 pt yavaş pan | 2,87 / 3,87 | 2,55 / 3,38 | 111 → 110 |
| 1100 pt hızlı pan | 2,29 / 2,86 | 2,26 / 3,10 | 113 → 111 |
| 1100 pt sürekli zoom | 3,89 / 53,96 | 3,44 / 4,80 | 144 → 143 |
| 1100 pt eşik çevresi | 3,00 / 3,88 | 2,20 / 2,69 | 60 → 58 |
| 620 pt yavaş pan | 2,54 / 3,14 | 1,73 / 2,03 | 77 → 76 |
| 620 pt hızlı pan | 2,57 / 11,21 | 1,72 / 2,63 | 78 → 77 |
| 620 pt sürekli zoom | 3,00 / 4,38 | 2,12 / 40,69 | 94 → 93 |
| 620 pt eşik çevresi | 2,41 / 3,74 | 1,66 / 2,28 | 47 → 44 |

Altı sabit merkezdeki 180 eşik örneğinde p95 3,13 → 3,24 ms, en uzun örnek 4,41 → 5,33 ms. İlk 199,9 km adımlarının en uzunu 3,93 → 3,50 ms. Son koşudaki 40,69 ms sürekli zoom örneği 256,65 km’de, şehir katmanı kapalıyken alındı. Bu koşu tek başına gecikmenin nedenini belirlemiyor. Daha önceki eşik koşularındaki 41–45 ms uç örnekleri bu kez eşikte görülmedi. [Önce eşik](before/esik-cpu.csv) · [Sonra eşik](after/esik-cpu.csv) · [Önce hareket](before/hareket.csv) · [Sonra hareket](after/hareket.csv) · [Önceki atlas ölçümü](../CityBoundaries/esik-cpu-tekrar.csv)

50 sabit PNG, 12 adet 2× PNG, döşeme karşılaştırma çifti ve 48 hareket PNG’si önce/sonra klasörlerinde bulunuyor. Edirne adı yavaş pan ve eşik hareketinde yerleşim çakışması nedeniyle görünmedi. Hızlı panda iki görünürlük geçişi her iki sürümde de görüldü. Ardışık örneklerde şehir çizgileri kamera ile birlikte hareket etti. [Geniş yavaş pan 30](after/edirne-1100-slow-30.png) · [31](after/edirne-1100-slow-31.png) · [32](after/edirne-1100-slow-32.png) · [Dar eşik 30](after/edirne-620-threshold-30.png) · [31](after/edirne-620-threshold-31.png) · [32](after/edirne-620-threshold-32.png)

## Canlı kabul

AppKit başlatma denemesi `hiservices-xpcservice` bağlantı hatası verdi. Yukarıdaki görüntüler ekran dışı Core Graphics çıktılarıdır. Canlı SpriteKit kontrolünde Edirne merkezliyken 115 km’de önce yavaş, sonra hızlı sağa ve sola pan yap. Ardından trackpad ile 202–198 km aralığını birkaç defa geç. Bunu 620 ve 1100 pt pencerelerde, varsa 1× ve 2× ekranlarda tekrarla. Rumeli kıyısındaki uzun düz döşeme kenarlarını ve yakın görünümde aynı sınırın iki yanına tıklayınca açılan şehir kartlarını kontrol et.

500 ve 202 km’deki 12 PNG önceki karelerle bayt düzeyinde eşleşti. Yakında bazı eski vilayet birleşimlerinde kısa açıklıklar hâlâ görülebiliyor. Bu açıklıklar için yeni coğrafi bağlantı çizilmedi.

Görsel koşuyu yeniden almak için proje kökünde `OTTOMAN_CITY_BOUNDARIES="$PWD/GraphicsBaseline/CityQA/recheck" swift test --filter historicalBoundaryContactSheets` komutunu çalıştır. Bu makinede SwiftPM’in `llbuild` sembolü eksik olduğu için derleme ve test çalıştırıcısı doğrudan `swiftc` ile oluşturuldu.

Şehir, sınır ve askerî harita kontrollerinin 11 testlik doğrudan Swift Testing koşusu geçti. PNG ve zamanlama üreten ekran dışı koşu ayrıca geçerek bütün çıktı dosyalarını yazdı.

Geniş koşu eski kampanya testinin önceki katman adını aradığını ortaya çıkardı. Test 1877’nin güncel tarihî sınır düğümünü ve uzak/yakın görünürlüğünü denetleyecek şekilde güncellendi. Aynı kampanya testi yeniden çalıştırıldığında geçti.

60 testlik geniş koşuda 59 test geçti. Tek hata eski kampanya katman beklentisiydi. Güncellenen testin ayrı doğrulama koşusu da geçti.
