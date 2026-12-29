"""Compare CityRenderProbe logs and unmasked scene pixels from fixed-step runs."""
from pathlib import Path
from statistics import median
import sys

from PIL import Image, ImageChops


def report(folder, tag, configuration):
    rows = [[], [], []]
    for path in sorted(folder.glob(tag + "[0-9].log")):
        lines = path.read_text(encoding="utf-8-sig").splitlines()
        checks = [line.split() for line in lines if line.startswith("RENDER ")]
        stages = [line.split() for line in lines if line.startswith("CITY_STAGE ")]
        if ([row[1:3] for row in checks] != [["0", "857"], ["1", "886"], ["2", "887"]]
                or len(stages) != 3 or any("SCRIPT ERROR" in line or "SHADER ERROR" in line for line in lines)
                or any(float(row[3]) <= 0 or row[3] == row[4] for row in checks)
                or not any("CITY_END Готово" in line for line in lines)):
            print("invalid GPU samples:", path.name)
            continue
        signature = tuple(line for line in lines if line.startswith(("Godot Engine", "Vulkan ", "CITY_START ")))
        signature += tuple(stage[-1] for stage in stages)
        if configuration and signature != configuration[0]:
            raise ValueError(f"Different device, settings or lap distance in {path}")
        if not configuration:
            configuration.append(signature)
            print(*signature)
        for _, lap, n, *values in checks:
            stage = dict(field.split("=") for field in stages[int(lap)][2:])
            rows[int(lap)].append([float(v) for v in values + [stage["p50"], stage["p95"], stage["p99"]]])
    print(tag, "lap runs GPU50 GPU95 calls primitives wall50 wall95 wall99 GPU95 range")
    for lap, values in enumerate(rows):
        if not values:
            raise ValueError(f"No valid samples for {tag} lap {lap}")
        times = [r[1] for r in values]
        print(lap + 1, len(values), *(round(median(v), 3) for v in zip(*values)),
              round(min(times), 3), round(max(times), 3))


def compare(a, b):
    for lap in range(3):
        for index in range(4):
            compare_frame(a / f"{lap}-{index}.png", b)


def compare_frame(path, b):
    with Image.open(path) as first, Image.open(b / path.name) as second:
        if first.size != second.size:
            raise ValueError(f"Different capture size at {path}")
        diff = ImageChops.difference(first.convert("RGB"), second.convert("RGB"))
        # Wall-clock refresh affects speed, distance and the progress bar too.
        scale = min(first.width / 1280, first.height / 720)
        diff.paste((0, 0, 0), tuple(round(n * scale) for n in (36, 96, 380, 137)))
        r, g, blue = diff.split()
        hist = ImageChops.lighter(r, ImageChops.lighter(g, blue)).histogram()
        print(path.name, "changed", sum(hist[1:]), "above 2/255", sum(hist[3:]),
              "peak", max(i for i, count in enumerate(hist) if count))


if __name__ == "__main__":
    root = Path(sys.argv[1])
    configuration = []
    for name in sys.argv[2:]:
        report(root, name, configuration)
    for left, right in zip(sys.argv[2:], sys.argv[3:]):
        print(left, right)
        compare(root / left, root / right)
