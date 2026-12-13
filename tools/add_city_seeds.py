#!/usr/bin/env python3
"""Merge tools/city_seeds_1877.txt into historical_city_centers_1877.json.

Run from the project root. Earlier generated ids (city-1000 and up) are rebuilt.
A city is filed under the province whose outline contains it.
"""
import json, math, re

shapes = json.load(open("historical_shapes_1877.json"))["regions"]
catalog = json.load(open("historical_city_centers_1877.json"))

def inside(p, rings):
    x, y = p
    c = False
    for ring in rings:
        for i in range(len(ring)):
            a, b = ring[i], ring[i - 1]
            if (a[1] > y) != (b[1] > y) and x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0]:
                c = not c
    return c

def edge_distance(p, rings):
    x, y = p
    k = math.cos(math.radians(y))
    best = 1e9
    for ring in rings:
        for i in range(len(ring)):
            ax, ay = (ring[i - 1][0] - x) * k, ring[i - 1][1] - y
            bx, by = (ring[i][0] - x) * k, ring[i][1] - y
            dx, dy = bx - ax, by - ay
            d = dx * dx + dy * dy
            t = max(0, min(1, -(ax * dx + ay * dy) / d)) if d else 0
            best = min(best, math.hypot(ax + t * dx, ay + t * dy))
    return best

def km(a, b):
    return 111.32 * math.hypot((a[0] - b[0]) * math.cos(math.radians(a[1])), a[1] - b[1])

def source(province):
    if province in ("anadolu", "osmanli-rumeli", "suriye-levant", "bagdat", "hicaz", "kibris", "jabal-shammar"):
        return "ottoman"
    if province in ("alman-imparatorlugu",):
        return "germany"
    if province in ("avusturya-macaristan",):
        return "habsburg"
    if province in ("abd", "kanada", "meksika", "brezilya", "arjantin", "sili", "peru", "bolivya",
                    "kolombiya", "ekvador", "venezuela", "paraguay", "uruguay", "kuba"):
        return "americas"
    if province in ("cing", "yettishar", "japonya", "joseon", "siyam", "britanya-hindistan", "afgan", "iran", "sibirya"):
        return "asia"
    if province in ("misir", "trablusgarp-ana", "cezayir", "tunus", "fas", "ethiopia", "bornu", "dahomey",
                    "avustralya", "yeni-zelanda"):
        return "world"
    return "europe"

# Cities must stay large enough to fight over: minimum distance in km between city centres.
SPACING = {
    "anadolu": 175, "osmanli-rumeli": 165, "suriye-levant": 125, "bagdat": 170,
    "hicaz": 300, "misir": 240, "trablusgarp-ana": 330, "cezayir": 300, "iran": 330, "fas": 260,
    "alman-imparatorlugu": 220, "avusturya-macaristan": 220, "italya": 210, "fransa": 240,
    "britanya-irlanda": 220, "ispanya": 250, "rusya-avrupa": 420, "sibirya": 950, "kanada": 900,
    "abd": 600,
    "meksika": 450, "arjantin": 550, "peru": 450, "bolivya": 420, "kolombiya": 400, "venezuela": 350,
    "sili": 450, "isvec-norvec": 380, "siyam": 320, "brezilya": 700, "cing": 520, "britanya-hindistan": 450, "avustralya": 800,
}

# Arazi açıklığı: çöl ve kurak bozkırda şehirler büyük, nehir vadisinde küçük olur.
# tools/geo_cache/city_openness.txt satırları "lon lat açıklık" biçimindedir; üretmek için:
#   swiftc -O tools/city_openness.swift -o /tmp/openness
#   python3 tools/add_city_seeds.py --points | /tmp/openness > açıklıklar  (bkz. RAPOR.md)
import sys
entries = []
for line in open("tools/city_seeds_1877.txt", encoding="utf-8"):
    line = line.strip()
    if line and not line.startswith("#") and not line.startswith("["):
        for entry in filter(None, (part.strip() for part in line.split(";"))):
            name, lat, lon = re.fullmatch(r"(.+?) (-?[\d.]+) (-?[\d.]+)", entry).groups()
            entries.append((float(lon), float(lat)))
if "--points" in sys.argv:
    for lon, lat in entries:
        print(lon, lat)
    sys.exit(0)
openness = {}
for line in open("tools/geo_cache/city_openness.txt"):
    lon, lat, value = line.split()
    openness[(float(lon), float(lat))] = float(value)
rivers = [point for river in json.load(open("rivers_1877.json"))["rivers"] for point in river[::2]]

def size_factor(point):
    value = openness[(point[0], point[1])]
    near_river = any(abs(r[0] - point[0]) < 0.4 and abs(r[1] - point[1]) < 0.3 and km(point, r) < 22 for r in rivers)
    # Yeşil ve sulak yer 0,85; derin çöl 3 kat aralık (vilayet aralığına göre).
    factor = 0.85 + 2.15 * max(0.0, min(1.0, (value - 0.1) / 0.55))
    if near_river:
        factor = 0.85 + (factor - 0.85) * 0.4
    return factor

seeds = [s for s in catalog["seeds"] if not (s["id"].startswith("city-") and int(s["id"][5:]) >= 1000)]
number, section, added, duplicate, moved, lost = 1000, None, 0, 0, [], []
for line in open("tools/city_seeds_1877.txt", encoding="utf-8"):
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    if line.startswith("["):
        section = line.strip("[]")
        continue
    for entry in filter(None, (part.strip() for part in line.split(";"))):
        name, lat, lon = re.fullmatch(r"(.+?) (-?[\d.]+) (-?[\d.]+)", entry).groups()
        point = [float(lon), float(lat)]
        province = section if section in shapes and inside(point, shapes[section]) else None
        if province is None:
            province = next((k for k, rings in shapes.items() if inside(point, rings)), None)
            near = section in shapes and edge_distance(point, shapes[section]) < 0.35
            if near:
                province = section  # harbour just off the simplified coast
            if province is None:
                lost.append(f"{name} [{section}]")
                continue
            if province != section:
                moved.append(f"{name}: {section}->{province}")
        number += 1  # ids follow the list position, so changing the spacing never renames a city
        spacing = SPACING.get(province, 220) * size_factor(point)
        # A small country still gets a second and third city to fight over.
        if sum(s["province"] == province for s in seeds) < 3:
            spacing = min(spacing, 90)
        if any(km(point, s["coordinate"]) < spacing or (s["name"] == name and s["province"] == province) for s in seeds):
            duplicate += 1
            continue
        added += 1
        seeds.append({"id": f"city-{number}", "name": name, "member": province, "province": province,
                      "coordinate": point, "zoom": 11, "source": source(province)})

catalog["seeds"] = seeds
with open("historical_city_centers_1877.json", "w", encoding="utf-8") as out:
    json.dump(catalog, out, ensure_ascii=False, separators=(",", ":"))
print(f"added {added}, skipped as too close {duplicate}, total {len(seeds)}")
print("moved", "; ".join(moved))
print("lost", "; ".join(lost))
