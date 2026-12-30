"""Run from the repository root with Python 3.10+ and Godot 4.8 stable."""
import argparse, csv, json, math, os, statistics, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
KEYS = "abs tcs esc counter speed drift parking shift start split".split()
OFF = {"aid_"+k: 1 for k in KEYS}
PAIR = {k: 1 if k in ("aid_tcs","aid_esc") else 2 for k in OFF}
PROFILES = {"auto": {}, "no_tcs": {"aid_tcs":1}, "no_esc":{"aid_esc":1},
            "pair":PAIR, "no_counter": dict(PAIR,aid_counter=1), "off":OFF,
            "speed_only":dict(OFF,aid_speed=2)}
# Start from rest, apply recorded processed pedal and stick inputs at 15 Hz.
CLIPS = [("021356",13.6,25.4,"auto"),("021619",0,11.3,"no_tcs"),
         ("021942",11,20,"off"),("022059",36.6,41.2,"pair"),
         ("022221",31.6,53,"auto")]


def clips(live):
    yield from CLIPS
    if (live/"20261229_024806.csv").exists():
        yield "024806",0,69.6,"raw_steer"


def cases(live, linear=False):
    raw_steer = {"aid_counter":1, "aid_speed":1}
    if live:
        for stamp,start,end,profile in clips(live):
            aids = raw_steer if profile=="raw_steer" else PROFILES[profile]
            with (live/f"20261229_{stamp}.csv").open(encoding="utf-8-sig") as src:
                rows = [r for r in csv.DictReader(src) if start <= float(r["time_s"]) < end]
            if len(rows) != round((end-start)*15) or float(rows[0]["speed_kmh"]) >= 5:
                raise ValueError(f"{stamp}: invalid clip length or start speed")
            commands = []
            for i,r in enumerate(rows):
                if (abs(float(r["time_s"])-start-i/15) >= .001 or int(r["mode"]) != 3
                        or float(r["payload_kg"]) != 135 or r["vehicle"] != "Sport"
                        or any(int(r[k+"_enabled"]) != int(aids.get("aid_"+k) != 1)
                               for k in ("tcs","esc","counter","speed"))):
                    raise ValueError(f"{stamp}: unexpected sample {i}")
                cmd = [float(r[k+"_pct"])/100 for k in ("steer","throttle","brake","handbrake")]
                if linear and i:
                    # Only interpolate recorded axes. Never interpolate gear numbers.
                    prev = commands[-1][:4]
                    for tick in range(1,5):
                        commands.append([a+(b-a)*tick/4 for a,b in zip(prev,cmd)]+[int(r["gear"])])
                else:
                    commands.extend([cmd+[int(r["gear"])]]*4)
            yield dict(id="live_"+stamp,entry=0,gear=1,replay=True,aids=aids,commands=commands)
    for speed,gear in [(40,1),(65,2),(90,2),(130,4)]:
        for sign in [1,-1]:
            yield dict(id=f"lock{speed}_raw_{sign}",entry=speed,gear=gear,replay=False,
                       aids=raw_steer,commands=[[sign,1,0,0]]*180)
    for name,speed,turn,gas,duration in [
        ("launch",0,1,1,8),("straight",40,0,1,3),("arc",40,1,1,3),
        ("light",40,.5,.1,3),("small",40,.5,.2,3),("medium",40,.5,.35,3),
        ("step",65,.12,1,2),("lane",90,.23,.5,2),("lift",90,1,0,2),
        ("fast",90,1,1,2),("high",130,1,1,2),("coast",130,1,0,2),("sweep",160,1,.5,2),("slalom",35,1,1,8)]:
        for profile in PROFILES:
            if speed>100 and profile!="auto":
                continue
            if name in ("straight","lift","fast","slalom") and profile not in ("auto","pair","off"):
                continue
            for sign in ([1,-1] if turn else [1]):
                commands = []
                for i in range(duration*60):
                    steer = turn*min(1,(i+1)/12)
                    if name=="slalom":
                        steer = max(-1,min(1,math.sin(i*math.pi/80)*5))
                    if name=="lane" and i>=54:
                        steer = 0
                    commands.append([sign*steer,gas,0,0])
                yield dict(id=f"{name}_{profile}_{sign}",entry=speed,gear=1 if speed<=40 else 2 if speed<=90 else 4,
                           replay=False,aids=PROFILES[profile],commands=commands)


