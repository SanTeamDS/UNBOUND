"""Optional facade detail pass on existing T7 arrays. Never edits geometry/runtime.
All new styles are visual hypotheses; building use stays unknown for building=yes."""
import json,gzip,collections,base64,zlib,hashlib
import numpy as np
from tomsk_t7_urban_facades import O,w,b,mesh_raw,BuildingPack,rgb,extra_row,AOI,P
import shapely as S

OUT=O.parent/'tomsk_t7_urban_facade_next'
BLD='TomskT7BuildingsUrban.t4b'
ROOF='TomskT7BuildingsUrbanRoof.t4b'
def read(p):return json.loads(p.read_text('utf8'))
def decode(d):
 return np.frombuffer(zlib.decompress(base64.b64decode(d['blob'])),dtype='<f4').reshape(-1,7).copy()
def encode(a):
 a=a.astype('<f4');return dict(vertices=len(a),raw_bytes=a.nbytes,blob=base64.b64encode(zlib.compress(a.tobytes(),9)).decode('ascii'))
def floor_evidence(r,tag,record):
 try:
  f=float(tag['building:levels'])
  if 1<=f<=60 and abs(f-round(f))<.001:return int(f),'osm_levels'
 except (KeyError,ValueError,TypeError):pass
 h=record.get('matches',{}).get('hoith') or {}
 try:
  f=float(h.get('floors'))
  if 1<=f<=60 and abs(f-round(f))<.001 and h.get('iou',0)>=.90 and r[4]=='external_hoith_floors':
   return int(f),'hoith_good_match'
 except (ValueError,TypeError):pass
 return None,'unknown'
def classify(r,tag,a):
 # Never assign generic windows to building parts or use a modeled height as floor evidence.
 if r[2]!='yes' or r[3] or tag.get('building')!='yes':return None
 material=tag.get('building:material','');area=a['area'];floor,evidence=floor_evidence(r,tag,a)
 plaus=(floor is not None and 2.1<=r[5]/floor<=4.2)
 address=bool(tag.get('addr:housenumber')) or bool((a.get('matches',{}).get('hoith') or {}).get('address'))
 if material in ('metal','glass','plastic'):style=10;reason='explicit nonmasonry material, generic shell'
 elif plaus and floor==1 and 45<=area<=250 and (address or material in ('brick','wood','plaster')):style=8;reason='known floor + footprint + address/material'
 elif plaus and 2<=floor<=3 and 45<=area<=350:style=8;reason='known low-rise floors + footprint'
 elif plaus and floor>=2 and area>=60:style=9;reason='known multi-level silhouette + footprint'
 else:style=10;reason='form-only generic facade, no window hypothesis'
 return dict(style=style,reason=reason,floors=floor,floor_source=evidence,material=material,area=area,building_use=tag.get('building:use','unknown'),address_available=address)
def colors(r,a,tag):
 material=a['material']
 # deterministic subtle moderate colors; source explicit colour always takes precedence
 s=int(hashlib.sha256(r[0].encode()).hexdigest()[:8],16)
 arr={8:['#ae9b87','#b9ac96','#a3ac99','#aaaba6','#b9a49a'],9:['#b8b0a3','#a9afb0','#b6aa99','#b9b8b0','#b3a5a0'],10:['#a4a49a','#b0aa9f','#9da39f','#aea79b','#a5a29b']}[a['style']]
 mat={'brick':'#a66e54','concrete':'#b8b8b0','wood':'#a98c65','metal':'#9da5a9','glass':'#6d8791','plaster':'#d0c3b0'}.get(material)
 return rgb(tag.get('building:colour')) if rgb(tag.get('building:colour')) is not None else rgb(mat or arr[s%len(arr)])*(.965+(s%31)/1000)
