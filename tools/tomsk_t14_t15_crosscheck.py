"""Root cross-layer QA and visual-only T9 exclusion in integrated copy."""
from pathlib import Path
import sys,json,zlib,gzip,hashlib,collections
R=Path(__file__).resolve().parents[1];sys.path[:0]=[str(R/'build/tomsk_relief_research/py'),str(R/'build/tomsk_t2/py'),str(R/'build/tomsk_py')]
import numpy as np,shapely as S,cv2
from PIL import Image
O=R/'docs/tomsk-t14-t15-integration';P=R/'build/tomsk_t14_t15_integrated/project';T9=R/'docs/tomsk-t9-urban-fill';res=P/'game/world/tomsk';W,D=19827.137455,21293.931121

def records():
 ss=R/'build/tomsk_t10_streets';idx=json.loads((ss/'TomskT10Streets.index.json').read_text('utf8'));blob=(ss/'TomskT10Streets.pack').read_bytes();o=np.array(idx['origin']);a=[]
 for key,layers in idx['sectors'].items():
  cell=int(key);org=o+np.array([cell%40,cell//40])*int(idx['cell_m'])
  for mat,(off,size,count) in layers.items():
   v=np.frombuffer(zlib.decompress(blob[off:off+size]),'<f4').reshape(-1,3,3).astype(float);assert len(v)==count;v[:,:,[0,2]]+=org;a.append(v)
 ys=R/'docs/tomsk-t10-yards';idx=json.loads((ys/'TomskT10Yards.index.json').read_text('utf8'));blob=(ys/'TomskT10Yards.pack').read_bytes();b=[];types=[]
 for cell,layers in idx['cells'].items():
  for mat,(off,size,raw,count) in layers.items():
   v=np.frombuffer(gzip.decompress(blob[off:off+size]),'<f4').reshape(-1,3,3).astype(float);assert len(v)==count;b.append(v);types.extend([mat]*count)
 return np.concatenate(a),np.concatenate(b),np.array(types)

def geometry():
 ss=R/'build/tomsk_t15_geometry';idx=json.loads((ss/'TomskT15Geometry.index.json').read_text('utf8'));blob=(ss/'TomskT15Geometry.pack').read_bytes();o=np.array(idx['origin']);a=[]
 for key,layers in idx['sectors'].items():
  cell=int(key);org=o+np.array([cell%40,cell//40])*int(idx['cell_m'])
  for mat,(off,size,count) in layers.items():
   v=np.frombuffer(zlib.decompress(blob[off:off+size]),'<f4').reshape(-1,3,3).astype(float);assert len(v)==count;v[:,:,[0,2]]+=org;a.append(v)
 v=np.concatenate(a);return v

def main():
 s,y,types=records();sp=S.polygons(s[:,:,[0,2]]);yp=S.polygons(y[:,:,[0,2]]);tree=S.STRtree(sp);pair=tree.query(yp,predicate='intersects');inter=S.area(S.intersection(yp[pair[0]],sp[pair[1]]));positive=inter>1e-5;report={'street_triangles':len(sp),'yard_triangles':len(yp),'surface_overlap_pairs':int(positive.sum()),'surface_overlap_m2':float(inter.sum()),'max_intersection_m2':float(inter.max(initial=0)),'overlap_by_yard_material':dict(collections.Counter(types[pair[0][positive]]))}
 if positive.any():print('Cross layer overlap:',report,flush=True)
 # Both new layers are visual. Avoid painting over their fresh surface with procedural blades or canopy placeholders.
 g=geometry();gp=S.polygons(g[:,:,[0,2]]);good=S.is_valid(gp)&(S.area(gp)>1e-8);g=g[good];gp=gp[good];old=np.concatenate([sp,yp]);p0=S.STRtree(old);q=p0.query(gp,predicate="intersects");ix=S.area(S.intersection(gp[q[0]],old[q[1]]));report.update({"t15_non_degenerate_surface_triangles":len(gp),"t15_old_surface_overlap_pairs":int((ix>1e-5).sum()),"t15_old_surface_overlap_m2":float(ix.sum()),"t15_old_surface_max_overlap":float(ix.max(initial=0))});p=np.concatenate([sp,yp,gp]);tr=S.STRtree(p);idx=json.loads((T9/'TomskT9Cells.index.json').read_text('utf8'));exclude=[];ct=collections.Counter();total=0
 with (T9/'TomskT9Cells.pack').open('rb') as f:
  for off,size,count in idx['cells'].values():
   f.seek(off);rows=json.loads(gzip.decompress(f.read(size)));v=[r for r in rows if r[1] in ('tree','pine','shrub','verge_grass')];total+=len(v)
   if not v:continue
   points=S.points(np.array([[r[2],r[4]] for r in v]));hits=tr.query(points,predicate='dwithin',distance=.18)
   for j in np.unique(hits[0]):exclude.append(v[j][0]);ct[v[j][1]]+=1
 report.update({'T9_vegetation_checked':total,'T9_visual_exclusions':len(exclude),'exclusions_by_kind':dict(ct),'source_T9_pack_sha256':idx['pack_sha256'],'source_baseline_preserved':True})
 (O/'T14T15-visual-crosscheck.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report),flush=True)
 # If cross-layer road/yard surface overlap is significant, report before changing visual layer priority.
 if report['surface_overlap_m2']>.05 or report['t15_old_surface_overlap_m2']>.05:raise SystemExit(2)
 ids=sorted(set(exclude));(res/'TomskT10T13T9Excluded.json').write_text(json.dumps(ids,separators=(',',':')),encoding='utf8')
 im=np.array(Image.open(T9/'TomskT9Green.png'));N=im.shape[0];clear=np.zeros_like(im)
 for tri in np.concatenate([s,y,g]):
  xy=tri[:,[0,2]];px=np.rint(((xy/np.array([W,D])+.5)*N-.5)*16).astype(np.int32);cv2.fillConvexPoly(clear,px,255,shift=4)
 # Conservative one-pixel grass exclusion around new mesh, not a physical modification.
 clear=cv2.dilate(clear,np.ones((3,3),np.uint8));im[clear>0]=0;Image.fromarray(im).save(res/'TomskT10T13Green.png',optimize=True);Image.fromarray(im).resize((4096,4096),Image.Resampling.BOX).save(res/'TomskT10T13GreenMobile.png',optimize=True)
 f=res/'TomskT9UrbanFill.gd';t=f.read_text('utf8')
 if 'var late_excluded:Dictionary' not in t:
  k='var enabled:=false';assert t.count(k)==1;t=t.replace(k,k+'\nvar late_excluded:Dictionary={}')
  k='\tif not enabled:set_process(false);return';assert t.count(k)==1;t=t.replace(k,k+'\n\tvar integrate:=OS.get_cmdline_user_args().has("--tomsk-t10-streets") or OS.get_cmdline_user_args().has("--tomsk-t10-yards")\n\tif integrate:\n\t\tvar source:Variant=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"TomskT10T13T9Excluded.json"))\n\t\tif source is Array:\n\t\t\tfor id:String in source:late_excluded[id]=true')
  k='grass_img=Image.load_from_file(ROOT+("TomskT9GreenMobile.png" if mobile else "TomskT9Green.png"))';assert t.count(k)==1;t=t.replace(k,'grass_img=Image.load_from_file(ROOT+(("TomskT10T13GreenMobile.png" if mobile else "TomskT10T13Green.png") if integrate else ("TomskT9GreenMobile.png" if mobile else "TomskT9Green.png")))')
  k='\tfor r:Array in rs:';assert t.count(k)==1;t=t.replace(k,k+'\n\t\tif late_excluded.has(r[0]):continue')
  f.write_text(t,encoding='utf8')
 (O/'T9-visual-exclusions.json').write_text(json.dumps(ids,indent=2),encoding='utf8')
if __name__=='__main__':main()


