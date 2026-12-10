# 1877 şehir bölgeleri

Paket, senaryodaki 40 kara sahibinin 56 askerî vilayetinde 241 şehir bölgesi içerir. Sayım oyuncunun ülke seçimine bağlı değildir. Harita 200 km ayrıntı eşiğine inince şehir konturları görünür. Bir şehir bölgesine tıklamak ilgili alanı vurgular ve bağlı vilayetin panelini açar. Savaş, hareket, ikmal ve gelir bu vilayetin kimliğiyle hesaplanır. Panel ve araç ipucu yöneticiyi güncel vilayet sahipliğinden okur. Kayıtta şehir bölgesinin kalıcı kimliği saklanır.

## Veri ve üretim

`scenario_1877.json` güç kataloğunu tanımlar. `historical_geography_1877.json`daki şehirler bir alt alan kaydına bağlıdır. `HistoricalAtlas.displayedRegions` birleştirilmiş grupları gösterir. `historical_shapes_1877.json` bu grupların kara halkalarını ve önceki iç çizgileri taşır. `MapScene` bu birleşik alanlardan askerî vilayetleri kurar. `MapBorderGeometry` kıyıyı, siyasi sınırları ve yakın görünümdeki iç çizgileri ayrı işler.

Şehir kataloğu, dönem atlasındaki yerlerden ve kaynaklı ek merkezlerden oluşturuldu. Kalıcı kimlikler katalogda bir kez verilir. Görünen ad, koordinat ve vilayetin güncel sahibi bu kimliğin parçası değildir. Tekrarlanan atlas girişleri ve aynı yerin yazım varyantları birleştirildi. Üretilen dosya merkez koordinatını, seçilebilir iç noktayı, vilayet anahtarını, kaynak kodunu, yöntemi ve halkaları birlikte taşır. [Şehir kataloğu](../../historical_city_centers_1877.json)

Gruplu vilayetlerde üretici, eski atlas alt alan maskelerini yayımlanan vilayetin kara şekli içinde yeniden kullanır. Birden fazla merkez varsa maske, enlem düzeltmeli yakınlık hücrelerine bölünür. Tek merkezli alanlarda bütün maske o şehre bağlanır. Birleştirme veya yuvarlamadan kalan alan yine aynı vilayetin merkezlerine dağıtılır. Uluslararası tarih çizgisi kesiminde boylamı 360° kaydırılmış merkez kopyalarıyla mesafe hesaplanır. Bu bölgeler şehir merkezli oyun alanlarıdır. Alt maske kullanımı, çizgiler için tarihî idari sınır iddiası anlamına gelmez. Günümüz idari sınırları bölücü olarak kullanılmadı.

Brezilya'nın üç merkezli ilk denemesinde Bahia bölgesi yaklaşık 4,30 milyon km², São Paulo bölgesi 3,75 milyon km² idi. 1868 imparatorluk atlası baz alınarak altı kara merkezi eklendi ve Brezilya dokuz bölgeye çıkarıldı. Şili ve Peru gibi atlasın tek merkez verdiği uzun alanlar da dönem kaynaklarıyla bölündü. [Brezilya 1868 atlası](https://bibliotecadigital.tse.jus.br/items/5673ff35-8b87-4128-9509-53db1a482cb0) · [Pissis 1875 Şili atlası](https://www.bibliotecanacionaldigital.gob.cl/visor/BND%3A334118) · [Paz Soldán 1865 Peru haritası](https://www.davidrumsey.com/luna/servlet/detail/RUMSEY~8~1~20562~570087%3AMapa-general-del-Peru-)

