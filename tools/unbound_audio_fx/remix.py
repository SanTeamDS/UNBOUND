"""Re-cut UNBOUND's original AFX1 PCM into game-ready mono layers. Run with numpy/scipy."""
import base64
import re
from pathlib import Path

import numpy as np
from scipy import signal

BANK = Path(__file__).resolve().parents[2] / "godot/game/audio_fx/bank"
RATE = 32000
rng = np.random.default_rng(81507)


def read(name):
    data = (BANK / (name + ".tres")).read_text("ascii")
    assert "mix_rate = 32000" in data and "stereo = false" in data
    raw = re.search(r'PackedByteArray\("([^"]+)"\)', data)[1]
    return np.frombuffer(base64.b64decode(raw), "<i2") / 32768.


sources = {name: read(name) for name in ("water", "leaves")}
for key in ("land", "knock", "scuff", "focus", "confirm", "gravel", "wood", "hard", "wet"):
    for i in range(2):
        sources[key + str(i)] = read(key + str(i))


def layer(key, start, gain, rate, lo, hi, length, attack=.002, tail=.025):
    src = sources[key] if key in sources else sources[key + str(variant % 2)]
    offset = rng.integers(0, len(src) - int(length * RATE * rate) - 1) if key in sources else 0
    n = min(len(mix) - int(start * RATE), round(length * RATE))
    t = np.arange(n) / RATE
    x = np.interp(t * RATE * rate + offset, np.arange(len(src)), src, right=0.)
    x = signal.sosfilt(signal.butter(2, (lo, hi), "bandpass", fs=RATE, output="sos"), x)
    env = np.minimum(1., np.minimum(t / attack, (t[-1] - t) / tail)).clip(0, 1)
    mix[int(start * RATE):int(start * RATE)+n] += x * env**1.5 * (gain / max(.001, abs(x).max()))


def resonate(freqs, decay):
    # Excite short panel modes with the actual impact. No baked-in room reverb.
    dry = mix.copy()
    for f in freqs:
        b, a = signal.iirpeak(f * rng.uniform(.96, 1.04), f * decay, fs=RATE)
        x = signal.lfilter(b, a, dry)
        mix[:] += .095 * x / max(.001, abs(x).max())


def render(name, duration, level, count=2):
    global mix, variant
    for variant in range(count):
        mix = np.zeros(round(RATE * duration))
        r = rng.uniform(.91, 1.09)
        if name == "latch":
            layer("confirm", 0, .6, .76*r, 350, 6000, .12)
            layer("wood", .035*r, .65, .67, 110, 1500, .19)
            layer("focus", .083*r, .5, .61, 800, 7000, .13)
            resonate([420, 810, 1370], .068)
        elif name == "shut":
            layer("scuff", 0, .32, .8, 60, 780, .14, .035)
            layer("knock", .052, .83, .67*r, 45, 600, .42)
            layer("land", .065, .52, 1.15, 42, 215, .28)
            layer("confirm", .064, .75, .7, 550, 6300, .13)
            layer("hard", .104, .28, .9, 150, 3000, .23)
            resonate([87, 136, 285, 706], .15)
        elif name == "crank":
            layer("confirm", 0, .7, .61, 200, 3200, .13)
            for i, t in enumerate([.027, .166, .284, .387, .477, .555]):
                layer("wood", t, .6, (.47+.07*i)*r, 54, 350, .145)
                layer("scuff", t, .27, 1.25, 830, 2300, .11)
            resonate([172, 503, 940], .082)
        elif name == "relay":
            layer("focus", 0, .8, .88*r, 800, 5400, .071)
            layer("wood", .009, .36, 1.36, 240, 850, .055)
        elif name == "wipe":
            layer("leaves", 0, .46, .74*r, 180, 1180, .34, .059, .16)
            layer("water", .025, .24, .81, 800, 3900, .26, .075, .12)
            layer("knock", .294, .21, 1.3, 80, 320, .09)
        elif name in ("cloth", "seat", "roll"):
            for t, weight in [(0, 1.), (.093*r, .6)]:
                layer("leaves", t, weight, .78*r, 410, 4100, .166, .04, .102)
            if name != "cloth":
                layer("knock", .095, .95, .65, 75, 660, .31)
                layer("leaves", .154, .7, .44*r, 200, 2000, .235, .066, .123)
            if name == "roll":
                layer("land", .265*r, 1.15, .81, 55, 390, .42)
                layer("gravel", .37*r, .54, .66, 420, 4300, .32)
                layer("leaves", .334, .82, .72, 180, 2800, .36, .061, .197)
        elif name == "grip":
            for t in (0, .035*r):
                layer("hard", t, .6, 1.45*r, 135, 1200, .115)
                layer("focus", t+.004, .36, .71, 900, 6000, .09)
            layer("scuff", .054, .49, .85, 460, 4700, .22)
        elif name == "slide":
            layer("gravel", 0, .48, .82, 200, 3300, .22)
            layer("leaves", .01, .62, .68*r, 620, 5500, .28, .03, .17)
            layer("scuff", .08, .5, .66, 110, 670, .28)
        elif name == "metal":
            layer("hard", 0, .76, .86*r, 90, 2600, .22)
            layer("confirm", .013, .42, .76, 630, 6400, .16)
            resonate([172, 318, 602, 1060, 2645], .225)
        elif name == "ice":
            layer("hard", 0, .86, 1.1, 80, 1940, .25)
            layer("gravel", .02, .44, 1.41*r, 1600, 9000, .2)
            layer("wet", .052, .24, 1.33, 680, 2600, .17)
        else:
            raise ValueError(name)
        mix = signal.sosfilt(signal.butter(2, 36, "highpass", fs=RATE, output="sos"), mix)
        mix[-640:] *= np.linspace(1., 0., 640)
        assert np.isfinite(mix).all() and abs(mix).max() > .001
        mix *= level / abs(mix).max()
        pcm = np.rint(mix * 32767).astype("<i2").tobytes()
        data = base64.b64encode(pcm).decode("ascii")
        (BANK / f"{name}{variant}.tres").write_text(
            '[gd_resource type="AudioStreamWAV" format=3]\n\n[resource]\n'
            f'format = 1\nmix_rate = {RATE}\ndata = PackedByteArray("{data}")\n',
            encoding="ascii", newline="\n")


for spec in [("latch", .29, .41), ("shut", .54, .56), ("crank", .73, .32),
             ("relay", .09, .185), ("wipe", .4, .115), ("cloth", .29, .12, 4),
             ("seat", .45, .29), ("roll", .76, .43), ("grip", .32, .43),
             ("slide", .38, .32), ("metal", .48, .46, 4), ("ice", .33, .45, 4)]:
    render(*spec)
