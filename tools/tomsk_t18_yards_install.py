"""Assets-only installer for an independently prepared T18 staging project; never main."""
import argparse,hashlib,shutil,json
from pathlib import Path
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t18-yards';B=R/'build'
def install(target):
 target=target.resolve()
 if not target.is_relative_to(B) or target==B or not (target/'project.godot').is_file():raise ValueError('Expected independent project copy under build/')
 info=json.loads((O/'TomskT18Yards.index.json').read_text('utf8'));assert hashlib.sha256((O/'TomskT18Yards.pack').read_bytes()).hexdigest()==info['sha256']
 directory=target/'game/world/tomsk';directory.mkdir(parents=True,exist_ok=True)
 for suffix in ('gd','index.json','pack'):shutil.copyfile(O/('TomskT18Yards.'+suffix),directory/('TomskT18Yards.'+suffix))
 print('Yards T18 installed assets-only:',directory)
if __name__=='__main__':
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--target',type=Path,required=True);install(parser.parse_args().target)
