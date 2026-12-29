"""Bake linear road material data. Run with Python, numpy, scipy and Pillow."""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter, map_coordinates

# 2:1 world projection in asphalt.gdshader. One texel = 4.4 cm.
W, H = 2048, 1024
ppm = W / 90
rng = np.random.default_rng(8149)
z, x = np.indices((H, W), dtype=np.float32) / ppm
x -= 45
z -= 25


def noise(metres):
    step = metres * ppm
    grid = rng.normal(size=(math.ceil(H / step)+2, math.ceil(W / step)+2))
    return map_coordinates(grid, [(z+25)/metres, (x+45)/metres], mode="nearest").astype("f")


grain = noise(.082)
coarse = noise(2.5)
variation = .5 + .13 * coarse + .085 * noise(.67) + .04 * grain
patch = np.zeros_like(x)
dirt = np.zeros_like(x)
# Supersample branching cracks to retain sub-texel widths in the mip chain.
fractures = Image.new("L", (W*3, H*3))
draw = ImageDraw.Draw(fractures)


def crack(cx, cz, angle, length, branch=False):
    points = []
    count = max(3, round(length / .105))
    drift = angle
    for _ in range(count):
        points.append(((cx + 45)*ppm*3, (cz + 25)*ppm*3))
        drift += .15 * (angle - drift) + rng.normal(0, .22)
        direction = drift + rng.normal(0, .42)
        cx += math.cos(direction)*.11
        cz += math.sin(direction)*.11
        if not branch and rng.random() < .095:
            crack(cx, cz, drift + rng.choice([-1, 1])*1.06, rng.uniform(.26, 1.15), True)
    draw.line(points, fill=174 if branch else 245, width=1 if branch else 2)


def stamp(cx, cz, a, b, angle, repair):
    # Work in a small bounding rectangle around each signed-distance decal.
    r = math.hypot(a, b) + .35
    i, j, k = round((cx+45)*ppm), round((cz+25)*ppm), math.ceil(r*ppm)
    box = np.s_[max(j-k, 0):j+k, max(i-k, 0):i+k]
    dx, dz = x[box]-cx, z[box]-cz
    u = dx*math.cos(angle) + dz*math.sin(angle)
    v = dz*math.cos(angle) - dx*math.sin(angle)
    if repair:
        edge = np.maximum(abs(u)-a, abs(v)-b) + .032*grain[box] + .04*coarse[box]
        patch[box] = np.maximum(patch[box], np.clip(.5-edge*11, 0, 1))
        dirt[box] -= .26*np.exp(-np.square(edge/.055))
    else:
        radius = np.hypot(u/a, v/b) + .24*grain[box] + .18*coarse[box]
        dirt[box] -= rng.uniform(.32,.68) * np.clip(1.15-radius, 0, 1)


# Road centre, orientation, usable half length, half width.
for cx, cz, yaw, length, width in [(0,13.5,0,43,5.47), (0,-20.3,0,43,4.32),
                                    (-23.42,-3.5,math.pi/2,12,4.92), (23.42,-3.5,math.pi/2,12,4.92)]:
    c, s = math.cos(yaw), math.sin(yaw)
    along = (x-cx)*c + (z-cz)*s
    across = (z-cz)*c - (x-cx)*s
    active = (abs(along) < length+1) & (abs(across) < width+.1)
    # Dust at the shoulder, polished pairs of wheel paths. Keep crossings clear.
    distance = width - abs(across)
    shoulder = np.clip(1-distance*1.35+.14*grain+.2*coarse,0,1)
    if yaw == 0:
        shoulder *= np.clip((abs(abs(x)-23.42)-4.5)*2,0,1)
    track = abs(abs(across)-width*.47)-.79 + .09*coarse
    dirt += active * (shoulder*.7 - .155*np.exp(-np.square(track/.29))*(1+.22*coarse))
    for n in range(round(length*1.6)):
        a, b = rng.uniform(-length,length), rng.uniform(-width+.35,width-.35)
        px, pz = cx+a*c-b*s, cz+a*s+b*c
        if n % 9 == 0:
            stamp(px,pz,rng.uniform(.52,1.8),rng.uniform(.32,.78),yaw+rng.normal(0,.045),True)
        elif n % 3 == 0:
            stamp(px,pz,rng.uniform(.2,.82),rng.uniform(.12,.38),yaw,False)
        else:
            crack(px,pz,yaw+rng.uniform(-math.pi,math.pi),rng.uniform(.65,3.8))

stamp(-10,15.2,.82,.39,.07,True)
stamp(-11.35,15.65,.42,.29,-.2,False)
crack(-11.8,14.2,.6,3.25)
crack(-9.7,15.5,1.2,1.55)
fissure = np.asarray(fractures, dtype="f").reshape(H,3,W,3).mean(axis=(1,3))/255
fissure = (fissure + .56*gaussian_filter(fissure,1.35)) * (1-.91*patch)
# R macro variation, G repair coverage, B signed dust/oil, A fracture coverage.
packed = np.stack((variation,patch,.5+.62*dirt,fissure), axis=-1)
target = Path(__file__).resolve().parents[1]/"godot/game/world/slice_district/textures/road_wear.png"
Image.fromarray(np.rint(np.clip(packed,0,1)*255).astype("uint8")).save(target)
