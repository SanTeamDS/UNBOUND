#!/usr/bin/env python3
"""P3 deterministic counter-command check; not a Jolt/device performance test."""
from pathlib import Path
from types import SimpleNamespace
import argparse, ast, difflib, hashlib, itertools, json, math, re, subprocess

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
PATH = "godot/vehicles/unbound/core/VehicleController.gd"
PIN = "78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
SHA = "82410d2c930025c91e0cc50226191e0fe746c0088761a5165768ff7c822458c6"
GUARD = 'var p3_counter_strength := OS.get_cmdline_user_args().has("--unbound-p3-counter-strength")'
OLD = "\tcorrection = move_toward(correction, clampf(assist, -0.38, 0.38), dt * 2.4)"
NEW = '\t# Scale AFTER the cap, and scale slew as well: gentle stays proportional\n\t# at saturation and during slide reversal. Never scale the driver command.\n\tvar counter_gain := get_assist_strength("counter") if p3_counter_strength and counter_enabled else 1.0\n\tcorrection = move_toward(correction, clampf(assist, -0.38, 0.38) * counter_gain, dt * 2.4 * counter_gain)'
def change(src):
    assert src.count("var counter_enabled := true") == 1 and src.count(OLD) == 1
    return src.replace("var counter_enabled := true", "var counter_enabled := true\n"+GUARD).replace(OLD, NEW)

def move(a,b,v): return min(a+v,b) if a<b else max(a-v,b)
def clamp(v,a,b): return min(b,max(a,v))
def smooth(a,b,v):
    u=clamp((v-a)/(b-a),0,1)
    return u*u*(3-2*u)

# Evaluate only pinned local controller's scalar RHS; not a copy of the proposed
# algorithm. Fields outside this bounded slice, e.g. tyre loads, are not simulated.
def rhs(text, prefix):
    rows=[line.strip()[len(prefix):] for line in text.splitlines() if line.strip().startswith(prefix)]
    assert len(rows)==1, (prefix,rows)
    node=ast.parse(rows[0], mode="eval")
    for n in ast.walk(node):
        assert isinstance(n,(ast.Expression,ast.Call,ast.Load,ast.Name,ast.Constant,ast.BinOp,ast.Mult,ast.Add,ast.Sub,ast.UnaryOp,ast.USub,ast.Attribute,ast.IfExp,ast.BoolOp,ast.And)), type(n)
        if isinstance(n,ast.Attribute): assert isinstance(n.value,ast.Name) and n.value.id=="mode_profile" and n.attr=="countersteer"
        if isinstance(n,ast.Call): assert isinstance(n.func,ast.Name) and n.func.id in {"get_assist_strength","clampf","move_toward","smoothstep","absf","maxf"}
    return compile(node,"<pinned steering RHS>","eval")
def compile_slice(src):
    block=src.split("func _steer(",1)[1].split("\nfunc ",1)[0]
    assert "if counter_enabled:\n\t\tassist = " in block
    return rhs(block,"var slide := "), rhs(block,"assist = "), (rhs(block,"var counter_gain := ") if "var counter_gain :=" in block else None), rhs(block,"correction = ")
def tick(ops, enabled_flag, level, prior, dt,v,beta,yaw,hand,profile):
    lut=dict(absf=abs,maxf=max,clampf=clamp,smoothstep=smooth,move_toward=move,get_assist_strength=lambda _:level,mode_profile=SimpleNamespace(countersteer=profile),correction=prior,p3_counter_strength=enabled_flag,counter_enabled=level>0,dt=dt,speed=v,beta=beta,yaw=yaw,handbrake=hand)
    def calc(code): return eval(code,{"__builtins__":{}},lut)
    lut["slide"]=calc(ops[0]);lut["assist"]=calc(ops[1]) if level>0 else 0
    if ops[2] is not None: lut["counter_gain"]=calc(ops[2])
    return calc(ops[3])
