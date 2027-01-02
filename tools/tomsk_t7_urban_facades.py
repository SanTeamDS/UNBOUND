"""Build source keyed facade UV/material data on existing indexed vertices.
No new building triangles, normals, or collision. Unknown material/height
remain generic visual choices, not surveyed architecture."""
import json,gzip,collections,base64,zlib,hashlib,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t6_building_patch as b
from tomsk_t7_extra_building_stage import mesh_raw,row as extra_row
from geometry_core import BuildingPack
from PIL import ImageColor
import shapely as S
O=w.ROOT/'build/tomsk_t7_urban';P=w.ROOT/'build/tomsk_t7_pedestrian'
AOI={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
def rgb(c):
 try:return np.asarray(ImageColor.getrgb(c)[:3],dtype=float)/255
 except (ValueError,TypeError):return None
def palette(r,tag):
 kind=r[2];h=r[5];material=tag.get('building:material','');seed=int(hashlib.sha256(r[0].encode()).hexdigest()[:8],16);rng=np.random.default_rng(seed)
 if kind=='construction':style=6;c='#a49c8f'
 elif kind in ('garage','garages','shed','service','roof','carport','transformer_tower','greenhouse','warehouse','industrial'):style=3;c='#a49481' if kind in ('garage','garages','shed') else '#a7aaa7'
 elif kind in ('house','detached','semidetached_house','bungalow','cabin','hut') or kind=='residential' and h<=9:style=2;c=['#b8a18e','#c5b49b','#b6b9a1','#c4b8aa','#a78c72'][seed%5]
 elif kind in ('apartments','residential','dormitory','hotel','terrace'):style=1;c=['#dbd0bc','#d1c9b8','#c0b9a8','#d0bfa5','#b8bbb6','#d1b3a5'][seed%6]
 elif kind in ('university','school','college','office','hospital','retail','commercial','public','civic','government','kindergarten'):style=4;c=['#c8c0af','#b9bec2','#ccbba8','#b9b5b0'][seed%4]
 else:style=0;c=['#c7c1af','#bfb9ae','#c9c4b7','#c2b9a8'][seed%4]
 if r[0]=='w1107970427':style=5;c='#b9b7b0'
 m={'brick':'#a66e54','concrete':'#b8b8b0','wood':'#a98c65','metal':'#9da5a9','glass':'#6d8791','plaster':'#d0c3b0'}.get(material)
 if m and style!=6:c=m
 explicit=rgb(tag.get('building:colour'));wall=explicit if explicit is not None else rgb(c)*rng.uniform(.94,1.04)
 rr=rgb(tag.get('roof:colour'));rr=rr if rr is not None else rgb(['#686c6d','#80786b','#6d6963','#8a8176'][seed%4])
 if style==6:rr=rgb('#9a9387')
 return style,np.clip(wall,0,1),np.clip(rr,0,1),seed%997/997
def main():
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'));osm={e['type'][0]+str(e['id']):e.get('tags',{}) for e in json.load(gzip.open(w.ROOT/'docs/tomsk-t4/city.osm.json.gz','rt',encoding='utf8'))['elements']}
 a=json.loads((P/'extra-building-audit.json').read_text('utf8'));solid=next(x for x in a['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98);db['tiles']['13-24'].append(extra_row(solid));fix=json.loads((O/'height-correction.json').read_text('utf8'));target=next(q for q in db['tiles']['13-24'] if q[0]==fix['osm_id']);target[5]=fix['new_height'];target[-1][0][1]=fix['new_roof']
 pack=BuildingPack(O/'TomskT7BuildingsUrban.t4b');data={};stats=[];classes=collections.Counter()
 for id in sorted(AOI):
  d=pack.desc[id]
  if not d[0]:continue
  p,n,ix,x,z=mesh_raw(gzip.decompress(pack.blob[d[0]:d[0]+d[1]]));pts=p[:,[0,2]].astype(float)+[x,z];rows=db['tiles'].get(b.key(id),[]);slabs=[];polys=[]
  for r in rows:
   tag=osm.get(r[0],{});style,wall,roof,seed=palette(r,tag);h=r[5];floor=tag.get('building:levels')
   if r[0]==fix['osm_id']:floor=24
   if floor is None and r[4]=='external_hoith_floors':floor=r[9].get('t4_height_refinement',{}).get('floor_count')
   try:floor=int(float(floor))
   except (TypeError,ValueError):floor=max(1,round(h/3.0))
   floor=max(1,min(60,floor));pitch=max(2.1,h/floor);classes[style]+=1
   for s in r[-1]:
    g=b.poly(s[2]);polys.append(g);slabs.append((r,s,g,style,wall,roof,seed,pitch))
  tree=S.STRtree(polys);hit=tree.query(S.points(pts),predicate='dwithin',distance=.003)
  candidates=collections.defaultdict(list)
  for j,k in zip(*hit):
   s=slabs[k][1]
   if abs(p[j,1]-s[0])<.003 or abs(p[j,1]-s[1])<.003:candidates[j].append(k)
  arr=np.zeros((len(p),7),dtype='<f4');arr[:,2:5]=rgb('#dedbd0');mapped=0;ambig=0
  for j,ks in candidates.items():
   if len(ks)!=1:ambig+=1;continue
   r,s,g,style,wall,roof,seed,pitch=slabs[ks[0]];mapped+=1
   if n[j,1]>.6:arr[j,:2]=pts[j]/2.5;arr[j,2:5]=roof;arr[j,5]=7;arr[j,6]=seed;continue
   if n[j,1]<-.6:arr[j,2:5]=wall*.85;continue
   # Oriented bays start/end on actual polygon wall edges, not global facade projection.
   tangent=np.array([n[j,2],-n[j,0]],float);q=pts[j];best=None
   for ring in [g.exterior,*g.interiors]:
    a=np.asarray(ring.coords)[:-1];d0=np.roll(a,-1,axis=0)-a;L=np.linalg.norm(d0,axis=1);ok=L>1e-6;u=np.zeros_like(d0);u[ok]=d0[ok]/L[ok,None];along=np.sum((q-a)*u,axis=1);dist=np.linalg.norm(q-(a+np.clip(along,0,L)[:,None]*u),axis=1)
    valid=np.flatnonzero((dist<.003)&(abs(u@tangent)>.998)&ok)
    for k in valid:
     score=dist[k]
     if best is None or score<best[0]:best=(score,a[k],u[k],float(L[k]),float(along[k]))
   if best is None:ux=float(q@tangent)/2.8;st=0
   else:
    _,a,u,L,along=best;st=style if L>=2.0 else 0;bay=max(1,round(L/(3.2 if style in (4,5) else 2.7)));ux=(along/L)*bay
   vy=(float(p[j,1])-float(r[7]))/pitch;arr[j,:2]=[ux,vy];arr[j,2:5]=wall;arr[j,5]=st;arr[j,6]=seed
  # Only procedural attributes are added; index/vertex arrays stay intact.
  assert np.isfinite(arr).all();data[str(id)]=dict(vertices=len(p),raw_bytes=arr.nbytes,blob=base64.b64encode(zlib.compress(arr.tobytes(),9)).decode('ascii'));stats.append(dict(sector=id,vertices=len(p),matched=mapped,ambiguous=ambig,unmatched=len(p)-mapped-ambig))
 (O/'TomskT7Facades.json').write_text(json.dumps(data,separators=(',',':')),encoding='utf8')
 rep=dict(sectors=len(data),vertices=sum(x['vertices'] for x in stats),matched=sum(x['matched'] for x in stats),ambiguous=sum(x['ambiguous'] for x in stats),unmatched=sum(x['unmatched'] for x in stats),style_counts=dict(classes),stats=stats,geometry_unchanged=True,source_pack_sha=w.sha(O/'TomskT7BuildingsUrban.t4b'),policy='Type/explicit material/colour/levels where available; procedural generic windows, roofs not survey. Construction volumes never given finished windows. Ambiguous source vertex keeps whitebox.')
 (O/'facades-report.json').write_text(json.dumps(rep,indent=2),encoding='utf8');print({k:v for k,v in rep.items() if k!='stats'})
if __name__=='__main__':main()
