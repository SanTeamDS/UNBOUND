"""Independent T18 mesh/evidence/old-layer and public streaming entry-point checks."""
import argparse,json,hashlib,gzip,shutil,subprocess
from pathlib import Path
from collections import Counter
import tomsk_t18_yards as t
from tomsk_t18_yards_install import install
from shapely.geometry import Polygon,LineString,Point
from shapely.strtree import STRtree
import shapely as S
import numpy as np
O=t.O;B=t.R/'build/tomsk_t18_yards/qa'
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--godot',type=Path,default=t.R/'build/engine48/Godot_v4.8-stable_win64_console.exe');args0=ap.parse_args();B.mkdir(parents=True,exist_ok=True)
 d=t.js(O/'TomskT18Yards.index.json');raw=(O/'TomskT18Yards.pack').read_bytes();assert hashlib.sha256(raw).hexdigest()==d['sha256']
 # Re-decode every emitted triangle; walls include vertical faces, and their horizontal projection is checked via footprint.
 prev=0;tt=[];mat=[];counts=Counter()
 for group in d['cells'].values():
  for m,(off,n,rs,c) in group.items():
   assert off==prev and n>0;prev+=n;buf=gzip.decompress(raw[off:off+n]);assert len(buf)==rs==36*c
   v=np.frombuffer(buf,np.dtype('<f4')).astype(float).reshape(-1,3,3);assert np.isfinite(v).all()
   normal=np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0]);assert np.min(np.linalg.norm(normal,axis=1))>1.e-7
   tt.extend(v);mat.extend([m]*len(v));counts[m]+=len(v)
 assert prev==len(raw) and dict(counts)==t.js(O/'report.json')['triangles']
 tt=np.array(tt);mat=np.array(mat);xy=tt[:,:,[0,2]];area=S.area(S.polygons(xy));isground=~np.isin(mat,['wall_brick','wall_neutral','gatepost']);assert np.min(area[isground])>1.e-8
 valid=area>1.e-8;polys=S.polygons(xy[valid]);center=tt.mean(axis=1);pc=center[valid];mats=mat[valid]
 print('loaded',len(tt),'faces; indexing previous geometry',flush=True)
 c=t.Ctx()
 # The exact T16 packed roads, old curbs/courtyards, T10 and T15 surfaces separately. No inferred center-only test.
 for tree,label in [(c.bt,'building'),(c.prior,'T10/T15')]:
  pairs=tree.query(polys,predicate='intersects')
  if pairs.size:
   # Tolerate only float32 boundary dust, never substantial surface overlap.
   overlap=S.area(S.intersection(polys[pairs[0]],tree.geometries[pairs[1]]));assert max(overlap)<.00015,(label,float(max(overlap)))
 assert np.all(S.covered_by(polys,c.s.city.buffer(.002))) and not np.any(S.intersects(polys,c.s.wet))
 cc=t.w.cell_ids(t.w.cell_coords(pc[:,[0,2]]))
 for sec in np.unique(cc):
  pp=polys[cc==sec];tree=c.old(int(sec));pairs=tree.query(pp,predicate='intersects')
  if pairs.size:
   ov=S.area(S.intersection(pp[pairs[0]],tree.geometries[pairs[1]]));assert max(ov)<.00015,(int(sec),max(ov))
 # Ground supports exact T7 visual and T3 dry terrain at +0.031m.
 pts=center[isground];h=c.height(pts[:,[0,2]]);err=abs(h+.031-pts[:,1]);assert np.isfinite(err).all() and err.max()<.002
 # Every rendered ground triangle belongs to its source-safe footprint (area/line). Evidence validates source kind/identity.
 ev=t.y.loadgz(O/'yard-evidence.odbl.json.gz');src={t.y.key(el):el for el in t.y.loadgz(t.SRC)['elements']}
 for r in ev['surface_sources']:
  assert r['source'] in src and r['tags']['surface'] in t.MAT
  if r['kind']=='mapped_internal_path_missing_visual':assert r['edge'] in c.edges
 safe={r['id']:S.from_wkb(bytes.fromhex(r['wkb_hex'])) for r in ev['surface_footprints']}
 for r in ev['surface_sources']:
  if not r['kind'].startswith('mapped_internal_path'):
   srcg=t.p.source_geom(src[r['source']],Counter());assert srcg.buffer(.003).covers(safe[r['id']])
 for m in set(mat[isground]):
  src_shapes=[safe[q['id']] for q in ev['surface_footprints'] if q['material']==m];mask=S.union_all(src_shapes).buffer(.003);assert np.all(S.covered_by(S.polygons(xy[(mat==m)&isground]),mask))
 for row in ev['wall_segments']:
  sid,source,kind,a,b,width,h,conf=row;assert source in src and src[source]['tags'].get('barrier') in ('wall','gate','swing_gate')
  foot=LineString([a,b]).buffer(width/2,cap_style='flat');assert len(c.rt.query(foot,predicate='intersects'))==0,(sid,'source road')
  assert not c.s.wet.intersects(foot) and c.s.city.buffer(.002).covers(foot)
  if kind=='wall_panel':assert min(g.distance(Point(np.mean([a,b],axis=0))) for g in t.lines(src[source]))<.16
 for r in ev['objects_and_proposals']:
  assert r[0] in src;pos=Point(r[4]);assert c.s.city.buffer(.002).covers(pos) and not c.s.wet.intersects(pos)
  if r[1]=='private_yard_candidate':
   g=t.p.source_geom(src[r[0]],Counter());assert g.buffer(.002).covers(pos) and r[-1]['clear_radius_m']>=1.6 and r[-2].startswith('PROPOSAL')
 # The user-facing layer entry point: actual opt-in packed streaming for every cell, off-mode/no residual children.
 project=B/'project';project.mkdir(exist_ok=True)
 (project/'project.godot').write_text('config_version=5\n[application]\nconfig/name="Tomsk T18 Yard isolated QA"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
 install(project);shutil.copyfile(O/'TomskT18YardsTest.gd',project/'TomskT18YardsTest.gd');logs={}
 for args in ([],['--tomsk-t18-yards']):
  cmd=[str(args0.godot),'--headless','--path',str(project),'--script','res://TomskT18YardsTest.gd','--']+args
  r=subprocess.run(cmd,capture_output=True,encoding='utf8',errors='replace',timeout=200);out=r.stdout+r.stderr;print(out[-1800:])
  (B/('on.log' if args else 'off.log')).write_text(out,encoding='utf8');assert r.returncode==0 and 'failures=0' in out and 'SCRIPT ERROR' not in out
  logs['on' if args else 'off']=[l for l in out.splitlines() if 'T18_YARDS_QA' in l]
 fixture={}
 for m in sorted(set(mat)):
  sel=np.flatnonzero(mat==m)
  if m.startswith('wall') or m=='gatepost':
   r=center[sel[len(sel)//2]];fixture[m]=list(r.round(3))
  else:
   # Largest actual source surface offers a clear stable sample.
   r=center[sel[np.argmax(area[sel])]];fixture[m]=list(r.round(3))
 result={'triangles':len(tt),'cells':len(d['cells']),'physical_geometry_added':0,'road_building_water_prior_area_overlap_over_0_00015_m2':0,'ground_max_height_error_m':round(float(err.max()),7),'wall_panel_anchors_checked':len(ev['wall_segments']),'object_proposal_anchors_checked':len(ev['objects_and_proposals']),'fixtures_xyz':fixture,'headless':logs,'sha256':d['sha256']}
 (O/'qa-report.json').write_text(json.dumps(result,indent=2),encoding='utf8');print(json.dumps(result))
if __name__=='__main__':main()

