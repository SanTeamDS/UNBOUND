"""Build the separate UNBOUND Physics QA APK, no install/network/live source writes.
Only pinned lab and vehicles paths, exact combined patch, and QA-only A/B switch.
Uses the same local M1 Android export/sign/verification workflow.
"""
from pathlib import Path
import datetime,hashlib,json,os,re,secrets,shutil,subprocess as sp,sys,tempfile,zipfile
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[3]
PIN="78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
PATCH=HERE.parents[1]/"COMBINED-R2B-review.patch"
PATCH_SHA="dbb28dd523e274700d0b12bd2dba54acf8a13e976a4514aba35450b3a648aeae"
PACKAGE="org.teamds.unbound.physqa.r2b20261229"
ENGINE=REPO/"build/engine48/Godot_v4.8-stable_win64_console.exe"
TEMPLATE=REPO/"build/engine48/templates/android_debug.apk"
FLAGS=sp.CREATE_NO_WINDOW if os.name=="nt" else 0
ENV=os.environ.copy();ENV["GIT_OPTIONAL_LOCKS"]="0";ENV["PYTHONDONTWRITEBYTECODE"]="1"
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def git(*a,cwd=REPO):return sp.check_output(["git",*a],cwd=cwd,env=ENV,creationflags=FLAGS)
def check_live():
    assert git("rev-parse","HEAD").decode().strip()==PIN
    assert not git("status","--porcelain","--","godot").strip(),"Live Godot dirty"
def index_path():
    p=Path(os.fsdecode(git("rev-parse","--git-path","index").strip()))
    return p if p.is_absolute() else REPO/p
def replace_once(path,old,new):
    s=path.read_text(encoding="utf-8")
    assert s.count(old)==1,(str(path),old)
    path.write_text(s.replace(old,new),encoding="utf-8",newline="\n")
def paths():
    sdk=Path(os.environ.get("LOCALAPPDATA",str(Path.home()/"AppData/Local")))/"Android/Sdk"
    jdk=Path(os.environ["JAVA_HOME"])
    tools=max([x for x in (sdk/"build-tools").iterdir() if x.is_dir() and re.fullmatch(r"\d+\.\d+\.\d+",x.name)],key=lambda p:tuple(map(int,p.name.split("."))))
    for x in [ENGINE,ENGINE.with_name("Godot_v4.8-stable_win64.exe"),TEMPLATE,jdk/"bin/java.exe",jdk/"bin/keytool.exe",tools/"zipalign.exe",tools/"lib/apksigner.jar",tools/"aapt2.exe"]:
        assert x.is_file(),str(x)
    return sdk,jdk,tools
