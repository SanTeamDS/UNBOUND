"""Install T15 shader and independent paint assets into a staging Godot project."""
from pathlib import Path
import argparse,shutil
R=Path(__file__).resolve().parents[1]
def main():
 a=argparse.ArgumentParser();a.add_argument('--project',required=True,type=Path);args=a.parse_args();d=args.project.resolve()
 if not (d/'project.godot').is_file():raise SystemExit('Pass an existing staging Godot project.')
 if d==(R/'godot').resolve():raise SystemExit('Production not modified by prototype.')
 if not (d/'game/world/tomsk/TomskT7CityMacro.png').is_file():raise SystemExit('T7 authorized material library missing.')
 o=d/'game/world/tomsk/t15';o.mkdir(parents=True,exist_ok=True)
 for f in ('TomskT15CityRoad.gdshader','TomskT15LanePaint.gdshader','TomskT15LaneVisual.gd','TomskT15Paint.index.json','TomskT15Paint.pack','NOTICE.txt'):shutil.copyfile(R/'docs/tomsk-t15-visual'/f,o/f)
 print('T15 visual assets installed:',o)
if __name__=='__main__':main()
