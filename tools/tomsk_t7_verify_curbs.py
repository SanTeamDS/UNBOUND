"""Independent visual curb checks; no physical support added."""
import sys,json,numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as v
stage=w.OUT.parent/'patch-district-opt';o=w.OUT.parent/'district-details-patch-district-opt-fine';s=w.Surfaces(use_t5_bridge=True);e,rt,ri,bt=p.read_sources();data=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'));curbs=json.loads((o/'curbs.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(v.decode(x)) for k,x in data.items()};records=[];probes=[]
for k,d in curbs.items():
 i=int(k);tri=v.decode(d);cross=abs(w.cross(tri[:,1][:,[0,2]]-tri[:,0][:,[0,2]],tri[:,2][:,[0,2]]-tri[:,0][:,[0,2]]));top=tri[cross>1e-8];poly=w.S.polygons(top[:,:,[0,2]]);u=w.S.union_all(poly);overlap=float(w.S.area(poly).sum()-u.area);hits=rt.query(u,predicate='intersects');mh=[j for j in hits if e[int(ri[j])]['classification']['kind']=='motor'];motor=sum(float(u.intersection(rt.geometries[j]).area) for j in mh);bh=bt.query(u,predicate='intersects');build=sum(float(u.intersection(bt.geometries[j]).area) for j in bh);assert motor<.01 and build<1e-8 and overlap<.02,(i,motor,build,overlap)
 centers=top.mean(axis=1);g=idx[i].query(centers[:,[0,2]],tolerance=1e-5);err=abs(centers[:,1]-g-.1);assert np.isfinite(g).all() and np.max(err)<.003,(i,np.max(err))
 for j in np.linspace(0,len(centers)-1,12).astype(int):probes.append(dict(sector=i,xz=centers[j,[0,2]].tolist(),solid_y=float(g[j]),visual_curb_y=float(centers[j,1])))
 records.append(dict(sector=i,triangles=len(tri),top_faces=len(top),motor_overlap_m2=motor,building_overlap_m2=build,top_overlap_m2=overlap,max_visual_curb_height_error_m=float(np.max(err))))
(o/'curb-probes.json').write_text(json.dumps({'probes':probes},indent=2),encoding='utf8');(o/'independent-curbs.json').write_text(json.dumps({'records':records,'probes':len(probes),'visual_only':True},indent=2),encoding='utf8');print(records)
