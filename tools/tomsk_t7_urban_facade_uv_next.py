"""Wall-component UV repair on facade-next prototype. Exact geometry unchanged."""
import json,gzip,collections,math
import numpy as np
from tomsk_t7_urban_facade_next import *
from tomsk_t7_urban_facades import palette
WINDOW_STYLES={1,2,4,5,8,9}
def metric(p,n,ix,a):
 tri=ix.reshape(-1,3)
 mixed=int(np.any(a[tri,5]!=a[tri[:,0],5][:,None],axis=1).sum())
 edges=np.concatenate([tri[:,[0,1]],tri[:,[1,2]],tri[:,[2,0]]]);pa=p[edges[:,0]];pb=p[edges[:,1]]
 l=np.linalg.norm(pa[:,[0,2]]-pb[:,[0,2]],axis=1)
 mask=(abs(pa[:,1]-pb[:,1])<.01)&(l>=2)&(abs(n[edges[:,0],1])<.1)&(abs(n[edges[:,1],1])<.1)&np.isin(a[edges[:,0],5],list(WINDOW_STYLES))&np.isin(a[edges[:,1],5],list(WINDOW_STYLES))
 ratio=np.abs(a[edges[mask,0],0]-a[edges[mask,1],0])/l[mask]
 return dict(mixed_style_triangles=mixed,horizontal_window_edges=len(ratio),bad_window_uv=int(((ratio<.16)|(ratio>.63)).sum()),above_one=int((ratio>1).sum()))
