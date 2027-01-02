"""Copy only independently built yard assets into an isolated copy. No shared world edits."""
import argparse,hashlib,shutil,json
from pathlib import Path
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t10-yards';B=R/'build'
def install(target):
 target=target.resolve()
 if not target.is_relative_to(B) or target.is_relative_to(B/'tomsk_t7_patch_world') or target==B or not (target/'project.godot').is_file():raise ValueError('Expected independent project copy under build/, not T7 shared or production.')
 info=json.loads((O/'TomskT10Yards.index.json').read_text('utf8'));assert hashlib.sha256((O/'TomskT10Yards.pack').read_bytes()).hexdigest()==info['sha256']
 directory=target/'game/world/tomsk';directory.mkdir(parents=True,exist_ok=True)
 for suffix in ('gd','index.json','pack'):shutil.copyfile(O/('TomskT10Yards.'+suffix),directory/('TomskT10Yards.'+suffix))
 print('Yards installed assets-only:',directory)
if __name__=='__main__':
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--target',type=Path,required=True);install(parser.parse_args().target)
