"""Scoped Windows runner. Validate with --mode validate; no repo writes outside QA/P4.
Headless validates behavior but not phone or rendering FPS. All files are append-only."""
import argparse, ctypes, datetime as dt, json, os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path
from ctypes import wintypes as W
from analyze import analyze
from generate import BASE,HERE,ROOT,git

def cpu_seconds(process):
    kernel=ctypes.WinDLL("kernel32",use_last_error=True)
    fn=kernel.GetProcessTimes
    fn.argtypes=[W.HANDLE]+[ctypes.POINTER(W.FILETIME)]*4; fn.restype=W.BOOL
    fields=[W.FILETIME() for _ in range(4)]
    if not fn(W.HANDLE(process._handle),*[ctypes.byref(x) for x in fields]): raise ctypes.WinError(ctypes.get_last_error())
    return sum((x.dwHighDateTime<<32)+x.dwLowDateTime for x in fields[2:])*1e-7

def meter_project(tmp):
    # Source-only minimal, pinned test project. No editor import, city assets or
    # primary checkout edits. Omit the unreachable view preload in headless.
    import io, zipfile
    dest=Path(tmp)/"source-only"; dest.mkdir()
    with zipfile.ZipFile(io.BytesIO(git("archive","--format=zip",BASE,"godot/project.godot","godot/vehicles/unbound/core","godot/game/interaction/VehicleAdapter.gd"))) as z:
        for name in z.namelist():
            if not name.startswith("godot/") or Path(name).is_absolute() or ".." in Path(name).parts:
                raise RuntimeError("Unexpected archived path")
        z.extractall(dest)
    for check in (True,False):
        cmd=["git","apply","--no-index","--whitespace=error-all"]+(["--check"] if check else [])+[str(HERE/"p4_diagnostic_meter.patch")]
        subprocess.run(cmd,cwd=dest,check=True)
    wrapper=(HERE/"run_fixture.gd").read_text(encoding="utf-8")
    view='const VIEW = preload("res://vehicles/unbound/view/VehicleView.gd")'
    if wrapper.count(view)!=1: raise RuntimeError("Headless diagnostic fixture drift")
    wrapper=wrapper.replace(view,'var VIEW: Script # headless only; no visual asset cache/import')
    fixture=dest/"run_meter.gd"; fixture.write_text(wrapper,encoding="utf-8")
    return dest/"godot",fixture

def hazard_fixture(tmp):
    # Same gate and parked cars, new stimuli in place of near-focus/native-hit
    # already covered by the base fixture. Never alter the timing workload.
    wrapper=(HERE/"run_fixture.gd").read_text(encoding="utf-8")
    replacements={
       "initial_position = b.global_position; focus=b.global_position; next_stage()":
       "initial_position = b.global_position; cars[2].apply_central_impulse(Vector3.LEFT*cars[2].mass*1.5); next_stage()",
       'if b.sleeping or b.can_sleep: failures.append("did not wake on near focus")':
       'if b.sleeping or b.can_sleep or b.global_position.distance_to(cars[2].global_position)<5.0: failures.append("did not wake before an approaching vehicle made contact")',
       'b.apply_central_impulse(Vector3.RIGHT*b.mass*2.0); next_stage()':
       'b.wheels[0].condition.temperature_c = 42.0; next_stage()',
       'if b.sleeping or b.linear_velocity.length()<0.1: failures.append("Jolt external impact did not wake/move")':
       'if b.sleeping or b.can_sleep or b.wheels[0].condition.temperature_c>=42.0: failures.append("heated tire did not wake car and continue thermal integration")',
       'floor_shape.set_deferred("disabled",true); next_stage()':
       'b.road_wetness=0.25; next_stage()',
       'if b.sleeping or b.global_position.y >= initial_position.y-0.01: failures.append("support loss left car in air")':
       'if b.sleeping or b.can_sleep: failures.append("wet road failed to disable rest optimization")',
    }
    for old,new in replacements.items():
        if wrapper.count(old)!=1: raise RuntimeError("Base scenario changed; review hazard profile")
        wrapper=wrapper.replace(old,new)
    fixture=Path(tmp)/"run_hazards.gd"; fixture.write_text(wrapper,encoding="utf-8")
    return fixture

