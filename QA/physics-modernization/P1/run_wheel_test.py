"""Two tiny processes in temporary isolated Godot 4.8 QA project; no checkout mutation."""
from pathlib import Path
import tempfile,subprocess,re,json,os,sys,hashlib
from package_p1 import HERE,REPO,fixture,PIN
def run():
    engine=Path(sys.argv[1]) if len(sys.argv)>1 else REPO/"build/engine48/Godot_v4.8-stable_win64_console.exe"
    assert engine.is_file(),"Supply the path to the project's Godot 4.8 editor binary"
    with tempfile.TemporaryDirectory(prefix="UNBOUND_p1_kernel_") as t:
        temp=Path(t);root=temp/"fixture";fixture(root)
        e=os.environ.copy()
        for key in ["APPDATA","LOCALAPPDATA","HOME","XDG_CONFIG_HOME","XDG_CACHE_HOME","XDG_DATA_HOME","XDG_STATE_HOME"]:
            d=temp/key;d.mkdir();e[key]=str(d)
        version=subprocess.run([str(engine),"--version"],env=e,text=True,capture_output=True,check=True,timeout=12).stdout.strip()
        assert version.startswith("4.8.stable"),version
        records=[]
        for mode,extra in [("control",[]),("candidate",["--","--unbound-p1-tires"])]:
            proc=subprocess.run([str(engine),"--headless","--path",str(root),"--log-file",str(temp/(mode+".log")),"--script","res://WheelParityTest.gd",*extra],env=e,text=True,capture_output=True,timeout=60)
            out=proc.stdout+"\n"+proc.stderr
            if proc.returncode or re.search(r"SCRIPT ERROR:|Parse Error:|^ERROR:",out,re.M):raise RuntimeError(mode+"\n"+out[:4000])
            rec=json.loads(next(l.split("P1_WHEEL_JSON ",1)[1] for l in out.splitlines() if "P1_WHEEL_JSON " in l))
            assert rec["failed"]==0 and rec["mode"]==mode,rec
            records.append(rec)
        report={"kind":"Godot standalone real Wheel.tire + TireFlex A/B; not whole-world, Android or timings","engine":version,"pin":PIN,"patched_wheel_sha256":hashlib.sha256((root/"Wheel.gd").read_bytes()).hexdigest(),"results":records}
        (HERE/"wheel-results.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
        print(json.dumps(report))
if __name__=="__main__":run()
