"""Independent geometry and runtime regression for T10 yards. Writes only separate build/tomsk_t10_yards/qa."""
from pathlib import Path
import gzip,json,hashlib,subprocess,argparse,shutil,sys,collections
import tomsk_t10_yards as y
from tomsk_t10_yards_install import install
import numpy as np
import shapely as S
from shapely.geometry import Polygon
from shapely.strtree import STRtree
R=y.R;O=y.O;B=R/'build/tomsk_t10_yards/qa'
def main():
 parser=argparse.ArgumentParser();parser.add_argument('--godot',type=Path,default=Path(r'D:\Tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe'));ns=parser.parse_args()
 B.mkdir(parents=True,exist_ok=True);data=json.loads((O/'TomskT10Yards.index.json').read_text('utf8'));raw=(O/'TomskT10Yards.pack').read_bytes();assert hashlib.sha256(raw).hexdigest()==data['sha256']
 prev=0;tri=[];materials=[];allpoints=[]
 for k,v in sorted(data['cells'].items()):
  for m,d in sorted(v.items()):
   off,n,nn,count=d;assert n>0 and off==prev;prev+=n;buf=gzip.decompress(raw[off:off+n]);assert len(buf)==nn==36*count
   t=np.frombuffer(buf,dtype='<f4').reshape(-1,3,3).astype(float);assert np.isfinite(t).all()
   # Generator crops render surfaces to centimeter clearance; >1e-8 m2 rejects invisible degenerates.
   q=t[:,:,[0,2]];gp=S.polygons(q);assert np.min(S.area(gp))>1.e-8
   tri.extend(gp);materials.extend([m]*len(gp));allpoints.extend(t.mean(axis=1))
 assert prev==len(raw)
 allpoints=np.array(allpoints);polys=np.array(tri);evidence=y.loadgz(O/'yard-evidence.odbl.json.gz');survey={y.key(e):e for e in y.loadgz(y.T8/'city-surface-source.osm.json.gz')['elements'] if e.get('tags',{}).get('amenity')=='parking'}
 stats=collections.Counter();lot={};ids=set()
 for r in evidence['parking']:
  ident,loc,edge,sta,side,ring=r;assert ident not in ids;ids.add(ident)
  if loc not in lot:lot[loc]=y.p.source_geom(survey[loc],stats).buffer(.002)
  assert lot[loc].covers(Polygon(ring));assert survey[loc]['tags'].get('parking','surface')=='surface'
 # Independently re-read full T5 road skins, integrated building solids, city & wet map; test emitted meshes, not candidate center points.
 surf=y.w.Surfaces(use_t5_bridge=True);edges,rt,rids,old=y.roads.read_sources();del old
 shapes=[]
 for group in y.loadgz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
  for r in group:
   for s in r[-1]:shapes.append(S.make_valid(Polygon(s[2][0],s[2][1:])))
 bt=STRtree(shapes);assert not len(rt.query(polys,predicate='intersects')[0]) and not len(bt.query(polys,predicate='intersects')[0]);assert not np.any(S.intersects(polys,surf.wet)) and np.all(S.covered_by(polys,surf.city))
 # Independently inspect exact emitted T7 road skins (surface groups, not only approximate graph widths).
 rp=y.w.RoadPack(y.ROAD_PACK);cells=y.w.cell_ids(y.w.cell_coords(allpoints[:,[0,2]]))
 for sector in np.unique(cells):
  ix=cells==sector
  for gi,(v,tt) in enumerate(rp.mesh(int(sector))) if rp.desc[int(sector)][0] else []:
   if gi not in (0,1,2,4) or not len(tt):continue
   roadpolys=S.polygons(v[tt][:,:,[0,2]])
   roadpolys=roadpolys[(S.area(roadpolys)>1e-10)&S.is_valid(roadpolys)]
   assert len(STRtree(roadpolys).query(polys[ix],predicate='intersects')[0])==0
 # Every exact lot base must be an eligible OSM lot, matched by material, and every proposed
 # stall rectangle must be covered by emitted base geometry, not only its abstract source.
 lot_surfaces={r[0]:r[2] for r in evidence['parking_surfaces']};assert set(lot_surfaces)==set(lot)
 mats=np.array(materials);actual_trees={}
 for mat in sorted(set(lot_surfaces.values())):
  pp=polys[mats==mat];assert len(pp)>0;actual_trees[mat]=STRtree(pp)
  source=S.union_all([lot[k] for k,v in lot_surfaces.items() if v==mat]).buffer(.003)
  assert np.all(S.covered_by(pp,source))
 worst=0.
 for r in evidence['parking']:
  q=Polygon(r[5]);tr=actual_trees[lot_surfaces[r[1]]];near=tr.geometries[tr.query(q.buffer(.004),predicate='intersects')]
  dest=S.union_all(near).buffer(.003)
  missing=q.difference(dest).area;worst=max(worst,missing);assert missing<.005,(r[0],missing)
 # Driveway registry contains real, unchanged graph edges and their OSM IDs. Geometry is not duplicated as new roads.
 st=y.loadgz(R/'build/tomsk_t5_prep/graph/source-way-tags.json.gz')
 for eid,wid,d in evidence['driveways']:assert eid in edges and edges[eid]['way_id']==wid and st[str(wid)].get('service')=='driveway' and min(d)>=0
 for r in evidence['parking']:assert st[str(edges[r[2]]['way_id'])]['highway']=='service'
 # Real surface height, including exact T7 visual overrides.
 h=surf.sample(allpoints[:,[0,2]])['solid_y'];c=y.w.cell_ids(y.w.cell_coords(allpoints[:,[0,2]]))
 path=y.w.OUT.parent/'patch-district-opt/TomskT7TerrainVisual.json'
 for k,v in json.loads(path.read_text('utf8')).items():
  mask=c==int(k)
  if np.any(mask):
   ix=y.w.MeshHeightIndex(y.vd.decode(v));val=ix.query(allpoints[mask][:,[0,2]],tolerance=1e-5);h[mask]=np.where(np.isfinite(val),val,h[mask])
 errs=abs(allpoints[:,1]-h-np.where(np.equal(materials,'chalk'),.044,.025));assert np.isfinite(errs).all() and max(errs)<.007,(np.nanmin(errs),np.nanmax(errs))
 project=B/'project';project.mkdir(exist_ok=True)
 (project/'project.godot').write_text('config_version=5\n[application]\nconfig/name="Tomsk T10 Yard isolated QA"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
 install(project);shutil.copyfile(O/'TomskT10YardsTest.gd',project/'TomskT10YardsTest.gd')
 logs={}
 for flag in ([],['--tomsk-t10-yards']):
  cmd=[str(ns.godot),'--headless','--path',str(project),'--script','res://TomskT10YardsTest.gd','--']+flag
  run=subprocess.run(cmd,capture_output=True,encoding='utf8',errors='replace',timeout=200);out=run.stdout+run.stderr
  (B/('on.log' if flag else 'off.log')).write_text(out,encoding='utf8');print(out[-2300:])
  assert run.returncode==0 and 'failures=0' in out and 'SCRIPT ERROR' not in out
  logs['on' if flag else 'off']=[l for l in out.splitlines() if 'T10_YARDS_QA' in l]
 fixture={}
 for m in set(materials):
  sel=np.flatnonzero(np.equal(materials,m));fixture[m]=list(allpoints[sel[len(sel)//2]].round(2))
 report={'triangles':len(polys),'empty_bays':len(ids),'lots':len(lot),'existing_driveway_edges':len(evidence['driveways']),'worldwide_emitted_road_building_water_intersections':0,'actual_t7_packed_road_skin_intersections':0,'exact_parking_surfaces':len(lot_surfaces),'parking_bays_full_support':len(ids),'parking_bay_max_missing_m2':round(worst,8),'max_ground_offset_error_m':round(max(errs),5),'godot_headless':logs,'fixture_xyz':fixture,'sha256':data['sha256']}
 (B/'report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report))
if __name__=='__main__':main()
