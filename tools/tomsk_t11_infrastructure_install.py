"""Install only the isolated T11 visual assets. Does not patch World or enable it."""
from pathlib import Path
import argparse,shutil
R=Path(__file__).resolve().parents[1]
def main():
 a=argparse.ArgumentParser();a.add_argument('--project',required=True,type=Path);args=a.parse_args();d=args.project.resolve()
 if not (d/'project.godot').is_file():raise SystemExit('Pass an existing staging Godot project.')
 if d==(R/'godot').resolve():raise SystemExit('Do not install into production from this prototype.')
 o=d/'game/world/tomsk/t11';o.mkdir(parents=True,exist_ok=True)
 for f in ('TomskT11Infrastructure.gd','TomskT11Data.json.gz','NOTICE.txt'):shutil.copyfile(R/'docs/tomsk-t11-infrastructure'/f,o/f)
 print('T11 assets installed:',o)
if __name__=='__main__':main()
