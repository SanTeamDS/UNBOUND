"""Bake small *linear roughness* fields for the existing CC0 MakeHuman UVs.
No native mesh or restricted animation pack is read or redistributed.
Run from anywhere: python tools/author_character_finish.py [--check]
A change to the UV layouts requires repainting these fields, not just rebaking.
"""
from pathlib import Path
import base64
import sys

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "godot" / "native_assets" / "slice_human"


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def field(name, size):
    source = Image.open(ASSETS / (name + ".webp")).convert("RGB")
    rgb = np.asarray(source.resize((size, size), Image.Resampling.BOX), dtype=np.float64) / 255
    v, u = (np.indices((size, size), dtype=np.float64) + .5) / size
    r, g, b = np.moveaxis(rgb, -1, 0)
    luma = .2126 * r + .7152 * g + .0722 * b

    if name == "outfit":
        # In this specific CC0 atlas, blue islands below V=.54 are denim;
        # black/olive torso and sleeves are matte cloth; red stripes are the tie.
        denim = smooth(.006, .045, b-r) * smooth(.53, .59, v)
        tie = smooth(.015, .050, r-g) * (1-smooth(.53, .59, v))
        # Smooth variations across weave folds. Do not copy baked shadows to gloss.
        rough = .79 + .05 * denim - .17 * tie + .035 * (luma-.30)
    elif name == "boot":
        # Tread is the upper two mirrored brown islands; leather upper is below.
        sole = 1 - smooth(.28, .355, v)
        rough = .46 + .37 * sole + .07 * (1.0-luma)
    elif name == "skin":
        # Duplicated face lobes lie on the right, centered either side of V=.51.
        # Wide feathered fields; the anatomical distinction survives all mip levels.
        def oval(x, y, rx, ry):
            return np.exp(-2.2 * (((u-x)/rx)**2 + ((v-y)/ry)**2))
        forehead = oval(.817, .343, .115, .085) + oval(.817, .675, .115, .085)
        face = oval(.86, .51, .155, .235)
        # Face response is deliberately subtle; torso, ears and fingers stay satin.
        rough = .635 - .085 * forehead - .049 * face + .020 * (luma-.5)
    else:
        raise ValueError(name)
    return Image.fromarray(np.rint(255*np.clip(rough, 0, 1)).astype(np.uint8))


def serialize(image):
    """ImageTexture resource, ready without import. R8 linear UNORM + full mips."""
    width, height = image.size
    parts = [image.tobytes()]
    while image.width > 1 or image.height > 1:
        image = image.resize((max(1,image.width//2), max(1,image.height//2)), Image.Resampling.BOX)
        parts.append(image.tobytes())
    payload = base64.b64encode(b"".join(parts)).decode("ascii")
    return ('[gd_resource type="ImageTexture" load_steps=2 format=3]\n\n'
            '[sub_resource type="Image" id="Image_roughness"]\n'
            'data = {\n"data": PackedByteArray("' + payload + '"),\n'
            '"format": "Red8",\n"height": ' + str(height) + ',\n'
            '"mipmaps": true,\n"width": ' + str(width) + '\n}\n\n'
            '[resource]\nimage = SubResource("Image_roughness")\n')


def main():
    check = "--check" in sys.argv
    for name,size in (("skin",128),("outfit",128),("boot",64)):
        image = field(name, size)
        data = serialize(image).encode("ascii")
        path = ASSETS / (name + "_rough.tres")
        if check:
            if not path.is_file() or path.read_bytes() != data:
                raise SystemExit("non-reproducible: " + str(path))
        else:
            path.write_bytes(data)
        print(name, image.size, "range/255", image.getextrema(), "serialized bytes", len(data))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

