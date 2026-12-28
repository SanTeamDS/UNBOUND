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


def circles():
    for radius,speed in [(12,25),(16,30),(22,35),(30,40),(45,50)]:
        for sign in [1,-1]:
            yield dict(id=f"circle{radius}_auto_{sign}", radius=radius, entry=speed,gear=1,
                       replay=False,aids={},commands=[[sign,1,0,0]]*240)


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
    parser.add_argument("--handling",action="store_true")
    parser.add_argument("--steering",action="store_true")
    parser.add_argument("--circles",action="store_true")
    parser.add_argument("--lift",action="store_true",help="Reproduce 025519 lift-off with fresh and hot tires")
    parser.add_argument("--quick",action="store_true")
    args=parser.parse_args()
    out=args.out.resolve()
    items=list(handling_cases() if args.handling else steering_cases() if args.steering else lift_cases() if args.lift else circles() if args.circles else cases(args.live,args.linear))
    for item in items:
        item["baseline"]=args.baseline
        if args.pre_lift:
            item["pre_lift"]=True
        if args.previous:
            item["previous"]=True
    if args.quick:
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
    print(len(items),"cases",out)

if __name__=="__main__":
    main()
