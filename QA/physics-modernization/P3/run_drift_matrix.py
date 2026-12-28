"""Paired synthetic-input diagnostic; use a free DS-PC Godot slot only.
No source/index change. Candidate = exact R2B patch in a disposable copy.
"""
import csv, datetime, gzip, hashlib, io, json, math, os, subprocess as sp, sys, tempfile
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
import run_combined as common
FLAG="--unbound-p1-tires-r2b"
PATCH=HERE.parent/"P1/revision-2b/P1R2B-opt-in.patch"
SOURCES=("VehicleController.gd","Wheel.gd","DriverInput.gd")
CASES=[]
for model in ["Sport","Hatch","Offroad"]:
    for surface in ["dry","wet"]:
        for source,aids,side in [
            ("keyboard","aided","1"),("keyboard","aided","-1"),
            ("touch","aided","1"),
            ("gamepad","auto","1"),("gamepad","auto","-1"),
            ("slider","auto","1"),("gamepad","all_off","1")]:
            CASES.append((model,source,surface,aids,side))
CASES += [("Sport","legacy","dry","aided","1"),("Sport","manual_ref","dry","auto","1")]
def sha(blob):return hashlib.sha256(blob).hexdigest()
def get_index():
    p=Path(os.fsdecode(common.git("rev-parse","--git-path","index").strip()))
    return p if p.is_absolute() else common.REPO/p
def case_key(case):return "-".join(case)
def num(row,key):return float(row[key])
def all_rows_valid(rows,n):
    if len(rows)!=n or any(None in r or None in r.values() for r in rows):return False
    if not all(int(b["tick"])==int(a["tick"])+1 for a,b in zip(rows,rows[1:])):return False
    return all(math.isfinite(float(v)) for row in rows for k,v in row.items() if not k.endswith("_surface"))
def traction(rows,case):
    gas=[r for r in rows if num(r,"sent_gas")>0]; assert gas
    def fr(r,w):return math.hypot(num(r,w+"_Fx_N"),num(r,w+"_Fy_N"))/max(1.0,num(r,w+"_limit_N"))
    def avg(values):
        x=list(values);return sum(x)/len(x)
    wnames=["FL","FR","RL","RR"]
    f={}
    for w in wnames:
        f[w]={"gas_mean_use":avg(fr(r,w) for r in gas),
              "gas_mean_abs_slip":avg(abs(num(r,w+"_slip")) for r in gas),
              "gas_max_abs_slip":max(abs(num(r,w+"_slip")) for r in gas),
              "gas_mean_abs_alpha_deg":math.degrees(avg(abs(num(r,w+"_alpha_rad")) for r in gas)),
              "max_force_ratio":max(fr(r,w) for r in rows),"max_load_N":max(num(r,w+"_Fz_N") for r in rows)}
    undriven=["FL","FR"] if case[0]=="Sport" else ["RL","RR"] if case[0]=="Hatch" else []
    opposite_axle_nm=max((abs(num(r,w+"_axle_Nm")) for r in rows for w in undriven),default=0.)
    source=case[1]
    analog_errors=0
    if source in ("gamepad","slider"):
        zone=.14 if source=="gamepad" else .055
        for r in rows:
            a,b=num(r,"target_steer"),num(r,"sent_steer")
            if abs(a)<=zone: analog_errors+=abs(b)>0.0001
            else: analog_errors+=(a*b<=0.0 or abs(b)>1.0001)
    return {"wheel":f,"undriven_peak_Nm":opposite_axle_nm,"analog_direction_errors":analog_errors,
            "gas_mean_speed_mps":avg(math.hypot(num(r,"v_forward_mps"),num(r,"v_side_mps")) for r in gas),
            "gas_front_mean_use":avg(fr(r,w) for r in gas for w in wnames[:2]),
            "gas_rear_mean_use":avg(fr(r,w) for r in gas for w in wnames[2:]),
            "gas_front_mean_slip":avg(abs(num(r,w+"_slip")) for r in gas for w in wnames[:2]),
            "gas_rear_mean_slip":avg(abs(num(r,w+"_slip")) for r in gas for w in wnames[2:]),
            "surfaces":sorted(set(r[w+"_surface"] for r in rows for w in wnames)),
            "peak_abs_yaw_accel_rad_s2":max(abs(num(b,"yaw_rad_s")-num(a,"yaw_rad_s"))*60 for a,b in zip(rows,rows[1:]))}
