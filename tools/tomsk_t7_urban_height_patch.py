"""Source-ID specific height patch. Exactly preserves old face indices and all
unaffected vertices, normals, CSR and compressed sectors. Current T6 untouched."""
from pathlib import Path
import json,gzip,struct,hashlib
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t6_building_patch as b
from tomsk_t7_extra_building_stage import mesh_raw
from geometry_core import BuildingPack
import shapely as S
O=w.ROOT/'build/tomsk_t7_urban';SUP=w.ROOT/'build/tomsk_t7_pedestrian/extra-buildings-stage/TomskBuildings.t4b'
ID='w1107970427';OWNER='13-24';HEIGHT=77.11
def main():
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'));r=next(q for q in db['tiles'][OWNER] if q[0]==ID);assert r[5]==95.0 and len(r[-1])==1 and not r[3] and r[6]==0
 s=r[-1][0];bot,oldroof=s[:2];newroof=oldroof+(HEIGHT-r[5]);g=b.poly(s[2]);owner=b.idof(OWNER);pack=BuildingPack(SUP);old=pack.blob;d=pack.desc[owner];oraw=gzip.decompress(old[d[0]:d[0]+d[1]]);p,n,i,x,z=mesh_raw(oraw)
 hit=(abs(p[:,1]-oldroof)<.0002)&S.intersects_xy(g.buffer(.002),p[:,0]+x,p[:,2]+z);assert hit.sum()>3
 # Every changed vertex has exactly the source top and lies on/in the target
 # ring. No other source footprint shares this top and polygon.
 for q in db['tiles'][OWNER]:
  if q[0]!=ID:
   for s0 in q[-1]:
    if abs(s0[1]-oldroof)<.001:assert not g.buffer(.002).intersects(b.poly(s0[2]))
 p2=p.copy();p2[hit,1]=newroof
 raw=struct.pack('<4sIIIdd',b'T4M1',1,len(p),len(i),x,z)+p2.astype('<f4').tobytes()+n.astype('<f4').tobytes()+i.astype('<u4').tobytes();chunk=gzip.compress(raw,compresslevel=5,mtime=0);start=struct.unpack_from('<I',old,28)[0];idx=old[32+24*pack.nt:start];buf=bytearray();descs=[]
 for j,a in enumerate(pack.desc):
  if j==owner:bb=chunk;rawsize=len(raw);tri,nv=a[3:]
  elif a[0]:bb=old[a[0]:a[0]+a[1]];rawsize,tri,nv=a[2:]
  else:descs.append(struct.pack('<Q4I',0,0,0,0,0));continue
  descs.append(struct.pack('<Q4I',start+len(buf),len(bb),rawsize,tri,nv));buf.extend(bb)
 path=O/'TomskT7BuildingsUrban.t4b';path.write_bytes(old[:32]+b''.join(descs)+idx+buf);new=BuildingPack(path)
 assert len(p2)==len(p) and np.array_equal(p2[~hit],p[~hit]);assert np.array_equal(p2[:,[0,2]],p[:,[0,2]]);assert idx==new.blob[32+24*new.nt:start]
 changed=[j for j in range(pack.nt) if old[pack.desc[j][0]:pack.desc[j][0]+pack.desc[j][1]]!=new.blob[new.desc[j][0]:new.desc[j][0]+new.desc[j][1]]];assert changed==[owner]
 source_url='https://tomsk.sibdom.ru/file/download/417263/'
 report=dict(osm_id=ID,owner=owner,address='Московский тракт, 107В',old_height=95,new_height=HEIGHT,old_roof=oldroof,new_roof=newroof,floors=24,changed_top_vertices=int(hit.sum()),unchanged_owner_payloads=pack.nt-1,indices_and_xz_unchanged=True,source='Разрешение на ввод 70-21-020-2025, страницы 2–3, фактическое значение 6.1.16',source_url=source_url,source_pdf_sha=w.sha(O/'permit-0.pdf'),source_plan_height_older=75.02,source_pack_sha=w.sha(SUP),patched_pack_sha=w.sha(path),construction_neighbors='w1206038493 and w1206038494 unchanged: uncertain completion and exact present height. No final facade on construction.',plan_shape_area=g.area,ground_ref=r[7])
 p0=g.representative_point();pts=np.array(s[2][0]);k=int(np.argmax(np.linalg.norm(np.roll(pts,-1,axis=0)-pts,axis=1)));a=pts[k];c=pts[(k+1)%len(pts)];mid=(a+c)*.5;inward=np.array([p0.x,p0.y])-mid;inward/=np.linalg.norm(inward)
 fixture=dict(id=ID,point=[p0.x,p0.y],old_top=oldroof,new_top=newroof,between_y=(oldroof+newroof)/2,wall_from=(mid-inward*.7).tolist(),wall_to=(mid+inward*.7).tolist(),wall_low_y=newroof-3)
 (O/'height-correction.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8');(O/'height-fixture.json').write_text(json.dumps(fixture,indent=2),encoding='utf8');print(report,flush=True)
if __name__=='__main__':main()