def main():
 OUT.mkdir(parents=True,exist_ok=True)
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'));osm={e['type'][0]+str(e['id']):e.get('tags',{}) for e in json.load(gzip.open(w.ROOT/'docs/tomsk-t4/city.osm.json.gz','rt',encoding='utf8'))['elements']}
 a=read(P/'extra-building-audit.json');solid=next(x for x in a['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98);db['tiles']['13-24'].append(extra_row(solid));fix=read(O/'height-correction.json');target=next(q for q in db['tiles']['13-24'] if q[0]==fix['osm_id']);target[5]=fix['new_height'];target[-1][0][1]=fix['new_roof']
 audit={r['id']:r for r in read(O/'height-audit.json')['records']}
 pack=BuildingPack(O/BLD);roof=BuildingPack(O/ROOF);base=read(O/'TomskT7Facades.json');roofbase=read(O/'TomskT7FacadesRoof.json')
 out={};roofout={};counts=collections.Counter();records=[];stats=[];oldstyle=collections.Counter();newstyle=collections.Counter();selected_counts=collections.Counter();unique_sources=set()
 for id in sorted(AOI):
  d=pack.desc[id]
  if not d[0]:continue
  p,n,ix,x,z=mesh_raw(gzip.decompress(pack.blob[d[0]:d[0]+d[1]]));pts=p[:,[0,2]].astype(float)+[x,z]
  rows=db['tiles'].get(b.key(id),[]);slabs=[];polys=[]
  for r in rows:
   tag=osm.get(r[0],{});c=classify(r,tag,audit.get(r[0],{})) if r[0] in audit else None
   if c:records.append(dict(id=r[0],owner=id,**c));counts[c['style']]+=1
   for s in r[-1]:g=b.poly(s[2]);polys.append(g);slabs.append((r,s,g,c,tag))
  tree=S.STRtree(polys);hit=tree.query(S.points(pts),predicate='dwithin',distance=.003);candidates=collections.defaultdict(list)
  for j,k in zip(*hit):
   s=slabs[k][1]
   if abs(p[j,1]-s[0])<.003 or abs(p[j,1]-s[1])<.003:candidates[j].append(k)
  before=decode(base[str(id)]);after=before.copy();ambiguous=0
  for j,ks in candidates.items():
   if len(ks)!=1:ambiguous+=1;continue
   r,s,g,c,tag=slabs[ks[0]]
   if c is None or abs(n[j,1])>.6:continue
   # Only actual oriented edge vertices. Never change data on ambiguous/short edges.
   tangent=np.array([n[j,2],-n[j,0]],float);q=pts[j];best=None
   for ring in [g.exterior,*g.interiors]:
    a=np.asarray(ring.coords)[:-1];dd=np.roll(a,-1,axis=0)-a;L=np.linalg.norm(dd,axis=1);ok=L>1e-6;u=np.zeros_like(dd);u[ok]=dd[ok]/L[ok,None];along=np.sum((q-a)*u,axis=1);dist=np.linalg.norm(q-(a+np.clip(along,0,L)[:,None]*u),axis=1)
    valid=np.flatnonzero((dist<.003)&(abs(u@tangent)>.998)&ok)
    for k in valid:
     if best is None or dist[k]<best[0]:best=(dist[k],L[k],along[k])
   if not best:continue
   _,L,along=best
   if L<2.0:continue
   assert int(before[j,5])==0
   st=c['style'];after[j,2:5]=colors(r,c,tag);after[j,5]=st
   # UV coordinates all use edge lengths; unknown-floor style 10 uses 3m continuous visual panels.
   pitch=r[5]/c['floors'] if c['floors'] and 2.1<=r[5]/c['floors']<=4.2 else 3.
   after[j,0]=along/L*max(1,round(L/(2.7 if st==8 else 3.2)))
   after[j,1]=(float(p[j,1])-float(r[7]))/pitch
   unique_sources.add(r[0]);selected_counts[st]+=1
  changed=np.any(before!=after,axis=1)
  assert np.isfinite(after).all();assert (after[changed,5]>=8).all();assert np.all(before[changed,5]==0)
  assert np.array_equal(before[~changed],after[~changed]);assert np.array_equal(before[n[:,1]>.6],after[n[:,1]>.6])
  # Triangle texture style must be consistent across selected/new generic faces. Avoid a flat-varying interpolation artifact at a mixed triangle.
  tri=ix.reshape(-1,3)
  mixed=np.any(changed[tri],axis=1)&(~np.all(changed[tri],axis=1)|np.any(after[tri,5]!=after[tri[:,0],5][:,None],axis=1))
  # Revert all vertices of mixed faces, propagating until no partially changed triangle.
  mixed_initial=int(mixed.sum())
  while mixed.any():
   bad=np.unique(tri[mixed]);after[bad]=before[bad]
   changed=np.any(before!=after,axis=1)
   mixed=np.any(changed[tri],axis=1)&(~np.all(changed[tri],axis=1)|np.any(after[tri,5]!=after[tri[:,0],5][:,None],axis=1))
  aa=np.unique(before[:,5],return_counts=True);oldstyle.update(dict(zip(map(int,aa[0]),map(int,aa[1]))));aa=np.unique(after[:,5],return_counts=True);newstyle.update(dict(zip(map(int,aa[0]),map(int,aa[1]))))
  out[str(id)]=encode(after)
  rb=decode(roofbase[str(id)]);assert np.array_equal(rb[:len(before)],before);rr=rb.copy();rr[:len(after)]=after
  # The retained base indices may still appear on partial roofs; the appended exact roof vertices are byte identical.
  assert np.array_equal(rr[len(after):],rb[len(after):]);assert int(roof.desc[id][4])==len(rr)
  roofout[str(id)]=encode(rr)
  stats.append(dict(sector=id,vertex_count=len(before),roof_vertex_count=len(rr),changed=int(changed.sum()),mixed_faces_rejected=mixed_initial,ambiguous_source_vertices=ambiguous))
 (OUT/'TomskT7FacadesNext.json').write_text(json.dumps(out,separators=(',',':')),encoding='utf8')
 (OUT/'TomskT7FacadesRoofNext.json').write_text(json.dumps(roofout,separators=(',',':')),encoding='utf8')
 report=dict(source_building_pack_sha=w.sha(O/BLD),source_roof_pack_sha=w.sha(O/ROOF),source_facade_sha=w.sha(O/'TomskT7Facades.json'),source_roof_facade_sha=w.sha(O/'TomskT7FacadesRoof.json'),sectors=len(stats),candidate_buildings=len(records),candidate_styles=dict(counts),unique_sources_with_selected_vertices_before_mixed_rejection=len(unique_sources),changed_vertices=sum(x['changed'] for x in stats),old_vertex_styles=dict(oldstyle),new_vertex_styles=dict(newstyle),stats=stats,records=records,policy='No real building use inferred. Generic styles 8/9 propose windows only for explicit/strong source floor count, plausible floor pitch, footprint and (solo floor) address/material. Style 10 is windowless generic surface. Ambiguous source IDs, short wall edges, construction and roof vertices unchanged. Mixed generic face vertices reverted. Exact building packs and all collision remain unchanged.')
 (OUT/'facade-next-report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print({k:v for k,v in report.items() if k not in ('records','stats')})
if __name__=='__main__':main()

