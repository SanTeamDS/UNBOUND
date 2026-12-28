"""Mirrored open-loop power slides on the normal_autodrive dry pad."""
import csv
import hashlib
import json
import math
import os
import subprocess
import tempfile
from itertools import groupby
from pathlib import Path

import normal_autodrive as auto

AUDIT = auto.ROOT / "build/physics-audit"
ENGINE = auto.ROOT / "build/engine48/Godot_v4.8-stable_win64_console.exe"
RUNNER = "tests/physics/normal_autodrive.gd"
HZ = 60
TURN = 80


def case(side, power):
    phases = [(TURN, .68 * side, power), (137, -.52 * side, .10), (90, 0, .06)]
    commands = [[steer, gas, 0, 0, 1] for n, steer, gas in phases for _ in range(n)]
    label = "right" if side > 0 else "left"
    return dict(id=f"{label}_{power}", entry=50, gear=1, baseline=False,
                replay=True, aids=auto.OFF, commands=commands)


def run(out, items):
    (out / "cases.json").write_text(json.dumps(items))
    env = os.environ.copy()
    for key in ("APPDATA", "HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
        (out / key).mkdir()
        env[key] = str(out / key)
    subprocess.run([ENGINE, "--headless", "--path", auto.ROOT / "godot",
                    "--fixed-fps", str(HZ), "--script", "res://" + RUNNER, "--", out],
                   env=env, check=True, timeout=90)
    auto.summarize(out, items)  # checks tick order, count and finite values
    traces = {item["id"]: [] for item in items}
    with (out / "ticks.csv").open() as stream:
        for row in csv.DictReader(stream):
            traces[row.pop("case")].append({k: float(v) for k, v in row.items()})
    return traces


def evaluate(side, slide, control):
    angles = [-side * r["beta"] for r in slide]
    spans = [list(group) for active, group in groupby(
        range(len(slide)), key=lambda i: angles[i] >= 5) if active]
    span = max(spans, key=len, default=[])
    peak = max(angles)
    ref = max(abs(r["beta"]) for r in control)
    end = slide[-1]
    start = slide[-HZ-1]
    course = math.degrees(math.atan2(end["x"] - start["x"], start["z"] - end["z"]))
    beta = max(abs(r["beta"]) for r in slide[-HZ:])
    yaw = max(abs(r["yaw"]) for r in slide[-HZ:])
    low = min(r["kmh"] for r in slide)
    checks = {
        "entry": all(abs(rows[0]["kmh"] - 50) <= 1 for rows in (slide, control)),
        "state": all(r["gear"] == 1 and r["contacts"] == 4 and
                     not any(r[k] for k in ("hand", "brake", "counter", "tcs", "esc"))
                     for rows in (slide, control) for r in rows),
        "power": ref < 3 and any(i < TURN and slide[i]["gas"] >= .95 and
                                  max(slide[i]["rl_slip"], slide[i]["rr_slip"]) >= .2
                                  for i in span),
        "slide": len(span) >= 45 and 6 <= peak <= 35 and min(angles) > -5,
        "catch": any(side * slide[i]["rack"] < 0 for i in span),
        "speed": low >= 35 and end["kmh"] >= 40,
        "straight": beta <= 1 and yaw <= 2 and abs(course) <= 3,
    }
    failed = [name for name, ok in checks.items() if not ok]
    ticks = f"{span[0]}–{span[-1]}" if span else "—"
    at_peak = slide[angles.index(peak)]["kmh"]
    label = "Вправо" if side > 0 else "Влево"
    row = (f"| {label} | {ticks} | {len(span)/HZ:.3f} | {-side*peak:+.2f} | {ref:.2f} | "
           f"{slide[0]['kmh']:.2f} / {at_peak:.2f} / {low:.2f} / {end['kmh']:.2f} | "
           f"{beta:.3f} | {yaw:.3f} | {course:+.2f} | {end['x']:+.2f} | "
           f"{', '.join(failed) or 'PASS'} |")
    deep = any(all(a >= 10 for a in angles[i:i+HZ]) for i in range(len(angles)-HZ+1))
    return row, not failed, deep


def fingerprint():
    root = auto.ROOT / "godot"
    digest = hashlib.sha256()
    for path in [root / RUNNER, *sorted((root / "vehicles/unbound").rglob("*.gd"))]:
        digest.update(path.relative_to(root).as_posix().encode())
        digest.update(path.read_bytes())
    return digest.hexdigest()


def main():
    AUDIT.mkdir(parents=True, exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix="drift-", dir=AUDIT))
    sides = (1, -1)
    items = [case(s, g) for s in sides for g in (1, .1)]
    revision = fingerprint()
    traces = run(out, items)
    if revision != fingerprint():
        raise RuntimeError("Vehicle scripts changed during run. Repeat the test.")
    results = [evaluate(s, *(traces[case(s, g)["id"]] for g in (1, .1))) for s in sides]
    passed = all(ok for _, ok, _ in results)
    table = "\n".join(row for row, _, _ in results)
    report = f"""# Sport · Normal · OFF · сухая площадка · {'PASS' if passed else 'FAIL'}

Из корня проекта в Windows запустить `python -B tools/drift_recovery.py`.
Godot 4.8 stable, headless, 60 Гц. [Команды]({out.name}/cases.json) · [Телеметрия]({out.name}/ticks.csv).
SHA-256 раннера и скриптов vehicles/unbound при замере `{revision}`.

| Поворот | Тики заноса | Секунды | Пик β, ° | Контроль max abs β, ° | Вход / при пике / мин / выход, км/ч | Конец β max, ° | Конец yaw max, °/с | Курс, ° | Смещение X, м | Итог |
|---|---|---|---|---|---|---|---|---|---|---|
{table}\n\nГлубокий занос в обе стороны — {'PASS' if all(r[2] for r in results) else 'FAIL'}.

После разгона раннер отключает помощники. Первая передача, без тормоза и ручника.
Вправо на тиках 0–79 руль +68%, газ 100%. На 80–216 руль −52%, газ 10%.
На 217–306 руль по центру, газ 6%. Влево знаки руля зеркальные.
В контрольной паре меняется только начальный газ до 10%. Обратной связи нет.

Критерии для умеренного заноса в каждую сторону. Порог глубокого заноса (≥ 10° в течение секунды) оценивается отдельно.

- Оба заезда начинаются при 50 ± 1 км/ч. На каждом тике четыре контакта, первая передача, нулевые тормоза, counter, TCS и ESC.
- Самый длинный непрерывный участок с β ≥ 5° в сторону скольжения (в правом повороте β отрицателен) длится ≥ 45 тиков. Пик 6–35°, обратный занос < 5°. В контроле модуль β < 3°.
- На этом участке до сброса газа хотя бы один тик с газом ≥ 95% и пробуксовкой хотя бы одного заднего колеса ≥ 0,20. Рейка успевает повернуться против поворота ещё во время заноса.
- Скорость всегда ≥ 35 км/ч, на выходе ≥ 40. За последние 60 тиков максимумы модулей β ≤ 1° и скорости рыскания ≤ 2°/с. Отклонение курса по перемещению за секунду от оси −Z ≤ 3°. Проверяется выход параллельно исходной прямой, со смещением по X.
"""
    (AUDIT / "drift-run.md").write_text(report, encoding="utf-8")
    print(out, "PASS" if passed else "FAIL")
    return int(not passed)


if __name__ == "__main__":
    raise SystemExit(main())
