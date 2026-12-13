#!/usr/bin/env python3
"""OpenHistoricalMap (CC0) ülke kayıtlarından borders_1877.json üretir.

Kayıtlar tools/ohm_cache/ içine bir kez indirilir; sonraki çalıştırmalar ağ kullanmaz.
Her çizgi (way) bir kez sadeleştirildiği için komşu ülkeler aynı noktaları paylaşır.
"""
import json
import math
import pathlib
import subprocess
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / "tools" / "ohm_cache"
OUTPUT = ROOT / "borders_1877.json"
TOLERANCE = 0.004  # derece (~400 m)

# Sıra önceliktir: önce gelen alan, sonrakinden kırpılmaz.
# (anahtar, kapsadığı oyun bölgeleri, OHM kayıtları, [batı, güney, doğu, kuzey])
# Kutu, denizaşırı toprakların kaydı gereksiz yere değiştirmesini önler.
OUTLINES = [
    ("sirbistan", ["sirbistan"], [2952971], None),
    ("karadag", ["karadag"], [2857708], None),
    ("romanya", ["romanya"], [2746400], None),
    ("yunan", ["yunan"], [2855110], None),
    ("isvicre", ["isvicre"], [2798802], None),
    ("belcika", ["belcika"], [2797729], None),
    ("hollanda", ["hollanda"], [2883430], [3, 50, 8, 54]),
    ("danimarka", ["danimarka"], [2869935], [7, 54, 16, 58]),
    ("portekiz", ["portekiz"], [2959467], [-10, 36, -6, 43]),
    ("ispanya", ["ispanya"], [2860664], [-10, 35.9, 5, 44]),
    ("italya", ["italya"], [2696424], None),
    ("alman", ["prcc", "saksonya", "bavyera", "guney-alman"], [2691465], [5, 47, 24, 56]),
    ("avusturya", ["avusturya", "macar", "galicya"], [2692702], None),
    ("fransa", ["fransa"], [2696298], [-6, 41, 10, 52]),
    ("birlesik-krallik", ["britanya", "irlanda"], [2828388], [-11, 49.8, 2, 61]),
    ("isvec-norvec", ["isvec-norvec"], [2956665], [3, 55, 32, 72]),
    ("cezayir", ["cezayir"], [2690953], None),
    ("misir", ["misir"], [2690836], None),
    ("kibris", ["kibris"], [2979873], None),
    ("iran", ["iran"], [2694889], None),
    ("afgan", ["afgan"], [2822864], None),
    ("kuwait", ["kuwait"], [2840192], None),
    ("bahrain", ["bahrain"], [2848318], None),
    ("abu-dhabi", ["abu-dhabi"], [2848320], None),
    ("aden", ["aden"], [2848486], None),
    ("rusya", ["finlandiya", "lehistan", "rus-avrupa", "sibirya"], [2851276], None),
    # Tunus için OHM kaydı yok; üretici onu Osmanlı'dan önce şematik haliyle ayırır.
    ("osmanli", ["bosna", "tuna", "edirne", "selanik", "yanya", "rumeli", "dersaadet",
                 "cezayir-bahr", "girit", "hudavendigar", "aydin", "kastamonu", "ankara",
                 "konya", "adana", "sivas", "trabzon", "erzurum", "diyarbekir", "halep",
                 "sam", "bagdat", "hicaz", "trablusgarp", "bingazi"], [2979963], None),
    # Doğu ve Güney Asya. Küçükler büyüklerden önce.
    ("pondicherry", ["pondicherry"], [2961649], None),
    ("ryukyu", ["ryukyu"], [2890077], None),
    ("japonya", ["japonya"], [2961279], None),
    ("joseon", ["joseon"], [2694486], None),
    ("hindistan", ["britanya-hindistan"], [2848219, 2848313], None),
    ("siyam", ["siyam"], [2874875], None),
    # Yedişehir için OHM kaydı yok; üretici onu Çing'den önce şematik haliyle ayırır.
    ("cing", ["cing"], [2961277], None),
    # Amerika
    ("hawaii", ["hawaii"], [2874796], None),
    ("gronland", ["gronland"], [2870660], None),
    ("abd", ["abd"], [2874795], None),
    ("kanada", ["kanada"], [2831033, 2831205, 2828508], None),
    ("meksika", ["meksika"], [2841217], None),
    ("kuba", ["kuba"], [2841669], None),
    ("venezuela", ["venezuela"], [2842572], None),
    ("kolombiya", ["kolombiya"], [2848970], None),
    ("ekvador", ["ekvador"], [2848856], None),
    ("peru", ["peru"], [2851021], None),
    ("bolivya", ["bolivya"], [2860946], None),
    ("paraguay", ["paraguay"], [2863122], None),
    ("uruguay", ["uruguay"], [2802055], None),
    ("sili", ["sili"], [2949553], None),
    ("arjantin", ["arjantin"], [2863121], [-75, -50, -53, -20]),
    ("brezilya", ["brezilya"], [2860728], None),
]


def fetch(relation):
    path = CACHE / f"{relation}.xml"
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        # curl, sistem sertifikalarını kullanır (python.org kurulumunda eksik olabiliyor).
        data = subprocess.run(
            ["curl", "-sSf", "-m", "900", "--retry", "3", "--retry-delay", "20", "-A", "map-importer/1.0",
             "--data-urlencode", f"data=[timeout:600];relation({relation});(._;way(r);node(w););out;",
             "https://overpass-api.openhistoricalmap.org/api/interpreter"],
            check=True, capture_output=True).stdout
        # Yarım veya hatalı yanıtı önbelleğe yazma (Overpass hatayı <remark> ile bildirir).
        if ET.fromstring(data).find("remark") is not None:
            raise SystemExit(f"Overpass sorgusu tamamlanamadı: {relation}")
        path.write_bytes(data)
        print(f"indirildi {relation}: {len(data) / 1e6:.1f} MB", flush=True)
    return ET.parse(path).getroot()


