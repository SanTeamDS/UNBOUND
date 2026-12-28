"""Run a single P3 drift diagnostic against a pre-existing clean A or staged B.
Never stages/edits files in a project. No engine call unless this CLI is invoked.
Use P0-proven isolated profile; external input events stay inside test process.
"""
from pathlib import Path
import argparse, csv, gzip, hashlib, io, json, os, subprocess, sys, tempfile
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
ENGINE = REPO / "build/engine48/Godot_v4.8-stable_win64_console.exe"
EXPECTED_ENGINE = "4.8.stable.official.6b1d9928d"
def sha(blob):
    return hashlib.sha256(blob).hexdigest()
def run():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project",type=Path,required=True,help="path to live baseline Godot project or an already prepared candidate snapshot")
    ap.add_argument("--case",default="Sport,legacy,dry,aided,1")
    ap.add_argument("--evidence",required=True,help="new output stem, simple unique filename, in P3 directory")
    ap.add_argument("--trace",action="store_true",help="save all captured per-tick telemetry (~tens of KiB compressed)")
    ap.add_argument("--p1",action="store_true",help="pass actual P1 experiment switch")
    ap.add_argument("--p3",action="store_true",help="pass actual P3 experiment switch")
    a=ap.parse_args()
    project=a.project.resolve(strict=True)
    assert (project/"project.godot").is_file()
    stem=a.evidence
    assert stem and all(c.isascii() and (c.isalnum() or c in '._-') for c in stem) and stem not in ('.','..')
    output=HERE/(stem+".json")
    raw_output=HERE/(stem+".csv.gz")
    assert not output.exists() and not raw_output.exists(),"New evidence only"
    import datetime
    env_base=os.environ.copy()
    # Do NOT redirect system temp: unique per-process app/home dirs instead.
    expected=subprocess.check_output([str(ENGINE),"--version"],env=env_base).decode().strip()
    assert expected==EXPECTED_ENGINE
    case=a.case.split(",")
    assert len(case)==5 and case[0] in ["Sport","Hatch","Offroad"] and case[1] in ["legacy","manual_ref","keyboard","touch","gamepad","slider"] and case[2] in ["dry","wet"] and case[3] in ["auto","aided","all_off"] and case[4] in ["1","-1"]
    before={n:sha((project/"vehicles/unbound/core"/n).read_bytes()) for n in ("VehicleController.gd","Wheel.gd","DriverInput.gd")}
    record={"case":case,"engine":expected,"stamp_utc":datetime.datetime.now(datetime.timezone.utc).isoformat(),
      "scope":"single fixed-step Jolt scenario, synthetic events to actual input path, no physical-pad/mobile validation or FPS",
      "sources":before,"script_sha256":sha((HERE/"capture_drift.gd").read_bytes()),"p1":a.p1,"p3":a.p3}
    with tempfile.TemporaryDirectory(prefix="UNBOUND-DRIFT-",dir=Path(tempfile.gettempdir()).resolve()) as tmp:
        temp=Path(tmp).resolve()
        assert temp.parent==Path(tempfile.gettempdir()).resolve() and temp.name.startswith("UNBOUND-DRIFT-")
        env=env_base.copy()
        for key in ["APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"]:
            env[key]=str(temp/key); (temp/key).mkdir()
        env["UNBOUND_P0_PROFILE"]=str(temp)
        env.pop("UNBOUND_DRIFT_TRACE",None)
        path=temp/"drift.csv"
        if a.trace: env["UNBOUND_DRIFT_TRACE"]=str(path)
        def command(script,name,flags):
            return subprocess.run([str(ENGINE),"--headless","--audio-driver","Dummy","--path",str(project),"--fixed-fps","60",
                "--log-file",str(temp/(name+".log")),"--script",str(script),"--",*flags],
                stdin=subprocess.DEVNULL,capture_output=True,encoding="utf-8",errors="replace",creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0),env=env,cwd=project,timeout=90)
        p=command(HERE.parent/"P0/profile_probe.gd","probe",[])
        assert p.returncode==0 and "QA_PROFILE_ISOLATED=true" in p.stdout.splitlines(),"isolated profile not verified"
        record["profile_probe"]=p.stdout.splitlines()
        flags=["--drift-case="+a.case]
        if a.p1:flags.append("--unbound-p1-tires-r2b")
        if a.p3:flags.append("--unbound-p3-counter-strength")
        p=command(HERE/"capture_drift.gd","drift",flags)
        lines=(p.stdout+"\n"+p.stderr).strip().splitlines()
        record["log"]=lines
        record["exit"]=p.returncode
        contexts=[json.loads(line.split(" ",1)[1]) for line in lines if line.startswith("DRIFT_CONTEXT ")]
        summaries=[json.loads(line.split(" ",1)[1]) for line in lines if line.startswith("DRIFT_RESULT ")]
        record["context"]=contexts
        record["metrics"]=summaries
        good=p.returncode==0 and len(contexts)==1 and len(summaries)==1 and summaries[0]["failures"]==0 and not any("SCRIPT ERROR" in line or "Parse Error" in line for line in lines)
        if a.trace and path.exists():
            blob=path.read_bytes()
            rows=list(csv.DictReader(io.StringIO(blob.decode("utf-8"))))
            complete=len(rows)==(summaries[0]["samples"] if summaries else -1) and not any(None in row or None in row.values() for row in rows)
            record["trace_rows"]=len(rows)
            record["trace_complete"]=complete
            record["trace_sha256"]=sha(blob)
            with raw_output.open("xb") as out:
                out.write(gzip.compress(blob,mtime=0))
            good=good and complete
        elif a.trace:good=False
        if len(contexts)==1:
            ctx=contexts[0]
            good=good and ctx["controller_sha256"]==before["VehicleController.gd"] and ctx["wheel_sha256"]==before["Wheel.gd"] and ctx["input_sha256"]==before["DriverInput.gd"]
        else:good=False
    after={n:sha((project/"vehicles/unbound/core"/n).read_bytes()) for n in before}
    record["source_hashes_unchanged"]=before==after
    record["status"]="PASS" if good and before==after else "FAIL"
    # This status is a valid single diagnostic/legacy reference, not a
    # verdict of realistic handling or release readiness.
    with output.open("x",encoding="utf-8",newline="\n") as out:
        print(json.dumps(record,indent=2,ensure_ascii=False),file=out)
    print(record["status"],str(output))
    if summaries: print(json.dumps(summaries[0],ensure_ascii=False))
    return 0 if record["status"]=="PASS" else 1
if __name__=="__main__": raise SystemExit(run())