def read_from_pin(name):
    return subprocess.check_output(["git","-C",str(REPO),"show",PIN+":"+name]).decode("utf-8").replace("\r\n","\n")

def main():
    args=argparse.ArgumentParser()
    args.add_argument("--emit", action="store_true",help="write new candidate.patch only (never apply)")
    cmd=args.parse_args()
    src=read_from_pin(PATH)
    assert hashlib.sha256(src.encode()).hexdigest()==SHA
    edited=change(src)
    patch="".join(difflib.unified_diff(src.splitlines(True),edited.splitlines(True),fromfile="a/"+PATH,tofile="b/"+PATH))
    if cmd.emit:
        with (HERE/"candidate.patch").open("x", encoding="utf-8", newline="\n") as f: f.write(patch)
    assert (HERE/"candidate.patch").read_bytes() == patch.encode()
    legacy=compile_slice(src); opt=compile_slice(edited)
    profiles={}
    for filename in ["RoadModes","TrackModes"]:
        t=read_from_pin("godot/vehicles/unbound/core/"+filename+".gd")
        for mode, value in re.findall(r'const (\w+) := \{\s*"falloff": [0-9.]+, "countersteer": ([0-9.]+)',t):profiles[mode]=float(value)
    assert set(profiles)=={"COMFORT","NORMAL","SPORT","DRIFT"}
    settings=read_from_pin("godot/lab/Settings.gd")
    assert '"По режиму","Выкл.","Полностью","Мягко"' in settings
    assert "0.5 if choice == 3 else 1.0" in src and "if not counter_enabled:\n\t\tcorrection = 0.0" in src
    assert "if key.begins_with(\"aid_\"):" in settings and "lab.car.set_assists(state)" in settings
    n=0
    for v,b,y,h,profile,dt in itertools.product([-10,0,3,7,10,24,52],[-.85,-.3,-.08,0,.08,.3,.85],[-1.2,0,.9],[0,.5,1],profiles.values(),[1/30,1/60,1/120]):
        args=(dt,v,b,y,h,profile)
        full=tick(legacy,False,1,0,*args)
        assert tick(legacy,False,.5,0,*args)==full, "baseline defect not reproduced"
        assert tick(opt,False,.5,0,*args)==full
        assert tick(opt,True,1,0,*args)==full
        assert tick(opt,True,0,0,*args)==0
        assert abs(2*tick(opt,True,.5,0,*args)-full)<1e-12
        if v<=3: assert full==0
        n+=1
    trace=[]
    old_soft=full=soft=0.0
    for i in range(84):
        beta=.8 if i<28 else (-.8 if i<56 else 0)
        args=(1/60,25,beta,0,0,profiles["COMFORT"])
        old_soft=tick(legacy,False,.5,old_soft,*args)
        full=tick(opt,True,1,full,*args)
        soft=tick(opt,True,.5,soft,*args)
        assert old_soft==full and abs(2*soft-full)<1e-12 and abs(soft)<=.19
        if i in (0,9,27,28,37,47,55,56,65,75,83):
            trace.append(dict(tick=i+1, full_rad=round(full,6), soft_rad=round(soft,6), old_soft_rad=round(old_soft,6)))
    x=.38
    for i in range(10):
        y=tick(opt,True,.5,x,1/60,25,.8,0,0,.8)
        assert 0<=x-y<=.0200000001 and y>=.19
        x=y
    assert abs(x-.19)<1e-12
    print(json.dumps({"scope":"pinned GDScript scalar expressions on deterministic host inputs; not measured vehicle motion, FPS or CPU","baseline":PIN,"sha256_source_lf":SHA,"sha256_candidate_lf":hashlib.sha256(edited.encode()).hexdigest(),"grid_vectors":n,"reversal_ticks":84,"live_full_to_soft_ticks":10,"raw_zero_crossing_trace":trace,"result":"PASS"},indent=2))
if __name__=="__main__": main()