def evaluate(results):
    pairs=[]; hard=[]; review=[]
    def stable(m):return abs(m["end_beta_deg"])<1 and abs(m["end_yaw_rad_s"])<.05
    for case in CASES:
        key=case_key(case); A=results["A_"+key]; B=results["B_"+key]
        am,bm=A["metrics"],B["metrics"]
        asv,bsv=A["traction"],B["traction"]
        hard_here=[]; review_here=[]
        if A["status"]!="PASS" or B["status"]!="PASS":hard_here.append("fixture/legacy gate failed")
        if bm["unexpected_assist_ticks"]>0:hard_here.append("unexpected helper intervention")
        if bm["max_tire_force_over_limit"]>1.0001:hard_here.append("friction limit exceeded")
        if bsv["undriven_peak_Nm"]>1e-6:hard_here.append("torque on undriven axle")
        if bsv["analog_direction_errors"]:hard_here.append("synthetic analog direction failed")
        if am["lost_contact_ticks"]==0 and bm["lost_contact_ticks"]>0:hard_here.append("new flat-ground contact loss")
        if stable(am) and not stable(bm):hard_here.append("baseline settled, candidate did not")
        if case[0]=="Sport" and case[2]=="dry" and case[3]!="all_off":
            field="longest_in_band_ticks" if am["feedback_driver"] else "total_in_band_ticks"
            if am[field]>144 and bm[field]<=144: hard_here.append("Sport baseline >2.4s, candidate <=2.4s")
            if am["opposite_beta_deg"]<6 and bm["opposite_beta_deg"]>=6:hard_here.append("Sport excessive rebound")
            if am["peak_beta_deg"]<40 and bm["peak_beta_deg"]>=40:hard_here.append("Sport excessive beta")
            if am["exit_speed_mps"]>15 and bm["exit_speed_mps"]<=15:hard_here.append("Sport exit speed")
            if am["shifted_power_ticks"]==0 and bm["shifted_power_ticks"]>0:hard_here.append("Sport new power shift")
        # Screen only, not a physical coefficient or an acceptance threshold
        # tuned to pass the candidate. A meaningful change needs human review.
        field="longest_in_band_ticks" if am["feedback_driver"] else "total_in_band_ticks"
        if am[field]>=18 and am[field]-bm[field]>max(6,.10*am[field]):review_here.append("hold loss >0.1s and >10%")
        if abs(bm["peak_beta_deg"]-am["peak_beta_deg"])>5:review_here.append("peak beta changed >5deg")
        if abs(bm["exit_speed_mps"]-am["exit_speed_mps"])>.05*max(1,am["exit_speed_mps"]):review_here.append("exit speed changed >5%")
        if bm["max_normalized_force_step"]-am["max_normalized_force_step"]>.10:review_here.append("larger normalized force step >0.10")
        if not stable(am):review_here.append("stock A does not settle on this canned input")
        row={"case":case,"hard":hard_here,"review":review_here,
          "metrics_A":am,"metrics_B":bm,"traction_A":asv,"traction_B":bsv}
        pairs.append(row)
        hard.extend([key+": "+x for x in hard_here]);review.extend([key+": "+x for x in review_here])
    parity=[]
    for mode in ("A","B"):
        for model in ["Sport","Hatch","Offroad"]:
            for surface in ["dry","wet"]:
                p=results[mode+"_"+case_key((model,"keyboard",surface,"aided","1"))]
                t=results[mode+"_"+case_key((model,"touch",surface,"aided","1"))]
                equal=p["trace_sha256"]==t["trace_sha256"]
                parity.append({"variant":mode,"model":model,"surface":surface,"equal":equal})
                if not equal:hard.append(mode+"-"+model+"-"+surface+": keyboard/touch trace mismatch")
    symmetry=[]
    for model in ["Sport","Hatch","Offroad"]:
        for surface in ["dry","wet"]:
            for source,aids in [("keyboard","aided"),("gamepad","auto")]:
                cols=["total_in_band_ticks","longest_in_band_ticks","peak_beta_deg","heading_deg","exit_speed_mps"]
                dif={}
                for mode in ["A","B"]:
                    m=[results[mode+"_"+case_key((model,source,surface,aids,s))]["metrics"] for s in ("-1","1")]
                    dif[mode]={k:abs(m[0][k]-m[1][k]) for k in cols}
                threshold=[1,1,.25,1,.25]
                ok=all(dif["B"][k]<=dif["A"][k]+tol for k,tol in zip(cols,threshold))
                symmetry.append({"model":model,"surface":surface,"source":source,"gaps":dif,"not_worse":ok})
                if not ok:review.append(model+"-"+surface+"-"+source+": larger left/right asymmetry")
    return {"pairs":pairs,"digital_parity":parity,"symmetry":symmetry,"hard_failures":hard,"review_flags":review,
            "native_diagnostic_pass":not hard,"promotion_ready":False}
