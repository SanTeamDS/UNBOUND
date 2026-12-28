"""Run from any directory on the pinned Windows checkout: python QA/physics-modernization/P0/run_p0.py
Single process at a time; no network, APKs, game setting writes, or imports. Requires populated project import cache.
Fast headless deterministic fixed-step mode is not rendered frame rate. Refuses user:// outside scratch.
"""
from pathlib import Path
import csv, ctypes, datetime, hashlib, json, os, platform, subprocess, sys, tempfile, time
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
GODOT = REPO / 'build/engine48/Godot_v4.8-stable_win64_console.exe'
SUITES = ['MAIN', 'migration/WorldIntegrationTest', 'integration/DrivingLabTest', 'integration/RiversideParkingTest',
          'integration/VehicleCityRouteTest','integration/VehicleAdapterTest',
          'brakes/BrakeSystemTest','brakes/StoppingTest','physics/TireModelTest','physics/tire_curves',
          'physics/tread_contact','physics/axles','physics/drivetrain','physics/transmission_next',
          'physics/drift_control','physics/p0_drift','physics/maneuvers','physics/curbs',
          'physics/offroad','physics/steering_rack','physics/suspension_differential',
          'physics/suspension_v2','physics/water_manual','integration/Assists']
def sha(p):
    with open(p,'rb') as src: return hashlib.file_digest(src,'sha256').hexdigest()
def git(*args):
    return subprocess.check_output(['git',*args], cwd=REPO, encoding='utf-8',errors='replace').strip()
def main():
    pin=git('rev-parse','HEAD'); now=datetime.datetime.now().astimezone()
    out = HERE / 'runs' / now.strftime('%Y%m%d-%H%M%S-%f')
    out.mkdir(parents=True,exist_ok=False)
    initial = git('status','--porcelain','--','godot')
    initial_diff = hashlib.sha256(subprocess.check_output(['git','diff','HEAD','--','godot'],cwd=REPO)).hexdigest()
    receipt={'started':now.isoformat(),'os':platform.platform(),'cpu':platform.processor(),'git':pin,'starting_godot_status':initial,'starting_tracked_diff_sha256':initial_diff,'engine':subprocess.check_output([GODOT,'--version']).decode().strip(),'engine_sha256':sha(GODOT.with_name('Godot_v4.8-stable_win64.exe')),'physics_ticks_per_second':60,'renderer':'dummy (headless)','main':'res://game/World.tscn','test_entry':'res://lab/DrivingLab.tscn; main World.tscn','runner_sha256':sha(__file__),'scenarios':{},'performance':'No FPS from fixed-fps. Wall seconds include startup/exit. Timed physics callbacks and headless loop are from separate bench script, not process-wide CPU utilization.'}
    env=os.environ.copy()
    with tempfile.TemporaryDirectory(prefix='unbound-p0-physics-') as td:
        env['UNBOUND_P0_PROFILE']=td
        for key in ('APPDATA','LOCALAPPDATA','HOME','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME'):
            p=Path(td)/key;p.mkdir();env[key]=str(p)
        def run(tag, extra, timeout=100):
            meter=None
            if tag=='bench':
                from cpu_meter import Meter
                env['UNBOUND_P0_IPC']=str(Path(td)/'ipc')
                meter=Meter(env['UNBOUND_P0_IPC'], GODOT.with_name('Godot_v4.8-stable_win64.exe'))
            args=[str(GODOT),'--headless','--path',str(REPO/'godot'),'--log-file',str(Path(td)/'engine.log'),'--fixed-fps','60',*extra]
            start=time.perf_counter()
            try:
                cp=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env,cwd=REPO,timeout=timeout)
                output=cp.stdout.decode('utf-8','replace')
                code=cp.returncode
            except subprocess.TimeoutExpired as e:
                output=(e.stdout or b'').decode('utf-8','replace')+'\nTIMEOUT';code=124
            if meter: meter.close()
            output=output.replace('\r\n','\n')
            duration=time.perf_counter()-start
            path=out/(tag.replace('/','_')+'.log')
            path.write_text(output,encoding='utf-8')
            errors=[line.strip() for line in output.splitlines() if 'SCRIPT ERROR:' in line or line.lstrip().startswith('ERROR:')]
            receipt['scenarios'][tag]={'exit':code,'elapsed_wall_s':round(duration,4),'engine_runtime_errors':errors[:15],'error_line_count':len(errors),'sha256':sha(path)}
            (out/'receipt.json').write_text(json.dumps(receipt,indent=2,ensure_ascii=False),encoding='utf-8')
            print(f'{tag}: exit {code}, {len(errors)} error lines; {duration:.3f}s',flush=True)
            return code
        if run('profile_probe',['--script',str(HERE/'profile_probe.gd')])!=0: raise SystemExit('Refusing to run on personal user://')
        subset=SUITES if not sys.argv[1:] else sys.argv[1:]
        for test in subset:
            if test=='bench':
                env['UNBOUND_P0_METRICS']=str(out/'metrics.json')
                run(test,['--script',str(HERE/'baseline.gd')],timeout=150)
            elif test=='MAIN':
                run('MAIN',['--quit-after','180'])
            elif test in SUITES:
                run(test,['--script','res://tests/'+test+'.gd'])
            else: raise SystemExit('Unknown scenario')
        if not sys.argv[1:] and (HERE/'baseline.gd').exists():
            env['UNBOUND_P0_METRICS']=str(out/'metrics.json')
            run('bench',['--script',str(HERE/'baseline.gd')],timeout=150)
    enddiff=hashlib.sha256(subprocess.check_output(['git','diff','HEAD','--','godot'],cwd=REPO)).hexdigest()
    receipt.update(ending_godot_status=git('status','--porcelain','--','godot'),ending_git=git('rev-parse','HEAD'),ending_tracked_diff_sha256=enddiff)
    (out/'receipt.json').write_text(json.dumps(receipt,indent=2,ensure_ascii=False),encoding='utf-8')
    print(out,flush=True)
    return int(any(s['exit']!=0 or s['error_line_count'] for s in receipt['scenarios'].values()) or receipt['ending_git'] !=pin or enddiff != initial_diff)
if __name__=='__main__': sys.exit(main())
