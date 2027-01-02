"""Whole-city T6/T7 source/pack technical audit; no runtime changes.
All claims scoped to known source footprints, not a census of real buildings."""
import json,gzip,struct,hashlib,collections,math,re,time
from pathlib import Path
import numpy as np
from tomsk_t7_urban_facade_next import w,b,mesh_raw,BuildingPack,extra_row
import shapely as S
from shapely.ops import unary_union
OUT=w.ROOT/'build/tomsk_t7_city_buildings';UR=w.ROOT/'build/tomsk_t7_urban'
SOURCE=w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz'
T6=w.ROOT/'godot/game/world/tomsk/TomskBuildings.t4b'
T7=UR/'TomskT7BuildingsUrbanRoof.t4b'
def read(p):return json.loads(Path(p).read_text('utf-8-sig'))
def gz(p):return json.load(gzip.open(p,'rt',encoding='utf8'))
def save(name,obj):(OUT/name).write_text(json.dumps(obj,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf8')
def zipj(name,obj):(OUT/name).write_bytes(gzip.compress(json.dumps(obj,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),mtime=0))
def digest(path):return w.sha(path)
def stats(a):return [float(x) for x in np.quantile(a,[0,.5,.95,.99,1])] if len(a) else []
def source_expected(rows):
 refs=[set() for _ in range(b.NT)]
 for key,rr in rows.items():
  owner=b.idof(key)
  for r in rr:
   for s in r[-1]:
    p=b.poly(s[2]);x0,z0,x1,z1=p.bounds;c0=b.cell(x0-.002,z0-.002);c1=b.cell(x1+.002,z1+.002)
    for x in range(c0[0],c1[0]+1):
     for z in range(c0[1],c1[1]+1):refs[z*b.NX+x].add(owner)
 return refs
def pack_audit(path,rows):
 pack=BuildingPack(path);blob=pack.blob;magic,ver,nx,nz,nt,nrefs,ds,start=struct.unpack_from('<4s7I',blob)
 assert (magic,ver,nx,nz,nt,ds)==(b'T4B1',1,40,43,1720,24)
 assert start==32+24*nt+4*(nt+1+nrefs)
 ref0=32+24*nt;offs=np.frombuffer(blob,'<u4',nt+1,ref0);refs=np.frombuffer(blob,'<u4',nrefs,ref0+4*(nt+1));assert offs[0]==0 and offs[-1]==nrefs and np.all(np.diff(offs.astype('int64'))>=0)
 exp=source_expected(rows);err=[];cells=[];triqs=[];trins=[];triowners=[]
 cursor=start;counts=collections.Counter()
 for i,desc in enumerate(pack.desc):
  actual=refs[offs[i]:offs[i+1]].tolist()
  if actual!=sorted(exp[i]):err.append({'tile':i,'csr_actual':actual,'csr_expected':sorted(exp[i])})
  off,sz,rawsz,tris,nv=desc
  if not off:
   if any(desc):err.append({'tile':i,'empty_descriptor_invalid':list(desc)})
   if b.key(i) in rows:err.append({'tile':i,'missing_source_owner':True})
   counts['empty_descriptors']+=1;continue
  if off!=cursor or off+sz>len(blob):err.append({'tile':i,'payload_offset':off,'expected':cursor})
  cursor=off+sz
  raw=gzip.decompress(blob[off:off+sz]);p,n,ix,x,z=mesh_raw(raw)
  if len(raw)!=rawsz or len(p)!=nv or len(ix)!=3*tris or len(raw)!=32+24*nv+12*tris:err.append({'tile':i,'payload_sizes_invalid':True})
  if not np.isfinite(p).all() or not np.isfinite(n).all() or ix.max()>=len(p):err.append({'tile':i,'payload_numeric_invalid':True});continue
  xex=i%40*500-b.W/2;zex=i//40*500-b.H/2
  if max(abs(x-xex),abs(z-zex))>1e-8:err.append({'tile':i,'origin_wrong':True})
  t=p[ix].astype('float64').reshape(-1,3,3);nn=n[ix[::3]].astype('float64');cross=np.cross(t[:,2]-t[:,0],t[:,1]-t[:,0]);sz0=np.linalg.norm(cross,axis=1);normerr=float(np.max(abs(np.linalg.norm(n.astype('float64'),axis=1)-1)));good=sz0>1e-7
  wind=float(np.min(np.sum(cross[good]*nn[good],axis=1)/sz0[good])) if good.any() else 0
  if not good.all() or normerr>1e-5 or wind<.99:err.append({'tile':i,'degenerate':int((~good).sum()),'normal_error':normerr,'min_winding':wind})
  # Exact source-tight plan coverage via owner polygon union: per owner bounds compare (roof T7 may be sloped).
  rr=rows.get(b.key(i),[]);g=unary_union([b.poly(s[2]) for r in rr for s in r[-1]])
  if g.is_empty:err.append({'tile':i,'pack_without_source_rows':True})
  else:
   gp=t[:,:,[0,2]].reshape(-1,2)+[x,z];bb0=np.r_[gp.min(axis=0),gp.max(axis=0)];bberr=float(np.max(abs(bb0-np.array(g.bounds))))
   if bberr>.003:err.append({'tile':i,'source_bbox_error_m':bberr})
  # Hash geometric triangles irrespective of index/winding. Quantize to 0.1mm.
  t[:,:,0]+=x;t[:,:,2]+=z;q=np.rint(t*10000).astype('<i4');order=np.lexsort((q[:,:,2],q[:,:,1],q[:,:,0]),axis=-1);q=np.take_along_axis(q,order[:,:,None],axis=1)
  triqs.append(q.reshape(-1,9));trins.append(nn.astype('<f4'));triowners.append(np.full(len(q),i,dtype='<u2'))
  counts['owner_payloads']+=1;counts['triangles']+=len(ix)//3;counts['vertices']+=len(p);counts['unused_vertices']+=len(p)-len(np.unique(ix));counts['roof_faces']+=int((nn[:,1]>.05).sum());counts['bottom_faces']+=int((nn[:,1]<-.05).sum());counts['wall_faces']+=int((abs(nn[:,1])<=.05).sum())
  cells.append({'owner':i,'source_rows':len(rr),'triangles':tris,'vertices':nv,'referenced_by_cells':int(sum(i in a for a in exp)),'normal_error':normerr,'min_winding':wind})
 if cursor!=len(blob):err.append({'payload_end':cursor,'file_length':len(blob)})
 q=np.concatenate(triqs);nn=np.concatenate(trins);oo=np.concatenate(triowners)
 keys=np.ascontiguousarray(q).view(np.dtype((np.void,q.dtype.itemsize*9))).ravel()
 sort=np.argsort(keys);kk=keys[sort];same=np.flatnonzero(kk[:-1]==kk[1:]);duplicates=[]
 for j in same:
  a,c=int(sort[j]),int(sort[j+1]);dot=float(nn[a]@nn[c])
  duplicates.append({'owners':[int(oo[a]),int(oo[c])],'normal_dot':dot,'geometry_xyz':(q[a].reshape(3,3)/10000.).tolist(),'type':'coincident_same_orientation' if dot>.99 else 'coincident_opposite_orientation' if dot<-.99 else 'coincident_other'})
 dcnt=collections.Counter(d['type'] for d in duplicates);dcnt.update({'cross_owner':sum(x['owners'][0]!=x['owners'][1] for x in duplicates)})
 occupied_query=sum(bool(s) for s in exp);nrefs_ex=sum(len(s) for s in exp)
 return dict(path=str(path.relative_to(w.ROOT)),sha=digest(path),descriptors=nt,counts=dict(counts),csr_refs=nrefs,expected_csr_refs=nrefs_ex,query_cells_nonempty=occupied_query,source_owner_count=len(rows),errors=err,coincident_triangles=dict(dcnt),duplicate_triangles=duplicates,cells=cells)
def matching(geoms,refs):
 # Avoid overly broad GloBFP footprint match; same rules as pilot audit.
 rg=[];rr=[]
 for r in refs:
  g=S.from_wkb(bytes.fromhex(r['geometry_wkb']))
  if g.is_valid and not g.is_empty and g.area>1:rg.append(g);rr.append(r)
 tree=S.STRtree(rg);hit=tree.query(geoms,predicate='intersects');a,b0=hit
 gg=np.asarray(geoms,dtype=object);rg=np.asarray(rg,dtype=object)
 ga=S.area(gg[a]);ra=S.area(rg[b0]);inter=S.area(S.intersection(gg[a],rg[b0]));iou=inter/(ga+ra-inter);valid=(iou>=.60)&(np.minimum(inter/ga,inter/ra)>=.70)&(S.distance(S.centroid(gg[a]),S.centroid(rg[b0]))<5)
 cand=collections.defaultdict(list)
 for ai,bi,sim in zip(a[valid],b0[valid],iou[valid]):cand[int(ai)].append((float(sim),int(bi)))
 result={};ambig=0
 for i,c in cand.items():
  c.sort(reverse=True)
  if len(c)>1 and c[0][0]-c[1][0]<.16:ambig+=1;continue
  v,j=c[0];r=rr[j];result[i]={'id':r['id'],'iou':round(v,5),'floors':r.get('floors'),'height_m':r.get('height_m'),'address':r.get('address')}
 return result,{'candidate_geometries':len(rg),'matched':len(result),'ambiguous_rejected':ambig}
def height_value(v):
 try:
  x=re.fullmatch(r'\s*([0-9]+(?:[.,][0-9]+)?)\s*(m|ft|метр(?:а|ов)?)?\s*',str(v),flags=re.I)
  if not x:return None
  h=float(x[1].replace(',','.'));return h*.3048 if x[2]=='ft' else h
 except (TypeError,ValueError):return None
def source_audit(rows):
 source_osm=gz(w.ROOT/'docs/tomsk-t4/city.osm.json.gz');osm={x['type'][0]+str(x['id']):x.get('tags',{}) for x in source_osm['elements']}
 records=[];gg=[];sg=[];slabrec=[]
 for owner,rr in rows.items():
  for r in rr:
   parts=[b.poly(s[2]) for s in r[-1]];g=S.union_all(parts);assert g.is_valid and not g.is_empty;gg.append(g)
   tag=osm.get(r[0],{});rec=dict(id=r[0],owner=owner,type=r[2],height=float(r[5]),source=r[4],part=bool(r[3]),min_height=float(r[6]),ground_ref=float(r[7]),ground_range=float(r[8]),area=float(g.area),centroid=list(g.centroid.coords[0]),address=' '.join(filter(None,[tag.get('addr:street'),tag.get('addr:housenumber')])) or None,explicit_levels=height_value(tag.get('building:levels')),explicit_height=height_value(tag.get('height')),tags={k:v for k,v in tag.items() if k.startswith(('building','roof','height','min_height','addr:'))})
   records.append(rec);ri=len(records)-1
   for s,p in zip(r[-1],parts):
    assert p.is_valid and p.area>1e-8 and s[1]>=s[0]
    sg.append(p);slabrec.append({'record':ri,'bottom':s[0],'top':s[1],'mode':b.slab_mode(s)})
 print('source rows',len(records),'slabs',len(sg),flush=True)
 gg=np.asarray(gg,dtype=object);sg=np.asarray(sg,dtype=object)
 # all slabs, not just same owner; true positive 3D overlap excludes roof-only surfaces and vertical touching.
 tree=S.STRtree(sg);hit=tree.query(sg,predicate='intersects');a,c=hit;mask=a<c;a,c=a[mask],c[mask]
 ar=S.area(S.intersection(sg[a],sg[c]));ba=np.asarray([s['bottom'] for s in slabrec]);ta=np.asarray([s['top'] for s in slabrec]);active=np.array([s['mode']=='solid' for s in slabrec]);vert=np.minimum(ta[a],ta[c])-np.maximum(ba[a],ba[c]);valid=(ar>.003)&(vert>.002)&active[a]&active[c]
 overlap=[]
 for j,k,jarea,jvert in zip(a[valid],c[valid],ar[valid],vert[valid]):
  r0=records[slabrec[j]['record']];r1=records[slabrec[k]['record']];pt=sg[j].intersection(sg[k]).representative_point();iou=jarea/(sg[j].area+sg[k].area-jarea);overlap.append(dict(ids=[r0['id'],r1['id']],owners=[r0['owner'],r1['owner']],plan_overlap=float(jarea),vertical_overlap=float(jvert),volume_m3=float(jarea*jvert),iou=float(iou),point=[pt.x,pt.y],same_source=r0['id']==r1['id']))
 print('pair audit',len(a),len(overlap),flush=True)
 hoith,hs=matching(gg,gz(w.ROOT/'docs/tomsk-t4/kontiki-tomsk-floor-candidates.json.gz'));print('hoith',hs,flush=True)
 globfp,gs=matching(gg,gz(w.ROOT/'build/tomsk_t4_prep/height_refinement/globfp_tomsk_height_candidates.json.gz'));print('globfp',gs,flush=True)
 flags=collections.Counter();sources=collections.Counter();types=collections.Counter();heights=[];rangs=[]
 for i,r in enumerate(records):
  sources[r['source']]+=1;types[r['type']]+=1;heights.append(r['height']);rangs.append(r['ground_range'])
  m=hoith.get(i);g=globfp.get(i);r['hoith']=m;r['globfp']=g;f=r['explicit_levels'] or (m or {}).get('floors');h=r['height'];issues=[]
  if h>40:issues.append('high_rise_gt40')
  if h<=0:issues.append('invalid_nonpositive_height')
  if f and (h/f<2.1 or h/f>4.1):issues.append('floor_pitch_outlier')
  eh=r['explicit_height']
  if eh is not None and abs(h-eh)>.05:issues.append('explicit_osm_vs_current_height')
  if r['ground_range']>3:issues.append('foundation_range_gt3')
  if r['ground_range']>8:issues.append('foundation_range_gt8')
  if g and g.get('height_m') and abs(h-g['height_m'])>max(3,.35*h):issues.append('historic_globfp_disagreement')
  if m and m.get('floors') and r['explicit_levels'] and abs(m['floors']-r['explicit_levels'])>=2:issues.append('hoith_vs_osm_floor_disagreement_ge2')
  if r['source'].startswith('estimate'):issues.append('estimate_height')
  if r['type']=='construction':issues.append('construction_state_unverified')
  r['flags']=issues;flags.update(issues)
 ids=collections.Counter(r['id'] for r in records);dups={k:v for k,v in ids.items() if v>1}
 coverage=dict(raw_osm_elements=len(source_osm['elements']),runtime_records=len(records),unique_runtime_ids=len(ids),active_osm_ids=sum(k in osm for k in ids),non_osm_ids=[k for k in ids if k not in osm],duplicate_source_ids=dups,owner_sectors=len(rows),active_footprint_union_m2=float(S.area(S.union_all(gg))),slabs=len(sg))
 return dict(coverage=coverage,sources=dict(sources),types=dict(types),height_m_quantiles=stats(heights),foundation_range_quantiles=stats(rangs),flags=dict(flags),hoith=hs,globfp=gs,intersecting_pairs=len(a),solid_overlap_pairs=len(overlap),same_source_volume_overlaps=sum(r['same_source'] for r in overlap),overlap_pairs=sorted(overlap,key=lambda x:-x['volume_m3']),records=records)
def main():
 OUT.mkdir(parents=True,exist_ok=True)
 db=gz(SOURCE);base=db['tiles'];a=pack_audit(T6,base);save('T6-pack-audit.json',a);print('T6',a['counts'],a['coincident_triangles'],'errors',len(a['errors']),flush=True)
 rows=gz(SOURCE)['tiles'];supp=read(w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json');solid=next(x for x in supp['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98);rows['13-24'].append(extra_row(solid))
 fix=read(UR/'height-correction.json');target=next(q for q in rows['13-24'] if q[0]==fix['osm_id']);target[5]=fix['new_height'];target[-1][0][1]=fix['new_roof']
 p=pack_audit(T7,rows);save('T7-pack-audit.json',p);print('T7',p['counts'],p['coincident_triangles'],'errors',len(p['errors']),flush=True)
 s=source_audit(rows);records=s.pop('records');zipj('city-building-source-records.json.gz',records);save('city-building-source-audit.json',s);save('city-height-review.json',sorted([r for r in records if any(f in r['flags'] for f in ('high_rise_gt40','foundation_range_gt8','floor_pitch_outlier','explicit_osm_vs_current_height','historic_globfp_disagreement','hoith_vs_osm_floor_disagreement_ge2'))],key=lambda r:(-('high_rise_gt40' in r['flags']),-r['ground_range'],-r['height'])))
 print('CITY',s['coverage'],s['flags'],'overlap',s['solid_overlap_pairs'],flush=True)
if __name__=='__main__':main()