def lift_cases():
    # 025519 at 63.0 s, 15 Hz. Mirror tire history with the driver's commands.
    hot = [[89.89,.191813],[101.66,.215745],[166.74,.229203],[173.93,.242462]]
    for sign in [-1,1]:
        measured = hot if sign<0 else [hot[i] for i in (1,0,3,2)]
        for label,tires in [("fresh",[[20,0]]*4),("worn",[[20,w] for _,w in measured]),("hot",measured)]:
            for lock in [1,.5]:
                for no_drag in [False,True]:
                    commands = [[0,.29409,0,0,1]]*4 + [[0,.08769,0,0,1]]*4
                    for turn in [.13429,.51244]+[1]*20:
                        commands.extend([[sign*turn*lock,0,0,0,1]]*4)
                    yield dict(id=f"lift_{label}_{lock}_{int(no_drag)}_{sign}", entry=55,gear=1,
                               tires=tires,no_drag=no_drag,replay=True,aids=OFF,commands=commands)


def circles(unassisted=False):
    profile, aids, pedal, ticks = ("off", OFF, .5, 300) if unassisted else ("auto", {}, 1, 240)
    for radius,speed in [(12,25),(16,30),(22,35),(30,40),(45,50)]:
        for sign in [1,-1]:
            yield dict(id=f"circle{radius}_{profile}_{sign}", radius=radius, entry=speed,gear=1,
                       replay=False,aids=aids,commands=[[sign,pedal,0,0]]*ticks)


def arc_release_cases():
    # A recorded pedal schedule, independent of the vehicle's response.
    for case in circles(True):
        release = {16: 165, 22: 195}.get(case["radius"])
        if release is None:
            continue
        sign = case["commands"][0][0]
        case["id"] = case["id"].replace("circle", "release")
        case["commands"] = [[sign, .5 - .35 * min(1, max(0, (i-release+1)/12)), 0, 0]
                            for i in range(360)]
        yield case


def fast_circles():
    for radius, speed, gear in [(45, 50, 1), (65, 75, 2), (90, 90, 2), (130, 130, 4)]:
        for profile, aids, pedal in [("auto", {}, 1.), ("off", OFF, .5)]:
            for side in (-1, 1):
                yield dict(id=f"fast{radius}_{profile}_{side}", entry=speed, gear=gear,
                           radius=radius, fast_arc=True, replay=False, aids=aids, commands=[[side,pedal,0,0]]*420)


def steady_circles():
    for case in fast_circles():
        if case["radius"] == 130:
            yield dict(case, id=case["id"].replace("fast", "steady"), steady=True)


def verify_steady_circles(out):
    from compare_circles import sample
    traces = read_traces(out)
    cases, stations = sample(out)
    for case in cases:
        name = case["id"]
        rows = traces[name]
        end = stations[name, 90]
        if max(abs(r["kmh"] - case["entry"]) for r in rows) > 3:
            raise ValueError(f"{name}: speed controller left the comparison window")
        if end["peak_m"] > .05 * case["radius"] or end["beta_deg"] > 6:
            raise ValueError(f"{name}: missed steady arc {end}")
        print(f"{name}: peak {end['peak_m']:.2f} m, 90 deg in {end['time_s']:.3f} s")


def smoke_cases():
    for profile, aids in [("auto", {}), ("off", OFF)]:
        for steer in (.35, .50, 1.0):
            for gas in (0., .35):
                for side in (-1, 1):
                    commands = [[side*steer*min(1, (i+1)/18) if i < 180 else 0,
                                 gas if i < 180 else 0, 0, 0] for i in range(240)]
                    yield dict(id=f"smoke_{profile}_{steer}_{gas}_{side}", entry=60, gear=2,
                               replay=False, aids=aids, commands=commands)


def speed_turn_cases():
    for speed, gear in [(65, 2), (90, 2), (130, 4)]:
        for profile, aids in [("auto", {}), ("off", OFF)]:
            for level, turn in [("half", .5), ("full", 1.)]:
                for sign in [1, -1]:
                    commands = [[sign*turn*min(1, (i+1)/12, max(0, (90-i)/12)), .35, 0, 0]
                                for i in range(180)]
                    yield dict(id=f"speed{speed}_{profile}_{level}_{sign}", entry=speed, gear=gear,
                               replay=False, aids=aids, commands=commands)


