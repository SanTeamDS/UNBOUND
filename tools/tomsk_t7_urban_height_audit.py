"""Audit all pilot building heights against independent historic sources and tags.
No automated replacement from modeled heights. Verified permit fact prioritized.
"""
import json,gzip,collections,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t6_building_patch as b
from tomsk_t7_extra_building_audit import local_geometry
import shapely as S
from shapely.geometry import Polygon
O=w.ROOT/'build/tomsk_t7_urban'
AOI={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
def gz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
def main():
 db=gz(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz');osm={x['type'][0]+str(x['id']):x.get('tags',{}) for x in gz(w.ROOT/'docs/tomsk-t4/city.osm.json.gz')['elements']}
 refs=[(gz(w.ROOT/'docs/tomsk-t4/kontiki-tomsk-floor-candidates.json.gz'),'hoith'),(gz(w.ROOT/'build/tomsk_t4_prep/height_refinement/globfp_tomsk_height_candidates.json.gz'),'globfp')]
 trees=[]
 for rr,name in refs:
  geoms=[];records=[]
  for x in rr:
   g=S.from_wkb(bytes.fromhex(x['geometry_wkb']))
   if g.is_valid and not g.is_empty and g.area>1:geoms.append(g);records.append(x)
  trees.append((S.STRtree(geoms),geoms,records,name))
 def match(g,tree,gg,rr):
  c=[]
  for j in tree.query(g,predicate='intersects'):
   p=gg[j];a=g.intersection(p).area;iou=a/(g.area+p.area-a)
   if iou>=.60 and min(a/g.area,a/p.area)>=.70 and g.centroid.distance(p.centroid)<5:c.append((iou,j))
  c.sort(reverse=True)
  if not c or (len(c)>1 and c[0][0]-c[1][0]<.16):return None
  i,j=c[0];r=rr[j];return dict(id=r['id'],iou=round(i,5),floors=r.get('floors'),height_m=r.get('height_m'),address=r.get('address'))
 out=[];counts=collections.Counter();sources=collections.Counter()
 for own,rows in db['tiles'].items():
  if b.idof(own) not in AOI:continue
  for r in rows:
   pp=[b.poly(s[2]) for s in r[-1]];g=S.union_all(pp);tag=osm.get(r[0],{});source=r[4];sources[source]+=1
   m={name:match(g,tree,gg,rr) for tree,gg,rr,name in trees}
   h=r[5];floors=tag.get('building:levels') or (m['hoith'] or {}).get('floors');f=None
   try:f=float(floors)
   except (ValueError,TypeError):pass
   model=(m['globfp'] or {}).get('height_m');errs=[]
   if f and (h/f<2.1 or h/f>4.1):errs.append('height_per_floor_outlier')
   if h>40:errs.append('high_rise_review')
   if r[8]>2:errs.append('foundation_range_gt2m')
   if 'estimate' in source:errs.append('estimated_height')
   if model and abs(h-model)>max(3,.35*h):errs.append('historic_modeled_height_disagreement')
   if tag.get('building')=='construction':errs.append('construction_state_unverified')
   if r[0]=='w1107970427':errs.append('actual_permit_verified')
   for k in errs:counts[k]+=1
   out.append(dict(id=r[0],owner=own,type=r[2],height=h,source=source,levels=f,area=g.area,centroid=list(g.centroid.coords[0]),ground_ref=r[7],ground_range=r[8],tags={k:v for k,v in tag.items() if k.startswith(('addr:','building','roof','height','start_date','opening_date'))},matches=m,flags=errs))
 report=dict(aoi=sorted(AOI),rows=len(out),sources=dict(sources),flags=dict(counts),records=out,policy='No automatic height rewrite from historic model or disputed construction state; project height versus completed verified permit distinct.')
 (O/'height-audit.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 print('AUDIT',report['rows'],report['sources'],report['flags'])
 for x in sorted(out,key=lambda r:-r['height']):
  if x['height']>40:print(x['id'],x['height'],x['tags'],x['matches'])
if __name__=='__main__':main()
