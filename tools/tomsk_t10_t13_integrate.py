"""Root integration of independent Astra layers on the separate T9 copy."""
from pathlib import Path
import shutil,subprocess,sys,argparse
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t10-t13-integration';P=R/'build/tomsk_t10_t13_integrated/project'

def copy(src,dst):
    if not src.is_file():raise FileNotFoundError(src)
    dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
def run(*args):subprocess.run([sys.executable,'-B',*map(str,args)],cwd=R,check=True)
def main():
    p=argparse.ArgumentParser();p.add_argument('modules',nargs='*',choices=['streets','yards','infra','buildings']);a=p.parse_args()
    if not (P/'project.godot').is_file():raise RuntimeError('Separate integration copy required')
    res=P/'game/world/tomsk';copy(O/'TomskT10T13Layers.gd',res/'TomskT10T13Layers.gd')
    f=res.parent/'TomskRoaded.gd';s=f.read_text('utf8')
    if 'var late_layers:Node3D' not in s:
        k='var urban_fill:Node3D';assert s.count(k)==1;s=s.replace(k,k+'\nvar late_layers:Node3D')
        k='\t\tadd_child(urban_fill)\n\tsuper()';assert s.count(k)==1;s=s.replace(k,'\t\tadd_child(urban_fill)\n\tif OS.get_cmdline_user_args().has("--tomsk-t10-streets") or OS.get_cmdline_user_args().has("--tomsk-t10-yards") or OS.get_cmdline_user_args().has("--tomsk-t11-infrastructure"):\n\t\tlate_layers=load("res://game/world/tomsk/TomskT10T13Layers.gd").new()\n\t\tadd_child(late_layers)\n\tsuper()')
        k='\tif is_instance_valid(urban_fill) and urban_fill.is_inside_tree():urban_fill.prepare_focus(foot,vehicle)';assert s.count(k)==1;s=s.replace(k,k+'\n\tif is_instance_valid(late_layers) and late_layers.is_inside_tree():late_layers.prepare_focus(foot,vehicle)');f.write_text(s,encoding='utf8')
    for module in a.modules:
        if module=='streets':
            for src,dst in [(R/'tools/tomsk_t10_streets.gd','TomskT10Streets.gd'),(R/'tools/tomsk_t10_streets.gdshader','TomskT10Streets.gdshader'),(R/'build/tomsk_t10_streets/TomskT10Streets.pack','TomskT10Streets.pack'),(R/'build/tomsk_t10_streets/TomskT10Streets.index.json','TomskT10Streets.index.json')]:copy(src,res/dst)
        elif module=='yards':run(R/'tools/tomsk_t10_yards_install.py','--target',P)
        elif module=='infra':run(R/'tools/tomsk_t11_infrastructure_install.py','--project',P)
        elif module=='buildings':run(R/'tools/tomsk_t12_buildings.py','install',P)
        print('Integrated',module,flush=True)
if __name__=='__main__':main()