def steering_cases():
    # Keep pedal and stick traces identical across chassis and steering choices.
    for name, speed, turn, gas in [("part",50,.5,.35), ("arc",50,1,1),
                                   ("hold",50,.5,.15), ("lane",90,.23,.5)]:
        for profile, level, grip, gravity in [
            ("mild",3,1,1), ("safe",3,1,1), ("auto",0,1,1), ("tcs",2,1,1), ("esc",2,1,1), ("counter",2,1,1), ("weak",2,1,1), ("raw",1,1,1), ("full",2,1,1), ("soft",3,1,1),
            ("tire",3,1.08,1), ("weight",3,1,1.05), ("both",3,1.08,1.05)]:
            for sign in [1,-1]:
                commands = [[sign*turn*min(1,(i+1)/12) if name!="lane" or i<54 else 0,
                             gas,0,0] for i in range(150)]
                aids = dict(OFF,aid_speed=level) if level else {}
                if profile in ("tcs","esc","counter"):
                    aids["aid_"+profile] = 2
                if profile in ("mild", "safe"):
                    aids["aid_tcs"] = 3 if profile=="mild" else 2
                if profile=="weak":
                    aids["aid_counter"] = 3
                yield dict(id=f"{name}_{profile}_{sign}", entry=speed, gear=1 if speed==50 else 2,
                           replay=False, aids=aids, grip_scale=grip,
                           gravity_scale=gravity, commands=commands)


def catch_cases():
    # Open-loop reaction-delay sweep. No saved game state or yaw feedback.
    for sign in [1,-1]:
        for delay in [24,30,36,42,48,54,60,66]:
            commands = []
            for i in range(210):
                if i < delay:
                    steer, gas = min(1,(i+1)/12), 1
                elif i < delay + 30:
                    steer, gas = -.74, .10
                else:
                    steer, gas = 0, .15
                commands.append([steer*sign,gas,0,0])
            yield dict(id=f"catch{delay}_off_{sign}",entry=50,gear=1,
                       replay=False,aids=OFF,commands=commands)


def handling_cases():
    for name, steer, gas in [("dry", .5, .35), ("wet", .4, .23), ("split", 0, .22),
                             ("power", .55, .65), ("lift", .55, .35)]:
        for profile, aids in [("off", OFF), ("traction",dict(OFF,aid_tcs=3)),
                              ("catch",dict(OFF,aid_counter=3)), ("esc",dict(OFF,aid_esc=3))]:
            for side in [1,-1]:
                surface = ["wet","dry"][::side] if name=="split" else ["wet" if name=="wet" else "dry"]*2
                commands = []
                for i in range(180):
                    turn = steer*side*min(1,(i+1)/12,max(0,(90-i)/12))
                    pedal = gas if i < (42 if name=="lift" else 90) else .08
                    commands.append([turn,pedal,0,0])
                yield dict(id=f"{name}_{profile}_{side}", entry=50, gear=1,
                           replay=False, aids=aids, commands=commands, surfaces=surface)


def summarize(out,items):
    groups = {c["id"]:[] for c in items}
    with (out/"ticks.csv").open() as f:
        for r in csv.DictReader(f):
            key = r.pop("case")
            groups[key].append({k:float(v) for k,v in r.items()})
    result = []
    for c in items:
        key = c["id"]
        z = groups[key]
        if len(z)!=len(c["commands"]) or any(i!=r["tick"] or not all(map(math.isfinite,r.values()))
                                              for i,r in enumerate(z)):
            raise ValueError(key)
        avg = lambda k: statistics.mean(r[k] for r in z)
        peak = lambda k:max(abs(r[k]) for r in z if r["kmh"]>10)
        result.append(dict(case=key,entry=z[0]["kmh"],exit=z[-1]["kmh"],beta=peak("beta"),
            yaw=sum(r["yaw"] for r in z)/60,x=z[-1]["x"],drive=avg("drive_nm"),
            launch_loss=avg("raw_nm")-avg("start_nm"),esc_loss=avg("start_nm")-avg("esc_nm"),
            tcs_loss=avg("esc_nm")-avg("tcs_nm"),tcs=avg("tcs"),use=peak("force_use"),
            opposed=sum(abs(r["steer"])>=.8 and r["steer"]*r["rack"]<0 for r in z),
            airborne=sum(r["contacts"]!=4 for r in z)))
    with (out/"summary.csv").open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames=result[0])
        w.writeheader()
        for row in result:
            w.writerow({k:round(v,4) if isinstance(v,float) else v for k,v in row.items()})