def run(args):
    if git("rev-parse","HEAD").decode().strip()!=BASE or git("status","--porcelain","--","godot").strip():
        raise SystemExit("Current main differs from pinned physics; revalidate initial state first.")
    engine = ROOT/"build/engine48/Godot_v4.8-stable_win64.exe"
    ident=dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    out=HERE/"runs"/ident; out.mkdir(parents=True,exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="unbound-p4-test-") as tmp:
        env=os.environ.copy(); env["P4_PROFILE"]=tmp; env["P4_IPC"]=tmp
        for key in ("APPDATA","LOCALAPPDATA","HOME","XDG_CONFIG_HOME","XDG_CACHE_HOME","XDG_DATA_HOME"):
            d=Path(tmp)/key; d.mkdir(); env[key]=str(d)
        bench_root=ROOT/"godot"; fixture=HERE/"run_fixture.gd"
        if args.hazards:
            if args.mode!="validate" or args.count!=3: raise SystemExit("Extended safety checks require validate, count 3")
            fixture=hazard_fixture(tmp)
        if args.meter:
            if not args.headless or args.mode=="validate": raise SystemExit("Meter is limited to separate headless count diagnostics")
            bench_root,fixture=meter_project(tmp)
        cmd=[str(engine),"--path",str(bench_root),"--log-file",str(Path(tmp)/"godot.log"),"--max-fps","60"]
        if args.headless or args.mode=="validate": cmd+=["--headless"]
        if args.mode=="validate": cmd+=["--fixed-fps","60"]
        # OS pipes are not always available for the Windows GUI build. User-only
        # CPU samples are therefore recorded by polling the scoped log marker.
        cmd+=["--script",str(fixture),"--",f"--p4-mode={args.mode}",f"--p4-count={args.count}",f"--p4-id={ident}",f"--p4-duration={args.seconds}",f"--p4-warm={args.warm}"]
        from subprocess import CREATE_NO_WINDOW
        proc=subprocess.Popen(cmd,cwd=ROOT,env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,creationflags=CREATE_NO_WINDOW)
        log=Path(tmp)/"godot.log"; start=time.perf_counter(); cpu0=cpu1=t0=t1=None; text=""
        deadline=start+max(45,args.warm+args.seconds+45)
        while proc.poll() is None and time.perf_counter()<deadline:
            if cpu0 is None and (Path(tmp)/"start").exists(): cpu0=cpu_seconds(proc); t0=time.perf_counter()
            if cpu0 is not None and cpu1 is None and (Path(tmp)/"end").exists(): cpu1=cpu_seconds(proc); t1=time.perf_counter()
            time.sleep(.025)
        if proc.poll() is None:
            proc.terminate(); proc.wait(timeout=10)
        text=log.read_text(encoding="utf-8",errors="replace") if log.exists() else text
        (out/"godot.log").write_text(text,encoding="utf-8")
        errs=[x for x in text.splitlines() if "SCRIPT ERROR:" in x or re.match(r"^\s*ERROR:",x)]
        result={"scenario":"approaching_mover_tire_heat_wetness" if args.hazards else "default","id":ident,"git":BASE,"engine":engine.name,"mode":args.mode,"population":args.count,"exit":proc.returncode,"engine_errors":errs,"functional":False,"physical_android":False,"poll_ms":25,"process_cpu_seconds":None,"sampled_wall_s":None,"logical_core_equivalents":None}
        if cpu1 is not None and t1>t0:
            result.update(process_cpu_seconds=cpu1-cpu0,sampled_wall_s=t1-t0,logical_core_equivalents=(cpu1-cpu0)/(t1-t0))
        if args.mode=="validate":
            m=re.search(r"P4_VALIDATE (\{.*\})",text)
            if m: result["validation"]=json.loads(m.group(1)); result["functional"]=not result["validation"]["failures"]
        else:
            candidates=list(Path(tmp).rglob("p4-"+ident+".json"))
            if len(candidates)==1:
                raw=json.loads(candidates[0].read_text(encoding="utf-8")); shutil.copyfile(candidates[0],out/"raw.json")
                result["summary"]=analyze(raw); result["functional"]=(result["summary"]["diagnostic_only"]==args.meter)
        (out/"receipt.json").write_text(json.dumps(result,indent=2,ensure_ascii=False),encoding="utf-8")
        print(out); print(json.dumps(result,ensure_ascii=True))
        return 0 if proc.returncode==0 and not errs and result["functional"] else 1
if __name__=="__main__":
    p=argparse.ArgumentParser(); p.add_argument("--count",type=int,choices=[1,3,10,25],default=3);p.add_argument("--mode",choices=["stock","sleep","validate"],default="validate");p.add_argument("--headless",action="store_true");p.add_argument("--hazards",action="store_true",help="additional safety validation only");p.add_argument("--meter",action="store_true",help="separate source-only diagnostic process; never for comparing CPU/FPS");p.add_argument("--seconds",type=float,default=30);p.add_argument("--warm",type=float,default=10)
    sys.exit(run(p.parse_args()))