def prepare(tmp,record):
    box=tmp/"snapshot";box.mkdir()
    tracked=git("ls-files","-z","--","godot/lab","godot/vehicles","godot/project.godot","godot/export_presets.cfg").decode().strip("\0").split("\0")
    assert len(tracked)>150
    total=0
    for rel in tracked:
        src=REPO/rel; dst=box/rel
        assert src.is_file() and not src.is_symlink() and dst.resolve().is_relative_to(box.resolve())
        assert not re.search(r"\.(keystore|jks|pfx|p12|key|pem|apk|log)$",rel,re.I)
        dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst);total+=dst.stat().st_size
    game=box/"godot";core=game/"vehicles/unbound/core"
    before={n:sha(core/n) for n in ("VehicleController.gd","Wheel.gd")}
    for n in before:
        rel="godot/vehicles/unbound/core/"+n
        src=git("show",PIN+":"+rel)
        assert (core/n).read_bytes().replace(b"\r\n",b"\n")==src
        (core/n).write_bytes(src)
    git("apply","--check","--no-index",str(PATCH),cwd=box)
    git("apply","--no-index",str(PATCH),cwd=box)
    record["combined_sources"]={n:sha(core/n) for n in ("VehicleController.gd","Wheel.gd","TireCurveP1R2B.gd")}
    qa=game/"qa_ab";qa.mkdir()
    for name in ("PhysicsAB.gd","FeatureGate.gd"):
        shutil.copyfile(HERE/name,qa/name)
    tests=game/"tests";tests.mkdir()
    shutil.copyfile(HERE/"Smoke.gd",tests/"qa_ab_smoke.gd")
    # Only the gate source and QA hookup differ from exact reviewed patch.
    replace_once(core/"VehicleController.gd","extends RigidBody3D\n","extends RigidBody3D\n\nconst QAGate := preload(\"res://qa_ab/FeatureGate.gd\")\n")
    replace_once(core/"VehicleController.gd",'var p3_counter_strength := OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p3-counter-strength")','var p3_counter_strength := QAGate.p3()')
    replace_once(core/"Wheel.gd","extends RefCounted\n","extends RefCounted\n\nconst QAGate := preload(\"res://qa_ab/FeatureGate.gd\")\n")
    replace_once(core/"Wheel.gd",'if OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p1-tires-r2b"):','if QAGate.p1():')
    replace_once(game/"lab/DrivingLab.gd","\tcamera.keep_aspect = Camera3D.KEEP_HEIGHT\n\t_follow(0.0)\n\t_read()","\tcamera.keep_aspect = Camera3D.KEEP_HEIGHT\n\t_follow(0.0)\n\t_read()\n\tvar physics_qa := get_node_or_null(\"/root/QAPhysicsAB\")\n\tif physics_qa:\n\t\tphysics_qa.attach_lab(self)")
    cfg=game/"project.godot"
    replace_once(cfg,'config/name="UNBOUND"','config/name="UNBOUND Physics QA"')
    replace_once(cfg,'run/main_scene="res://game/World.tscn"','run/main_scene="res://lab/DrivingLab.tscn"')
    replace_once(cfg,"[display]","[autoload]\nQAPhysicsAB=\"*res://qa_ab/PhysicsAB.gd\"\n\n[display]")
    preset=game/"export_presets.cfg"
    for old,new in [('package/unique_name="org.teamds.unbound"',f'package/unique_name="{PACKAGE}"'),('package/name="UNBOUND"','package/name="UNBOUND Physics QA"'),('package/signed=true','package/signed=false'),('version/name="0.4.4"','version/name="R2B-AB-QA1"'),('version/code=8','version/code=1'),('exclude_filter="tests/*,*.md,*.csv,*.translation"','exclude_filter="tests/*,*.csv,*.translation"'),('include_filter="vehicles/unbound/view/geometry.json"','include_filter="vehicles/unbound/view/geometry.json,vehicles/unbound/core/README.md"')]:
        replace_once(preset,old,new)
    cfg_text=preset.read_text()
    assert "keystore/" not in cfg_text and "gradle_build/use_gradle_build=false" in cfg_text and "permissions/internet=false" in cfg_text
    cache=game/".godot";cache.mkdir()
    with zipfile.ZipFile(TEMPLATE) as z:
        icons={"main_192x192":"icon","adaptive_foreground_432x432":"icon_foreground","adaptive_background_432x432":"icon_background","adaptive_monochrome_432x432":"icon_monochrome"}
        with preset.open("a",encoding="utf-8",newline="\n") as f:
            for field,n in icons.items():
                dest=cache/(n+".webp")
                dest.write_bytes(z.read("res/mipmap-xxxhdpi-v4/"+n+".webp"))
                f.write(f'\nlauncher_icons/{field}="res://.godot/{n}.webp"')
            f.write("\n")
    record["snapshot"]={"tracked_paths":len(tracked),"source_bytes":total,"scope":"DrivingLab + vehicles only (all three models), no World/player/city or production saves"}
    record["qa_sources"]={str(p.relative_to(game)):sha(p) for p in (qa/"PhysicsAB.gd",qa/"FeatureGate.gd",tests/"qa_ab_smoke.gd",game/"lab/DrivingLab.gd",core/"VehicleController.gd",core/"Wheel.gd",cfg,preset)}
    return game
