# map2.1 · 1877 sınır aktarımı

Kullanıcının sağladığı OpenHistoricalMap `map2.1` ve önceki `map` XML dışa aktarımları birlikte okundu. Dosyalar kaynak olarak OpenHistoricalMap’i ve CC0 veri koşulunu belirtiyor. 1 Ocak 1877’de etkin ilişkiler kullanıldı.

| Bölge | Uygulanan geometri | Kaynak ilişki |
|---|---|---|
| İran–Osmanlı | Basra Körfezi’nden kuzeye uzanan 26 ortak sınır parçası | 2694889 · 2979963 |
| Mısır | Hidivlik halkaları, mevcut güney bölgeleriyle birleştirildi | 2690836 |
| Cezayir–Tunus | Yaklaşık 34,4°–36,99° K arasında izlenebilen doğu kesimi | 2690953 |
| Kuveyt | Kara ve ada halkaları | 2840192 |
| Bahreyn | Kara ve ada halkaları | 2848318 |
| Yunanistan | İkinci dosyayla aynı olduğu doğrulanan 1877 geometrisi | 2855110 |

Dörtgen çıkarmak için coğrafi sınır uydurulmadı. İran’ın kuzey ve güney birleşimleri, Cezayir–Tunus kesiminin güney ucu mevcut atlasla birleştirildi. İran ortak kenarındaki küçük çizim örnekleri 0,00012° toleransla sadeleştirildi. İki taraf aynı kenarı kullandı. Tüm yeni parçalar mevcut kara maskesine kırpıldı. Şehir seçim alanları, vilayet gelirinin kullandığı alanlar ve siyasi boyama güncel geometriye oturuyor. Eski kayıtlar için iki yeni bölgenin başlangıç sahibi ve hazine kaydı eklenir.

Trucial States kaydının 37 parçasından 27’si, İran dış çevresinin 135 parçasından 53’ü ve Cezayir dış çevresinin 23 parçasından 12’si dosyalarda eksik. Bu nedenle Arabistan’ın tamamı, İran’ın doğusu ve Cezayir’in batısı için tam aktarım yapılmadı. Mısır’ın güneyindeki önceki oyun bölgeleri korundu.

Geometri denetiminde 49 ülke, 67 vilayet ve 252 şehir var. Yayımlanan şehir çizgilerinin kara dışına taşması 0°. [Geometri sonuçları](geometri.log)

[İran batı sınırı](iran-bati.png) · [Mısır](misir.png) · [Kuveyt ve Bahreyn](korfez.png) · [Yunanistan](yunanistan.png) · [Cezayir–Tunus](cezayir-tunus.png)

Dört ilgili test geçti. Bunlar şehir seçimleri, sınırın iki yanı, önceki kayıtların açılması, ülke ve şehir listesi ile ekran dışı harita görüntülerini kapsar. Yerel SwiftPM `llbuild` uyuşmazlığı nedeniyle standart komutlar çalışmadı. Oyun ve testler doğrudan `swiftc` ile derlendi. [Test çıktısı](testler.log)
