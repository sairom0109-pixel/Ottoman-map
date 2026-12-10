# 1877 haritasında ordu ikmali

**Serbest oyun.** Ana menüde **Yeni Oyun** ile girip ülke seçimi sırasında **1877** düğmesine basın. **Ülke Listesi** ve harita aynı 56 askerî bölgenin güncel sahibini seçer. Aşağıdaki 40 ülkenin her biri seçilebilir. Bir oyunda oyuncu bir ülkeyi, yapay zekâ kalan 39 ülkeyi yönetir.

**Kampanya.** **1877 Krizi** iki sabit başlangıç sunar. Osmanlı kampanyasında oyuncu `ottoman` olur ve diğer 39 ülkeyi AI yönetir. Sırbistan kampanyasında oyuncu `serbia` olur ve diğer 39 ülkeyi AI yönetir. Her iki kampanyada da yalnızca AI tarafından yönetilen ortak küme, bu iki ülke dışındaki 38 ülkedir. Kampanya sonundaki serbest oyun geçişi askerî dünya durumunu, ikmal merkezlerini ve stokları devralır. Kayıt yüklemede etkinleştirmeyi haritanın `historical` senaryo kimliği belirler.

## Haritada deneme

1. **Yeni Oyun → 1877 → Ülke Listesi → Oyuna Başla** yoluyla bir ülke seçin. Osmanlı ile Rumeli’de başlayıp Anadolu yönündeki hattı inceleyebilirsiniz.
2. Ordu rozetine tıklamak **Askerî Komuta** panelini açar. Vilayetteki kendi ordularınız panelde numaralarıyla ayrı ayrı seçilir.
3. **İkmal hattını göster** ile seçili ordunun yolunu açın. Panel, ara vilayetlerden hangisinin kaybının bütün alternatif yolları keseceğini gösterir. Merkezde duran ordunun yolu tek noktadır.
4. **Hareket Emri** ile haritaya dönün. Hedefin üstünde beklerken varıştaki günlük teslimatı, ihtiyacı ve diğer orduların toplam teslimatındaki değişimi okuyun. Sağ tıklamak emri verir. Tahmin güncel sahipliği ve mevcut kuvveti kullanır.
5. Merkeze bağlı, ordusuz bir dost vilayette **Alay Kur** ile ikinci orduyu oluşturabilirsiniz. Mevcut ordunun bulunduğu yerde kurulan alay o orduya eklenir. Britanya ile Kanada’da bir alay kurmak kopuk bölgeyi denemeye yarar.

## Günlük hesap

Her 100 asker günde bir erzak birimi tüketir. Merkezin günlük kapasitesi 20 ile merkez vilayet gelirinin dört katından büyük olanıdır. Aynı merkez önce bağlı orduların günlük ihtiyaçlarını karşılar. Kapasite yetmezse her ordu ihtiyacıyla orantılı pay alır. Artan kapasite stok doldurur. Günlük dolum sınırı yarım günlük ihtiyaç, azami stok beş günlük ihtiyaçtır. Başlangıç orduları dolu stokla, yeni kurulan ordular boş stokla başlar.

Hat askerî haritanın mevcut bağlantılarını kullanır. Ara vilayetlerin tamamını ordunun ülkesi kontrol etmelidir. Bağlı bir dost vilayetine komşu düşman vilayetine günlük ihtiyacın en fazla yarısı ulaşır. Kuşatmacı açığı taşınan stoktan karşılar. Düşman vilayeti daha ilerideki ordulara ikmal aktaramaz. Merkez işgal edilirse geri alınana kadar dağıtım durur. Günlük hesap hareket ve muharebeden sonra, kuşatma ilerlemesinden önce yapılır. Stok da tükenince takviye edilebilen asker sayısı azalır. İkmalsiz kuşatma normal ilerlemenin dörtte biriyle sürer. AI, varışta günlük ihtiyacın dörtte üçü karşılanamıyorsa veya açıkla iki günden az dayanabilecekse yürüyüşü bekletir. Savaş karar izinde `supplyHold`, ordu numarası ve hedef vilayet görünür.

## Başlangıç envanteri

Kimlikler gruplanmış tarihî atlastaki askerî bölgelere aittir. Merkez sütununda vilayet anahtarı ve kayıtta kullanılan sayısal kimlik bulunur. Her satır bir başlangıç ordusudur.

