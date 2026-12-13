#!/usr/bin/env python3
"""Outlines of 1877 states and colonies that the game does not play yet.

Reads tools/geo_cache/ohm_countries.json (OpenHistoricalMap, CC0) and writes
tools/geo_cache/scenery_raw.json for generate_scenery.swift. Earlier entries win overlaps.
"""
import json, os

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "geo_cache")
# (name, colour group, OpenHistoricalMap relation ids)
SURVEYED = [
    ("Gambiya", "britain", [2803502]), ("Sierra Leone", "britain", [2828775]), ("Altın Kıyısı", "britain", [2828425]),
    ("Lagos Kolonisi", "britain", [2828665]), ("Batı Griqualand", "britain", [2971778]), ("Natal", "britain", [2691742]),
    ("Oranje Özgür Devleti", "boer", [2691740]), ("Transvaal", "boer", [2691738]), ("Kap Kolonisi", "britain", [2828440]),
    ("Britanya Hondurası", "britain", [2807603]), ("Jamaika", "britain", [2834850]), ("Bahamalar", "britain", [2834851]),
    ("Britanya Guyanası", "britain", [2848104]), ("Boğazlar Yerleşimleri", "britain", [2848280]),
    ("Fransız Guyanası", "france", [2861194]), ("Fransız Koşinşinası", "france", [2920528]), ("Yeni Kaledonya", "france", [2874842]),
    ("Angola", "portugal", [2962057]), ("Mozambik", "portugal", [2698261]), ("Yeşil Burun Adaları", "portugal", [2962010]),
    ("Portekiz Timoru", "portugal", [2864415]), ("Filipinler", "spain", [2860736]), ("İspanyol Ginesi", "spain", [2860391]),
    ("Hollanda Doğu Hint Adaları", "netherlands", [2864437]), ("Surinam", "netherlands", [2884613]),
    ("Liberya", "green", [2828769]), ("Sokoto Halifeliği", "olive", [2869649]), ("Zengibar", "rose", [2831533]),
    ("Merina Krallığı", "violet", [2865803]), ("Maskat ve Umman", "rose", [2905974]), ("Nepal", "violet", [2893390]),
    ("Dai Nam (Vietnam)", "gold", [2920532]), ("Brunei", "olive", [2961070]), ("Sarawak", "rose", [2961078]),
    ("Guatemala", "olive", [2807642]), ("El Salvador", "violet", [2808164]), ("Honduras", "gold", [2808172]),
    ("Nikaragua", "green", [2871202]), ("Kosta Rika", "rose", [2808163]), ("Haiti", "violet", [2841719]),
    ("Dominik Cumhuriyeti", "gold", [2841713]), ("Buhara Emirliği", "green", [2961275]), ("Hive Hanlığı", "olive", [2851348]),
    ("Türkmen Boyları", "gold", [2958072]), ("Ruanda", "green", [2863642]), ("Burundi", "rose", [2863640]),
    ("Majerteen Sultanlığı", "gold", [2923110]), ("Hobyo Sultanlığı", "olive", [2923111]), ("Darül Kuti", "violet", [2918031]),
    # Senegal kıyısındaki yerel krallıklar (Fransız karakolları 1877'de yalnız kıyıdaydı).
    ("Kayor", "olive", [2879282]), ("Sine", "rose", [2879275]), ("Jolof", "gold", [2879271]),
    ("Bundu", "violet", [2879806]), ("Niani", "green", [2879807]), ("Wuli", "rose", [2879810]),
]
# OpenHistoricalMap'te 1877 kaydı olmayan devletler: Natural Earth'ün gerçek idari sınırlarından
# (ülke veya birinci düzey bölge). Oynanan topraklar ve yukarıdakiler sonradan çıkarılır.
NATURAL = [
    # OHM'deki Mısır Hidivliği (1867-1899) yalnız Mısır'ı kapsar. 1877'deki Mısır Sudanı (Darfur 1874,
    # Ekvatorya ve Bahrülgazal dahil) bugünkü Sudan ile Güney Sudan'a çok yakındır.
    ("Mısır Sudanı", "ottoman", [("Sudan", None), ("South Sudan", None)]),
    ("Burma Krallığı", "gold", [("Myanmar", None)]),          # Aşağı Burma İngiliz Hindistanı'ndadır
    ("Kamboçya", "violet", [("Cambodia", None)]),             # Battambang Siyam'dadır
    ("Gabon", "france", [("Gabon", None)]),
    ("Aşanti", "gold", [("Ghana", ["Ashanti", "Brong Ahafo"])]),
    ("Vaday Sultanlığı", "violet", [("Chad", ["Ouaddaï", "Wadi Fira", "Sila", "Batha", "Salamat", "Guéra"])]),
    ("Zulu Krallığı", "green", [("South Africa", ["KwaZulu-Natal"])]),  # Natal kolonisi çıkarılır
    ("Buganda ve Bunyoro", "violet", [("Uganda", "Central"), ("Uganda", "Western")]),
    ("Matabele Krallığı", "olive", [("Zimbabwe", ["Matabeleland North", "Matabeleland South", "Bulawayo"])]),
]
APPROXIMATE = []

