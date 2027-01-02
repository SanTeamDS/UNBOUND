"""Pedestrian surface data extension. Retains the old material masks outside
the pilot. No geometry/collision modifications. Original seamless textures."""
import collections,json,gzip,base64,zlib,shutil
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
from scipy.ndimage import gaussian_filter
from PIL import Image
O=w.ROOT/'build/tomsk_t7_pedestrian';D=w.OUT.parent/'district-details-patch-district-opt-fine';ST=w.OUT.parent/'patch-district-opt'
AOI={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
NAMES=['asphalt','paving','gravel','earth','concrete','grass']
TAGS={'asphalt':0,'paving_stones':1,'gravel':2,'fine_gravel':2,'compacted':2,'ground':3,'earth':3,'dirt':3,'unpaved':3,'concrete':4,'concrete:plates':4,'grass':5}
def main():
 edges,rt,ri,_=p.read_sources();r=w.RoadPack(ST/'TomskT7Roads.t5r');old=json.loads((D/'materials-continuous.json').read_text('utf8'));masks={};stats=[];source=collections.defaultdict(set)
 with gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8') as f:tags=json.load(f)
 for id in sorted(AOI|set(map(int,old))):
  x,z=id%40,id//40;o=w.ORIGIN+w.TILE*np.array([x,z]);rect=w.box(o[0]-.05,o[1]-.05,o[0]+500.05,o[1]+500.05);hits=rt.query(rect,predicate='intersects');polys=[[] for _ in NAMES]
  if id in AOI:
   for h in hits:
    e=edges[int(ri[h])];c=e['classification'];t=tags.get(str(e['way_id']),{});k=TAGS.get(t.get('surface'))
    if k is None or c['kind']!='walk' or c['structure']!='at_grade' or c['highway'] in ('steps','elevator') or not c.get('foot_candidate_public',False) or t.get('foot') in ('private','no') or t.get('access') in ('private','no','customers'):continue
    polys[k].append(rt.geometries[h]);source[NAMES[k]].add(e['id'])
  unions=[w.S.union_all(q).buffer(.05) for q in polys];mm={};totals=np.zeros(6,dtype=int);groups=r.mesh(id)
  for g,(pts,ix) in enumerate(groups[:3]):
   if not len(pts):continue
   colors=np.zeros((len(pts),6),dtype='uint8');prev=old.get(str(id),{}).get(str(g))
   if prev:
    assert prev['vertices']==len(pts);colors[:,:2]=np.frombuffer(zlib.decompress(base64.b64decode(prev['blob'])),dtype='uint8').reshape(-1,2)
   # Do not repaint motor surface from a pedestrian polygon. On walk/other
   # groups only uniquely tagged boundaries override the old surface.
   if id in AOI and g in (1,2):
    hit=np.stack([w.S.intersects_xy(q,pts[:,0],pts[:,2]) for q in unions],axis=1);unique=hit.sum(axis=1)==1;colors[unique]=255*hit[unique].astype('uint8')
   if colors.any():
    n=(colors>0).sum(axis=0);totals+=n;mm[str(g)]=dict(vertices=len(pts),counts=dict(zip(NAMES,map(int,n))),blob=base64.b64encode(zlib.compress(colors.tobytes(),9)).decode('ascii'))
  if mm:masks[str(id)]=mm;stats.append(dict(sector=id,counts=dict(zip(NAMES,map(int,totals)))))
 (O/'walk-materials.json').write_text(json.dumps(masks,separators=(',',':')),encoding='utf8');report=dict(material_sectors=len(masks),pilot_sectors=len(AOI),source_edges={k:len(v) for k,v in source.items()},vertices={k:sum(q['counts'][k] for q in stats) for k in NAMES},geometry_unchanged=True,ambiguous_overlaps='retain previous mask',stats=stats);(O/'walk-materials-report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print({k:v for k,v in report.items() if k!='stats'})
 # Repeatable tileable procedural textures in world-space scale.
 dest=O/'path-material-assets';dest.mkdir(exist_ok=True);n=512;rng=np.random.default_rng(20270107)
 def noise(s):
  q=gaussian_filter(rng.normal(size=(n,n)),s,mode='wrap');return q/q.std()
 fine,mid,macro=noise(.65),noise(2.2),noise(17.)
 yy,xx=np.meshgrid(np.arange(n),np.arange(n),indexing='ij')
 def save(name,base,delta):
  a=np.clip(np.array(base)[None,None,:]+delta[:,:,None],0,255).astype('uint8');Image.fromarray(a,'RGB').save(dest/(name+'.png'))
 stone=noise(1.7);save('gravel',[127,119,104],6*fine+12*mid+6*macro+13*np.maximum(stone,0))
 save('earth',[114,91,65],5*fine+6*mid+9*macro)
 # Four repeating slabs per 2.4m tile. Gentle seams.
 seam=np.minimum(xx%256,256-xx%256);seam=np.minimum(seam,np.minimum(yy%256,256-yy%256));save('concrete',[151,148,140],4*fine+3*mid+3*macro-18*np.exp(-seam**2/3))
 save('grass',[83,104,57],7*fine+6*mid+12*macro)
 (dest/'sources.json').write_text(json.dumps(dict(author='TeamDS prototype',method='original seeded procedural noise; periodic',textures=NAMES[2:],no_external_assets=True),indent=2),encoding='utf8')
if __name__=='__main__':main()
