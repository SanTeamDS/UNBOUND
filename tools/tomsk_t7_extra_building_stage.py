"""One two-source whitebox in the streamed T4B1 pack, 118 ML-only
historical-height proxies are separately streamed visual-only. No T6 edits.
GloBFP footprint IoU≈0.999 indicates likely reused Microsoft shapes, not
independent confirmation. Keep that distinction explicit in runtime and ODbL.
"""
from pathlib import Path
import json,gzip,struct,hashlib,base64,zlib,collections
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t6_building_patch as baker
from geometry_core import BuildingPack
O=w.ROOT/'build/tomsk_t7_pedestrian';OUT=O/'extra-buildings-stage'

def row(x):
 return ['ovt:'+x['id'],None,'yes',False,x['height_source'],x['height_estimate_m'],0.,x['ground_min_m'],x['ground_max_m']-x['ground_min_m'],{'source':'Overture Microsoft ML Buildings','overture_id':x['id'],'source_provenance':x['sources'],'hoith_match':x['hoith_match'],'globfp_match':x['globfp_match'],'prototype':True},'unassigned',0,[[x['bottom_m'],x['top_m'],x['rings_xz'],False,'solid']]]
def mesh_raw(raw):
 m,v,n,ni,x,z=struct.unpack_from('<4sIIIdd',raw);assert(m,v)==(b'T4M1',1);p=np.frombuffer(raw,'<f4',n*3,32).reshape(-1,3);norms=np.frombuffer(raw,'<f4',n*3,32+n*12).reshape(-1,3);ix=np.frombuffer(raw,'<u4',ni,32+n*24);return p,norms,ix,x,z

def main():
 assert not OUT.exists();OUT.mkdir();audit=json.loads((O/'extra-building-audit.json').read_text('utf8'));allx=audit['accepted_records'];solid=[x for x in allx if x['hoith_match'] and x['hoith_match']['iou']<.98];visual=[x for x in allx if x not in solid];assert len(solid)==1 and len(visual)==118
 pack=BuildingPack();old=pack.blob;owner=solid[0]['sector'];key=baker.key(owner);new_row=row(solid[0]);r=baker.mesh_for(key,[new_row]);nr,_,nt,nv,_=r;p1,n1,i1,x,z=mesh_raw(nr);d=pack.desc[owner];oraw=gzip.decompress(old[d[0]:d[0]+d[1]]) if d[0] else None
 if oraw:
  p0,n0,i0,x0,z0=mesh_raw(oraw);assert x==x0 and z==z0
 else:p0=np.empty((0,3),'<f4');n0=p0.copy();i0=np.empty(0,'<u4')
 p2=np.concatenate([p0,p1]);n2=np.concatenate([n0,n1]);i2=np.r_[i0,i1+len(p0)].astype('<u4');raw=struct.pack('<4sIIIdd',b'T4M1',1,len(p2),len(i2),x,z)+p2.astype('<f4').tobytes()+n2.astype('<f4').tobytes()+i2.tobytes();chunk=gzip.compress(raw,compresslevel=5,mtime=0)
 # Keep all old owner references, add the new object's owner to every tile
 # intersecting its actual plan bbox with the same 2mm tolerance.
 refs={i:set(pack.owner_references(i).tolist()) for i in range(pack.nt)};coords=np.array(solid[0]['rings_xz'][0]);lo=coords.min(axis=0)-.002;hi=coords.max(axis=0)+.002;c0=w.cell_coords([lo])[0];c1=w.cell_coords([hi])[0]
 for cz in range(c0[1],c1[1]+1):
  for cx in range(c0[0],c1[0]+1):refs[cz*40+cx].add(owner)
 offsets=[0];flat=[]
 for i in range(pack.nt):flat.extend(sorted(refs[i]));offsets.append(len(flat))
 start=32+24*pack.nt+4*(pack.nt+1+len(flat));buf=bytearray();descs=[]
 for i,a in enumerate(pack.desc):
  if i==owner:b=chunk;rawsize=len(raw);tris=len(i2)//3;nv=len(p2)
  elif a[0]:b=old[a[0]:a[0]+a[1]];rawsize,tris,nv=a[2:]
  else:descs.append(struct.pack('<Q4I',0,0,0,0,0));continue
  descs.append(struct.pack('<Q4I',start+len(buf),len(b),rawsize,tris,nv));buf.extend(b)
 path=OUT/'TomskBuildings.t4b';path.write_bytes(struct.pack('<4s7I',b'T4B1',1,40,43,pack.nt,len(flat),24,start)+b''.join(descs)+np.array(offsets,'<u4').tobytes()+np.array(flat,'<u4').tobytes()+buf);new=BuildingPack(path)
 changed=[i for i in range(pack.nt) if (old[pack.desc[i][0]:pack.desc[i][0]+pack.desc[i][1]] if pack.desc[i][0] else b'')!=(new.blob[new.desc[i][0]:new.desc[i][0]+new.desc[i][1]] if new.desc[i][0] else b'')];assert changed==[owner]
 p3,n3,i3,_,_=mesh_raw(gzip.decompress(new.blob[new.desc[owner][0]:new.desc[owner][0]+new.desc[owner][1]]));assert np.array_equal(p3[:len(p0)],p0) and np.array_equal(n3[:len(n0)],n0) and np.array_equal(i3[:len(i0)],i0)
 # Optical-only grouped preview, local indexed mesh payload, no body or support.
 by=collections.defaultdict(list)
 for x in visual:by[x['sector']].append(row(x))
 vdata={};visual_tri=0
 for id,rows in sorted(by.items()):
  raw0,_,nt,nv,_=baker.mesh_for(baker.key(id),rows);vdata[str(id)]=dict(vertices=nv,triangles=nt,raw_bytes=len(raw0),blob=base64.b64encode(zlib.compress(raw0,9)).decode('ascii'));visual_tri+=nt
 (OUT/'TomskT7ExtraBuildingsVisual.json').write_text(json.dumps(vdata,separators=(',',':')),encoding='utf8')
 # ODbL machine-readable addendum: geometry and estimate provenance for both modes.
 db=dict(schema='T7 supplemental provisional volumes',license='ODbL-1.0',attribution=['© OpenStreetMap contributors','Overture Maps Foundation','Microsoft ML Buildings','How Old Is This House (Kontiki, ODbL)','3D-GloBFP v4 modeled height attributes, CC BY 4.0; preserves source attribution'],source_manifest=json.loads((O/'overture-district-manifest.json').read_text('utf8')),solid_prototype=[solid[0]],visual_only=visual,policy='No claim of independent confirmation for 118 reused shapes; one two-source match is physically prototyped only in isolated stage. Heights estimated. No main map changes.')
 (OUT/'building-addendum.odbl.json.gz').write_bytes(gzip.compress(json.dumps(db,ensure_ascii=False,separators=(',',':')).encode('utf8'),mtime=0));rep=dict(status='isolated_candidate',solid_prototypes=1,solid_owner=owner,visual_only_prototypes=len(visual),visual_owner_count=len(by),visual_triangles=visual_tri,solid_added_triangles=len(i1)//3,unchanged_owner_payloads=pack.nt-1,old_vertex_index_prefix_identical=True,source_pack_sha256=w.sha(w.DATA/'TomskBuildings.t4b'),new_pack_sha256=w.sha(path));(OUT/'report.json').write_text(json.dumps(rep,indent=2),encoding='utf8');print(rep)
if __name__=='__main__':main()