def simplify(points, tolerance):
    """Uçları koruyan Douglas-Peucker."""
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        (ax, ay), (bx, by) = points[first], points[last]
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy)
        worst, index = 0.0, None
        for i in range(first + 1, last):
            px, py = points[i]
            distance = (abs(dx * (py - ay) - dy * (px - ax)) / length if length
                        else math.hypot(px - ax, py - ay))
            if distance > worst:
                worst, index = distance, i
        # Kapalı çizgide uçlar çakışır: şekil kaybolmasın diye en uzak nokta tutulur.
        if index is not None and (worst > tolerance or not length):
            keep[index] = True
            stack += [(first, index), (index, last)]
    return [p for p, wanted in zip(points, keep) if wanted]


def load(relation):
    root = fetch(relation)
    nodes = {n.get("id"): (float(n.get("lon")), float(n.get("lat"))) for n in root.iter("node")}
    ways = {w.get("id"): [n.get("ref") for n in w.findall("nd")] for w in root.iter("way")}
    target = next(r for r in root.iter("relation") if r.get("id") == str(relation))
    members = [(m.get("ref"), m.get("role")) for m in target.findall("member")
               if m.get("type") == "way" and m.get("role") in ("outer", "inner", "")]
    result = {}
    for ref, role in members:
        refs = ways.get(ref, [])
        if len(refs) < 2:
            continue
        points = simplify([nodes[r] for r in refs], TOLERANCE)
        result.setdefault("inner" if role == "inner" else "outer", []).append(
            (refs[0], refs[-1], points))
    return result


def assemble(segments, label):
    """Çizgileri uç düğümlerinden halkalara bağlar; kopuklukları en yakın uçla kapatır."""
    ends = {}
    for index, (start, end, _) in enumerate(segments):
        ends.setdefault(start, []).append(index)
        ends.setdefault(end, []).append(index)
    unused = set(range(len(segments)))
    chains = []
    for seed in range(len(segments)):
        if seed not in unused:
            continue
        unused.remove(seed)
        start, end, points = segments[seed]
        points = list(points)
        for _ in range(2):  # önce ileri, sonra ters yönden uzat
            while start != end:
                following = next((i for i in ends[end] if i in unused), None)
                if following is None:
                    break
                unused.remove(following)
                a, b, extra = segments[following]
                if a == end:
                    points += extra[1:]
                    end = b
                else:
                    points += extra[::-1][1:]
                    end = a
            start, end, points = end, start, points[::-1]
        chains.append((start == end, points))
    rings = [points[:-1] for closed, points in chains if closed]
    broken = [points for closed, points in chains if not closed]
    while broken:
        ring = broken.pop()
        while True:
            tail = ring[-1]
            options = [(math.dist(tail, ring[0]), None, False)]
            for i, other in enumerate(broken):
                options += [(math.dist(tail, other[0]), i, False),
                            (math.dist(tail, other[-1]), i, True)]
            gap, index, reverse = min(options, key=lambda option: option[0])
            if gap > 0.05:
                print(f"  {label}: {gap:.2f}° boşluk düz çizgiyle kapatıldı "
                      f"({tail[0]:.2f}, {tail[1]:.2f})")
            if index is None:
                break
            other = broken.pop(index)
            ring += other[::-1] if reverse else other
        rings.append(ring)
    return [r for r in rings if len(r) > 2]


def clip(ring, box):
    """Sutherland-Hodgman: halkayı kutuya kırpar."""
    west, south, east, north = box
    for axis, limit, sign in ((0, west, 1), (0, east, -1), (1, south, 1), (1, north, -1)):
        output = []
        for i, current in enumerate(ring):
            previous = ring[i - 1]
            inside = (current[axis] - limit) * sign >= 0
            if inside != ((previous[axis] - limit) * sign >= 0):
                t = (limit - previous[axis]) / (current[axis] - previous[axis])
                output.append(tuple(previous[k] + t * (current[k] - previous[k]) for k in (0, 1)))
            if inside:
                output.append(current)
        ring = output
        if not ring:
            break
    return ring


def area(ring):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1])) / 2


def main():
    outlines = []
    for key, members, relations, box in OUTLINES:
        rings = []
        for relation in relations:
            parts = load(relation)
            for role, direction in (("outer", 1), ("inner", -1)):
                for ring in assemble(parts.get(role, []), f"{key}/{role}"):
                    if box:
                        ring = clip(ring, box)
                    if len(ring) < 3:
                        continue
                    # Dış halkalar saat yönünün tersine, delikler saat yönünde.
                    if area(ring) * direction < 0:
                        ring = ring[::-1]
                    rings.append([[round(x, 5), round(y, 5)] for x, y in ring])
        outlines.append({"id": key, "members": members, "relations": relations, "rings": rings})
        print(f"{key}: {len(rings)} halka, {sum(map(len, rings))} nokta", flush=True)
    OUTPUT.write_text(json.dumps({
        "source": "OpenHistoricalMap, CC0 — https://www.openhistoricalmap.org",
        "date": "1877-01-01",
        "outlines": outlines,
    }, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"yazıldı {OUTPUT.name}: {OUTPUT.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
