# 1877 atlas çizgileri

Önceki denetimde yayımlanan şehir halkaları ve 621 ortak çizgi aralığı bu çalışmada değiştirilmedi. Görsel referans, Rumeli–Ege’de 26,5° D / 40° K merkezli 1100 × 680 pt atlas penceresi. Karşılaştırma, 100 km ölçeğinde çekilen [0,50 pt](rumeli-100km-50-2x.png), [0,58 pt](rumeli-100km-58-2x.png) ve [0,75 pt](rumeli-100km-75-2x.png) denemeleri ile önceki [CityBoundaries](../CityBoundaries) setini kullanır.

Şehir çizgisi 0,58 pt, vilayet çizgisi 0,68 pt. Açık zeminde yeterli fark bırakan ve koyu zeminde parlak bir ağ oluşturmayan zemin türevi mürekkep seçildi. 0,50 pt, özellikle zayıf kontrastlı kısa kenarlarda daha çabuk geri plana düşüyor. 0,75 pt varyantı kıyı ve etiketlerle daha fazla yarışıyor. Çizgiler ekran noktası cinsinden sabit. Uçlar düz ve kenar yumuşatma açık. Normal çizgi, zeminle karıştırılarak tek kez renklendiriliyor.

| Katman | Başlangıç | Tam görünürlük |
|---|---:|---:|
| Şehir sınırları | 200 km | 110 km |
| Şehir adları | 160 km | 100 km |
| Vilayet sınırları | 200 km | 135 km |

Şehir çizgisi ve adı geçişinin başında ve sonunda eğim sıfır. Harita kamerası bu değerleri doğrudan hesaplıyor. Hareket sırasında zamanlanmış bir renk ya da çizgi animasyonu birikmiyor.

[500 km](rumeli-ege-500km.png) · [155 km](rumeli-ege-155km.png) · [115 km](rumeli-ege-115km.png) · [115 km, 2×](rumeli-ege-115km-2x.png)

Açık mavi [Atina](atina-105km.png) ve [seçili Atina](atina-105km-secili.png), daha koyu kahverengi [Edirne](edirne-105km.png) ve [seçili Edirne](edirne-105km-secili.png) aynı yakınlıkta. Üzerine gelme yalnızca %6 yüzey tonu. Seçim %10 dolgu ve 0,72 pt pirinç vurgu kullanıyor. Askerî hedef hattı mevcut muharebe rengine geçti.

[Edirne denetim değişikliği](edirne-105km-el-degistirmis-2x.png) kontrollü senaryo örneği. Aynı vilayetin farklı denetleyicilere ait şehirleri arasındaki aralık, 0,87 pt siyasi sınır stilini alır. Aynı aralığa ikinci bir şehir çizgisi eklenmez. Aynı yeni yöneticiye bağlı şehirlerin arasındaki çizgi o ülkenin kara renginden türetilir. Vilayetler arasındaki mevcut atlas sınırları kendi katmanında kalır.

## Kamera ölçümü

1100 × 680 pt pencere tarifi, aynı 1877 geometrisi ve optimize Swift derlemesiyle önceki CitySeams rotalarıyla karşılaştırıldı. Sayılar kamera yerleşimi ve sahne güncellemesinin CPU süresi. SpriteKit pencere kare aralığı ve GPU süresi ölçülmedi. Her rotada 180 ısınma sonrası örnek var. Düğüm sayısı, rota boyunca görülen en yüksek değer.

| Hareket | Önce p50 / p95 / en uzun (ms) · düğüm | Sonra p50 / p95 / en uzun (ms) · düğüm |
|---|---:|---:|
| Yavaş çapraz pan | 0,88 / 1,09 / 1,37 · 112 | 1,01 / 1,48 / 60,01 · 158 |
| Hızlı pan | 0,57 / 1,08 / 1,14 · 112 | 0,72 / 1,33 / 1,73 · 161 |
| Sürekli zoom | 1,09 / 1,78 / 2,13 · 144 | 1,39 / 1,90 / 2,42 · 201 |
| 200 km eşiğinde ileri–geri | 0,87 / 1,49 / 1,63 · 58 | 1,06 / 1,32 / 1,59 · 144 |
| Yatay pan | — | 0,94 / 1,34 / 1,75 · 153 |
| Dikey pan | — | 0,92 / 1,32 / 2,03 · 151 |

Altı kamera konumu içinde ilk eşik geçişindeki en uzun CPU süresi 1,39 ms → 1,88 ms. Ortak çizgilerin şehir çiftine göre gruplanması görünür düğüm sayısını artırdı. Geniş ve dar kamera rotaları [hareket verisinde](hareket.csv), ilk eşik örnekleri [eşik ölçümlerinde](esik-cpu.csv). Yatay, dikey ve çapraz pan için 1× ve 2× ardışık ekran dışı kareler aynı klasörde.

`swift build` ve `swift test` kurulu SwiftPM'in `llbuild` sembol hatasıyla durdu. Oyun ve ilgili test yürütücüsü macOS 15.5 SDK ile doğrudan `swiftc` kullanılarak derlendi. Sekiz geometri, seçim ve atlas örneği kontrolü geçti. Kamera çıktısı testi diğer sahne testleriyle aynı anda koşarken döşeme bekleme sınırına ulaştı ve tek başına 26,78 saniyede geçti. Canlı pencere kontrolü yapılmadı.

Tekrar koşusunda yavaş çapraz panın p95 değeri 1,04 ms ve en uzun örneği 1,42 ms oldu. İlk koşudaki 60,01 ms bu rotada tekrarlanmadı. Tekrarda eşik rotasında geniş ve dar pencerede birer yaklaşık 49 ms CPU örneği oluştu. Biri şehir çizgisi opaklığı sıfırken kaydedildi. Bu sıçramaların kaynağı kesinleşmedi. [Tekrar ölçümleri](hareket-tekrar.csv)
