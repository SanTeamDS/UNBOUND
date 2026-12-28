"""Review only. Single disposable project (~116 MiB source+imports), no reimport.
A exact pinned live files; B identical isolated project + canonical review patch.
No modification of live game, index, branches, exports or published repo.
"""
import datetime, difflib, hashlib, json, os, re, shutil, subprocess as sp, tempfile
from pathlib import Path
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
PIN="78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
ENGINE=REPO/"build/engine48/Godot_v4.8-stable_win64_console.exe"
EXPECTED_ENGINE="4.8.stable.official.6b1d9928d"
ENV=os.environ.copy()
ENV["GIT_OPTIONAL_LOCKS"]="0"
ENV["PYTHONDONTWRITEBYTECODE"]="1"
COMPONENTS=[HERE/"P1/revision-2b/P1R2B-opt-in.patch",HERE/"P3/candidate.patch",HERE/"P2/revision-2/open-only.patch"]
CORE="godot/vehicles/unbound/core/"
CHANGED=[CORE+"VehicleController.gd",CORE+"Wheel.gd",CORE+"TireCurveP1R2B.gd"]
REGRESSIONS=["MAIN","migration/WorldIntegrationTest","integration/DrivingLabTest","integration/RiversideParkingTest",
 "integration/VehicleCityRouteTest","integration/VehicleAdapterTest","integration/Assists","physics/drivetrain",
 "physics/axles","physics/offroad","physics/maneuvers","physics/curbs","physics/p0_drift","physics/tread_contact","physics/drift_transition",
 "brakes/BrakeSystemTest","open","menu"]
TRACE_CASES={"physics/drivetrain","physics/axles","physics/offroad","physics/maneuvers","physics/curbs","physics/p0_drift","physics/tread_contact","physics/drift_transition"}
def digest(b):return hashlib.sha256(b).hexdigest()
def sha(p):return digest(Path(p).read_bytes())
def git(*a,cwd=REPO):return sp.check_output(["git",*a],cwd=cwd,env=ENV)
def original(rel):return git("show",PIN+":"+rel)
def receipt_path(rel):return HERE/rel
def require_pin():
    assert git("rev-parse","HEAD").decode().strip()==PIN,"Wrong git HEAD"
    assert not git("status","--porcelain","--","godot").strip(),"Live Godot is dirty; refuse"
def stage_patch(stage,record):
    before={}
    for rel in CHANGED:
        if rel.endswith("TireCurveP1R2B.gd"):continue
        before[rel]=original(rel);f=stage/rel;f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(before[rel])
    for comp in COMPONENTS:git("apply","--no-index",str(comp),cwd=stage)
    # Align P3's gate with P1: even an explicit flag cannot affect release.
    ctrl=stage/CHANGED[0]
    raw=ctrl.read_bytes()
    target=b'var p3_counter_strength := OS.get_cmdline_user_args().has("--unbound-p3-counter-strength")'
    assert raw.count(target)==1
    ctrl.write_bytes(raw.replace(target,b'var p3_counter_strength := OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p3-counter-strength")'))
    after={rel:(stage/rel).read_bytes().replace(b"\r\n",b"\n") for rel in CHANGED}
    patch=""
    for rel in CHANGED:
        b=before.get(rel,b"");a=after[rel]
        assert a!=b
        patch+=f"diff --git a/{rel} b/{rel}\n"
        if not b:patch+="new file mode 100644\n"
        patch+="".join(difflib.unified_diff(b.decode().splitlines(True),a.decode().splitlines(True),
          fromfile="a/"+rel if b else "/dev/null",tofile="b/"+rel,n=3))
    p=HERE/"COMBINED-R2B-review.patch"
    payload=patch.encode("utf-8")
    if p.exists():assert p.read_bytes()==payload,"Different review patch already exists; preserve it"
    else:p.write_bytes(payload)
    git("apply","--check","--whitespace=error","--",str(p))
    record["patch"]={"sha256":sha(p),"live_apply_check":True,"paths":CHANGED,
        "components":{str(x.relative_to(HERE)):sha(x) for x in COMPONENTS},
        "policy":"P1R2B/P3 explicit debug-only launch flags, default off; independent P2 open-only fix, no R1/R2/P4/P5"}
    record["candidate_sources"]={rel:digest(after[rel]) for rel in CHANGED}
    return p,after
