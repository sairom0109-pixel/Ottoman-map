# 1877 atlas ve ilk oturum kabulü

**Yeni Oyun · 1877** doğrudan ülke seçimine gider. Geçerli devam kaydı varsa **Oyuna Devam** ilk sıradadır. 2026, dönem seçicisinden açılabilir. Ülke onayı kamerayı başlangıç şehrine ve kartına getirir. İlk emir için **İnşaat ve ekonomi** veya **Alay Kur** kullanılır. Şehir kartı süren işleri, kalan günü ve duraklama nedenini gösterir. Tamamlanan alayın haberindeki **Orduya git** ilgili orduyu açar.

Seçili Edirne’nin etiketi yerleşimde vilayet adından önce değerlendirilir. Görünür yürüyüş rozetine yeniden tıklamak çakışan ordular arasında geçer. Haber odağı yaklaşık 180 ms sürer. Elle sürükleme ve yakınlaştırma bu hareketi keser. macOS Hareketi Azalt seçeneğinde kamera doğrudan hedefe geçer. Dar yatırım görünümünde engel ve geri ödeme metinleri satıra yayılır. Yapım ve eğitim aynı 4 pt ilerleme göstergesini kullanır.

## Görüntüler

Haritalar ve ana menü 1100 × 680 pt. 2× seçili şehir örneği 2200 × 1360 piksel. Yönetim içeriği 283 pt genişlikte ve 2× ölçekte. Harita çekimleri Core Graphics ve Core Text ile, menü ve yönetim SwiftUI ImageRenderer ile üretildi. Şehir kartı, ekrandaki dokunun yerini alan düz parşömenle çizildi.

| Görüntü | Önce | Sonra |
|---|---|---|
| Ana menü | [PNG](before/ana-menu.png) | [PNG](after/ana-menu.png) |
| Rumeli–Ege, 500 km | [PNG](before/1877-rumeli-ege-anadolu-500km-offscreen.png) | [PNG](after/1877-rumeli-ege-anadolu-500km-offscreen.png) |
| Rumeli–Ege, 202 ve 198 km | [202](before/1877-rumeli-ege-anadolu-202km-offscreen.png) · [198](before/1877-rumeli-ege-anadolu-198km-offscreen.png) | [202](after/1877-rumeli-ege-anadolu-202km-offscreen.png) · [198](after/1877-rumeli-ege-anadolu-198km-offscreen.png) |
| Rumeli–Ege, 115 km | [PNG](before/1877-rumeli-ege-anadolu-115km-offscreen.png) | [PNG](after/1877-rumeli-ege-anadolu-115km-offscreen.png) |
| Edirne seçili, 115 km | [1×](before/edirne-secili-1x.png) · [2×](before/edirne-secili-2x.png) | [1×](after/edirne-secili-1x.png) · [2×](after/edirne-secili-2x.png) |
| Aktif Ticaret Hanı yatırımı | [PNG](before/edirne-yonetim.png) | [PNG](after/edirne-yonetim.png) |
| İki ordu yürüyüşte | [PNG](before/1877-rumeli-ege-anadolu-marching-offscreen.png) | [PNG](after/1877-rumeli-ege-anadolu-marching-offscreen.png) |

Şehir sınırı **0,58 pt**, görünürlük geçişi **200–110 km**. 1× ve 2× kara referansları aynı çizgi modelini kullanıyor. [İstanbul–Çanakkale, 95 km](details/historical-bogazlar-95km-offscreen.png) · [Sırbistan, 115 km ve 2×](../CityQA/after/sirbistan-115km-2x.png) · [Denver, 115 km ve 2×](../CityQA/after/abd-denver-115km-2x.png) · [Çizgi yöntemi ve örnekleri](../ATLAS.md)

## CPU karşılaştırması