def read_traces(out):
    traces = {}
    with (out / "ticks.csv").open() as stream:
        for row in csv.DictReader(stream):
            traces.setdefault(row.pop("case"), []).append({k: float(v) for k,v in row.items()})
    return traces


def verify_unassisted(traces):
    for name,rows in traces.items():
        if any(r["contacts"] != 4 or r["force_use"] > 1.0001 or
               any(r[k] for k in ("tcs", "esc", "counter", "esc_brake", "tcs_brake")) or
               not r["raw_nm"] == r["start_nm"] == r["esc_nm"] == r["tcs_nm"]
               for r in rows):
            raise ValueError(f"{name}: contact or intervention")


def verify_off_circles(out):
    from compare_circles import sample
    traces = read_traces(out)
    verify_unassisted(traces)
    cases, stations = sample(out)
    for case in cases:
        name = case["id"]
        end = stations[name,90]
        if end["peak_m"] > .15 or end["beta_deg"] > 6 or end["kmh"] < case["entry"] + 12:
            raise ValueError(f"{name}: {end}")
        # The runner checks entry gear before issuing commands. Tick 0
        # already includes the first automatic shift at higher entry speeds.
        gears = [case["gear"]] + [r["gear"] for r in traces[name]]
        if gears[-1] != 2 or any(a > b for a,b in zip(gears,gears[1:])):
            raise ValueError(f"{name}: unexpected gear sequence")
        # Beyond the quarter turn this is a saturation test, not a lane target.
        rows = traces[name]
        peak = max(abs(r["beta"]) for r in rows)
        if peak > 18:
            raise ValueError(f"{name}: prolonged half-pedal slide {peak:.2f} deg")
    print("Unassisted circle checks passed through 90 degrees and five seconds of half pedal")


def verify_fast_circles(out):
    from compare_circles import sample
    traces = read_traces(out)
    cases, stations = sample(out)
    for case in cases:
        name = case["id"]
        rows = traces[name]
        if case["aids"] == OFF:
            verify_unassisted({name: rows})
        end = stations[name,90]
        if abs(rows[0]["kmh"]-case["entry"]) > 1 or end["beta_deg"] > 8:
            raise ValueError(f"{name}: entry or slide {end}")
        if end["kmh"] < case["entry"]:
            raise ValueError(f"{name}: lost speed {end}")
        if end["peak_m"] > .05*case["radius"]:
            if not case["aids"] and not case.get("previous") and case["radius"] in (90, 130):
                raise ValueError(f"{name}: left 5% corridor before 90 degrees, peak {end['peak_m']:.2f} m")
            print(f"{name}: outside 5% corridor by peak deviation {end['peak_m']:.2f} m")


def verify_smoke(out):
    traces = read_traces(out)
    for case in smoke_cases():
        name = case["id"]
        rows = traces[name]
        if case["aids"] == OFF:
            verify_unassisted({name: rows})
        if abs(rows[0]["kmh"]-60) > 1 or any(r["contacts"] != 4 for r in rows):
            raise ValueError(f"{name}: invalid entry or contact")
        for wheel in ("fl", "fr", "rl", "rr"):
            puffs = sum(r[wheel+"_smoke"] > 0 for r in rows)
            if puffs:
                raise ValueError(f"{name}: {wheel} emitted {puffs} puffs")
    print("60 km/h smoke checks passed")


