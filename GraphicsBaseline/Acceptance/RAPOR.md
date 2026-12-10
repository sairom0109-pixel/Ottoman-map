# 1877 tam harita kabulü

Kapsam, paketli atlası normal oyun sahnesinden açarak ölçüldü. 56 askerî vilayet ve 40 ülkenin tamamı doğrulandı. Serbest oyunda her ülke seçilebilir. Bir ülke oyuncuya, diğer 39 ülke AI'ya verilir. Osmanlı ve Sırbistan kampanyaları oyuncunun ülkesini senaryoya göre önceden belirler. Başlangıç barışında açık savaş hedefi yoktur. Tablodaki sınır adayları, savaş ilan edilirken seçilebilen vilayet ve hedef türlerini sayar. Yerel destek, vade gününe kadar sürecek bir inşaat ister. [Ülke matrisi](ulkeler.md)

## Oyun yolları

| Yol | Doğrulama |
|---|---|
| Yeni Oyun → 1877 → Ülke Listesi → Oyuna Başla | Ana menü bağları kaynakta izlendi. Paketli 1877 sahnesi açıldı ve 40 ülke ayrı kontrolcülerle seçildi. |
| 1877 Krizi | Osmanlı ve Sırbistan rolleri, açılış fermanları ve toplam altı kampanya sonu test edildi. |
| Oyuncu ülkesinin değişmesi | Önceki ülkenin özel raporları yeni ülkenin görünümüne taşınmadı. Bölgesel taahhüt sahipliği korunuyor. |
| Eski kayıt | Arşivdeki 120. gün İsviçre kaydı gün ve sahiplikle birlikte açıldı. Yeni alanlar mevcut dünyadan üretildi. |
| Yeni kayıt | Keşif emri, ülke seçimi ve kayıt hızı geri yüklendi. Dünya tekrarında savaş hedefleri, stoklar, istihbarat ve vadeler imzaya dahil edildi. |
| Kampanya sonucu → serbest oyun | Kampanya sonu testleri aynı devlet ve mali durumu doğruladı. Açık bölgesel vadenin devamı ayrı maliye testinde altı gün sonucuyla doğrulandı. |
| 2026 | Normal sahne 250 ülke ve 250 bölge yükledi. 365 günlük kayıt tekrarı ve ekran dışı Benelüks ölçümü çalıştı. |

AppKit, masaüstü servis bağlantısını kuramadı. Canlı ana menü tıklaması, pencere giriş odakları, kaydırma, sağ tıklama ve ferman üzerindeki haritaya gitme işlemi bu oturumda elle doğrulanamadı. Otomatik kontroller gerçek oyun denetleyicilerini ve ekran dışı SpriteKit/SwiftUI sahnelerini kullandı.

## Üç yaklaşım

Aynı iki başlangıcın her birinde toplam asker sayısı korunarak bir alay ihtiyat ordusuna ayrıldı. Bütün dallar aynı tarihli son görülme raporuyla başladı. A iki orduyu hemen gönderdi. B iki gün keşif bekledi ve bir orduyu ikmal hattının gerisinde tuttu. C yerel gelirle Ticaret Hanı projesini destekledi, Osmanlı ile ele geçirme, Sırbistan ile Belgrad'ı savunma hedefini seçti. Osmanlı-Romanya ve Sırbistan-Rumeli karşılaştırmaları gerçek atlas, başlangıç hazinesi, hareket, muharebe, kuşatma ve ikmal kurallarını kullandı. Ekonomi ve savaş AI'sı deney sırasında kapalıydı. Sırbistan C dalında karşı tarafın Belgrad'a yürüyüşü test emriyle başlatıldı.

| Başlangıç | Dal | Geçen gün | Tutulan vilayet | Kesintisiz tutulan gün | Eksik ikmal günü | Hazine farkı, altın | Barış |
|---|---|---:|---|---:|---:|---:|---|
| Osmanlı → Romanya | A | 48 | Romanya | 14 | 22 | +1.246,69 | Talep edilmedi |
| Osmanlı → Romanya | B | 48 | — | 0 | 32 | +1.169,12 | Talep edilmedi |
| Osmanlı → Romanya | C | 48 | — | 0 | 34 | +1.138,26 | Reddedildi |
| Sırbistan → Rumeli | A | 48 | — | 0 | 0 | +171,20 | Talep edilmedi |
| Sırbistan → Rumeli | B | 48 | — | 0 | 0 | +171,20 | Talep edilmedi |
| Sırbistan, Belgrad savunması | C | 6 | Sırbistan | 6 | 0 | −132,88 | Kabul edildi, ateşkes 19. günün sonuna kadar |

