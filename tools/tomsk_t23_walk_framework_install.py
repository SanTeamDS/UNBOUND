"""Install T23 read-only data/query in an explicit staging project. No script hooks."""
from pathlib import Path
import argparse,hashlib,shutil,json
R=Path(__file__).resolve().parents[1]
def main():
    p=argparse.ArgumentParser();p.add_argument('--project',required=True,type=Path);p.add_argument('--qa',action='store_true');a=p.parse_args()
    root=a.project.resolve();assert (root/'project.godot').is_file()
    assert root!=(R/'godot').resolve(),'Use an explicit isolated project for T23'
    doc=R/'docs/tomsk-t23-walk-framework';build=R/'build/tomsk_t23_walk_framework'
    src=doc if (doc/'TomskT23Walk.pack').is_file() else build
    report=json.loads((src/'framework-report.json').read_text('utf8'))
    sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
    assert sha(src/'TomskT23Walk.pack')==report['pack_hash'] and sha(src/'TomskT23Walk.index.json')==report['index_hash']
    dest=root/'game/world/tomsk/t23';dest.mkdir(parents=True,exist_ok=True)
    for n in ('TomskT23Walk.pack','TomskT23Walk.index.json'):
        shutil.copyfile(src/n,dest/n)
    reader=R/'tools/tomsk_t23_walk_framework.gd'
    if not reader.is_file():reader=doc/'TomskT23WalkFramework.gd'
    shutil.copyfile(reader,dest/'TomskT23WalkFramework.gd')
    if a.qa:
        shutil.copyfile(src/'runtime-fixture.json',dest/'TomskT23WalkFixture.json')
        test=R/'tools/tomsk_t23_walk_framework_test.gd'
        if not test.is_file():test=doc/'TomskT23WalkTest.gd'
        target=root/'tests/integration';target.mkdir(parents=True,exist_ok=True);shutil.copyfile(test,target/'TomskT23WalkTest.gd')
    print(json.dumps({'project':str(root),'target':str(dest),'pack_hash':report['pack_hash'],'no_world_hooks':True,'query':'RefCounted.Open once; sector_at/query_sector/connections/nearest/feature_by_id/nearby_features'},indent=2))
if __name__=='__main__':main()