def verify_speed_turn(out):
    traces = read_traces(out)
    measurements = []
    # Minimum travel heading at 1.5 s, half and full input respectively.
    floors = {65: ((18, 37), (31, 37)), 90: ((14, 27), (30, 28)),
              130: ((8, 15), (21, 19))}
    for case in speed_turn_cases():
        name, speed = case["id"], case["entry"]
        rows = traces[name]
        if len(rows) != len(case["commands"]) or any(
                r["tick"] != i or r["contacts"] != 4 or r["force_use"] > 1.001
                or not all(map(math.isfinite, r.values())) for i, r in enumerate(rows)):
            raise ValueError(f"{name}: invalid trace")
        off = case["aids"] == OFF
        if off:
            verify_unassisted({name: rows})
        # Direction of travel over the last 50 ms, independent of body yaw.
        side = math.copysign(1, case["commands"][0][0])
        a, b = rows[86], rows[89]
        course = math.degrees(math.atan2(side*(b["x"]-a["x"]), a["z"]-b["z"]))
        mid, end = [(rows[i]["x"], rows[i]["z"]) for i in (44, 89)]
        cross = abs(mid[0]*end[1]-mid[1]*end[0])
        if cross < 1e-6:
            raise ValueError(f"{name}: degenerate turn")
        radius = math.hypot(*mid)*math.hypot(*end)*math.dist(mid,end)/(2*cross)
        measurements.append((name, rows[0]["kmh"], b["kmh"], radius, course))
        peak = max(abs(r["beta"]) for r in rows)
        floor = floors[speed][off][abs(case["commands"][30][0]) == 1]
        if (course < floor or b["kmh"] < speed-12 or peak > (14 if off else 5)
                or abs(rows[-1]["yaw"]) > 3 or abs(rows[-1]["rack"]) > .1):
            raise ValueError(f"{name}: course {course:.2f}, peak slip {peak:.2f}, exit {b['kmh']:.2f}")
    with (out/"turns.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(["case","entry_kmh","kmh_1_5s","fit_radius_m","course_deg"])
        writer.writerows(measurements)
    print("Speed turn checks passed")


def verify_arc_release(out):
    traces = read_traces(out)
    verify_unassisted(traces)
    for case in arc_release_cases():
        name, radius = case["id"], case["radius"]
        rows = traces[name]
        side = case["commands"][0][0]
        if len(rows) != len(case["commands"]) or any(
                r["tick"] != i or not all(map(math.isfinite, r.values()))
                for i, r in enumerate(rows)):
            raise ValueError(f"{name}: incomplete trace")
        error = max(abs(math.hypot(radius-side*r["x"], r["z"])-radius) for r in rows)
        peak = max(abs(r["beta"]) for r in rows)
        if error > .65 or peak > 6 or abs(rows[-1]["beta"]) > 3 or rows[-1]["kmh"] < case["entry"]+10:
            raise ValueError(f"{name}: {error:.3f} m, peak {peak:.2f} deg, exit {rows[-1]['kmh']:.2f}")
        print(f"{name}: peak error {error:.3f} m, peak slip angle {peak:.2f} deg")


def verify_catch(out):
    traces = read_traces(out)
    verify_unassisted(traces)
    failures = []
    for case in catch_cases():
        name = case["id"]
        rows = traces[name]
        # Late corrections are a diagnostic of the limit, including spins.
        delay = next(i for i, cmd in enumerate(case["commands"]) if cmd[1] < 1)
        if delay > 42:
            continue
        if (max(abs(r["beta"]) for r in rows) >= 30 or rows[-1]["kmh"] < 45 or
                any(abs(r["beta"]) > 1 or abs(r["yaw"]) > 2 for r in rows[-30:])):
            failures.append((name, "recovery"))
        if name.endswith("_1"):
            mirror = traces[name[:-1]+"-1"]
            if any(abs(a["beta"]+b["beta"]) > .15 or abs(a["kmh"]-b["kmh"]) > .2
                   for a,b in zip(rows,mirror)):
                failures.append((name, "asymmetry"))
    if failures:
        raise ValueError(failures)
    print("Catch checks passed through 0.70 s")


def verify_handling(out):
    """Check the trajectory and the separate interventions at every physics tick."""
    traces = read_traces(out)
    failures = []
    for case in handling_cases():
        name = case["id"]
        maneuver, profile, side = name.split("_")
        z = traces[name]
        def check(ok, reason):
            if not ok:
                failures.append(f"{name}: {reason}")
        def peak(key):
            return max(abs(r[key]) for r in z)
        expected = [1.0 if s=="dry" else .72 for s in case["surfaces"]]
        check([z[3]["fl_mu"], z[3]["fr_mu"]] == expected, "surface")
        check(peak("force_use") <= 1.0001 and all(r["contacts"]==4 for r in z), "contact")
        check(peak("beta") < 7 and abs(z[-1]["beta"]) < 1 and abs(z[-1]["yaw"]) < 2, "recovery")
        check(z[-1]["kmh"] > (60 if maneuver in ("power","dry") else 52), "exit speed")
        if maneuver=="power":
            check(abs(sum(r["yaw"] for r in z)/60) > 37, "wide line")
        if profile != "traction":
            check(peak("tcs_brake")==peak("tcs")==0 and all(r["tcs_nm"]==r["esc_nm"] for r in z), "TCS off")
        if profile != "esc":
            check(peak("esc_brake")==peak("esc")==0 and all(r["esc_nm"]==r["start_nm"] for r in z), "ESC off")
        if profile != "catch":
            check(peak("counter")==0, "counter off")
        if maneuver=="power" and profile!="off":
            check(peak({"catch":"counter","traction":"tcs_brake","esc":"esc_brake"}[profile])>0, "inactive")
        if side=="1":
            mirror = traces[name[:-1]+"-1"]
            check(all(abs(r["beta"]+m["beta"]) < .15 and abs(r["kmh"]-m["kmh"]) < .2
                      for r,m in zip(z,mirror)), "asymmetry")
    if failures:
        raise ValueError(failures)
    print("Handling checks passed")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out",type=Path)
    parser.add_argument("--live",type=Path)
    parser.add_argument("--engine",type=Path,default=ROOT/"build/engine48/Godot_v4.8-stable_win64_console.exe")
    parser.add_argument("--linear", action="store_true", help="Interpolate live inputs between 15 Hz samples")
    revision=parser.add_mutually_exclusive_group()
    revision.add_argument("--baseline",action="store_true")
    revision.add_argument("--previous",action="store_true",help="Disable only the axle revision")
    revision.add_argument("--pre-lift",action="store_true")
    suite=parser.add_mutually_exclusive_group()
    suite.add_argument("--catch",action="store_true")
    suite.add_argument("--handling",action="store_true")
    suite.add_argument("--steering",action="store_true")
    suite.add_argument("--speed-turn",action="store_true")
    suite.add_argument("--smoke60",action="store_true")
    suite.add_argument("--fast-circles",action="store_true")
    suite.add_argument("--steady-circles",action="store_true",help="R130 near 130 km/h with pedal feedback")
    suite.add_argument("--circles",action="store_true")
    suite.add_argument("--circles-off",action="store_true",help="Half pedal on five radii with all aids off")
    suite.add_argument("--arc-release",action="store_true",help="Ease off while holding a long unassisted turn")
    suite.add_argument("--lift",action="store_true",help="Reproduce 025519 lift-off with fresh and hot tires")
    parser.add_argument("--quick",action="store_true")
    args=parser.parse_args()
    out=args.out.resolve()
    if args.steady_circles:
        items = list(steady_circles())
    elif args.fast_circles:
        items = list(fast_circles())
    elif args.smoke60:
        items = list(smoke_cases())
    elif args.speed_turn:
        items = list(speed_turn_cases())
    elif args.arc_release:
        items = list(arc_release_cases())
    elif args.circles or args.circles_off:
        items = list(circles(args.circles_off))
    elif args.catch or args.handling:
        items = list(catch_cases() if args.catch else handling_cases())
    elif args.steering or args.lift:
        items = list(steering_cases() if args.steering else lift_cases())
    else:
        items = list(cases(args.live,args.linear))
    for item in items:
        item["baseline"]=args.baseline
        if args.pre_lift:
            item["pre_lift"]=True
        if args.previous:
            item["previous"]=True
    if args.quick and not (args.handling or args.catch or args.circles_off or args.arc_release or args.speed_turn or args.smoke60 or args.fast_circles or args.steady_circles):
        items=[x for x in items if x["replay"] or x["id"].endswith("_auto_1") or x["id"]=="arc_pair_1"]
    out.mkdir(parents=True,exist_ok=False)
    (out/"cases.json").write_text(json.dumps(items))
    env=os.environ.copy()
    for key in ["APPDATA","HOME","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"]:
        env[key]=str(out/key)
        Path(env[key]).mkdir()
    subprocess.run([args.engine,"--headless","--path",ROOT/"godot","--fixed-fps","60",
        "--script","res://tests/physics/normal_autodrive.gd","--",out],env=env,check=True,timeout=420)
    summarize(out,items)
    if args.steady_circles:
        verify_steady_circles(out)
    if args.fast_circles:
        verify_fast_circles(out)
    if args.smoke60:
        verify_smoke(out)
    if args.speed_turn:
        verify_speed_turn(out)
    if args.arc_release:
        verify_arc_release(out)
    if args.circles_off:
        verify_off_circles(out)
    if args.catch:
        verify_catch(out)
    if args.handling:
        verify_handling(out)
    print(len(items),"cases",out)

if __name__=="__main__":
    main()
