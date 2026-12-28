"""Build two small disposable *text-only* fixtures from pinned Git blobs.
Does not read or write the Git index, touch the live game or copy the map.
No measurement of host/phone CPU or rendered FPS. All simulation is headless.
Requires already-installed matching Godot 4.8 and an otherwise-idle test slot.
Usage: python -I -B run_ab.py [--stage-check] [--engine PATH]
"""
import argparse, json, os, re, shutil, subprocess as sp, tempfile
from pathlib import Path
from hashlib import sha256

HERE=Path(__file__).resolve().parent
ROOT=next(d for d in HERE.parents if (d/".git").exists())
PIN='78a60f8449ecc5e4d42e028eb3c6cc93936de74c'
CORE='godot/vehicles/unbound/core/'
def git(*args):
    return sp.check_output(['git','-C',str(ROOT),*args],stderr=sp.STDOUT)
def capture(args,wd,env,deadline=60):
    r=sp.run(args,cwd=wd,env=env,stdout=sp.PIPE,stderr=sp.STDOUT,timeout=deadline)
    return r.returncode,r.stdout.decode('utf-8','replace')
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--engine',type=Path,default=ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe')
    parser.add_argument('--stage-check',action='store_true',help='No Godot or perf runs; only verify blobs, patch application, and scope.')
    args=parser.parse_args()
    if git('rev-parse','HEAD').decode().strip()!=PIN:
        raise SystemExit('HEAD no longer matches approved baseline; rebase first.')
    sources=[s for s in git('ls-tree','-r','--name-only',PIN,'--',CORE).decode().splitlines() if s.endswith(('.gd','.tres','.tscn'))]
    sources+=['godot/vehicles/unbound/view/geometry.json','godot/tests/physics/maneuvers.gd','godot/tests/physics/drivetrain.gd', 'godot/tests/physics/axles.gd','godot/tests/physics/offroad.gd']
    sourcebytes={f:git('show',f'{PIN}:{f}') for f in sources}
    for path,b in sourcebytes.items():
        local=(ROOT/path).read_bytes().replace(b'\r\n',b'\n')
        if local!=b.replace(b'\r\n',b'\n'): raise SystemExit('Live source differs from pin: '+path)
    output={'source':PIN,'patch_sha256':sha256((HERE/'powertrain.patch').read_bytes()).hexdigest(),'scenarios':{}}
    with tempfile.TemporaryDirectory(prefix='UNBOUND-P2-QA-') as td:
        tmp=Path(td).resolve()
        assert tmp.parent==Path(tempfile.gettempdir()).resolve() and tmp.name.startswith('UNBOUND-P2-QA-')
        for side in ['STOCK','PATCH_OFF','PATCH_ON']:
            dest=tmp/side; game=dest/'godot'; home=dest/'private_userdata'
            game.mkdir(parents=True); home.mkdir()
            env=os.environ.copy()
            for k in ('HOME','USERPROFILE','APPDATA','LOCALAPPDATA','XDG_DATA_HOME','XDG_CONFIG_HOME','XDG_CACHE_HOME'): env[k]=str(home)
            for path,b in sourcebytes.items():
                target=dest/path; target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(b)
            if side!='STOCK':
                sp.run(['git','apply','--no-index','--whitespace=error',str(HERE/'powertrain.patch')],cwd=dest,check=True)
                # Same helper bytes in the actual patch and the pure test harness.
                assert (dest/(CORE+'P2Powertrain.gd')).read_text(encoding='utf-8')==(HERE/'P2Powertrain.gd').read_text(encoding='utf-8')
            # This explicitly selects the same solver, tick and interpolation as main.
            # Renderer/headless setting and no city resources distinguish this from a device run.
            (game/'project.godot').write_text('config_version=5\n[application]\nconfig/name="P2-Temporary-QA"\n[physics]\n3d/physics_engine="Jolt Physics"\ncommon/physics_ticks_per_second=60\ncommon/physics_interpolation=true\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf-8')
            if side=='PATCH_ON':
                scene=dest/(CORE+'Sport.tscn')
                text=scene.read_text(encoding='utf-8'); needle='spec = ExtResource("2")'
                assert text.count(needle)==1
                scene.write_text(text.replace(needle,needle+'\nexperimental_p2_powertrain = true'),encoding='utf-8')
            if args.stage_check: continue
            exe=args.engine.resolve()
            if side=='STOCK':
                code,ver=capture([str(exe),'--version'],dest,env)
                assert code==0 and re.match(r'^4\.8\.stable\.',ver.strip()), ver
                output['engine']=ver.strip()
            tests={'stock_drivetrain':'res://tests/physics/drivetrain.gd','axles':'res://tests/physics/axles.gd','offroad':'res://tests/physics/offroad.gd'}
            if side=='PATCH_ON':
                for f in ['P2Powertrain.gd','test_p2.gd']: shutil.copyfile(HERE/f,game/f)
                tests={'scalar':'res://test_p2.gd',**tests}
            for test,script in tests.items():
                code,out=capture([str(exe),'--headless','--path',str(game),'--fixed-fps','60','--script',script,'--log-file',str(dest/(test+'.log'))],dest,env)
                lines=[s for s in out.splitlines() if s.startswith(('Drive:','Drivetrain failures','Axle failures','Offroad failures','Front share ','Offroad 0-100 ','Roll ','P2_QA','ERROR:','SCRIPT ERROR:'))]
                output['scenarios'][side+'_'+test]={'exit':code,'lines':lines}
                if code!=0 or 'ERROR:' in out or not any(s.startswith(('Drivetrain failures 0','Axle failures 0','Offroad failures 0','P2_QA')) for s in lines):
                    output['scenarios'][side+'_'+test]['tail']=out.splitlines()[-24:]
            if not args.stage_check and side=='PATCH_OFF':
                output['default_off_stock_trace_identical']=all(output['scenarios']['STOCK_'+t]==output['scenarios']['PATCH_OFF_'+t] for t in tests)
    print(json.dumps(output,indent=2,ensure_ascii=True))
    if args.stage_check: return
    if not output.get('default_off_stock_trace_identical') or any(s.get('tail') or s['exit']!=0 for s in output['scenarios'].values()):
        raise SystemExit(1)
if __name__=='__main__': main()
