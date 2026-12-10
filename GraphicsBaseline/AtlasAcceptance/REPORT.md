# 1877 şehir atlası son kabul

Yedi kamera merkezi kullanıldı. Rumeli–Ege, Edirne, İstanbul–Çanakkale, Anadolu–İran, Sırbistan, Denver ve Edirne’nin yönetimi değiştirilmiş bir Rumeli kaydı. Önce ve sonra aynı 1100 × 680 pt kamera, aynı seçim durumu ve aynı ekran dışı çiziciyle kaydedildi. Sabit kareler 420, 155 ve 100 km ile 200, 160, 135, 110 ve 100 km eşiklerinin komşu örneklerini kapsıyor.

| Örnek | Önce | Sonra |
|---|---|---|
| Rumeli–Ege, 420 km | [Önce](before/rumeli-ege-420.0.png) | [Sonra](after/rumeli-ege-420.0.png) |
| Rumeli–Ege, 155 km | [Önce](before/rumeli-ege-155.0.png) | [Sonra](after/rumeli-ege-155.0.png) |
| Rumeli–Ege, 100 km | [Önce](before/rumeli-ege-100.0.png) | [Sonra](after/rumeli-ege-100.0.png) |
| Edirne seçimi, 100 km tam kare | [Önce](before/edirne-100.0.png) | [Sonra](after/edirne-100.0.png) |
| Edirne seçimi, 2× kırpım | [Önce](before/edirne-detail.png) | [Sonra](after/edirne-detail.png) |
| Boğazlar, 2× kırpım | [Önce](before/bogazlar-detail.png) | [Sonra](after/bogazlar-detail.png) |
| Kısmi fetih, 2× kırpım | [Önce](before/kismi-fetih-detail.png) | [Sonra](after/kismi-fetih-detail.png) |

Edirne seçiliyken tam poligon çevresine uygulanan pirinç vurgu, kıyının üstünde ikinci bir kontur ve küçük ada çevresinde parlak bir halka oluşturuyordu. Seçim dolgusu aynı poligonu kullanıyor. 0,72 pt pirinç çizgi, önceden hazırlanmış ortak kara kenarlarına taşındı. Adalar ve kıyı boyunca seçim dolgusunun kenarı okunuyor. Şehir çizgisi 0,58 pt, vilayet çizgisi 0,68 pt ve siyasi kenar 0,87 pt. Şehir katmanı 200–110 km, adlar 160–100 km arasında beliriyor. Atlas verisi ve tıklama geometrisi değişmedi.

Ayrıca kameralarda opaklığı sıfır olan vilayet çizgilerinin düğümleri gizlendi ve değişmeyen görünürlük değerinin tekrar yazılması kaldırıldı.

## Hareket ve ölçüm

Edirne ve boğazlar için 180’er pozdan oluşan tur, yaklaşma, yakın ölçekte çapraz pan, 200 km çevresinde ileri–geri hareket ve uzaklaşma içeriyor. Her turda yaklaşma, pan ve eşik etrafından ardışık kareler kaydedildi. [Edirne pan kareleri 70](after/edirne-motion-70.png), [71](after/edirne-motion-71.png), [72](after/edirne-motion-72.png). [Boğazlarda döşemeli kareler 72](after/bogazlar-tiles-72.png), [73](after/bogazlar-tiles-73.png), [74](after/bogazlar-tiles-74.png).

Edirne etiketi 52–107. pozlar, boğaz turunda izlenen Tekfurdağı etiketi 49–103. pozlar boyunca kesintisiz kaldı. İncelenen yakın karelerde boğaz üzerinden geçen yeni şehir çizgisi görülmedi. Isınmış iki rotanın eşleşen 112 pozunda görünür düğüm sayısı aynıydı. Bu turda navigasyon sırasında atlas yeniden hazırlanmadı.

Ölçülen süre kamera yerleşimi ve sahne güncellemesinin CPU süresi. 16,7 ms, karşılaştırma için kullanılan 60 Hz bütçesi. İlk geçiş her sahne için 200,1 km’den 199,9 km’ye ilk adımı, ısınmış geçiş sonraki iki tekrarı gösterir. GPU ve gerçek pencerenin kare aralığı ölçülmedi.

| Rota | Önce p95 / en uzun / 16,7 ms üstü | Sonra p95 / en uzun / 16,7 ms üstü |
|---|---:|---:|
| İlk eşik adımı, 7 örnek | 1,97 / 1,97 ms / 0 | 1,53 / 1,53 ms / 0 |
| Isınmış eşik adımı, 14 örnek | 2,29 / 2,29 ms / 0 | 2,18 / 2,18 ms / 0 |
| Edirne turu, 180 örnek | 2,31 / 3,16 ms / 0 | 1,93 / 2,31 ms / 0 |
| Boğazlar turu, 180 örnek | 2,28 / 3,23 ms / 0 | 1,75 / 3,27 ms / 0 |

[Önce ham ölçümler](before/motion.csv) · [Sonra ham ölçümler](after/motion.csv)

Kısmi fetih görseli kontrollü sahiplik kaydından üretildi. Gerçek SpriteKit pencere kaydı alınamadı. Bu nedenle ekrandaki canlı kare aralıkları ve ekrana özgü hareket kalitesi açık kaldı.

## Oynanış ve derleme

Edirne adı ve merkezinden aynı kimlik seçildi. Edirne–Filibe sınırının iki yanındaki 200 m civarı iç noktalarda kart ve vurgu doğru şehre geçti. Ada, su, ortak kenar, ordu rozeti ve İzmir’e şehir hedefli yürüyüş de geçti. Kısmi fetih kaydı ve barış sonrası şehir sahipliği ayrı olarak kontrol edildi. İki sürümde de toplam 696 CPU örneği alındı. En uzun örnek 3,53 ms → 3,27 ms, bütçe aşımı 0 → 0.

`swift build` ve `swift test` çağrıları yerel SwiftPM `llbuild` sembol uyuşmazlığıyla durdu. Uygulama ve doğrulayıcı macOS 15.5 SDK ile doğrudan `swiftc` üzerinden derlendi. Kabul turu önce ve sonra geçti. Son sürümde yedi ilgili test ayrıca geçti.
