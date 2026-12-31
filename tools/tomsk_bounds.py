"""Reproduce the T1 envelope from the archived OSM polygon. Requires pyproj."""
import json
from pathlib import Path

from pyproj import Geod, Proj

source = Path(__file__).resolve().parents[1] / "docs/tomsk-7261645.geojson"
feature = json.loads(source.read_text(encoding="utf-8"))
ring, = feature["geometry"]["coordinates"]
lon, lat = zip(*ring)
grid = Proj("+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84")
east, north = grid(lon, lat)
center = []
for axis in (east, north):
    lo, hi = min(axis), max(axis)
    center.append((lo + hi) / 2)
    print(f"{lo=:.6f} {hi=:.6f} span={hi-lo:.6f} center={center[-1]:.9f}")
print("center lon, lat", grid(*center, inverse=True))
print("area km^2", abs(Geod(ellps="WGS84").polygon_area_perimeter(lon, lat)[0]) / 1e6)
