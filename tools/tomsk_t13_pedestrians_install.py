"""T13 data-only installer; no editing any existing game code.
--smoke builds/runs own headless sandbox. --project installs only to isolated build (not T7/T8/T9's shared project).
"""
from pathlib import Path
import argparse,hashlib,json,shutil,subprocess
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t13-pedestrians';B=R/'build/tomsk_t13_pedestrians'
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def run():
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--project',type=Path);ap.add_argument('--smoke',action='store_true');args=ap.parse_args()
 if (args.project is None)==(not args.smoke):ap.error('choose exactly one: --smoke or --project DIR')
 dst=(B/'project' if args.smoke else args.project).resolve()
 if not dst.is_relative_to((R/'build').resolve()) or dst==(R/'build/tomsk_t7_patch_world/project').resolve():raise ValueError('isolated build project only')
 if args.smoke:
  dst.mkdir(parents=True,exist_ok=True)
  (dst/'project.godot').write_text('config_version=5\n[application]\nconfig/name="T13 pedestrian smoke"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
 elif not (dst/'project.godot').is_file():raise ValueError('existing isolated project required')
 out=dst/'game/world/tomsk';out.mkdir(parents=True,exist_ok=True)
 report=json.loads((O/'T13-report.json').read_text('utf8'));idx=json.loads((O/'TomskT13People.index.json').read_text('utf8'))
 if digest(O/'TomskT13People.pack')!=idx['pack_sha256']:raise ValueError('stale or corrupt T13 pack')
 if not args.smoke:
  # Reject projects where source terrain/roads/decor differ from the audited variant, or missing inputs.
  for f,h in [('TomskT7RoadsDistrictOpt.t5r',report['inputs']['T7_road']),('TomskT7TerrainDistrictOpt.json',report['inputs']['T7_terrain']),('TomskRoadGraph.t5g',report['inputs']['graph']),('TomskT6GraphOverlay.json',report['inputs']['overlay']),('TomskT9Cells.pack',report['t9_pack_sha256'])]:
   if not (out/f).is_file() or digest(out/f)!=h:raise ValueError('requires matching T9/district-opt input '+f)
 for n in ('TomskT13Pedestrians.gd','TomskT13People.pack','TomskT13People.index.json'):
  shutil.copyfile(O/n,out/n)
 if args.smoke:
  shutil.copyfile(O/'T13Smoke.gd',dst/'T13Smoke.gd')
  cmd=[str(R/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--headless','--path',str(dst),'--user-data-dir',str(B/'userdata'),'--log-file',str(B/'godot.log'),'--script','res://T13Smoke.gd']
  result=subprocess.run(cmd,capture_output=True,encoding='utf8',errors='replace',timeout=120)
  lines=(result.stdout+'\n'+result.stderr).splitlines();print('\n'.join(lines[-20:]))
  data=next((json.loads(s[len('T13_SMOKE '):]) for s in lines if s.startswith('T13_SMOKE ')),None)
  if result.returncode or not data or not data['ok'] or any('SCRIPT ERROR:' in l or 'Parse Error:' in l for l in lines):raise RuntimeError('T13 headless failed')
  (O/'T13-smoke.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n',encoding='utf8')
 else:print('T13 data + visual script installed; opt-in wiring is left to integration loader.')
if __name__=='__main__':run()