relations = {e["id"]: e for name in ("ohm_countries.json", "ohm_extra.json")
             for e in json.load(open(os.path.join(CACHE, name)))["elements"]}
countries = json.load(open(os.path.join(CACHE, "ne_50m_admin_0_countries.geojson")))["features"]
provinces = json.load(open(os.path.join(CACHE, "ne_10m_admin_1_states_provinces.geojson")))["features"]

def polygons(geometry):
    parts = geometry["coordinates"] if geometry["type"] == "MultiPolygon" else [geometry["coordinates"]]
    out = []
    for polygon in parts:
        for index, ring in enumerate(polygon):
            ring = [[round(x, 4), round(y, 4)] for x, y in ring]
            area = sum(a[0] * b[1] - a[1] * b[0] for a, b in zip(ring, ring[1:] + ring[:1]))
            if (area < 0) == (index == 0):
                ring.reverse()  # dış halka saat yönünün tersine, delikler tersine
            out.append(ring)
    return out

def natural(parts):
    result = []
    for admin, which in parts:
        if which is None:
            features = [f for f in countries if f["properties"].get("ADMIN") == admin or f["properties"].get("admin") == admin]
        elif isinstance(which, str):
            features = [f for f in provinces if f["properties"].get("admin") == admin and f["properties"].get("region") == which]
        else:
            features = [f for f in provinces if f["properties"].get("admin") == admin and f["properties"].get("name") in which]
        assert features, (admin, which)
        for feature in features:
            result += polygons(feature["geometry"])
    return result

def rings(relation):
    """Join member ways end to end. Inner rings keep nonzero fill by opposite orientation."""
    result = []
    for role in ("outer", "inner"):
        ways = [[(p["lon"], p["lat"]) for p in m["geometry"] if p] for m in relation["members"]
                if m["type"] == "way" and m.get("role") in ((role, "") if role == "outer" else (role,)) and m.get("geometry")]
        ends = {}
        for i, way in enumerate(ways):
            ends.setdefault(way[0], []).append(i)
            ends.setdefault(way[-1], []).append(i)
        used = set()
        for i, way in enumerate(ways):
            if i in used:
                continue
            used.add(i)
            line = list(way)
            while line[0] != line[-1]:
                step = next((j for j in ends.get(line[-1], []) if j not in used), None)
                if step is None:
                    break
                used.add(step)
                line += ways[step][1:] if ways[step][0] == line[-1] else ways[step][-2::-1]
            if len(line) < 4:
                continue
            area = sum(a[0] * b[1] - a[1] * b[0] for a, b in zip(line, line[1:] + line[:1]))
            if (area < 0) == (role == "outer"):
                line.reverse()
            result.append([[round(x, 4), round(y, 4)] for x, y in line])
    return result

entries = [{"name": n, "group": g, "approximate": False, "rings": [r for i in ids for r in rings(relations[i])]}
           for n, g, ids in SURVEYED]
def smooth(points, passes=1):
    for _ in range(passes):
        points = [q for i, p in enumerate(points) for q in (
            (0.75 * p[0] + 0.25 * points[(i + 1) % len(points)][0], 0.75 * p[1] + 0.25 * points[(i + 1) % len(points)][1]),
            (0.25 * p[0] + 0.75 * points[(i + 1) % len(points)][0], 0.25 * p[1] + 0.75 * points[(i + 1) % len(points)][1]))]
    return [(round(x, 4), round(y, 4)) for x, y in points]

entries += [{"name": n, "group": g, "approximate": False, "rings": natural(parts)} for n, g, parts in NATURAL]

for name, group, outline in APPROXIMATE:
    outline = smooth(outline)
    area = sum(a[0] * b[1] - a[1] * b[0] for a, b in zip(outline, outline[1:] + outline[:1]))
    entries.append({"name": name, "group": group, "approximate": True,
                    "rings": [[list(p) for p in (outline if area > 0 else outline[::-1])]]})
json.dump(entries, open(os.path.join(CACHE, "scenery_raw.json"), "w"), ensure_ascii=False)
print(len(entries), "outlines;", [e["name"] for e in entries if not e["rings"]], "empty")
