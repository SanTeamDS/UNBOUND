"""Convert verified original MIT BeamNG.Earth COLLADA geometry to Godot-ready GLB.
No external textures, collision meshes or proprietary BeamNG.drive assets are used.
The UNBOUND bench is a separate procedural project-native derivative.
"""
from pathlib import Path
import hashlib, json, math, shutil, struct, xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parents[3]
RAW=ROOT/'build/tomsk_t9_beamng_assets_raw'
OUT=Path(__file__).resolve().parent
ART=Path('mod/beamng_earth/levels/beamng_earth/art/shapes/beamngEarth')
PIN='8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b'
GROUPS={'city_lamps':('build_city_lamps.py',['bne_lamp_eu_concrete','bne_lamp_eu_steel']), 'fr_fences':('build_french_fences.py',['bne_fr_fence_'+x for x in ('brick','dark_stone','iron','limestone','mesh','rails','slats','wood')]), 'fr_furniture':('build_french_furniture.py',['bne_fr_'+x for x in ('j1','j3','j4_l','j4_r','j6','lantern','signpost','wood_neutral','wood_pole')]), 'regional_poles':('build_regional_poles.py',['bne_pole_concrete_recessed'])}
NS={'c':'http://www.collada.org/2005/11/COLLADASchema'}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def vec_sub(a,b):return tuple(x-y for x,y in zip(a,b))
def cross(a,b):return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def norm(a):return math.sqrt(dot(a,a))
def unit(a):
 n=norm(a);assert n>1e-10;return tuple(x/n for x in a)
def coord(v):return (v[0],v[2],-v[1]) # right-handed metres: source Z up to Y up

def load_source(node):
 a=node.find('c:float_array',NS);data=list(map(float,a.text.split()));acc=node.find('c:technique_common/c:accessor',NS);st=int(acc.get('stride','1'));offset=int(acc.get('offset','0'));count=int(acc.get('count'));return [tuple(data[offset+i*st:offset+(i+1)*st]) for i in range(count)]

def geometry(geom):
 mesh=geom.find('c:mesh',NS);sources={s.get('id'):load_source(s) for s in mesh.findall('c:source',NS)}
 verts={v.get('id'):v.find('c:input',NS).get('source')[1:] for v in mesh.findall('c:vertices',NS)};groups={};fixes=0;degen=0
 for tr in mesh.findall('c:triangles',NS):
  material=tr.get('material').removesuffix('-mat'); inputs={x.get('semantic'):(x.get('source')[1:],int(x.get('offset','0'))) for x in tr.findall('c:input',NS)};stride=max(k[1] for k in inputs.values())+1
  a,ao=inputs['VERTEX'];a=verts[a];b,bo=inputs['NORMAL'];c,co=inputs.get('TEXCOORD',(None,0));idx=list(map(int,tr.find('c:p',NS).text.split()));assert len(idx)==int(tr.get('count'))*3*stride
  g=groups.setdefault(material,[])
  for i in range(0,len(idx),3*stride):
   vs=[]
   for j in range(3):
    start=i+j*stride;pos=coord(sources[a][idx[start+ao]]);normal=unit(coord(sources[b][idx[start+bo]]));uv=sources[c][idx[start+co]][:2] if c else (0.,0.);vs.append((pos,normal,uv))
   cr=cross(vec_sub(vs[1][0],vs[0][0]),vec_sub(vs[2][0],vs[0][0]));
   if norm(cr)<1e-9:degen+=1;continue
   if dot(cr,tuple(sum(v[1][j] for v in vs) for j in range(3)))<0:vs[1],vs[2]=vs[2],vs[1];fixes+=1
   g.extend(vs)
 return groups,fixes,degen

def mat_from_bne(name,source):
 obj=source[name];st=obj['Stages'][0];color=st.get('baseColorFactor',[.7,.7,.7,1]);color=[min(1.,max(0.,float(v))) for v in color]
 out={'name':name,'pbrMetallicRoughness':{'baseColorFactor':color,'metallicFactor':float(st.get('metallicFactor',0.0)),'roughnessFactor':float(st.get('roughnessFactor',.8))},'doubleSided':bool(obj.get('doubleSided',False))}
 return out

