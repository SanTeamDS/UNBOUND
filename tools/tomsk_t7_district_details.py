"""Surveyed-tag-guided street detail prototype: curb strips on mapped sidewalks.
All geometry strictly visual-only, 0.10m curb height is a design proxy, not surveyed.
Texture masks attach to existing road vertex buffers (no duplicate road overlay).
"""
import argparse,base64,gzip,json,collections,zlib,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
from shapely.geometry import LineString,Polygon
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as verify
D=w.OUT.parent/'district-candidates-guarded'
OUT=w.OUT.parent/'district-details'

# All curb geometry is generated in world metres with explicit source IDs.
def quad(a,b,c,d):return np.array([[a,b,c],[b,d,c]],dtype=float)
def main():
 global OUT
 pa=argparse.ArgumentParser();pa.add_argument('--stage',default='patch-district-opt');pa.add_argument('--fine',action='store_true');args=pa.parse_args();stage=w.OUT.parent/args.stage;assert (stage/'report.json').is_file();OUT=OUT.parent/(OUT.name+'-'+args.stage+('-fine' if args.fine else ''));assert not OUT.exists();OUT.mkdir(parents=True)
 s=w.Surfaces(use_t5_bridge=True);edges,rt,ri,bt=p.read_sources();r=w.RoadPack(stage/'TomskT7Roads.t5r');data=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(verify.decode(v)) for k,v in data.items()}
 with gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8') as f:tags=json.load(f)
 with gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/nodes.json.gz','rt',encoding='utf8') as f:nodes=json.load(f)
 reviewed=json.loads((D/'report.json').read_text('utf8'));accepted=[(e,x) for e in reviewed['reports'] for x in e['segments'] if x['status']=='candidate_geometry_pass'];asphalt=collections.defaultdict(list);pavers=collections.defaultdict(list);curbs=collections.defaultdict(list);details=[];approaches=[];seen=set()
 def ground(q):
  q=np.asarray(q);ids=w.cell_ids(w.cell_coords(q));h=s.sample(q)['solid_y']
  for i in np.unique(ids):
   if int(i) in idx:
    mask=ids==i;h[mask]=idx[int(i)].query(q[mask],tolerance=1e-5)
  return h
 # Exact asphalt-source mask from accepted centreline corridor; no material
 # reassignment in ambiguous overlap with any other mapped road/footway.
 for e,x in accepted:
  edge=e['edge'];sector=x['sector'];d=np.load(D/(x['key']+'.npz'));line=LineString(d['center_xz']);width=edges[edge]['classification']['width_candidate_m'];src=tags[str(edges[edge]['way_id'])]
  if src.get('surface')=='asphalt':
   poly=line.buffer(width/2,cap_style='flat');hits=rt.query(poly,predicate='intersects');other=hits[ri[hits]!=edge];bh=bt.query(poly,predicate='intersects');poly=poly.difference(S.union_all([*rt.geometries[other],*bt.geometries[bh]])) if len(other)+len(bh) else poly
   if poly.area>0:asphalt[sector].append(poly)
  if edge not in (999,2016,4565):continue
  # Only explicitly mapped sidewalk ways. Adjacent path location is not inferred.
  mainline=LineString(edges[edge]['geometry_xz']);corridor=line.buffer(width/2+12,cap_style='flat')
  hit=rt.query(corridor,predicate='intersects')
  for i in hit:
   eid=int(ri[i]);se=edges[eid];st=tags.get(str(se['way_id']),{});cl=se['classification']
   if st.get('footway')!='sidewalk' or cl['structure']!='at_grade' or (edge,eid) in seen:continue
   seen.add((edge,eid));sx,xy=verify.interp_path(np.array(se['geometry_xz']),.75);L=sx[-1]
   if L<6:continue
   tangent=np.gradient(xy,axis=0);tangent/=np.linalg.norm(tangent,axis=1)[:,None];norm=np.c_[-tangent[:,1],tangent[:,0]];points=S.points(xy);closest=S.line_interpolate_point(mainline,S.line_locate_point(mainline,points));toward=S.get_coordinates(closest)-xy;dist=np.linalg.norm(toward,axis=1);sign=np.sign(np.sum(toward*norm,axis=1));half=float(cl.get('width_candidate_m') or 1.8)/2
   # Road-facing curb located just outside existing sidewalk; leave endpoints,
   # crossings, mapped paths, and building footprint margins unmodified.
   inner=xy+norm*sign[:,None]*half;outer=xy+norm*sign[:,None]*(half+.12);ok=(sx>=3)&(sx<=L-3)&(dist>width/2+half+.14)&(dist<width/2+5)&(abs(np.sum(toward*norm,axis=1))/np.maximum(dist,1e-8)>.8)&S.intersects_xy(corridor,xy[:,0],xy[:,1]);kept=[];rej=collections.Counter();length=0.
   for j in range(len(xy)-1):
    if not(ok[j] and ok[j+1]) or sign[j]!=sign[j+1]:rej['end_or_alignment']+=1;continue
    q=np.array([inner[j],outer[j],inner[j+1],outer[j+1]]);cells=w.cell_ids(w.cell_coords(q));sid=int(cells[0]);
    if not np.all(cells==sid) or sid!=sector:rej['sector']+=1;continue
    poly=Polygon(q[[0,1,3,2]])
    if not poly.is_valid or poly.area<=0:rej["fold"]+=1;continue
    hits=rt.query(poly,predicate='intersects');other=hits[ri[hits]!=eid];bh=bt.query(poly,predicate='dwithin',distance=.2)
    if any(poly.intersection(rt.geometries[h]).area>1e-8 for h in other) or len(bh):rej['mapped_feature']+=1;continue
    if any(poly.intersection(u).area>1e-8 for u in kept[-3:]):rej['self_overlap']+=1;continue
    y=ground(q)
    if not np.isfinite(y).all():rej['support']+=1;continue
    # Top and sides only, no collision body. Nominal height above actual ground.
    def mesh_curbs(q,depth=0):
     yy=ground(q)
     if not np.isfinite(yy).all():return []
     v=np.c_[q[:,0],yy+.10,q[:,1]];low=np.c_[q[:,0],yy+.018,q[:,1]];top=quad(v[0],v[1],v[2],v[3]);cent=top.mean(axis=1);err=abs(cent[:,1]-ground(cent[:,[0,2]])-.10)
     if args.fine and (not np.isfinite(err).all() or np.max(err)>.0025):
      if depth>=5:return []
      m0=(q[0]+q[2])*.5;m1=(q[1]+q[3])*.5
      return mesh_curbs(np.array([q[0],q[1],m0,m1]),depth+1)+mesh_curbs(np.array([m0,m1,q[2],q[3]]),depth+1)
     return [np.concatenate([top,quad(low[0],v[0],low[2],v[2]),quad(v[1],low[1],v[3],low[3])])]
    meshes0=mesh_curbs(q)
    if not meshes0:rej['curb_height']+=1;continue
    curbs[sid].extend(meshes0);kept.append(poly);length+=float(np.linalg.norm(inner[j+1]-inner[j]))
   # Paving-stone material masks only for source-tagged sidewalks. Preserve
   # actual footprint and s=ends around mapped connections; no invented paving.
   if st.get('surface')=='paving_stones':
    poly=LineString(xy).buffer(half,cap_style='flat').intersection(corridor);others=rt.query(poly,predicate='intersects');other=others[ri[others]!=eid];bh=bt.query(poly,predicate='intersects');poly=poly.difference(S.union_all([*rt.geometries[other],*bt.geometries[bh]])) if len(other)+len(bh) else poly
    if poly.area>0:pavers[sector].append(poly)
   # Check explicit source entrance tags at existing mapped sidewalk ends.
   for n,pt in [(se['u'],xy[0]),(se['v'],xy[-1])]:
    nt=nodes.get(n,{}).get('tags',{});bnear=bt.query(S.Point(pt),predicate='dwithin',distance=1.0)
    if len(bnear):approaches.append(dict(sidewalk_edge=eid,node=n,entrance_tag=nt.get('entrance'),building_near=True,xz=pt.tolist()))
   details.append(dict(main_edge=edge,sidewalk_edge=eid,way=se['way_id'],surface=st.get('surface'),width_m=half*2,width_source=cl.get('width_source'),curb_length_m=length,curb_height_design_m=.10,accepted_cells=len(kept),rejected=dict(rej)))
 # Serialize independent curb meshes and exact group vertex masks (no road
 # triangle duplicated); source asphalt/paving tags select material in shader.
 meshes={};masks={};curb_tri=0;mask_vertices=0
 for sector,parts in curbs.items():
  z=np.concatenate(parts).reshape(-1,3).astype('<f4');meshes[str(sector)]=dict(count=len(z),blob=base64.b64encode(zlib.compress(z.tobytes(),9)).decode('ascii'));curb_tri+=len(z)//3
 for sector in sorted(set(asphalt)|set(pavers)):
  ap=S.union_all(asphalt[sector]);pp=S.union_all(pavers[sector]);g=r.mesh(sector);mm={}
  for i,(pts,ix) in enumerate(g[:3]):
   if not len(pts):continue
   motor=S.intersects_xy(ap,pts[:,0],pts[:,2]);stone=S.intersects_xy(pp,pts[:,0],pts[:,2]);stone&=~motor;colors=np.stack([motor,stone],axis=1).astype('uint8')*255
   if np.any(colors):mm[str(i)]=dict(vertices=len(pts),asphalt_vertices=int(motor.sum()),stone_vertices=int(stone.sum()),blob=base64.b64encode(zlib.compress(colors.tobytes(),9)).decode('ascii'));mask_vertices+=int((motor|stone).sum())
  masks[str(sector)]=mm
 (OUT/'curbs.json').write_text(json.dumps(meshes,separators=(',',':')),encoding='utf8');(OUT/'materials.json').write_text(json.dumps(masks,separators=(',',':')),encoding='utf8')
 report=dict(status='visual_only_design_prototype',district_stage=args.stage,curb_triangles=curb_tri,curb_length_m=sum(x['curb_length_m'] for x in details),tagged_material_vertices=mask_vertices,sidewalks=details,building_approaches=approaches,explicit_entrance_count=sum(bool(x['entrance_tag']) for x in approaches),material_sectors=sorted(int(k) for k in masks),curb_sectors=sorted(int(k) for k in meshes),limitations='Curb width/height are design proxy, not measured. No added collision. Original mapped sidewalk surfaces are unchanged; only source-tagged materials on existing vertices. No invented entrance/access.' )
 (OUT/'report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print(json.dumps({k:v for k,v in report.items() if k not in ('sidewalks','building_approaches')},ensure_ascii=False),flush=True)
if __name__=='__main__':main()