def setup_snapshot(tmp,record):
    box=tmp/"snapshot";box.mkdir()
    tracked=git("ls-files","-z","--","godot").decode().strip("\0").split("\0")
    bytes_n=0
    for rel in tracked:
        path=REPO/rel;out=box/rel
        assert path.is_file() and not path.is_symlink() and out.resolve().is_relative_to(box.resolve())
        out.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(path,out);bytes_n+=out.stat().st_size
    # Original generated native character resources required by World.gd.
    generated=["equipment_native.res","jump_native.res","kevin_ground_native.res","landing_motion.res","native_body.scn","parkour_native.res"]
    record["generated_native_assets"]={}
    for name in generated:
        src=REPO/"godot/native_assets"/name; dst=box/"godot/native_assets"/name
        assert src.is_file() and not src.is_symlink()
        dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
        record["generated_native_assets"][name]={"size":dst.stat().st_size,"sha256":sha(dst)}
    cache_src=REPO/"godot/.godot";cache_dst=box/"godot/.godot";cache_dst.mkdir()
    # Read-only copy of only the already imported resources. No editor import/build.
    shutil.copytree(cache_src/"imported",cache_dst/"imported")
    for n in ("uid_cache.bin","global_script_class_cache.cfg"):
        shutil.copyfile(cache_src/n,cache_dst/n)
    cache_bytes=sum(f.stat().st_size for f in cache_dst.rglob("*") if f.is_file())
    record["snapshot"]={"tracked_files":len(tracked),"source_bytes":bytes_n,"import_cache_bytes":cache_bytes,
      "path_scope":"single disposable copy, original imported assets reused by copying, not reimported"}
    # Every selected path matches the commit; all other source files are from clean tracked tree.
    for rel in CHANGED[:2]:
        assert (box/rel).read_bytes().replace(b"\r\n",b"\n")==original(rel)
        (box/rel).write_bytes(original(rel)) # ensure exact LF for patch application in disposable copy
    # QA-only script, same as the independently validated exercise, not in candidate patch.
    shutil.copyfile(HERE/"P2/revision-2/test_open.gd",box/"godot/test_open_review.gd")
    source=(HERE/"P3/check_native.gd").read_text(encoding="utf-8")
    start=source.index("var failures: int")
    source="extends SceneTree\n"+source[start:]
    source=source.replace("\tif not stage_for_process():\n\t\tquit(2)\n\t\treturn\n","")
    source=source.replace('\tif car.get_script() != staged or not ("p3_counter_strength" in car):\n\t\tpush_error("Candidate patch not present. Refusing to report a native candidate test.")\n\t\tquit(2)\n\t\treturn\n',
'''\tvar staged: bool = ("p3_counter_strength" in car)
\tvar wants_patch := OS.get_environment("UNBOUND_COMBINED") == "1"
\tcheck(staged == wants_patch, "vehicle candidate identity")
\tcheck(("_p1_curve" in car.wheels[0]) == wants_patch, "wheel candidate identity")
\tif wants_patch:
\t\tfor w in car.wheels:
\t\t\tcheck((w._p1_curve != null) == args.has("--unbound-p1-tires-r2b"), "tire flag identity")
''')
    source=source.replace('check(car.p3_counter_strength == enabled, "launch flag")','check(not enabled if not staged else car.p3_counter_strength == enabled, "launch flag")')
    source=source.replace('check(body.get_script() == staged, "road fixture candidate identity")','check(("p3_counter_strength" in body) == (OS.get_environment("UNBOUND_COMBINED") == "1"), "road fixture candidate identity")')
    assert "stage_for_process" not in source and "== staged," not in source
    (box/"godot/check_review.gd").write_text(source,encoding="utf-8",newline="\n")
    record["qa_scripts"]={"test_open_review.gd":sha(box/"godot/test_open_review.gd"),"check_review.gd":sha(box/"godot/check_review.gd")}
    return box