def glb(file,name,groups,materials,extras=None):
 data=bytearray();views=[];accessors=[];ps=[];mats=[];allpoints=[]
 def accessor(vals,kind,component,fmt,tar):
  while len(data)%4:data.append(0)
  off=len(data);flat=[x for v in vals for x in v] if kind!='SCALAR' else vals;raw=struct.pack('<'+str(len(flat))+fmt,*flat);data.extend(raw)
  view=len(views);views.append({'buffer':0,'byteOffset':off,'byteLength':len(raw),'target':tar});desc={'bufferView':view,'componentType':component,'count':len(vals),'type':kind}
  if kind=='VEC3' and tar==34962:desc.update(min=[min(v[j] for v in vals) for j in range(3)],max=[max(v[j] for v in vals) for j in range(3)])
  ai=len(accessors);accessors.append(desc);return ai
 for key,rows in sorted(groups.items()):
  if not rows:continue
  assigned={};unique=[];ix=[]
  for row in rows:
   i=assigned.get(row)
   if i is None:i=len(unique);assigned[row]=i;unique.append(row)
   ix.append(i)
  assert len(unique)<=65535
  pos=[v[0] for v in unique];n=[v[1] for v in unique];uv=[v[2] for v in unique];allpoints.extend(pos)
  ps.append({'attributes':{'POSITION':accessor(pos,'VEC3',5126,'f',34962),'NORMAL':accessor(n,'VEC3',5126,'f',34962),'TEXCOORD_0':accessor(uv,'VEC2',5126,'f',34962)},'indices':accessor(ix,'SCALAR',5123,'H',34963),'material':len(mats),'mode':4});mats.append(materials[key])
 count=sum(len(x)//3 for x in groups.values());lo=[min(p[j] for p in allpoints) for j in range(3)];hi=[max(p[j] for p in allpoints) for j in range(3)]
 doc={'asset':{'version':'2.0','generator':'UNBOUND T9 original asset conversion'},'scene':0,'scenes':[{'nodes':[0]}],'nodes':[{'name':name,'mesh':0}],'meshes':[{'name':name,'primitives':ps}], 'buffers':[{'byteLength':len(data)}],'bufferViews':views,'accessors':accessors,'materials':mats}
 if extras:doc['extras']=extras
 jb=json.dumps(doc,separators=(',',':'),ensure_ascii=True).encode();jb+=b' '*((-len(jb))%4);data.extend(b'\0'*((-len(data))%4));file.write_bytes(struct.pack('<4sII',b'glTF',2,12+8+len(jb)+8+len(data))+struct.pack('<I4s',len(jb),b'JSON')+jb+struct.pack('<I4s',len(data),b'BIN\0')+data)
 return {'file':file.name,'triangles':count,'surfaces':len(ps),'bounds_min_xyz_m':lo,'bounds_max_xyz_m':hi,'dimensions_xyz_m':[round(y-x,4) for x,y in zip(lo,hi)],'sha256':sha(file)}

def bench_groups():
 # Existing T7 bench is a single wooden seat/back and four steel legs. Keep
 # its ground pivot, long +X and face -Z, but replace seat/back with wood slats,
 # add connected angled back braces, lower stringers and supported armrests.
 g={k:[] for k in ('wood_warm','wood_medium','wood_light','metal')}
 def beam(mat,center,size,axis=0.,rot_x=0.):
  cx,cy,cz=center;dx,dy,dz=(x*.5 for x in size);a=math.cos(axis);b=math.sin(axis);c=math.cos(rot_x);d=math.sin(rot_x)
  def r(v):
   x,y,z=v; y,z=c*y-d*z,d*y+c*z;return (a*x+b*z,y,-b*x+a*z)
  pp=[(-dx,-dy,-dz),(-dx,-dy,dz),(-dx,dy,dz),(-dx,dy,-dz),(dx,-dy,-dz),(dx,-dy,dz),(dx,dy,dz),(dx,dy,-dz)]
  for ids in ((0,1,2,3),(4,7,6,5),(0,4,5,1),(3,2,6,7),(0,3,7,4),(1,5,6,2)):
   pts=[tuple(w+u for w,u in zip(r(pp[i]),center)) for i in ids];n=unit(cross(vec_sub(pts[1],pts[0]),vec_sub(pts[2],pts[0]))); uv=[(0.,0.),(1.,0.),(1.,1.),(0.,1.)]
   for i in (0,1,2,0,2,3):g[mat].append((pts[i],n,uv[i]))
 wood=('wood_medium','wood_light','wood_warm','wood_medium','wood_warm')
 for i in range(5):beam(wood[i],(0,.468,-.205+i*.099),(1.72,.055,.091))
 # back leans backwards 13 degrees, leaving rear wheels / grass clear.
 for i in range(4):beam(wood[i],(0,.64+i*.081,.25+i*.018),(1.72,.069,.043),rot_x=math.radians(13))
 for x in (-.62,.62):
  for z in (-.16,.145):beam('metal',(x,.218,z),(.054,.436,.057))
  beam('metal',(x,.427,-.015),(.065,.057,.52))
  beam('metal',(x,.68,.265),(.056,.53,.056),rot_x=math.radians(12))
  beam('metal',(x,.54,-.205),(.050,.19,.05))
  beam('metal',(x,.63,.02),(.06,.046,.47),rot_x=math.radians(-3))
 for z in (-.17,.16):beam('metal',(0,.355,z),(1.36,.042,.044))
 cols={'wood_warm':(.37,.19,.092),'wood_medium':(.44,.24,.122),'wood_light':(.5,.28,.14),'metal':(.10,.12,.13)}
 mats={k:{'name':k,'pbrMetallicRoughness':{'baseColorFactor':[*v,1.], 'metallicFactor':0.55 if k=='metal' else 0.,'roughnessFactor':.68 if k=='metal' else .82}} for k,v in cols.items()}
 return g,mats

def main():
 dest=OUT/'glb';dest.mkdir(parents=True,exist_ok=True);records=[]
 for folder,(generator,names) in GROUPS.items():
  base=RAW/ART/folder;mj=base/'main.materials.json';mats=json.loads(mj.read_text('utf8'))
  for name in names:
   path=base/(name+'.dae');tree=ET.parse(path);asset=tree.find('c:asset',NS);assert asset.findtext('c:up_axis',namespaces=NS)=='Z_UP';assert float(asset.find('c:unit',NS).get('meter'))==1.
   author=asset.findtext('.//c:authoring_tool',namespaces=NS);assert author and "BeamNG.Earth" in author and (generator in author or "build_rail_crossing_props.py" in author),(name,author)
   geoms=[x for x in tree.findall('c:library_geometries/c:geometry',NS) if not x.get('id').endswith('-col-g')];assert len(geoms)>=2
   row={'name':name,'source_path':str((ART/folder/(name+'.dae')).as_posix()),'source_sha256':sha(path),'materials_source_sha256':sha(mj),'generator':'tools/'+generator,'authoring_tool':author,'license':'MIT','origin':'source ground pivot, Y up after proper rotation (x,z,-y)','axis_note':'local +X along lamp arm or fence-panel length; other objects retain source +X; no baked transform','lod':{}}
   for lod,geom in [('near',geoms[0]),('far',geoms[-1])]:
    groups,fixes,degen=geometry(geom);assert groups
    file=dest/(name+('_lod1' if lod=='far' else '')+'.glb');info=glb(file,name,groups,{k:mat_from_bne(k,mats) for k in groups},{'source':row['source_path'],'commit':PIN,'license':'MIT','lod':lod});info.update({'source_geom_id':geom.get('id'),'winding_corrections':fixes,'degenerate_triangles_removed':degen});row['lod'][lod]=info
   records.append(row)
 g,m=bench_groups();file=dest/'unbound_park_bench.glb';rec=glb(file,'unbound_park_bench',g,m,{'origin':'UNBOUND T7-derived original bench geometry','source':'tools/tomsk_t7_urban_details.gd'});records.append({'name':'unbound_park_bench','source_path':'tools/tomsk_t7_urban_details.gd','source_sha256':sha(ROOT/'tools/tomsk_t7_urban_details.gd'),'license':'UNBOUND project-native geometry; separate from MIT BeamNG files','origin':'ground center; +X across seat, -Z facing path','axis_note':'local -Z front (backrest +Z); align -Z to facing direction','lod':{'near':rec}})
 shutil.copyfile(RAW/'LICENSE',OUT/'LICENSE-BeamNG-Earth-MIT.txt');report={'schema_version':1,'upstream_commit':PIN,'upstream_repository':'https://github.com/TecnaGamer/BeamNG.Earth','license_scope':'Original upstream geometry only, with numeric base color/metal/roughness; all external textures, collision geometry, stock game assets intentionally excluded. UNBOUND bench separate.','files':records};(OUT/'asset-provenance.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print(json.dumps([(x['name'],x['lod']['near']['triangles'],x['lod']['near']['dimensions_xyz_m']) for x in records],ensure_ascii=False))

if __name__=='__main__':main()

