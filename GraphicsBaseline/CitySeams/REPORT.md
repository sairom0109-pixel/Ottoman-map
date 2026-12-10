# 1877 şehir sınırı denetimi

40 ülke, 56 vilayet ve 241 şehirde 163.846 kaynak halka kenarı tarandı. Eski ve yeni JSON karşılaştırmasında tek değişen alan `internalLinesByProvince`. Şehir kimlikleri, seçim noktaları, poligon halkaları ve bunları kullanan kayıt şeması aynı. Çizim verisi 682 parçadan 621 tekil kara aralığına geçti. Önceki çizimde karşılığı bulunmayan 35 aralık için konumlar ve şehir kimlikleri ayrı kaydedildi.

## Veri ve çizim

Üretici şehir halkalarını mevcut vilayet kara maskesiyle birlikte inceler. Aynı doğru üzerindeki kısmi eşleşmeleri uç noktalar eşit olmadığında da birleştirir. İki tarafı ayrı şehirlere düşen kara aralıklarını tek kez yayınlar. Son kontrolde her aralığın yüzde 15, 50 ve 85'inde oyunla aynı projeksiyon ve tıklama sıralaması kullanılır. Gerektiğinde çizgi aynı doğru üzerinde alt aralıklara ayrılır. Çizilen parçalar için maskenin dışında ölçülen toplam uzunluk 0°.

Ortak kenar eşleşme toleransı kaynak koordinatlarında 0,0000002° ve projeksiyonda 0,0000008 dünya birimi. Bu değer çok hassas koordinat yuvarlamalarını karşılar. Aynı çizginin ikinci kez çıkmasını önleyen üretim toleransı 0,000002°. Harita testinde projeksiyonda 0,001 birim ötede duran paralel kenar korunur. Üst sınır önceliği vilayet ve kıyı katmanına verilir. Fethedilen şehir dolgusunda ilave kontur kaldırıldı. Şehir çizgisinin mevcut 0,58 pt stili ve yakınlık geçişi korundu.

## Yeniden üretilebilir örnekler

Kamera merkezleri boylam, enlem sırasındadır. Yakın görünüm için 115 km ölçek çubuğunu kullanın.

| Şehirler | Kamera merkezi | Sonuç |
|---|---|---|
| Van `city-0048`, Mardin `city-0051` | 43,275397° D · 37,288880° K | Önceki çizimde eksik ortak aralık geri geldi |
| Adana `city-0040`, Diyarbekir `city-0050` | 37,871043° D · 37,029479° K | Ayrı uçlara bölünmüş ortak aralık geri geldi |
| Saraybosna `city-0001`, İşkodra `city-0015` | 19,588997° D · 43,626515° K | Eksik kısa ortak aralık geri geldi |

[Şehir bazında envanter](atlas.csv.edges.csv) · [Geri getirilen çizgi aralıkları](atlas.csv.restored.csv) · [Geometri denetimi](verification.log) · [Sabit kamera görselleri](screenshots/)

## Doğrulama sınırı

Envanterde 953,6651° toplam kenar uzunluğu kesin sınıflandırılamadı. Bu toplam, şehir halkalarındaki bütün parçalar üzerinden hesaplanan koordinat uzunluğudur ve bir eksik çizgi uzunluğu ölçümü değildir. Öne çıkan artıklar Çing, Rusya Avrupa, Brezilya ve Avustralya geometrilerindedir. Miras kalan vilayet maskelerinde sayısal örtüşmeler de var. Bu artıklar için yeni sınır uydurulmadı. Üretilmiş düz bölüm sınırları ve tarihî veri belirsizlikleri korunuyor. Bütün sınırların eksiksizliği bu veriyle kesinleştirilemedi.

609 çizgi orta noktasının iki yanında ve 241 şehrin seçim noktasında harita hit testi geçti. Kalan 12 yayınlanmış aralık dünya biriminde 0,000004 veya daha kısa olduğu için testin yan örnekleme eşiğinin altında. Su, ada, ortak kenar davranışı, sahiplik geçişi ve barış sonrası seçim kontrolleri geçti. Yedi ilgili test ve bir ekran dışı atlas görüntüsü testi başarılı. Görsel çıktılar macOS oyun penceresi yerine mevcut ekran dışı atlas çizicisinden alındı.

`swift build` ve `swift test` çalıştırıldı. Kurulu SwiftPM, `llbuild` sembolü uyuşmazlığıyla açılışta durdu. Oyun ve ilgili test yürütücüsü macOS 15.5 SDK ile doğrudan `swiftc` kullanılarak derlendi.