İki sürüm aynı ortamda swiftc -O -D DEBUG, x86_64 hedefiyle çalıştırıldı. Grafik koşusu iş yükü başına 30 ısınma adımı ve 180 ölçüm kullandı. Etkileşim koşusu 12 ordulu Rumeli durumunu, iki hareket emrini ve 3× simülasyonda şehir değiştirmeyi kullanıyor. Ölçüm komut ve ana iş parçacığı sahne güncellemesini çevreleyen CPU süresidir. GPU sunumu, SwiftUI çizim süresi ve ayrı simülasyon/raster kuyruklarının tamamı bu değerlerin dışında.

Hücre sırası **p50 / p95 / p99 / en uzun / 16,667 ms üstündeki örnek sayısı**. Süreler ms.

| Koşu | Örnek | Önce | Sonra |
|---|---:|---|---|
| Yavaş pan | 180 | 0.929 / 1.212 / 4.131 / 45.992 / 1 | 2.383 / 3.462 / 3.804 / 3.987 / 0 |
| Uzaklaşma ve yakınlaşma | 180 | 1.166 / 1.403 / 1.841 / 7.459 / 0 | 1.867 / 4.027 / 4.576 / 4.710 / 0 |
| İki ordunun yürüyüşü | 180 | 0.032 / 0.047 / 0.099 / 0.126 / 0 | 0.060 / 0.103 / 0.328 / 11.837 / 0 |
| 200 km çevresi · sonraki geçişler | 32 | 1.174 / 1.537 / 1.627 / 1.627 / 0 | 1.458 / 1.711 / 1.724 / 1.724 / 0 |
| Yoğun orduda seçim | 180 | 0.313 / 0.528 / 0.709 / 0.889 / 0 | 0.325 / 0.515 / 0.786 / 0.925 / 0 |
| 3× simülasyonda şehir paneli | 180 | 0.106 / 0.176 / 0.200 / 0.250 / 0 | 0.060 / 0.088 / 0.103 / 0.103 / 0 |

İlk 199,9 km güncellemesi **1.767 → 1.782 ms**. Sonraki eşik örnekleri tabloda ayrı. Rumeli panında bütçe aşımı **1 → 0**. Aykırı sürelerin kaynağı bu koşuda ayrıştırılamadı.

Şehir paneli açıkken ordu verisi ve seçim değişmedikçe rozet ve rota katmanının yeniden kurulması atlanıyor. Üç dönem değişimi, kayıt yükleme ve panel açıp kapama döngüsünde rozet ve etiket alt düğümleri **2 ve 831** olarak kaldı. [Önce düğüm sayımı](before/reload-nodes.csv) · [Sonra düğüm sayımı](after/reload-nodes.csv)

[Önce ham atlas](before/cpu-samples.csv) · [Sonra ham atlas](after/cpu-samples.csv) · [Önce ham etkileşim](before/interaction-cpu.csv) · [Sonra ham etkileşim](after/interaction-cpu.csv)

## Doğrulama sınırı

SwiftPM ile swift build ve swift test yerel llbuild simge hatasında durdu. Doğrudan swiftc derlemesi ve Swift Testing çalıştırıcısı kullanıldı. 42 işlev ve kampanya regresyon testi geçti. Üç ayrı ekran dışı ölçüm ve çizim koşusu da tamamlandı. AppKit oturumu görüntü hizmetine bağlanamadı ve ekran yakalama başarısız oldu. Menüden gerçek fareyle iki dakikalık oynanış, trackpad hareketi, canlı animasyonun zamanlaması ve gerçek pencerenin kare aralığı canlı kontrolde açık. Ekran dışı testler oyun sınıflarını, emir doğrulamasını ve kamera koordinatlarını çalıştırdı.

Yeniden üretim için Swift Testing çalıştırıcısına **graphicsBaseline** testiyle OTTOMAN_GRAPHICS_BASELINE, **sessionAndOverlayBaseline** testiyle OTTOMAN_ATLAS_POLISH çıktı dizinini ver.