Eksik ikmal günü, teslimat ve gün başı taşınan stok en az bir ordunun o günkü ihtiyacını karşılamadığında sayıldı. Hazine farkı dalın kendi bitiş gününe aittir. Altı ve 48 günlük farklar aynı sürenin getirisi olarak karşılaştırılmaz. Osmanlı'da Romanya'yı yalnızca iki ordunun birlikte katıldığı dal aldı. İhtiyatı geride bırakmak saldırı kuvvetini küçülttü ve uzun kuşatmanın ikmal açığını önleyemedi. Sırbistan Rumeli'yi iki saldırı dalında da alamadı. Belgrad savunması ve yerel yatırım erken ateşkes sağladı. İnşaatın peşin maliyeti altı günlük bakiyeye yansıdı. İkmal, gelir veya muharebe katsayıları değiştirilmedi. [Deney çıktısı](oynanis.csv)

## 365 gün ve yeniden yükleme

İsviçre oyuncu, 39 ülke AI olarak ilerledi. Başlangıca İsviçre'nin keşfi ve yerel inşaat taahhüdü eklendi. Kesintisiz koşu ile 120. gün kaydından devam eden koşuda 121–365. günlerin 245 imzası eşleşti. İmzalar hazineyi, sahipliği, orduları ve stokları, ülkeye özel raporları, keşif emirlerini, savaş hedeflerini ve bölgesel vadeleri kapsar. 2026 koşusunun 245 imzası da eşleşti. Ayrı 1×/3× saat koşusunda keşif, savunma sayacı, erzak ve vade sonucu yedinci günde aynıydı. [Özet](replays.csv) · [Günlük imzalar](replay-signatures.csv)

Osmanlı–Rusya savaşı 100. günde başladı, 124. günde sonuçsuz kapandı. İki yürüyüş emri de 100. gündeydi. Tekrarlanan yürüyüş veya ikmal bekletme emri kaydedilmedi. 120. gün bir ordunun teslimatı talebinin altındaydı. 365. gün 41 ordunun son teslimatında açık ve sıfır stok görülmedi. Aynı vilayetteki aynı ülke ordularının en büyük grubu 120. ve 365. günlerde ikiydi. Böylece bu doğal koşu süresiz yığılma göstermedi. Özellikle aşırı yüklenmiş bir savaş cephesinin 365 gün ayrı stres testi açık. Oyuncuya gelen yeni talepler ardışık günlerde oluşmadı. AI çiftindeki geçersiz teklifin aynı gün yeniden açılması ise ayrı regresyon testiyle sınandı. [Savaşlar](wars-1877.csv) · [Yürüyüş ve ikmal kararları](orders-1877.csv) · [Günlük ölçümler](ticks-1877.csv)

## Düzeltilen sorunlar

- Keşifteki veya muharebedeki ordu yürüyüş emri veremediği hâlde varış tahmini gösterilebiliyordu. Harita ve emir aynı uygunluk kontrolünü kullanıyor. Uygun hedefte yürüyüş süresi ve **İkmal tahmini** ayrı satırda, tarihli istihbarat altta.
- İmleç aynı vilayette kaldığında ikmal ağı tekrar tekrar hesaplanıyordu. Önizleme artık vilayet ve oyun durumu değiştiğinde yenileniyor. Kontrol değişince araç ipucunun başlığı ve rengi de yenileniyor.
- Cephe şartları değişip AI'nın açık barış teklifi geçersiz kalınca aynı değerlendirmede yeni bir teklif çıkabiliyordu. Eski teklif kapatılırken yeniden teklif için mevcut 18 günlük süre uygulanıyor. Regresyon testi geçersiz teklifin kalktığını ve hemen yenilenemediğini doğruluyor.

## Oyuncu arayüzü

