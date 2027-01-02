"""Install the verified visual-only curb model into isolated district copy."""
from pathlib import Path
import shutil,sys,json
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';world=stage/'project/game/world';res=world/'tomsk';detail=stage/('district-details-'+sys.argv[1]);assert (detail/'report.json').is_file()
for src,dst in [(detail/'curbs.json',res/'TomskT7Curbs.json'),(ROOT/'tools/tomsk_t7_street_detail.gd',res/'TomskT7StreetDetail.gd')]:
 assert not dst.exists();shutil.copyfile(src,dst)
p=world/'TomskRoaded.gd';t=p.read_text('utf8');anchor='var roads:Roads';assert t.count(anchor)==1;t=t.replace(anchor,anchor+'\nvar street_detail=preload("res://game/world/tomsk/TomskT7StreetDetail.gd").new()');old='add_child(roads)\n\tsuper()';assert t.count(old)==1;t=t.replace(old,'add_child(roads)\n\tadd_child(street_detail)\n\tsuper()');old='roads.prepare_focus(foot,vehicle)';assert t.count(old)==1;t=t.replace(old,'roads.prepare_focus(foot,vehicle)\n\tif is_instance_valid(street_detail) and street_detail.is_inside_tree():street_detail.prepare_focus(tile_at(foot),tile_at(vehicle))');p.write_text(t,encoding='utf8');print('Visual curb model installed; no collision geometry added')
