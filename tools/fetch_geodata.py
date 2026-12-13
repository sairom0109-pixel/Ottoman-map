#!/usr/bin/env python3
"""Download open geodata used to draw city regions (no account, no personal data).

OpenHistoricalMap 1877 district lines (CC0), Natural Earth rivers (public domain)
and Mapzen Terrarium elevation tiles (AWS Open Data; attribution required).
"""
import concurrent.futures, os, subprocess, sys

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "geo_cache")
OVERPASS = "https://overpass-api.openhistoricalmap.org/api/interpreter"
RIVERS = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
TILES = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/5/{x}/{y}.png"

def fetch(url, name, *extra):
    path = os.path.join(CACHE, name)
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return
    subprocess.run(["curl", "-sSf", "--retry", "5", "--retry-all-errors", "-m", "900", "-A", "map-data-script",
                    *extra, url, "-o", path + ".part"], check=True)
    os.replace(path + ".part", path)

os.makedirs(os.path.join(CACHE, "tiles"), exist_ok=True)
for name in ("ne_10m_rivers_lake_centerlines.geojson", "ne_10m_rivers_europe.geojson"):
    fetch(RIVERS + name, name)
    print(name, flush=True)
with concurrent.futures.ThreadPoolExecutor(8) as pool:
    list(pool.map(lambda t: fetch(TILES.format(x=t[0], y=t[1]), f"tiles/{t[0]}_{t[1]}.png"),
                  [(x, y) for x in range(32) for y in range(3, 25)]))
print("tiles", flush=True)
# Finer elevation and Natural Earth land cover for the relief overlay (public domain).
os.makedirs(os.path.join(CACHE, "tiles6"), exist_ok=True)
with concurrent.futures.ThreadPoolExecutor(12) as pool:
    list(pool.map(lambda t: fetch(TILES.replace("/5/", "/6/").format(x=t[0], y=t[1]), f"tiles6/{t[0]}_{t[1]}.png"),
                  [(x, y) for x in range(64) for y in range(10, 46)]))
print("tiles6", flush=True)
# Zoom 7 for the close-up relief (100 km scale and closer).
os.makedirs(os.path.join(CACHE, "tiles7"), exist_ok=True)
with concurrent.futures.ThreadPoolExecutor(16) as pool:
    list(pool.map(lambda t: fetch(TILES.replace("/5/", "/7/").format(x=t[0], y=t[1]), f"tiles7/{t[0]}_{t[1]}.png"),
                  [(x, y) for x in range(128) for y in range(20, 92)]))
print("tiles7", flush=True)
fetch("https://naciscdn.org/naturalearth/50m/raster/NE1_50M_SR_W.zip", "landcover.zip")
print("landcover", flush=True)
# Countries and colonies of 1877, to fill the land the game does not play yet.
fetch(OVERPASS, "ohm_countries.json", "--data-urlencode", "data=[out:json][timeout:800][maxsize:1073741824];"
      'relation["boundary"="administrative"]["admin_level"~"^(2|3)$"](if: t["start_date"] < "1878" && '
      '(!is_tag("end_date") || t["end_date"] > "1877"));out geom qt;')
print("countries", flush=True)
for level in ("4", "5", "6"):
    query = ('[out:json][timeout:800][maxsize:1073741824];relation["boundary"="administrative"]'
             f'["admin_level"="{level}"](if: t["start_date"] < "1878" && '
             '(!is_tag("end_date") || t["end_date"] > "1877"));way(r);out geom qt;')
    fetch(OVERPASS, f"ohm_districts_{level}.json", "--data-urlencode", "data=" + query)
    print("level", level, flush=True)

# Khedivate of Egypt 1867-1899 (OpenHistoricalMap, CC0): gives the Egyptian Sudan of 1877.
fetch(OVERPASS, "ohm_extra.json", "--data-urlencode", "data=[out:json][timeout:600];relation(id:2690836);out geom;")
print("ohm extra", flush=True)
# Natural Earth countries and first-order regions (public domain) for states OpenHistoricalMap lacks in 1877.
fetch(RIVERS + "ne_50m_admin_0_countries.geojson", "ne_50m_admin_0_countries.geojson")
fetch(RIVERS + "ne_10m_admin_1_states_provinces.geojson", "ne_10m_admin_1_states_provinces.geojson")
print("natural earth admin", flush=True)