290 × 380 pt askerî paneli ekran dışında işlendi. Aynı vilayetteki iki ordu panel akışı üzerinden ayrı ayrı seçildi. Tarihi geçmiş keşif işaretinin ◷ etiketi görüldü. İkmal çizgisinin açılıp kapanması ve harita katmanlarının yeniden çizimi test edildi. Canlı imleç isabet alanları, kaydırma ve düğme etkileşimlerini ayrıca doğrulamak gerekiyor. [Dar panel örneği](dar-ordu-paneli.png)

## Grafik ölçümü

Mevcut GraphicsBaseline pan ve zoom iş yükleri, 1100 × 680 pt sahnede iş yükü başına 180 örnekle çalıştı. Oyuncu ordusu ve kamera konumu aynı kaldı. Açık koşuda seçili ikmal çizgisi ve sentetik tarihli rapor işareti eklendi. Aşağıdaki değerler güncelleme süresinin P95'idir ve milisaniye cinsindendir.

| Sahne | Pan kapalı → açık | Zoom kapalı → açık |
|---|---:|---:|
| Rumeli–Ege–Anadolu | 3,22 → 5,78 | 3,30 → 5,87 |
| Mısır–Sina | 3,79 → 3,71 | 4,81 → 4,64 |
| Benelüks–Ren, kontrol | 10,64 → 11,62 | 11,80 → 12,55 |

Rumeli'de her iki yük de açık koşuda daha yavaş ölçüldü. Mısır'da P95 farkı küçüktü. Benelüks kontrolünde 1877 katmanları eklenmediği hâlde süre değişti. Rumeli zoom koşusunda yerleştirilen raster parçası sayısı da 250'den 364'e çıktı. İlk kapalı koşunun başında kısa kabul koşusu tamamlanıyordu. Tekrarlar arasında sistem ve raster zamanlaması da değişti. Tablodaki fark, katmanların tek başına maliyetini veya ekrandaki FPS'yi ölçmez. Açık Rumeli pan ve zoom koşularının her birinde 16,67 ms'yi aşan bir örnek vardı. Canlı SpriteKit pencere zamanlaması açık. [Kapalı koşu](katmanlar-kapali.csv) · [Açık koşu](katmanlar-acik.csv) · [Rozetler](yuruyus-rozetleri.csv) · [Mısır sahnesi](misir-ikmal-istihbarat.png)

## İlk 10 dakika

1. Proje klasöründeki Terminal'de `./.build/kabul-1877/OttomanMap` komutunu çalıştır. **Yeni Oyun → 1877 → Ülke Listesi → Sırbistan → Oyuna Başla** yolunu izle.
2. Belgrad'daki ordu rozetini aç. **İkmal hattını göster** seçeneğini aç ve günlük ihtiyaç ile stok satırlarını oku. Merkezde başlayan hattın başlangıç ve bitiş noktası aynıdır.
3. **Komşu Vilayeti Keşfet → Rumeli** emrini ver. Oynat düğmesiyle iki gün geçir. **Keşif raporu** fermanında vilayete git. Bir gün sonra haritada aynı raporun tarihli eski işaretini ara.
4. Belgrad'da **Binalar → Ticaret Hanı → İnşa Et** yolunu izle. **Bölgesel öncelik** altında **Merkeze avans** ile **Yerel inşaata ayır** tutarlarını karşılaştır. Birini seç ve üst çubuktaki altın göstergesinden **Hazine defteri**ni aç. Altıncı günün sonunda vade haberine bak.
5. Rumeli'nin askerî panelinde **Savaş İlan Et** seçeneğini aç. Belgrad'ı **Savun** hedefi olarak seç. Cephe satırından ilerlemeyi ve **Barış koşullarını incele → Barış teklif et** seçeneğini kontrol et. Üç başarılı gün dolmadan önce teklifi göndermek sonraki teklif için bekleme süresi başlatabilir.

Bu oturumdaki `swift build` ve `swift test` komutları SwiftPM ile `llbuild` arasındaki eksik sembol hatasında durdu. Aynı kaynak dosyaları `swiftc` ve macOS 15.5 SDK ile derlendi. Standart kapsamda 14 takımda 53 test, son kabul ayrıntılarında üç odaklı test ve 365 gün doğrulamasında yedi test geçti.
