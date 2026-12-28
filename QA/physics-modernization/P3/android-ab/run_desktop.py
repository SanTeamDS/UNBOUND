"""Visible, independent QA playtest. Build in a unique ignored build folder.
No live game changes. Leave the user-visible game running for the tester.
"""
from pathlib import Path
import datetime,json,os,subprocess as sp,sys,time,tempfile
import build_android as base
def main():
    base.check_live();assert base.sha(base.PATCH)==base.PATCH_SHA;before=base.sha(base.index_path())
    root=Path(tempfile.gettempdir()).resolve()/("UNBOUND-Physics-AB-Desktop-"+datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    root.mkdir()
    rec={"package_scope":"desktop isolated test profile, no install","pin":base.PIN,"patch_sha":base.PATCH_SHA,"steps":{}}
    def save(): (root/"receipt.json").write_text(json.dumps(rec,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print("DESKTOP_QA",root,flush=True);save()
    game=base.prepare(root,rec);save()
    env=base.ENV.copy()
    # Smoke and actual player use distinct app data; never the user's
    # installed project's settings or this build's smoke settings.
    def profile(name):
        d=root/name;d.mkdir()
        e=env.copy();e["UNBOUND_P0_PROFILE"]=str(d)
        for k in ("APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME"):
            (d/k).mkdir();e[k]=str(d/k)
        return e
    qa_env=profile("smoke-profile")
    def gd(name,args,markers=(),timeout=180):
        print("Running",name,flush=True)
        p=sp.run([str(base.ENGINE),"--headless","--path",str(game),"--log-file",str(root/(name+"-engine.log")),*args],
            cwd=root,env=qa_env,capture_output=True,timeout=timeout,creationflags=base.FLAGS)
        msg=(p.stdout+b"\n"+p.stderr).decode("utf-8",errors="replace")
        (root/(name+".log")).write_text(msg,encoding="utf-8")
        fatal=[l for l in msg.splitlines() if ("SCRIPT ERROR" in l or "Parse Error" in l or l.startswith("ERROR:"))]
        rec["steps"][name]={"exit":p.returncode,"fatal":fatal,"markers":{m:m in msg for m in markers}};save()
        print(msg[-4000:],flush=True)
        assert p.returncode==0 and not fatal and all(m in msg for m in markers),name
    gd("import",["--import"],timeout=240)
    gd("startup",["--audio-driver","Dummy","--fixed-fps","60","--quit-after","150"],("QA_AB_STOCK_DEFAULT true",))
    gd("smoke",["--audio-driver","Dummy","--fixed-fps","60","--script","res://tests/qa_ab_smoke.gd"],("QA_AB_PROFILE_ISOLATED=true","QA_AB_SMOKE checks="," failures=0"))
    base.check_live();rec["index_unchanged"]=before==base.sha(base.index_path());assert rec["index_unchanged"];save()
    player_env=profile("player-profile")
    # Start interactive GUI, no hidden window, no change to system audio.
    gui=base.ENGINE.with_name("Godot_v4.8-stable_win64.exe")
    log=root/"play.log"
    with (root/"play-stdout.log").open("wb") as stream:
        p=sp.Popen([str(gui),"--path",str(game),"--log-file",str(log),"--windowed","--resolution","1280x720"],
            cwd=root,env=player_env,stdin=sp.DEVNULL,stdout=stream,stderr=sp.STDOUT,
            creationflags=(sp.DETACHED_PROCESS|sp.CREATE_NEW_PROCESS_GROUP if os.name=="nt" else 0))
    time.sleep(3)
    if p.poll() is not None:
        print((root/"play-stdout.log").read_text(encoding="utf-8",errors="replace")[-4000:],flush=True)
        raise RuntimeError("Visible QA window exited")
    rec["visible_pid"]=p.pid;rec["desktop_project"]=str(game);rec["player_profile"]=str(root/"player-profile");save()
    print("QA_VISIBLE_PID",p.pid,"project",game,flush=True)
if __name__=="__main__":main()
