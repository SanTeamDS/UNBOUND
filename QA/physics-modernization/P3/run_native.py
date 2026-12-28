#!/usr/bin/env python3
"""Serial P3 scene/menu checks; run only after P0's timing slot."""
from pathlib import Path
import argparse, json, os, subprocess, sys, tempfile, time
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--single",action="store_true",help="run only World Sport opt-in")
    parser.add_argument("--road",action="store_true",help="also measure matched 2.5 s actual vehicle slip recoveries on separate flat fixture")
    parser.add_argument("--evidence",help="optional new receipt filename in this folder")
    args=parser.parse_args()
    godot=REPO/"build/engine48/Godot_v4.8-stable_win64_console.exe"
    assert godot.is_file()
    receipt={"scope":"actual local scene and real settings control, matched synthetic steering inputs; not vehicle trajectory, CPU or FPS","runs":[]}
    root_tmp=Path(tempfile.gettempdir()).resolve()
    with tempfile.TemporaryDirectory(prefix="UNBOUND-P3-",dir=root_tmp) as fresh:
        temp=Path(fresh).resolve()
        assert temp.parent==root_tmp and temp.name.startswith("UNBOUND-P3-")
        env=os.environ.copy()
        for key in ["APPDATA","LOCALAPPDATA","HOME","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"]:
            env[key]=str(temp/key); (temp/key).mkdir()
        env["UNBOUND_P0_PROFILE"]=env["UNBOUND_P3_PROFILE"]=str(temp)
        def run(script, name, extra):
            cmd=[str(godot),"--headless","--audio-driver","Dummy","--path",str(REPO/"godot"),"--fixed-fps","60","--log-file",str(temp/(name+".log")),"--script",str(script),"--",*extra]
            p=subprocess.run(cmd,cwd=REPO,env=env,capture_output=True,encoding="utf-8",errors="replace",creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0),timeout=90)
            data=(p.stdout+"\n"+p.stderr).strip().splitlines()
            fatal=any("SCRIPT ERROR" in line or "Parse Error" in line for line in data)
            success=p.returncode==0 and not fatal
            observations=[line for line in data if any(s in line for s in ("ENGINE=","QA_PROFILE_ISOLATED=","P3 mode=","P3_ROAD ","P3_ROAD_DONE","SCRIPT ERROR","Parse Error","ERROR:"))]
            row={"name":name,"args":extra,"exit":p.returncode,"observations":observations}
            road_rows=[json.loads(line.split(" ",1)[1]) for line in observations if line.startswith("P3_ROAD ")]
            row["observations"]=[line for line in observations if not line.startswith("P3_ROAD ")]
            print(json.dumps(row,ensure_ascii=True),flush=True)
            if road_rows: row["road"]=road_rows
            return success, observations, row
        probe=HERE.parent/"P0/profile_probe.gd"
        okay,lines,_=run(probe,"profile",[])
        if not okay or "QA_PROFILE_ISOLATED=true" not in lines: raise SystemExit("user:// isolation not verified")
        receipt["engine"]=next(line for line in lines if line.startswith("ENGINE="))
        cases=[("world-sport-on",["--unbound-p3-counter-strength"])]
        if not args.single:
            cases += [("world-sport-stock-mode",[]),
                      ("world-hatch-stock-mode",["--p3-hatch"]),("world-hatch-on",["--p3-hatch","--unbound-p3-counter-strength"]),
                      ("world-offroad-stock-mode",["--p3-offroad"]),("world-offroad-on",["--p3-offroad","--unbound-p3-counter-strength"]),
                      ("lab-sport-on",["--p3-lab","--unbound-p3-counter-strength"])]
        for name,extra in cases:
            if args.road and "lab" not in name: extra=extra+["--p3-road"]
            okay,lines,row=run(HERE/"check_native.gd",name,extra)
            okay=okay and any(l.startswith("P3 mode=") and l.endswith("failures=0") for l in lines)
            if "--p3-road" in extra: okay=okay and len(row.get("road",[]))==12 and any(l.startswith("P3_ROAD_DONE ") and l.endswith("failures=0") for l in lines)
            row["result"]="PASS" if okay else "FAIL"
            receipt["runs"].append(row)
            if not okay: break
    receipt["result"]="PASS" if len(receipt["runs"])==len(cases) and all(r["result"]=="PASS" for r in receipt["runs"]) else "FAIL"
    if args.road and not args.single and receipt["result"]=="PASS":
        comparisons=[]
        for model in ["sport","hatch","offroad"]:
            index={}
            for runrow in receipt["runs"]:
                if not runrow["name"].startswith("world-"+model+"-"): continue
                for row in runrow["road"]:
                    index[("--unbound-p3-counter-strength" in runrow["args"], row["wet"], row["side"], row["choice"])]=row
            for wet in (False,True):
                for side in (-1,1):
                    def sample(flag,choice): return index[flag,wet,side,choice]
                    def eq(a,b): return a["sha_trace_1e4"]==b["sha_trace_1e4"]
                    control=all(eq(sample(False,c),sample(True,c)) for c in (1,2))
                    old_soft_identical=eq(sample(False,2),sample(False,3))
                    new_soft_changed=not eq(sample(False,3),sample(True,3))
                    # No invariant is imposed on time to recover, yaw or overshoot;
                    # these nonlinear outcomes must be judged separately per car.
                    result=control and old_soft_identical and new_soft_changed
                    comparisons.append({"model":model,"wet":wet,"side":side,"matched_off_and_full_traces":control,"legacy_soft_equal_full":old_soft_identical,"candidate_soft_different":new_soft_changed,"pass":result})
        receipt["road_paired"]=comparisons
        receipt["road_scope"]="paired 150-tick Jolt trajectory on flat surface after a matched rolling-start lateral disturbance; not hardware performance, touch usability, curb test, or a road-release signoff"
        if not all(r["pass"] for r in comparisons): receipt["result"]="FAIL"
        print("Road pairs",sum(r["pass"] for r in comparisons),"/",len(comparisons))
    if args.evidence:
        dest=HERE/args.evidence
        assert dest.resolve().parent==HERE and dest.suffix==".json"
        with dest.open("x", encoding="utf-8",newline="\n") as out: print(json.dumps(receipt,indent=2),file=out)
    return 0 if receipt["result"]=="PASS" else 1
if __name__=="__main__": sys.exit(main())