def main():
    common.require_pin()
    before=common.sha(get_index())
    common.git("apply","--check","--",str(PATCH))
    out=HERE/"r2b-runs"/datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    out.mkdir(parents=True)
    envbase=common.ENV.copy()
    record={"pin":common.PIN,"engine":sp.check_output([str(common.ENGINE),"--version"],env=envbase).decode().strip(),
            "patch_sha256":common.sha(PATCH),"harness_sha256":common.sha(HERE/"capture_drift.gd"),
            "scope":"Actual native Jolt body, synthetic key/touch/pad injection. No rendering, human feel, physical device, real tire-rig data, Android or timing claim.","scenarios":{}}
    assert record["engine"]==common.EXPECTED_ENGINE
    def save(): (out/"receipt.json").write_text(json.dumps(record,indent=2)+"\n",encoding="utf-8")
    print("P3 matrix",out,"cases per variant",len(CASES),flush=True);save()
    temp_root=Path(tempfile.gettempdir()).resolve()
    try:
        with tempfile.TemporaryDirectory(prefix="UNBOUND-DRIFT-MATRIX-",dir=temp_root) as td:
            tmp=Path(td).resolve();assert tmp.parent==temp_root and tmp.name.startswith("UNBOUND-DRIFT-MATRIX-")
            box=common.setup_snapshot(tmp,record);game=box/"godot";core=game/"vehicles/unbound/core"
            source_before={n:common.sha(core/n) for n in SOURCES}
            for variant in ["A","B"]:
                if variant=="B":
                    common.git("apply","--check","--no-index",str(PATCH),cwd=box)
                    common.git("apply","--no-index",str(PATCH),cwd=box)
                hashes={n:common.sha(core/n) for n in SOURCES}
                assert hashes["VehicleController.gd"]==source_before["VehicleController.gd"] and hashes["DriverInput.gd"]==source_before["DriverInput.gd"]
                assert (hashes["Wheel.gd"]!=source_before["Wheel.gd"])==(variant=="B")
                for case in CASES+([CASES[0]] if variant=="B" else []):
                    gateoff=variant=="B" and case==CASES[0] and "B_"+case_key(case) in record["scenarios"]
                    tag=("B-off" if gateoff else variant)+"_"+case_key(case)
                    prof=tmp/"profiles"/tag;prof.mkdir(parents=True)
                    env=envbase.copy()
                    for k in ("APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"):
                        d=prof/k;d.mkdir();env[k]=str(d)
                    env["UNBOUND_P0_PROFILE"]=str(prof); env["UNBOUND_DRIFT_TRACE"]=str(prof/"drift.csv")
                    cmd=[str(common.ENGINE),"--headless","--audio-driver","Dummy","--path",str(game),"--fixed-fps","60","--log-file",str(prof/"engine.log"),
                         "--script",str(HERE/"capture_drift.gd"),"--","--drift-case="+",".join(case)]
                    if variant=="B" and not gateoff:cmd.append(FLAG)
                    p=sp.run(cmd,env=env,cwd=box,capture_output=True,timeout=90,creationflags=getattr(sp,"CREATE_NO_WINDOW",0))
                    lines=(p.stdout+b"\n"+p.stderr).decode("utf-8",errors="replace").strip().splitlines()
                    ctx=[json.loads(l.split(" ",1)[1]) for l in lines if l.startswith("DRIFT_CONTEXT ")]
                    ms=[json.loads(l.split(" ",1)[1]) for l in lines if l.startswith("DRIFT_RESULT ")]
                    fatal=any("SCRIPT ERROR" in l or "Parse Error" in l for l in lines)
                    result={"case":case,"exit":p.returncode,"log":lines,"sources":hashes,"context":ctx,"result":ms,"status":"FAIL"}
                    csvpath=prof/"drift.csv"
                    if csvpath.exists() and len(ms)==1 and len(ctx)==1:
                        blob=csvpath.read_bytes();rows=list(csv.DictReader(io.StringIO(blob.decode("utf-8"))))
                        complete=all_rows_valid(rows,ms[0]["samples"])
                        if complete:
                            context_valid=all(ctx[0][k+"_sha256"]==hashes[v] for k,v in (("controller","VehicleController.gd"),("wheel","Wheel.gd"),("input","DriverInput.gd")))
                            result.update({"metrics":ms[0],"trace_sha256":sha(blob),"traction":traction(rows,case),"trace_rows":len(rows)})
                            (out/(tag+".csv.gz")).write_bytes(gzip.compress(blob,mtime=0))
                            if p.returncode==0 and ms[0]["failures"]==0 and not fatal and context_valid: result["status"]="PASS"
                    record["scenarios"][tag]=result;save()
                    print(tag,result["status"],ms[0]["total_in_band_ticks"] if ms else "no trace",flush=True)
                    if fatal or "metrics" not in result: raise RuntimeError("Harness fault; stop at "+tag)
            record["analysis"]=evaluate(record["scenarios"])
            a,b=record["scenarios"]["A_"+case_key(CASES[0])],record["scenarios"]["B-off_"+case_key(CASES[0])]
            record["flag_off_trace_same"]=a["trace_sha256"]==b["trace_sha256"]
            if not record["flag_off_trace_same"]:
                record["analysis"]["hard_failures"].append("patched, flag-off trace differed")
                record["analysis"]["native_diagnostic_pass"]=False
            save()
    finally:
        common.require_pin()
        record["live_source_clean"]=True
        record["index_unchanged"]=before==common.sha(get_index())
        save()
    print("HARD",len(record["analysis"]["hard_failures"]),"REVIEW",len(record["analysis"]["review_flags"]),flush=True)
    return 0 if record["analysis"]["native_diagnostic_pass"] and record["index_unchanged"] else 1
if __name__=="__main__": raise SystemExit(main())