def main():
    require_pin()
    index=Path(os.fsdecode(git("rev-parse","--git-path","index").strip()))
    if not index.is_absolute():index=REPO/index
    before=sha(index)
    out=HERE/"combined-r2b-runs"/datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    out.mkdir(parents=True)
    record={"pin":PIN,"initial_index_sha256":before,"engine":sp.check_output([str(ENGINE),"--version"],env=ENV).decode().strip(),
      "engine_sha256":sha(ENGINE.with_name("Godot_v4.8-stable_win64.exe")),"physics":"Jolt, fixed 60 Hz headless; not frame rate or CPU benchmark","scenarios":{}}
    assert record["engine"]==EXPECTED_ENGINE
    def save(): (out/"receipt.json").write_text(json.dumps(record,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    save()
    temp_root=Path(tempfile.gettempdir()).resolve()
    try:
        with tempfile.TemporaryDirectory(prefix="UNBOUND-combined-review-",dir=temp_root) as td:
            tmp=Path(td).resolve();assert tmp.parent==temp_root and tmp.name.startswith("UNBOUND-combined-review-")
            stage=tmp/"stage";stage.mkdir()
            patch,after=stage_patch(stage,record)
            box=setup_snapshot(tmp,record)
            game=box/"godot"
            save()
            def run(side,case,extra=()):
                tag=side+"_"+case.replace("/","_")
                profile=tmp/"profiles"/tag
                profile.mkdir(parents=True)
                env=ENV.copy()
                for key in ("APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"):
                    (profile/key).mkdir();env[key]=str(profile/key)
                env["UNBOUND_P0_PROFILE"]=env["UNBOUND_P3_PROFILE"]=str(profile)
                env["UNBOUND_COMBINED"]="0" if side=="A" else "1"
                common=[str(ENGINE),"--headless","--audio-driver","Dummy","--path",str(game),"--fixed-fps","60","--log-file",str(profile/"engine.log")]
                if case.startswith("MAIN"):cl=["--quit-after","180"]
                elif case=="profile":cl=["--script",str(HERE/"P0/profile_probe.gd")]
                elif case=="open":cl=["--script","res://test_open_review.gd"]
                elif case.startswith("menu"):cl=["--script","res://check_review.gd"]
                else:cl=["--script","res://tests/"+case+".gd"]
                try:
                    p=sp.run(common+cl+["--",*extra],env=env,cwd=box,capture_output=True,timeout=100)
                    t=(p.stdout+b"\n"+p.stderr).decode("utf-8",errors="replace");code=p.returncode
                except sp.TimeoutExpired as e:
                    t=((e.stdout or b"")+b"\n"+(e.stderr or b"")).decode("utf-8",errors="replace")+"\nTIMEOUT";code=124
                lines=[s.strip() for s in t.splitlines() if s.strip()]
                file=out/(tag+".log");file.write_text("\n".join(lines)+"\n",encoding="utf-8")
                errors=[s for s in lines if s.startswith(("SCRIPT ERROR:","ERROR:")) or "Parse Error:" in s]
                warnings=[s for s in lines if s.startswith("WARNING:")]
                obs=[s for s in lines if not s.startswith(("Godot Engine","WARNING:","ERROR:","at:","SCRIPT ERROR:"))]
                # World has a known shutdown leak on A and B; list explicitly, compare later.
                good=code==0 and not errors
                if case=="profile":good=good and "QA_PROFILE_ISOLATED=true" in lines
                if case=="open":
                    matches=[json.loads(s.split(" ",1)[1]) for s in lines if s.startswith("OPEN_FAULT ")]
                    good=good and len(matches)==1 and matches[0]["cases"]==108 and matches[0]["nonzero_intershaft_bias"]==(80 if side=="A" else 0)
                if case.startswith("menu"):good=good and any(s.startswith("P3 mode=") and s.endswith("failures=0") for s in lines)
                row={"exit":code,"errors":errors,"warnings":warnings,"observations":obs,"sha256":sha(file),"result":"PASS" if good else "FAIL"}
                record["scenarios"][tag]=row;save()
                print(tag,code,"errors",len(errors),"result",row["result"],flush=True)
                return row
            for side in ("A","B"):
                if side=="B":
                    git("apply","--check","--no-index",str(patch),cwd=box)
                    git("apply","--no-index",str(patch),cwd=box)
                    assert all((box/k).read_bytes().replace(b"\r\n",b"\n")==v for k,v in after.items())
                    record["patch"]["snapshot_apply_check"]=True;save()
                if run(side,"profile")["result"]!="PASS":raise RuntimeError("QA profile inaccessible")
                for case in REGRESSIONS:
                    rr=run(side,case)
                    if side=="A" and (rr["exit"]!=0 or any(l.startswith("SCRIPT ERROR:") for l in rr["errors"])):raise RuntimeError("Invalid source fixture at "+case)
                for i in range(1,4):run(side,"MAIN_"+str(i))
            # Stress both experimental switches at once on all actual menu models
            # and specific stock paths. These are exploratory, not default-mode gates.
            flags=("--unbound-p1-tires-r2b","--unbound-p3-counter-strength")
            for name,model in [("menu_sport",()),("menu_hatch",("--p3-hatch",)),("menu_offroad",("--p3-offroad",))]:
                run("C",name,flags+model+("--p3-road",))
            for case in ("integration/DrivingLabTest","physics/drivetrain","physics/maneuvers","physics/p0_drift","physics/drift_transition","physics/offroad","physics/curbs","brakes/BrakeSystemTest","brakes/StoppingTest"):
                run("C",case,flags)
            run("D1","physics/maneuvers",("--unbound-p1-tires-r2b",))
            run("D3","physics/maneuvers",("--unbound-p3-counter-strength",))
            s=record["scenarios"]
            trace={}
            for case in sorted(TRACE_CASES):
                tag=case.replace("/","_")
                trace[case]=s["A_"+tag]["observations"]==s["B_"+tag]["observations"]
            record["default_stock_trace_identical"]=trace
            world_boots={x:[s[x+"_MAIN"+suffix] for suffix in ("","_1","_2","_3")] for x in ("A","B")}
            record["world_shutdown_counts"]={x:{"exit_zero":sum(v["exit"]==0 for v in rows),"prior_leak_signature":sum(any("1 resources still in use at exit" in l for l in v["errors"]) for v in rows),"warnings":[v["warnings"] for v in rows],"errors":[v["errors"] for v in rows]} for x,rows in world_boots.items()}
            record["world_shutdown_compatible_with_prior_fault"]=all(v["exit"]==0 and all("1 resources still in use at exit" in l for l in v["errors"]) and all("2 ObjectDB instances were leaked at exit" in l for l in v["warnings"]) for rows in world_boots.values() for v in rows)
            record["default_candidate_pass"]=(
              all(s[x+"_"+case.replace("/","_")]["result"]=="PASS" for x in ("A","B") for case in REGRESSIONS if case!="MAIN")
              and all(trace.values()) and record["world_shutdown_compatible_with_prior_fault"])
            record["simultaneous_opt_in_experiment_pass"]=all(v["result"]=="PASS" for k,v in s.items() if k.startswith("C_"))
    finally:
        require_pin()
        record["ending_index_sha256"]=sha(index)
        record["index_unchanged"]=(before==record["ending_index_sha256"])
        record["live_source_clean"]=True
        save()
    print(out,flush=True)
    print("Default mode review",record.get("default_candidate_pass"),"; both flags",record.get("simultaneous_opt_in_experiment_pass"),"; index unchanged",record["index_unchanged"],flush=True)
    return 0 if record["default_candidate_pass"] and record["index_unchanged"] else 1
if __name__=="__main__": raise SystemExit(main())