def main():
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'));osm={e['type'][0]+str(e['id']):e.get('tags',{}) for e in json.load(gzip.open(w.ROOT/'docs/tomsk-t4/city.osm.json.gz','rt',encoding='utf8'))['elements']}
 a=read(P/'extra-building-audit.json');solid=next(x for x in a['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98);db['tiles']['13-24'].append(extra_row(solid));fix=read(O/'height-correction.json');target=next(q for q in db['tiles']['13-24'] if q[0]==fix['osm_id']);target[5]=fix['new_height'];target[-1][0][1]=fix['new_roof']
 audit={r['id']:r for r in read(O/'height-audit.json')['records']}
 pack=BuildingPack(O/BLD);roof=BuildingPack(O/ROOF);base=read(O/'TomskT7Facades.json');roofbase=read(O/'TomskT7FacadesRoof.json')
 proto=read(OUT/'TomskT7FacadesNext.json');proto_roof=read(OUT/'TomskT7FacadesRoofNext.json')
 out={};roofout={};stats=[]
 for id in sorted(AOI):
  d=pack.desc[id]
  if not d[0]:continue
  p,n,ix,x,z=mesh_raw(gzip.decompress(pack.blob[d[0]:d[0]+d[1]]));pts=p[:,[0,2]].astype(float)+[x,z]
  rows=db['tiles'].get(b.key(id),[]);slabs=[];polys=[]
  for r in rows:
   tag=osm.get(r[0],{});c=classify(r,tag,audit.get(r[0],{})) if r[0] in audit else None
   for s in r[-1]:g=b.poly(s[2]);polys.append(g);slabs.append((r,s,g,c,tag))
  tree=S.STRtree(polys);hit=tree.query(S.points(pts),predicate='dwithin',distance=.003);candidates=collections.defaultdict(list)
  for j,k in zip(*hit):
   s=slabs[k][1]
   if abs(p[j,1]-s[0])<.003 or abs(p[j,1]-s[1])<.003:candidates[j].append(k)
  before=decode(base[str(id)]);after=decode(proto[str(id)])
  N=len(p);parents=np.arange(N)
  def find(a):
   while parents[a]!=a:parents[a]=parents[parents[a]];a=parents[a]
   return a
  def union(a,b):
   x,y=find(a),find(b)
   if x!=y:parents[y]=x
  tri=ix.reshape(-1,3);walltri=tri[np.all(abs(n[tri,1])<.1,axis=1)];wallverts=np.unique(walltri)
  for t in walltri:union(t[0],t[1]);union(t[0],t[2])
  groups=collections.defaultdict(list)
  for j in wallverts:groups[find(j)].append(j)
  safe_count=0;fallback_count=0
  for group in groups.values():
   a=np.array(group);qs=[candidates[j] for j in a]
   owners={slabs[ks[0]][0][0] for ks in qs if len(ks)==1}
   if len(owners)!=1 or not all(len(ks)==1 for ks in qs):
    # Revert attributes to baseline, then turn off windows on entire ambiguous component only.
    after[a]=before[a];after[a,5]=0;fallback_count+=1;continue
   r,s,g,c,tag=slabs[qs[0][0]]
   # Shared indexed vertex components are coplanar or almost coplanar.
   avg=np.mean(n[a][:,[0,2]],axis=0);avg=avg/np.linalg.norm(avg)
   if np.min(n[a][:,[0,2]]@avg)<.998:
    after[a]=before[a];after[a,5]=0;fallback_count+=1;continue
   tang=np.array([avg[1],-avg[0]]);u=pts[a]@tang;length=max(u)-min(u)
   sty,wall,_,_=palette(r,tag)
   if c:sty=c['style']
   if length<2:sty=0
   if c and sty!=0:after[a,2:5]=colors(r,c,tag)
   after[a,5]=sty
   if length>1e-5:
    after[a,0]=(u-min(u))/length*max(1,round(length/(3.2 if sty in (4,5,9,10) else 2.7)))
   if sty in WINDOW_STYLES and c:
    pitch=r[5]/c['floors'];after[a,1]=(p[a,1]-r[7])/pitch
   elif sty==10:after[a,1]=(p[a,1]-r[7])/3.
   safe_count+=1
  assert np.isfinite(after).all();assert np.array_equal(after[n[:,1]>.6],before[n[:,1]>.6])
  # Every ambiguous vertex remains identical in color. Only style may be removed (never added).
  ambiguous=[j for j,ks in candidates.items() if len(ks)!=1]
  assert np.array_equal(after[ambiguous,2:5],before[ambiguous,2:5])
  out[str(id)]=encode(after)
  rb=decode(roofbase[str(id)]);rr=decode(proto_roof[str(id)]);rr[:N]=after
  assert np.array_equal(rr[N:],rb[N:]);assert int(roof.desc[id][4])==len(rr)
  roofout[str(id)]=encode(rr)
  d2=roof.desc[id];p2,n2,i2,_,_=mesh_raw(gzip.decompress(roof.blob[d2[0]:d2[0]+d2[1]]))
  stats.append(dict(sector=id,components=len(groups),source_safe_components=safe_count,fallback_components=fallback_count,before=metric(p2,n2,i2,rb),after=metric(p2,n2,i2,rr),changed_vertices=int(np.any(rr!=rb,axis=1).sum())))
 (OUT/'TomskT7FacadesNextUV.json').write_text(json.dumps(out,separators=(',',':')),encoding='utf8')
 (OUT/'TomskT7FacadesRoofNextUV.json').write_text(json.dumps(roofout,separators=(',',':')),encoding='utf8')
 tot={}
 for variant in ('before','after'):
  tot[variant]={k:sum(r[variant][k] for r in stats) for k in stats[0][variant]}
 report=dict(source_roof_pack_sha=w.sha(O/ROOF),source_base_pack_sha=w.sha(O/BLD),totals=tot,stats=stats,changed_vertices=sum(r['changed_vertices'] for r in stats),policy='Wall components use one tangent projection and integer bay count. If ambiguity or source disagreement spans component, preserve original RGB and no windows. Appended roof vertices and all mesh data remain identical. No changes to data tables or classification.')
 (OUT/'facade-next-uv-report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps({k:v for k,v in report.items() if k!='stats'},indent=2))
if __name__=='__main__':main()

