"""Pinned native A/R1/R2 evaluation & diagnostic trace. No source/index mutation."""
import datetime,hashlib,json,math,os,re,sys,tempfile,subprocess as sp,statistics
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parents[1]))
import run_combined as common
import package_r2 as r2
CORE=common.CORE
PY=common.ENV.copy();PY["PYTHONDONTWRITEBYTECODE"]="1"
P1=HERE.parent/"P1-opt-in.patch"
SUITE=("physics/maneuvers","physics/p0_drift","physics/drift_transition","physics/tire_curves","physics/tire_flex","physics/tire_condition","physics/tires_next","physics/axles","physics/offroad","physics/drivetrain","physics/curbs","physics/tread_contact","integration/DrivingLabTest","brakes/BrakeSystemTest")
TRACE_HELPER='''
func p1_trace(tick: int, side: int, gas: float, steer: float, pull: bool, test: String) -> void:
	var rows := []
	for w in car.wheels:
		rows.append([w.load_n,w.limit_n,w.force.x,w.force.y,w.slip,w.slip_angle,w._available_grip,w.angle,w.side_response,w.omega,w.rest.y,w.longitudinal,w.lateral,w.axle_torque_nm,w.brake_request_nm])
	print("P1_TRACE ",JSON.stringify({"test":test,"tick":tick,"dir":side,"gas":gas,"steer":steer,"pull":pull,"beta":beta(),"yaw":car.angular_velocity.y,"speed":car.linear_velocity.length(),"mass":car.mass,"gear":car.gear,"shift":car.shift_time,"caster":car.drift_control._angle,"tcs":car.traction_control,"esc":car.stability,"correction":car.correction,"w":rows}))
'''
def trace_scripts(game):
    p=game/"tests/physics/maneuvers.gd"; a=p.read_text(encoding="utf-8")
    needle="\t\tvar angle := -beta() * direction\n"
    assert a.count(needle)==1
    a=a.replace(needle,needle+'\t\tp1_trace(i, direction, float(gas), driver.steer, i >= 0 and i < 12, "digital")\n')+TRACE_HELPER
    (p.parent/"p1_trace_maneuvers.gd").write_text(a,encoding="utf-8",newline="\n")
    p=game/"tests/physics/p0_drift.gd";b=p.read_text(encoding="utf-8")
    b=b.replace('extends "res://tests/physics/maneuvers.gd"','extends "res://tests/physics/p1_trace_maneuvers.gd"')
    needle="\t\tangle = -beta() * side\n"
    assert b.count(needle)==1
    b=b.replace(needle,needle+'\t\tp1_trace(i, side, gas, steer*side, pull, "manual")\n')
    (p.parent/"p1_trace_manual.gd").write_text(b,encoding="utf-8",newline="\n")

def summary(rows):
    report={}
    for t in ("manual","digital"):
      for direction in (1,-1):
        x=[v for v in rows if v["test"]==t and v["dir"]==direction]
        if not x:continue
        assert all(b["tick"]==a["tick"]+1 for a,b in zip(x,x[1:]))
        g=[v for v in x if v["gas"]>0];hold=longest=0;inside=0
        for v in x:
            ok=v["gas"]>0 and 12<=-v["beta"]*direction<=32
            hold=(hold+1 if ok else 0);inside+=ok;longest=max(longest,hold)
        last=x[-1];lift=x[x.index(g[-1])+1:];stable=0
        for v in lift:stable=stable+1 if abs(v["beta"])<1 and abs(v["yaw"])<.05 else 0
        report[f"{t}/{direction}"]={"sample_count":len(x),"gas_ticks":len(g),"angle_in_target_s":inside/60,"continuous_target_s":longest/60,
          "peak_angle_deg":max(-v["beta"]*direction for v in x),"rebound_deg":max(v["beta"]*direction for v in x),"gas_heading_deg":math.degrees(sum(-v["yaw"]*direction/60 for v in g)),
          "gas_avg_speed_mps":statistics.mean(v["speed"] for v in g),"gas_min_speed_mps":min(v["speed"] for v in g),"exit_speed_mps":last["speed"],"exit_beta_deg":last["beta"],"exit_yaw_rps":last["yaw"],
          "gas_start_body_kinetic_kj":g[0]["mass"]*g[0]["speed"]**2/2000,"gas_end_body_kinetic_kj":g[-1]["mass"]*g[-1]["speed"]**2/2000,
          "gas_signed_shaft_work_kj_approx":sum(sum(w[13]*w[9] for w in v["w"]) for v in g)/60000,
          "gas_tread_dissipation_kj_approx":sum(sum(max(0,w[2]*(w[9]*w[10]-w[11])-w[3]*w[12]) for w in v["w"]) for v in g)/60000,
          "peak_yaw_rps":max(abs(v["yaw"]) for v in x),"peak_yaw_accel_rps2":max(abs(b["yaw"]-a["yaw"])*60 for a,b in zip(x,x[1:])),"recovery_s":(len(lift)-stable)/60,
          "gas_front_mean_use":statistics.mean(math.hypot(w[2],w[3])/max(w[1],1.) for v in g for w in v["w"][:2]),
          "gas_rear_mean_use":statistics.mean(math.hypot(w[2],w[3])/max(w[1],1.) for v in g for w in v["w"][2:]),
          "gas_rear_mean_slip":statistics.mean(abs(w[4]) for v in g for w in v["w"][2:]),"gas_rear_max_slip":max(abs(w[4]) for v in g for w in v["w"][2:]),
          "gas_rear_mean_slip_angle_deg":math.degrees(statistics.mean(abs(w[5]) for v in g for w in v["w"][2:])),
          "gas_caster_avg_deg":math.degrees(statistics.mean(abs(v["caster"]) for v in g)),"gas_peak_force_ratio":max(math.hypot(w[2],w[3])/max(w[1],1.) for v in g for w in v["w"]),
          "tcs_esc_ticks":sum(v["tcs"] or abs(v["esc"])>1e-6 for v in x),"gas_shifts":sum(v["shift"]>0 for v in g)}
    return report

