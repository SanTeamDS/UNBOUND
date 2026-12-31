"""Bake offline Tomsk T2 grid (GLO-30, EGM2008): python tools/tomsk_elevation.py.
Requires numpy, scipy, pyproj and Pillow with libtiff. Original tiles: ignored build/ cache.
The grid's northwestern anchor, scale and orientation are from T1, not a new city bbox.
"""
import base64
import hashlib
import json
from pathlib import Path
import urllib.request
import zlib

import numpy as np
from PIL import Image
from pyproj import Proj
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "build/tomsk_t2/source"
DATA = ROOT / "godot/game/world/tomsk"
HASHES = {84: "efaa71928d2dd910c07fba54c8051c62a5e4cbdbd08ab0122225b5730e65aebe",
          85: "2fb24e36889a9b96e816510bf4f6882c51507944409dda05bd3553f7bd58cc20"}
SIZE = (19827.137455, 21293.931121)
CENTER = (-695.647442169, 0.156517623)
TILE, N, PAD = 500, 16, 8
ORIGIN_Y = 60.0  # metres EGM2008, NOT an arbitrary flat level for either river
proj = Proj("+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84")

def axis(length):
    n = int(np.ceil(length / TILE))
    chunks = [np.linspace(i*TILE, min((i+1)*TILE, length), N+1)[:-1] for i in range(n)]
    base = np.r_[*chunks, length] - length/2
    return np.r_[base[0]-np.arange(PAD,0,-1)*(base[1]-base[0]), base,
                 base[-1]+np.arange(1,PAD+1)*(base[-1]-base[-2])]

def tile(e):
    name = f"Copernicus_DSM_COG_10_N56_00_E{e:03d}_00_DEM"
    url = f"https://copernicus-dem-30m.s3.amazonaws.com/{name}/{name}.tif"
    path = CACHE / (name+".tif")
    if not path.exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(url, path)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != HASHES[e]:
        raise RuntimeError(f"Unexpected source digest: {path} {digest}")
    with Image.open(path) as im:
        assert im.size == (2400, 3600) and im.tag_v2[33922][3:5] == (e, 57.)
        assert np.allclose(im.tag_v2[33550][:2], (1/2400, 1/3600))
        assert tuple(im.tag_v2[34735][8:12]) == (1025,0,1,2)  # RasterPixelIsPoint
        return np.asarray(im, dtype=np.float32), {"name": name, "url": url, "sha256": digest}

def main():
    x, z = (axis(s) for s in SIZE)
    X,Z = np.meshgrid(x,z)
    lon,lat = proj(X+CENTER[0],CENTER[1]-Z,inverse=True)
    data = [tile(e) for e in HASHES]
    mosaic = np.concatenate([t[0] for t in data], axis=1)
    assert lon.min() >= 84 and lon.max() < 86 and lat.min() > 56 and lat.max() < 57
    raw = ndimage.map_coordinates(mosaic,[(57-lat)*3600,(lon-84)*2400],order=1,prefilter=False)
    assert np.isfinite(raw).all() and raw.min() > 0
    # Positive DSM spikes and narrow elevated objects only. Never fill valleys with roofs.
    # This is not a classified bare-earth survey; continuous canopy can persist.
    median = ndimage.median_filter(raw,size=3)
    opened = ndimage.grey_opening(median,size=(5,5))
    correction = np.maximum(0, median-opened-1.5)
    filtered = ndimage.gaussian_filter(median-correction,sigma=0.7)
    roi = np.s_[PAD:-PAD,PAD:-PAD]
    raw, filtered = raw[roi], filtered[roi]
    h = (np.round(filtered*10)/10).astype("<f4")
    assert h.shape == (43*N+1, 40*N+1)
    blob = base64.b64encode(zlib.compress(h.tobytes(order="C"),9)).decode("ascii")
    DATA.mkdir(parents=True, exist_ok=True)
    # Native Resource dependency: no untracked external file read at runtime or special export filter.
    (DATA/"TomskElevation.tres").write_text(
        '[gd_resource type="Resource" load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://game/world/tomsk/ElevationData.gd" id="1"]\n\n'
        '[resource]\nscript = ExtResource("1")\n'
        f'width = {h.shape[1]}\nheight = {h.shape[0]}\ncompressed = PackedByteArray("{blob}")\n',
        encoding="utf-8")
    info = {"dataset":"Copernicus DEM GLO-30 Public (2021 AWS release)", "tiles":[t[1] for t in data],
            "horizontal":"T1 local Transverse Mercator, WGS84; east +X, north -Z",
            "vertical":"EGM2008 orthometric metres; world Y = EGM2008 - 60 m; no vertical exaggeration",
            "size_m":SIZE,"center_en_m":CENTER,"dimensions_x_z":h.shape[::-1],
            "bounds_lon_lat_with_padding":[lon.min(),lat.min(),lon.max(),lat.max()],
            "source_min_max_m": [float(raw.min()),float(raw.max())],
            "game_min_max_m": [float(h.min()),float(h.max())],
            "delta_abs_m_p50_p95_p99":[round(float(v),3) for v in np.percentile(abs(raw-h),[50,95,99])],
            "data_sha256":hashlib.sha256(h.tobytes()).hexdigest()}
    (ROOT/"docs/tomsk-t2-sources.json").write_text(json.dumps(info,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(info,indent=2))

if __name__ == "__main__":
    main()
