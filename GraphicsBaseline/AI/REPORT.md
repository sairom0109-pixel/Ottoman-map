# OttomanMap devlet AI denge doğrulaması

## Profiller ve karar takvimi

Özel profiller yalnız 1877’de ilgili güç kimliğine uygulanıyor. Günümüz ve diğer ülkeler varsayılanı kullanıyor. Değerler oyun dengeleme katsayılarıdır. Bina önceliği puana katkı yapar. Maliyet, geri ödeme, kuşatma, rota, hazır kuvvet, hazine ve saldırmazlık denetimleri emirden önce uygulanır. [1877 katsayıları](../../ai_profiles_1877.json) · [Varsayılan ve takvim](../../Sources/StateAIProfiles.swift)

| Profil | Bina önceliği | Ek rezerv | Savunma | Ticaret eşiği | Savaş için ilişki üst sınırı |
|---|---|---:|---:|---:|---:|
| Varsayılan | Merkeze katkı ve geri ödeme | 0 | 0 | +12 | −60 |
| Osmanlı | Ticaret | 4 | 4 | +10 | −63 |
| Rusya | Üretim | 0 | 3 | +14 | −57 |
| Avusturya-Macaristan | Ticaret | 6 | 0 | +8 | −68 |
| Sırbistan | Vergi | 3 | 10 | +12 | −67 |

Ekonomi için dönem 7, diplomasi için 6, yeni savaş değerlendirmesi için 4 simülasyon günü. Ülke kimliğinin UTF-8 baytlarından kararlı bir gün dilimi hesaplanır. Sürmekte olan savaşta sahiplik değişirse hedef yeniden değerlendirilir. Harekât değerlendirmesi aksi durumda dört günde bir yapılır. Ekonomi kendi mali durumunu okur ve tam ilişki tablosunu oluşturmaz. Savaş ilanında rota araması, kamuya açık gerekçesi ve önkoşulları bulunan adaylarla sınırlıdır.

## Koşuları yeniden üretme

Tam haritalar paketli atlas ve oyun başlangıç ordularıyla kuruldu. Oyuncu 1877’de İsviçre (`swiss`), Günümüz’de İsviçre (`CHE`). Oyuncu emir vermedi. Bekleyen diplomatik talepler normal süresini doldurdu. Başlangıç takvimi her dönemin 1 Ocak gününe sabitlendi. 180 ve 365 günlük koşular aynı 0. gün durumundan ayrı başladı. 365 günlük karşılaştırma 120. gün kaydedilip yeniden açılan bir kolla tekrarlandı. [1877 başlangıcı](historical-start.json) · [1877 gün 120](historical-day120.json) · [Günümüz başlangıcı](modern-start.json) · [Günümüz gün 120](modern-day120.json) · [Girdi özetleri](inputs.sha256)

Bağımsız deneylerin haritası testteki `laboratory` işlevinde. `growth` güvenli hazineyi, `tension` el değiştirmiş sınır bölgesini, `scarcity` sıfır gelirli ve 5 altınla başlayan ülkeyi yalıtır. Günümüz ek stres koşusunda kamuya açık güvence ihlali ve ağır gerilim vardır. [Güvenli büyüme](growth-start.json) · [Gerilim](tension-start.json) · [Kıtlık](scarcity-start.json) · [Günümüz ihlal deneyi](modern-breach-start.json) · [Test](../../Tests/StateAIBalanceTests.swift)

```sh
OTTOMAN_AI_BALANCE="$PWD/GraphicsBaseline/AI" swift test --filter StateAIBalanceTests
```