def main():
    common.require_pin(); out=HERE/"runs"/datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f");out.mkdir(parents=True)
    record={"pin":common.PIN,"engine":sp.check_output([str(common.ENGINE),"--version"],env=PY).decode().strip(),"native":"headless Godot 4.8, Jolt 60Hz, actual car body; no FPS measurement","scenarios":{},"traces":{}}
    assert record["engine"]==common.EXPECTED_ENGINE
    assert r2.patch().is_file()
    patch2=HERE/"P1R2B-opt-in.patch"; common.git("apply","--check","--",str(patch2))
    record["patches"]={"R1":common.sha(P1),"R2":common.sha(patch2)}
    def save(): (out/"receipt.json").write_text(json.dumps(record,indent=2)+"\n",encoding="utf-8")
    with tempfile.TemporaryDirectory(prefix="UNBOUND-P1R2-",dir=Path(tempfile.gettempdir()).resolve()) as t:
      tmp=Path(t).resolve();assert tmp.name.startswith("UNBOUND-P1R2-")
      box=common.setup_snapshot(tmp,record);game=box/"godot";trace_scripts(game)
      for mode,flag,patch in (("A","",None),("R1","--unbound-p1-tires",P1),("R2",r2.FLAG,patch2)):
        if len(sys.argv)>1 and mode not in sys.argv[1:]: continue
        if patch:
            common.git("apply","--check","--no-index",str(patch),cwd=box)
            common.git("apply","--no-index",str(patch),cwd=box)
        # Full same unchanged regression suite for A/R2; R1 diagnostically traced only.
        cases=("physics/p1_trace_maneuvers","physics/p1_trace_manual") if mode=="R1" else ("physics/p1_trace_maneuvers","physics/p1_trace_manual",*SUITE)
        traces=[]
        for case in cases:
            tag=mode+"_"+case.replace("/","_");prof=tmp/"profiles"/tag;prof.mkdir(parents=True)
            e=PY.copy()
            for k in ("APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"):
                d=prof/k;d.mkdir();e[k]=str(d)
            cmd=[str(common.ENGINE),"--headless","--audio-driver","Dummy","--path",str(game),"--fixed-fps","60","--log-file",str(prof/"engine.log"),"--script","res://tests/"+case+".gd"]
            if patch:cmd+= ["--",flag]
            p=sp.run(cmd,env=e,cwd=box,capture_output=True,timeout=90)
            text=(p.stdout+b"\n"+p.stderr).decode("utf-8",errors="replace")
            raw=text.splitlines();trace=[json.loads(l.split(" ",1)[1]) for l in raw if l.startswith("P1_TRACE ")];traces.extend(trace)
            text="\n".join(l for l in raw if not l.startswith("P1_TRACE "))+"\n"
            (out/(tag+".log")).write_text(text,encoding="utf-8")
            if trace:(out/(tag+".jsonl")).write_text("\n".join(json.dumps(v,separators=(",",":")) for v in trace)+"\n",encoding="utf-8")
            errors=[l for l in text.splitlines() if l.startswith(("ERROR:","SCRIPT ERROR:"))]
            record["scenarios"][tag]={"exit":p.returncode,"errors":errors,"trace_count":len(trace),"log_sha256":common.sha(out/(tag+".log"))}
            if trace:record["traces"][tag+"_sha256"]=common.sha(out/(tag+".jsonl"))
            save();print(tag,p.returncode,"trace",len(trace),"errors",len(errors),flush=True)
            if any("Parse Error:" in l or "Compile Error:" in l for l in errors): raise RuntimeError("Script compilation failed; stop remaining expensive tests: "+tag)
        record["traces"][mode]=summary(traces);save()
        if patch:common.git("apply","--reverse","--no-index",str(patch),cwd=box)
        assert (box/(CORE+"Wheel.gd")).read_bytes().replace(b"\r\n",b"\n")==common.original(CORE+"Wheel.gd")
        (box/(CORE+"Wheel.gd")).write_bytes(common.original(CORE+"Wheel.gd"))
    common.require_pin();record["live_source_clean"]=True;save();print(out,flush=True)
if __name__=="__main__":main()