"""Opt-in visual-only patch T20. Explicit project target; no mutation of main godot."""
from pathlib import Path
import argparse,hashlib,shutil,json
R=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    a=argparse.ArgumentParser();a.add_argument('--project',required=True,type=Path);args=a.parse_args()
    root=args.project.resolve()
    # Protect the user's main source during this isolated experiment.
    assert root!=(R/'godot').resolve(),'T20 installer only supports an explicit staging project'
    assert (root/'project.godot').is_file()
    f=root/'game/world/TomskFlat.gd';before=f.read_text('utf-8-sig')
    h=sha(f);s=before
    helper=root/'game/world/tomsk/TomskT20TerrainSlots.gd'
    src=R/'tools/tomsk_t20_performance_slots.gd'
    if not src.is_file():src=R/'docs/tomsk-t20-performance/TomskT20TerrainSlots.gd'
    for old,new in [
        ('var _renderers: Array[MultiMesh] = []','var _renderers: Array[MultiMesh] = []\nvar _t20_visual_slots:RefCounted\nvar _t20_incremental:=RuntimeFlags.args().has("--unbound-t20-terrain-slots")'),
        ('\t\tview.multimesh = mm','\t\tview.multimesh = mm\n\t\tif _t20_incremental:view.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF'),
        ('\tif _renderers.is_empty(): return\n\tvar counts := [0,0]','\tif _renderers.is_empty(): return\n\tif _t20_incremental:\n\t\tif _t20_visual_slots==null:_t20_visual_slots=load("res://game/world/tomsk/TomskT20TerrainSlots.gd").new()\n\t\t_t20_visual_slots.sync(self,_renderers,wanted,COLS,ROWS)\n\t\treturn\n\tvar counts := [0,0]')]:
        # Only exact current insertion points; fail closed if main changed.
        if new in s:continue
        assert s.count(old)==1,('T20 guard mismatch',old)
        s=s.replace(old,new)
    prefix='func prepare_focus(foot: Vector3, vehicle: Vector3) -> void:'
    guard='\tif _renderers.is_empty(): return'
    def physics_only(txt):return txt[txt.index(prefix):txt.index(guard,txt.index(prefix))]
    assert physics_only(before)==physics_only(s)
    shutil.copyfile(src,helper)
    if s!=before:f.write_text(s,'utf8')
    print(json.dumps({'project':str(root),'source_sha256':h,'patched_sha256':sha(f),'helper_sha256':sha(helper),'physics_prefix_sha256':hashlib.sha256(physics_only(s).encode()).hexdigest(),'flag':'--unbound-t20-terrain-slots','other_scripts_touched':0},indent=2))
if __name__=='__main__':main()

