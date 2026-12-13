#!/usr/bin/env python3
"""Pack rivers and 1877 district lines into tools/geo_cache/lines.bin and rivers_1877.json.

lines.bin: repeated (uint8 kind: 1 river, 2 district; uint32 count; count * 2 float32 lon, lat).
"""
import json, os, struct, array

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "tools", "geo_cache")

def write(out, kind, points):
    if len(points) < 2:
        return
    flat = array.array("f", [value for point in points for value in point])
    out.write(struct.pack("<BI", kind, len(points)))
    flat.tofile(out)

rivers, seen = [], set()
with open(os.path.join(CACHE, "lines.bin"), "wb") as out:
    for name in ("ne_10m_rivers_lake_centerlines.geojson", "ne_10m_rivers_europe.geojson"):
        for feature in json.load(open(os.path.join(CACHE, name)))["features"]:
            geometry = feature["geometry"]
            if not geometry:
                continue
            parts = geometry["coordinates"] if geometry["type"] == "MultiLineString" else [geometry["coordinates"]]
            rank = feature["properties"].get("scalerank") or 9
            for part in parts:
                write(out, 1, part)
                if rank <= 6 and "Canal" not in (feature["properties"].get("featurecla") or ""):
                    rivers.append([[round(x, 3), round(y, 3)] for x, y, *_ in part])
    for level in ("4", "5", "6"):
        for way in json.load(open(os.path.join(CACHE, f"ohm_districts_{level}.json")))["elements"]:
            tags = way.get("tags", {})
            if way["id"] in seen or tags.get("maritime") == "yes" or tags.get("natural") == "coastline":
                continue
            seen.add(way["id"])
            write(out, 2, [(p["lon"], p["lat"]) for p in way.get("geometry", []) if p])
with open(os.path.join(ROOT, "rivers_1877.json"), "w") as out:
    json.dump({"source": "Natural Earth 1:10m rivers (public domain)", "rivers": rivers}, out, separators=(",", ":"))
print(len(seen), "district ways,", len(rivers), "rivers for display")