Bu Command Line Tools oturumunda Swift Testing çerçeve yolu ve yazılabilir derleyici önbelleği açık verildi. [Yerel araç zinciri komutu](../REPORT.md#ölçüm-ve-tekrar)

## Ölçüm yöntemi

MacBookPro17,1, Apple M1, 8 GB, arm64, macOS 26.7.1 (25G241), Apple Swift 6.3.3, SwiftPM Debug. Sahne motoruna paketli harita ile başlandı ve harita hazırlığı ölçüm öncesi bitti. Yalıtılmış test simülasyonu günleri tek iş parçacığında ardışık yürüttü. `DispatchTime.uptimeNanoseconds`, gün toplamını ve ekonomi, diplomasi, savaş bölümlerini ölçtü. CSV, imza hesaplama ve ekran çizimi ölçümün dışında. Gerçek FPS ölçülmedi. [Ham süreler](ticks.csv)

## Tam harita sonuçları

Tablo oyuncu dışındaki ülkelerin toplamını verir. Bina sütunu başlayan vergi, ticaret ve üretim projeleri sırasındadır. Savaş ve barış sayıları ülke çifti başına bir kez sayıldı. Ülke dosyasındaki savaş günü o ülkenin taraf olduğu açık savaşların gün toplamıdır. Haber sayısı yeni oyuncu bildirimlerini içerir. [Ülke başına tüm sayaçlar](countries.csv) · [Gerçekleşen emirler](orders.csv) · [Savaş tarihçesi](wars.csv)

| Koşu | AI | Bina başlangıcı | Tamamlanan | Alay alımı | Takviye emri / asker | Negatif ülke-günü | Savaş / barış | En uzun savaş | Oyuncuya ilan | Haber toplam / günlük tepe |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1877 · 180 | 39 | 118 / 121 / 84 | 285 | 1 | 2 / 1298 | 0 | 1 / 1 | 24 gün | 0 | 14 / 1 |
| 1877 · 365 | 39 | 148 / 145 / 97 | 383 | 1 | 2 / 1298 | 0 | 1 / 1 | 24 gün | 0 | 31 / 1 |
| Günümüz · 180 | 249 | 715 / 613 / 288 | 1485 | 0 | 0 / 0 | 0 | 0 / 0 | 0 gün | 0 | 17 / 1 |
| Günümüz · 365 | 249 | 747 / 747 / 498 | 1991 | 0 | 0 / 0 | 0 | 0 / 0 | 0 gün | 0 | 36 / 1 |

| 1877, 365 gün | Başlayan vergi / ticaret / üretim | Tamamlanan | Alay alımı | Takviye emri | Savaş günü | Kapanış altını |
|---|---:|---:|---:|---:|---:|---:|
| Osmanlı | 15 / 16 / 8 | 37 | 1 | 1 | 24 | 23.945,53 |
| Rusya | 6 / 6 / 4 | 15 | 0 | 1 | 24 | 12.480,68 |
| Avusturya-Macaristan | 3 / 3 / 2 | 8 | 0 | 0 | 0 | 7.610,50 |
| Sırbistan | 3 / 3 / 2 | 8 | 0 | 0 | 0 | 6.046,33 |

## Bağımsız deneyler

| Durum | Ülke ve kapanış günü | Sonuç |
|---|---|---|
| Güvenli büyüme | Sırbistan · 28 | Bir vergi ve bir ticaret projesi başlattı. Bir bina tamamlandı. Hazine 275 → 271,80. |
| Diplomatik gerilim | Rusya–Sırbistan · 35 | Rusya 4. gün ilan ve yürüyüş emri verdi. Hedef ve kabul edilen barış 16. gün kaydedildi. |
| Kaynak kıtlığı | Sırbistan · 28 | Sıfır yerel gelir ve 5 altınla başladı. 26 gün negatif bakiye, kapanış −62,20. Alay alımı, takviye ve inşaat çıkmadı. Son değerlendirme 25. gün. |
| Günümüz güvence ihlali | RUS–UKR · 35 | Deneyde 0. gün kamuya açık ağır ihlal ve −85 ilişki var. 1. gün savaş, 15. gün hedef ve barış. |

Oyuncu hedefi yanlılığı ayrıca aynı sınır ihtilafında Sırbistan rolü AI ve oyuncu arasında değiştirilerek denendi. Rusya her iki durumda 4. gün aynı hedefe aynı yürüyüş emrini verdi. Tam harita koşularında oyuncuya ilan sıfırdı. Bu koşuların oyuncusu İsviçre idi. [Davranış ve yanlılık testleri](../../Tests/StateAIBalanceTests.swift)

## Arıza taraması

- İlk 365 günlük 1877 ölçümünde Rusya aynı değişmemiş hedef için 100, 204 ve 304. günlerde savaşa girdi. Üçü de sonuçsuz kapandı. Rus ordularında, sahiplik değişimiyle ayrılmamış dört A–B–A–B varış dizisi gözlendi. Ayar sonrası 100–124 savaşı kaldı ve aynı tanımla gidiş-dönüş dizisi sıfıra indi. Sonuçsuz savaşın aynı hedef ve sahiplikle tekrar başlaması yeni bir ihlal gerektiriyor. [İlk savaş kaydı](wars-before-retune.csv) · [Son savaş kaydı](wars.csv)
- İlk yatırımda 1877’de 38 ülke vergi, Avusturya-Macaristan ticaret seçti. Günümüz’de ilk tercihler 213 vergi, 11 ticaret ve 25 üretimdi. Her iki haritada sonraki yatırımlarda üç bina türü de kullanıldı. Erken 1877 seçiminde vergi ağırlığı sürüyor. [Emirlerin sırası](orders.csv)
- Tam haritalarda sürekli iflas veya süresiz pasif ülke görülmedi. Bütün AI ülkeleri yatırım yaptı ve en geç son altı gün içinde yeniden değerlendirildi. Kıtlık deneyinde inceleme sürdü ve emir çıkmadı. Gelirsizlik ile başlangıç bakiyesi yasal yatırım veya alay alımını karşılamadı. Bu bekleme, otomatik toparlanma garantisi vermiyor. [Ülke bakiyeleri ve son değerlendirmeler](countries.csv)
- 1877’de gerçek harita savaşı 24 gün sürdü. Günümüz tam harita başlangıcında savaş çıkmadı. Hazırlanmış Günümüz ihlali savaş ve barış üretti. Oyuncu haberlerinde günlük tepe dört tam koşuda da bir kaldı. [Savaş tarihçesi](wars.csv) · [Günlük haber sayıları](ticks.csv)

## Karar süresi

Milisaniye cinsinden ortanca / p95, tepe ve ekonomi inceleme aralıkları. Ölçümler simülasyon günü başına. [Ham süreler](ticks.csv)

| Koşu | AI ortanca / p95 | AI tepe | Toplam gün ortanca / p95 | Ekonomi / diplomasi / savaş p95 | Bir günde ekonomi incelemesi |
|---|---:|---:|---:|---:|---:|
| 1877 · 180 | 1,559 / 2,782 | 3,279 | 2,595 / 3,798 | 1,364 / 0,673 / 1,323 | 2–11 |
| 1877 · 365 | 1,432 / 2,788 | 3,510 | 2,449 / 3,848 | 1,294 / 0,653 / 1,376 | 2–11 |
| Günümüz · 180 | 12,938 / 14,306 | 15,817 | 19,078 / 20,548 | 10,362 / 4,033 / 0,103 | 27–42 |
| Günümüz · 365 | 12,928 / 13,891 | 15,235 | 19,014 / 19,982 | 10,283 / 3,909 / 0,107 | 27–42 |

## Kampanya, kayıt ve arayüz

Altı kampanya yolu dağıtılmış ekonomi, diplomasi ve savaş AI’sı açıkken oynatıldı. Sırbistan ateşkesi iki yönde de uygulandı. Osmanlı diplomatik sonu, 3× hız ve karar öncesi yeniden yüklemeyle aynı son güne, kararlara ve bakiyeye ulaştı. Kampanyadan serbest oyuna geçişte ordu ve inşaat durumları korundu ve sonraki gün işlendi. [Kampanya koşu kaydı](campaigns.log)

| Rol | Sonuç yolu | Gün | Kapanış altını | Borç | Ticaret neti |
|---|---|---:|---:|---:|---:|
| Osmanlı | Mali / savunma başarısı | 48 | 1.060,12 | 0,00 | 0,00 |
| Osmanlı | Diplomatik başarı | 48 | 820,12 | 0,00 | 6,00 |
| Osmanlı | Kayıp | 48 | 944,12 | 0,00 | 0,00 |
| Sırbistan | Mali / savunma başarısı | 36 | 112,80 | 0,00 | 0,00 |
| Sırbistan | Diplomatik başarı | 36 | 198,40 | 0,00 | 4,00 |
| Sırbistan | Kayıp | 36 | 204,40 | 0,00 | 0,00 |

İki tam haritanın 121–365. günlerinde kesintisiz ve yeniden yüklenen kolların emir, bakiye, ordu, sahiplik, ilişki, savaş planı ve inşaat imzaları birebir eşleşti. Ülke değişimi AI hafızasını ve eski rolün operasyon planını temizledi. Simülasyonda verilmiş yürüyüş emirleri, savaş durumu ve bakiyeler dünya durumunda kaldı. Yeni oyun boş AI hafızası ve savaş plansız başladı. [Tekrar özeti](replays.csv) · [Günlük imzalar](replay-signatures.csv)

AppKit bu oturumda erişilebilir ekran bildirmedi. Ferman, savaş haberi ve barış teklifi gerçek SpriteKit penceresinde denenemedi. Mevcut harita, rozet gizliliği, odak, HUD ve ferman kontrolleri otomatik paket testlerinde çalıştı.

`swift build` başarılı. Normal test koşusunda 42 test geçti. Uzun koşular çıktı dizini verilerek ayrıca çalıştırıldı.