def main():
    check_live();assert sha(PATCH)==PATCH_SHA
    before=sha(index_path())
    sdk,jdk,tools=paths()
    version=sp.check_output([str(ENGINE),"--version"],env=ENV,creationflags=FLAGS).decode().strip()
    assert version=="4.8.stable.official.6b1d9928d"
    temp_root=Path(tempfile.gettempdir()).resolve()
    for p in (temp_root,REPO):
        assert shutil.disk_usage(p).free>=4*1024**3,"Need >=4GiB free on "+str(p)
    out=REPO/"build"/("UNBOUND-Physics-AB-R2B-"+datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    out.mkdir()
    rec={"pin":PIN,"engine":version,"combined_patch_sha256":PATCH_SHA,"package":PACKAGE,"scope":"local unsigned-export then independent ephemeral QA signature; no install, push, network, production changes","steps":{}}
    def save(): (out/"receipt.json").write_text(json.dumps(rec,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    print("QA AB BUILD",out,flush=True);save()
    try:
        with tempfile.TemporaryDirectory(prefix="UNBOUND-physics-AB-",dir=temp_root) as td:
            tmp=Path(td).resolve();assert tmp.parent==temp_root and tmp.name.startswith("UNBOUND-physics-AB-")
            game=prepare(tmp,rec);save()
            editor=tmp/"editor_data";template_dir=editor/"export_templates/4.8.stable";template_dir.mkdir(parents=True)
            shutil.copyfile(TEMPLATE,template_dir/"android_debug.apk")
            for x in (ENGINE,ENGINE.with_name("Godot_v4.8-stable_win64.exe")):
                shutil.copyfile(x,tmp/x.name)
            (tmp/"_sc_").touch(exist_ok=False)
            (editor/"editor_settings-4.8.tres").write_text(
                '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                f'export/android/android_sdk_path = "{sdk.as_posix()}"\n'
                f'export/android/java_sdk_path = "{jdk.as_posix()}"\n'
                'export/android/shutdown_adb_on_exit = false\n',encoding="utf-8")
            env=ENV.copy()
            for k in ("APPDATA","LOCALAPPDATA","HOME","USERPROFILE","XDG_CONFIG_HOME","XDG_DATA_HOME","XDG_CACHE_HOME","ANDROID_USER_HOME"):
                d=tmp/k;d.mkdir();env[k]=str(d)
            env["UNBOUND_P0_PROFILE"]=str(tmp)
            env["JAVA_HOME"]=str(jdk)
            runner=tmp/ENGINE.name
            def command(name,argv,timeout=240,engine=False,markers=()):
                print("Running",name,flush=True)
                p=sp.run([str(x) for x in argv],env=env,cwd=tmp,capture_output=True,timeout=timeout,creationflags=FLAGS)
                msg=(p.stdout+b"\n"+p.stderr).decode("utf-8",errors="replace")
                log=out/(name+".log");log.write_text(msg,encoding="utf-8")
                fatal=[l for l in msg.splitlines() if ("SCRIPT ERROR" in l or "Parse Error" in l or l.startswith("ERROR:"))] if engine else []
                rec["steps"][name]={"exit":p.returncode,"log_sha256":sha(log),"fatal":fatal,"markers":{m:m in msg for m in markers}};save()
                if p.returncode!=0 or fatal or not all(m in msg for m in markers):
                    print(msg[-4000:],flush=True)
                    raise RuntimeError("Step failed: "+name)
                return msg
            def gd(name,args,markers=(),timeout=240):
                return command(name,[runner,"--headless","--path",game,"--log-file",tmp/(name+"-engine.log"),*args],timeout,True,markers)
            gd("import",["--import"],timeout=360)
            gd("startup",["--audio-driver","Dummy","--fixed-fps","60","--quit-after","150"],
               markers=("QA_AB_STOCK_DEFAULT true",),timeout=120)
            gd("qa_ab_smoke",["--audio-driver","Dummy","--fixed-fps","60","--script","res://tests/qa_ab_smoke.gd"],
               markers=("QA_AB_PROFILE_ISOLATED=true","QA_AB_SMOKE checks="," failures=0"),timeout=180)
            unsigned=tmp/"unsigned.apk";aligned=tmp/"aligned.apk";apk=tmp/"UNBOUND-Physics-AB-R2B.apk"
            gd("export",["--export-debug","Android",unsigned],timeout=360)
            command("align",[tools/"zipalign.exe","-P","16","4",unsigned,aligned])
            # Isolated short-lived dev signature. No user's keystore is read or copied.
            env["UNBOUND_QA_TEMP_PASS"]=secrets.token_hex(24)
            keystore=tmp/"ephemeral-preview.p12"
            command("signkey",[jdk/"bin/keytool.exe","-genkeypair","-keystore",keystore,"-storetype","PKCS12","-storepass:env","UNBOUND_QA_TEMP_PASS","-alias","preview","-keyalg","RSA","-keysize","2048","-validity","365","-dname","CN=UNBOUND Physics QA Local Preview"])
            signer=tools/"lib/apksigner.jar"
            command("sign",[jdk/"bin/java.exe","-jar",signer,"sign","--ks",keystore,"--ks-pass","env:UNBOUND_QA_TEMP_PASS","--out",apk,aligned])
            env.pop("UNBOUND_QA_TEMP_PASS",None)
            cert=command("verify_signature",[jdk/"bin/java.exe","-jar",signer,"verify","--verbose","--print-certs",apk],markers=("Verifies",))
            command("verify_alignment",[tools/"zipalign.exe","-c","-P","16","4",apk])
            badging=command("badging",[tools/"aapt2.exe","dump","badging",apk],markers=(f"package: name='{PACKAGE}'",))
            with zipfile.ZipFile(apk) as z:
                names=z.namelist()
                assert set(n.split("/")[1] for n in names if n.startswith("lib/") and n.endswith(".so"))=={"arm64-v8a","x86_64"}
                assert not any(n.startswith("assets/tests/") or re.search(r"\.(keystore|jks|pfx|p12|key|pem|ps1|bak|apk)$",n,re.I) for n in names)
                requirements=["assets/project.binary","assets/qa_ab/PhysicsAB.gdc","assets/qa_ab/FeatureGate.gdc","assets/vehicles/unbound/core/VehicleController.gdc","assets/vehicles/unbound/core/Wheel.gdc","assets/vehicles/unbound/core/TireCurveP1R2B.gdc","assets/vehicles/unbound/view/geometry.json","assets/vehicles/unbound/core/README.md","lib/arm64-v8a/libgodot_android.so","lib/x86_64/libgodot_android.so"]
                assert all(n in names for n in requirements),[n for n in requirements if n not in names]
                for n in ["lab/DrivingLab.tscn","vehicles/unbound/core/Sport.tscn","vehicles/unbound/core/DriverInput.tscn","vehicles/unbound/core/Hatch.tres","vehicles/unbound/core/Offroad.tres"]:
                    assert any(x.startswith("assets/"+n) for x in names),n
                for n in ["sport97.glb","hatch.glb","offroad.glb","sport97_cabin.glb","sport97_steering.glb"]:
                    assert any(x.startswith("assets/.godot/imported/"+n+"-") and x.endswith(".scn") for x in names),n
                (out/"apk-entries.txt").write_text("\n".join(names)+"\n",encoding="utf-8")
                rec["apk_checks"]={"resources":True,"secrets_and_tests_absent":True,"abi":["arm64-v8a","x86_64"],"package":PACKAGE,"signer_digest_lines":[l for l in cert.splitlines() if "certificate SHA-256 digest:" in l],"badging":[l for l in badging.splitlines() if l.startswith(("package:","native-code:","sdkVersion:","targetSdkVersion:", "application-label:"))]}
            target=out/apk.name
            assert not target.exists();shutil.copyfile(apk,target)
            rec["apk"]={"path":str(target),"bytes":target.stat().st_size,"sha256":sha(target)}
            save()
    finally:
        check_live(); rec["live_source_clean"]=True;rec["index_unchanged"]=sha(index_path())==before;save()
    assert rec["index_unchanged"]
    print(json.dumps(rec["apk"],ensure_ascii=False),flush=True)
if __name__=="__main__":main()