Kanada'nın batı ve iç bölgeleri için Victoria, Winnipeg ve dönem adıyla Fort Edmonton eklendi. ABD ve Rusya'nın uzak merkezleri için 1874 ABD atlası ve 1871 Asya Rusyası haritası kullanıldı. Kaynak listesi paketli veride de bulunur. [Winnipeg belediye arşivi](https://www.winnipeg.ca/people-culture/winnipegs-history) · [Kanada yer adları](https://natural-resources.canada.ca/maps-tools-publications/maps/geographical-names-canada/origin-names-canadas-provincial-territorial-capitals) · [Asher & Adams 1874](https://www.davidrumsey.com/luna/servlet/detail/RUMSEY~8~1~21056~600001%3AUnited-States%2C-Territories-) · [Asya Rusyası 1871](https://www.davidrumsey.com/luna/servlet/detail/RUMSEY~8~1~328272~90096764%3AKarta-Aziatskoy-Rossii)

## Ülke sayımı

| Ülke | Senaryo anahtarı | Vilayet | Şehir bölgesi |
|---|---|---:|---:|
| Osmanlı İmparatorluğu | `ottoman` | 8 | 71 |
| Rus İmparatorluğu | `russia` | 2 | 21 |
| Avusturya-Macaristan | `austria-hungary` | 1 | 10 |
| Alman İmparatorluğu | `germany` | 1 | 12 |
| Britanya İmparatorluğu | `britain` | 5 | 27 |
| Fransız Cumhuriyeti | `france` | 2 | 5 |
| İtalya Krallığı | `italy` | 1 | 4 |
| İsveç-Norveç Birliği | `sweden-norway` | 1 | 3 |
| Danimarka Krallığı | `denmark` | 3 | 3 |
| Hollanda Krallığı | `netherlands` | 1 | 1 |
| Belçika Krallığı | `belgium` | 1 | 1 |
| İsviçre Konfederasyonu | `swiss` | 1 | 1 |
| İspanya Krallığı | `spain` | 2 | 5 |
| Portekiz Krallığı | `portugal` | 1 | 1 |
| Yunanistan Krallığı | `greece` | 1 | 2 |
| Romanya Prensliği | `romania` | 1 | 5 |
| Sırbistan Prensliği | `serbia` | 1 | 2 |
| Karadağ Prensliği | `montenegro` | 1 | 1 |
| Tunus Beyliği | `tunisia` | 1 | 1 |
| Fas Sultanlığı | `morocco` | 1 | 1 |
| Kaçar İranı | `iran` | 1 | 3 |
| Afganistan Emirliği | `afghanistan` | 1 | 3 |
| Çing İmparatorluğu | `qing` | 1 | 7 |
| Japonya İmparatorluğu | `japan` | 1 | 2 |
| Joseon Krallığı | `joseon` | 1 | 2 |
| Siyam Krallığı | `siam` | 1 | 2 |
| Amerika Birleşik Devletleri | `usa` | 1 | 10 |
| Meksika Birleşik Devletleri | `mexico` | 1 | 2 |
| Brezilya İmparatorluğu | `brazil` | 1 | 9 |
| Arjantin Cumhuriyeti | `argentina` | 1 | 2 |
| Şili Cumhuriyeti | `chile` | 1 | 4 |
| Peru Cumhuriyeti | `peru` | 1 | 4 |
| Bolivya Cumhuriyeti | `bolivia` | 1 | 2 |
| Kolombiya Birleşik Devletleri | `colombia` | 1 | 3 |
| Ekvador Cumhuriyeti | `ecuador` | 1 | 2 |
| Venezuela Birleşik Devletleri | `venezuela` | 1 | 3 |
| Paraguay Cumhuriyeti | `paraguay` | 1 | 1 |
| Uruguay Cumhuriyeti | `uruguay` | 1 | 1 |
| Hawaii Krallığı | `hawaii` | 1 | 1 |
| Ryūkyū Krallığı | `ryukyu` | 1 | 1 |

Tek bölgeliler · Hollanda Krallığı, Belçika Krallığı, İsviçre Konfederasyonu, Portekiz Krallığı, Karadağ Prensliği, Tunus Beyliği, Fas Sultanlığı, Paraguay Cumhuriyeti, Uruguay Cumhuriyeti, Hawaii Krallığı, Ryūkyū Krallığı.

## Tıklanabilirlik ve aykırı örnekler

Ölçüm mevcut atlasın 1100 × 680 pt penceresi ve 115 km ölçek çubuğuyla yapıldı. Kamera seçilebilir iç noktaya getirildiğinde merkez çevresindeki 64 × 64 pt kare 2 pt aralıkla örneklendi. Alan sütunu kara içinde kalan 4 pt² hücrelerin toplamıdır. Açıklık, merkezin en yakın sınıra olan uzaklığıdır. HUD örtüşmeleri bu geometri ölçümüne dahil değildir. En-boy oranı, en büyük halkayı çevreleyen dikdörtgenin projeksiyondaki oranıdır. Fiziksel alan, lon/lat kenarlarının küresel integraliyle hesaplandı.

İlk geçişte çok dar görünen bazı kıyı merkezlerine, gerçek şehir koordinatı veri içinde korunarak daha içte bir seçim noktası verildi. Yakınlık düzeltmesi için önce gerçek noktaya yakın geçerli kara, sonra en çok 12 pt uzaklıkta daha açık bir nokta arandı. 100 noktada seçim noktası değişti. Bunların 89'u gerçek koordinata 15 km'den yakın. Orijinal noktası kendi hücresinin dışında olan 10 merkezin tamamı seçilebilir kara noktasına bağlandı. Reval, Antakya ve Pressburg gibi daha büyük farklar eski şematik vilayet geometrisi ile şehir koordinatı arasındaki farkı yansıtır. Kesin tarihî koordinat iyileştirmesi gerektiren bu farklar ölçüm dosyasında görülür.

| Örnek | Vilayet | Kara alanı km² | Kullanılabilir alan pt² |
|---|---|---:|---:|
| Aden | britanya-hindistan | 57,3 | 68 |
| Sakız | osmanli-rumeli | 1.374,5 | 692 |
| Midilli | osmanli-rumeli | 1.648,9 | 1068 |
| Fort Edmonton | kanada | 3.522.649,5 | 4096 |
| Yakutsk | sibirya | 3.467.427,2 | 4096 |
| Lhasa | cing | 3.446.472,0 | 4096 |

Aşağıdaki 19 bölge 8 pt'den az merkez açıklığı, 1.024 pt²'den az kullanılabilir alan veya 5:1'i aşan en-boy oranı nedeniyle işaretlendi. Ada, yarımada ve liman geometrilerinin bu eşiği aşması için kıyı genişletilmedi. Büyük Kanada ve Sibirya hücrelerinde kuzeydeki seyrek merkez dağılımı, büyük kara alanına karşın merkezde geniş tıklama alanı bırakıyor. Küçük adalarda şehir etiketi de seçimi açar.

| Şehir | Vilayet | Tıklama alanı pt² | Merkez açıklığı pt | Başlıca sınırlama |
|---|---|---:|---:|---|
| San Francisco | abd | 2048 | 4,88 | Kıyı veya iç su sınıra yakın |
| Sinop | anadolu | 1732 | 6,75 | Kıyı veya iç su sınıra yakın |
| Bahia | brezilya | 1704 | 6,92 | Kıyı veya iç su sınıra yakın |
| Bombay | britanya-hindistan | 1736 | 2,46 | Kıyı veya iç su sınıra yakın |
| Aden | britanya-hindistan | 68 | 2,05 | Dar kara parçası ve kıyı |
| Godthåb | gronland | 1620 | 5,78 | Kıyı veya iç su sınıra yakın |
| Honolulu | hawaii | 1128 | 7,58 | Kıyı veya iç su sınıra yakın |
| Reykjavík | izlanda | 1640 | 6,06 | Kıyı veya iç su sınıra yakın |
| Montréal | kanada | 3804 | 7,37 | Nehir ve ada geometrisi |
| Victoria | kanada | 1532 | 4,72 | Kıyı veya iç su sınıra yakın |
| Massava | misir | 220 | 1,50 | Dar kara parçası ve kıyı |
| Rodos | osmanli-rumeli | 1052 | 6,06 | Kıyı veya iç su sınıra yakın |
| Midilli | osmanli-rumeli | 1068 | 4,50 | Kıyı veya iç su sınıra yakın |
| Sakız | osmanli-rumeli | 692 | 7,26 | Dar kara parçası ve kıyı |
| Shuri | ryukyu | 544 | 5,48 | Dar kara parçası ve kıyı |
| Vladivostok | sibirya | 1944 | 4,50 | Kıyı veya iç su sınıra yakın |
| Wellington | yeni-zelanda | 1624 | 4,29 | Kıyı veya iç su sınıra yakın |
| Auckland | yeni-zelanda | 1948 | 3,94 | Kıyı veya iç su sınıra yakın |

## Geometrik doğrulama

Son paket, seçilebilir kara kapsamı için vilayet veya bölge çifti başına 0,000010 derece² toleransla doğrulandı. Bu eşik ekvatorda en çok yaklaşık 0,124 km²'ye karşılık gelir ve yüksek enlemlerde küçülür. Halka kesişimi denetiminde kenara dik 0,000001° toleransı kullanıldı. Alanı 0,000000000001 derece² altında kalan kesişim artıkları atıldı. En büyük açık 0,0000096215 derece², en büyük taşma 0,0000010451 derece², bir vilayet içindeki en büyük örtüşme 0,0000034321 derece² oldu.

Orijinal atlasın Hicaz–Mısır birleşiminde 0,0000141270 derece² örtüşme vardı. Üretilen şehir verisinde haritanın tıklama önceliği uygulandı ve bu küçük parça Mısır'a bağlandı. Düzeltilmiş vilayet maskelerindeki en büyük örtüşme 0,0000021948 derece². Kıyı ve delik sınırlarında kırpılan çizgiler açık segmentler olarak yazıldı. Doğrulayıcı denizde kalan çizgi uzunluğunu sıfır buldu. 20 delik halkası taşındı. Tolerans üstü boşluk, taşma, örtüşme veya halka kesişimi yok. Yinelenen kimlik, sahipsiz vilayet ve geçersiz seçim noktası yok. [Tüm şehir ölçümleri](olcumler.csv) · [Doğrulayıcı çıktısı](dogrulama.txt)

## Yeniden üretim

Proje kökünde, uyumlu macOS Swift araç zinciriyle çalıştırılır.

```zsh
swiftc -O generate_historical_geography.swift -o /tmp/ottoman-atlas-generator
/tmp/ottoman-atlas-generator --city-members /tmp/ottoman-city-members.json
swiftc -O generate_historical_cities.swift -o /tmp/ottoman-city-generator
/tmp/ottoman-city-generator /tmp/ottoman-city-members.json GraphicsBaseline/CityRegions/olcumler.csv
/tmp/ottoman-city-generator --validate GraphicsBaseline/CityRegions/olcumler.csv
```

Üyelik ve şehir bölgesi dosyaları çalışma sırasında çevrimiçi veriye ihtiyaç duymaz. Oyun, üretilmiş bölge dosyasını kendi kaynak paketinden okur.
