# Kaynaklar ve haklar

Oyunla dağıtılan veriler, yazı tipleri ve görseller.

| Öğe | Kaynak | Lisans / not |
|---|---|---|
| Kıyı, nehir, arazi örtüsü | Natural Earth | Kamu malı |
| 1877 sınırları | OpenHistoricalMap | CC0 |
| Kabartma (`Relief/`) | Mapzen / AWS Terrain Tiles (Terrarium) | Atıf gerekli: "Mapzen, AWS Terrain Tiles" ve alt kaynakları (SRTM, GMTED, ETOPO1) |
| Deniz derinliği (`ocean_depth.jpg`) | `generate_sea.swift` ile üretildi | Projenin kendi çizimi |
| Menü kapağı (`menu_cover.jpg`, 3840×2160) | Oyunun kendi harita çizimi (`zzCover` testi: `OTTOMAN_COVER=yol tools/build.sh test --filter zzCover`) | Projenin kendi çizimi; yukarıdaki harita verilerine dayanır |
| Yazı tipleri (`Fonts/`) | EB Garamond (Georg Duffner, Octavio Pardo), Cormorant Garamond (Christian Thalmann) | SIL Open Font License 1.1 (`Fonts/OFL-*.txt`) |
| Bayraklar | `Sources/MilitaryFlags.swift` içinde kodla çizildi | Projenin kendi çizimi |
| `firman_paper.png` | Bilinmiyor | **Denetlenmeli**: hakkı belirsizse yeniden üretilmeli |
| `menu_bg.jpg` | Bilinmiyor | Artık pakete girmiyor; klasörden silinebilir |
