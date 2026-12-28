"""Independent, mutually exclusive alternative: two-line early return for an open differential.
Reproduce the existing fault, check it vanished, then run original road/axle/offroad fixtures."""
import json, tempfile, subprocess as sp, shutil, os
from pathlib import Path
import runpy
shared=runpy.run_path(str(Path(__file__).with_name('run_ab.py')))
ROOT,HERE,CORE,PIN,git,capture=[shared[k] for k in ('ROOT','HERE','CORE','PIN','git','capture')]
def main():
    assert git('rev-parse','HEAD').decode().strip()==PIN
    files=[s for s in git('ls-tree','-r','--name-only',PIN,'--',CORE).decode().splitlines() if s.endswith(('.gd','.tres','.tscn'))]
    files+=['godot/vehicles/unbound/view/geometry.json']+[f'godot/tests/physics/{k}.gd' for k in ('maneuvers','drivetrain','axles','offroad')]
    src={f:git('show',f'{PIN}:{f}') for f in files}
    exe=ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'
    out={}
    with tempfile.TemporaryDirectory(prefix='UNBOUND-P2-open-') as td:
        tmp=Path(td).resolve();assert tmp.parent==Path(tempfile.gettempdir()).resolve() and tmp.name.startswith('UNBOUND-P2-open-')
        for side in ('STOCK','OPEN_ONLY'):
            dest=tmp/side; game=dest/'godot';home=dest/'home';home.mkdir(parents=True)
            env=os.environ.copy()
            for k in ('HOME','USERPROFILE','APPDATA','LOCALAPPDATA','XDG_DATA_HOME','XDG_CONFIG_HOME','XDG_CACHE_HOME'):env[k]=str(home)
            for path,b in src.items():
                target=dest/path;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(b)
            if side=='OPEN_ONLY':sp.run(['git','apply','--no-index',str(HERE/'open-only.patch')],cwd=dest,check=True)
            proj='config_version=5\n[application]\nconfig/name="P2-open-only-QA"\n[physics]\n3d/physics_engine="Jolt Physics"\ncommon/physics_ticks_per_second=60\ncommon/physics_interpolation=true\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n'
            (game/'project.godot').write_text(proj,encoding='utf-8')
            shutil.copyfile(HERE/'test_open.gd',game/'test_open.gd')
            cases={'open':'res://test_open.gd'}
            if side=='OPEN_ONLY':cases.update({k:'res://tests/physics/'+k+'.gd' for k in ('drivetrain','axles','offroad')})
            for name,script in cases.items():
                cr,t=capture([str(exe),'--headless','--path',str(game),'--fixed-fps','60','--script',script,'--log-file',str(dest/(name+'.log'))],dest,env)
                lines=[s for s in t.splitlines() if s.startswith(('OPEN_FAULT ','ERROR:','SCRIPT ERROR:','Drive:','Drivetrain failures','Axle failures','Offroad failures','Front share ','Offroad 0-100 ','Roll '))]
                out[side+'_'+name]={'exit':cr,'lines':lines}
                if cr or ('ERROR:' in t):out[side+'_'+name]['tail']=t.splitlines()[-12:]
    print(json.dumps(out,indent=2))
    original=json.loads(out['STOCK_open']['lines'][0].split(' ',1)[1])
    fixed=json.loads(out['OPEN_ONLY_open']['lines'][0].split(' ',1)[1])
    assert original['nonzero_intershaft_bias']>0 and fixed['nonzero_intershaft_bias']==0 and fixed['cases']==original['cases']
    assert all(v['exit']==0 and 'tail' not in v and v['lines'] for v in out.values())
if __name__=='__main__': main()