| Ülke | Ülke kimliği | Başlangıç merkezi | Kontrol edilen askerî bölgeler |
|---|---|---|---|
| Osmanlı İmparatorluğu | `ottoman` | `osmanli-rumeli` (10001) | `anadolu`, `osmanli-rumeli`, `suriye-levant`, `trablusgarp-ana`, `kibris`, `bagdat`, `hicaz`, `misir` |
| Rus İmparatorluğu | `russia` | `rusya-avrupa` (10007) | `rusya-avrupa`, `sibirya` |
| Avusturya-Macaristan | `austria-hungary` | `avusturya-macaristan` (10005) | `avusturya-macaristan` |
| Alman İmparatorluğu | `germany` | `alman-imparatorlugu` (10004) | `alman-imparatorlugu` |
| Britanya İmparatorluğu | `britain` | `britanya-irlanda` (10006) | `britanya-irlanda`, `britanya-hindistan`, `kanada`, `avustralya`, `yeni-zelanda` |
| Fransız Cumhuriyeti | `france` | `fransa` (10021) | `cezayir`, `fransa` |
| İtalya Krallığı | `italy` | `italya` (10020) | `italya` |
| İsveç-Norveç Birliği | `sweden-norway` | `isvec-norvec` (10027) | `isvec-norvec` |
| Danimarka Krallığı | `denmark` | `danimarka` (10026) | `danimarka`, `izlanda`, `gronland` |
| Hollanda Krallığı | `netherlands` | `hollanda` (10025) | `hollanda` |
| Belçika Krallığı | `belgium` | `belcika` (10024) | `belcika` |
| İsviçre Konfederasyonu | `swiss` | `isvicre` (10019) | `isvicre` |
| İspanya Krallığı | `spain` | `ispanya` (10022) | `ispanya`, `kuba` |
| Portekiz Krallığı | `portugal` | `portekiz` (10023) | `portekiz` |
| Yunanistan Krallığı | `greece` | `yunan` (10010) | `yunan` |
| Romanya Prensliği | `romania` | `romanya` (10011) | `romanya` |
| Sırbistan Prensliği | `serbia` | `sirbistan` (10009) | `sirbistan` |
| Karadağ Prensliği | `montenegro` | `karadag` (10008) | `karadag` |
| Tunus Beyliği | `tunisia` | `tunus` (10016) | `tunus` |
| Fas Sultanlığı | `morocco` | `fas` (10018) | `fas` |
| Kaçar İranı | `iran` | `iran` (10029) | `iran` |
| Afganistan Emirliği | `afghanistan` | `afgan` (10030) | `afgan` |
| Çing İmparatorluğu | `qing` | `cing` (10034) | `cing` |
| Japonya İmparatorluğu | `japan` | `japonya` (10032) | `japonya` |
| Joseon Krallığı | `joseon` | `joseon` (10033) | `joseon` |
| Siyam Krallığı | `siam` | `siyam` (10035) | `siyam` |
| Amerika Birleşik Devletleri | `usa` | `abd` (10036) | `abd` |
| Meksika Birleşik Devletleri | `mexico` | `meksika` (10038) | `meksika` |
| Brezilya İmparatorluğu | `brazil` | `brezilya` (10040) | `brezilya` |
| Arjantin Cumhuriyeti | `argentina` | `arjantin` (10042) | `arjantin` |
| Şili Cumhuriyeti | `chile` | `sili` (10043) | `sili` |
| Peru Cumhuriyeti | `peru` | `peru` (10048) | `peru` |
| Bolivya Cumhuriyeti | `bolivia` | `bolivya` (10049) | `bolivya` |
| Kolombiya Birleşik Devletleri | `colombia` | `kolombiya` (10051) | `kolombiya` |
| Ekvador Cumhuriyeti | `ecuador` | `ekvador` (10052) | `ekvador` |
| Venezuela Birleşik Devletleri | `venezuela` | `venezuela` (10053) | `venezuela` |
| Paraguay Cumhuriyeti | `paraguay` | `paraguay` (10050) | `paraguay` |
| Uruguay Cumhuriyeti | `uruguay` | `uruguay` (10041) | `uruguay` |
| Hawaii Krallığı | `hawaii` | `hawaii` (10054) | `hawaii` |
| Ryūkyū Krallığı | `ryukyu` | `ryukyu` (10055) | `ryukyu` |

## Kabul örnekleri

| Durum | Ölçülen sonuç |
|---|---|
| Osmanlı, çok cepheli ülke | 1.720 asker için Rumeli merkezinden günlük 17,2 birim. Anadolu’ya varış önizlemesi dost bağlantısından geçen bir yol buldu. |
| Sırbistan, küçük ülke | Belgrad’ın bulunduğu `sirbistan` bölgesinde 1.000 asker için günlük 10 birim teslim edildi. |
| Britanya, kopuk toprak | Kanada’da hesaplanan günlük teslimat sıfır. Britanya-İrlanda ile Kanada arasında Britanya kontrolünde kesintisiz bir askerî yol bulunmadı. |
| Kapasite ve bölünme | 20 birim kapasiteli merkezden 30 birim talep eden kuvvete 20 birim ulaştı. Aynı kuvvet iki eşit orduya bölündüğünde dağıtım 10 + 10 oldu. |
| Kesinti ve onarım | Üç vilayetlik hatta ara vilayetin kaybı teslimatı sıfırladı. Beş günlük stok tükendi. Bağlantı geri açıldığında 15 birim günlük ihtiyaç karşılandı, kalan 5 birim stoğa girdi. |
| Kayıt ve takvim | Eski 120. gün İsviçre kaydından ülke, sahiplik ve gün korunarak ikmal üretildi. Aynı kesintinin altıncı gününde 1× ve 3× hızdaki her ordunun stoğu eşitti. |
| Savaş | Stoksuz ve bağlantısız ordu takviye alamadı. Aynı kuşatmada stoklu ordu daha hızlı ilerledi. AI ikmal yüzünden duran yürüyüşü hedef vilayetle birlikte karar izine yazdı. |

Başlangıç verisi [1877 güç kataloğu](../../scenario_1877.json), [tarihî atlas](../../historical_geography_1877.json) ve [gerçek başlangıç kaydı](historical-start.json) üzerinden karşılaştırıldı. Tekrar çalıştırılabilir kontroller [ikmal testlerinde](../../Tests/ArmySupplyTests.swift), [harita testlerinde](../../Tests/MilitaryMapTests.swift) ve [kampanya devam testinde](../../Tests/CampaignTests.swift) bulunur.

**Derleme ve test ortamı.** Bu Mac’te `swift build` ve `swift test`, SwiftPM açılırken sistemdeki `llbuild.framework` içinde beklenen sembolü bulamadı. Oyun Swift 6.1.2 ve macOS 15.5 SDK ile doğrudan derlendi. Aynı oyun nesne koduna bağlanan Swift Testing koşusunda 10 takımdaki 44 test geçti. Paket kaynakları çalıştırılabilir dosyanın yanındadır. Canlı ana menü penceresinin açılışı bu oturumda AppKit servis bağlantısı nedeniyle doğrulanamadı.
