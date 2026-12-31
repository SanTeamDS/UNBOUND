import collections,csv,gzip,json,math,sys,pathlib,hashlib
import numpy as np
from scipy import ndimage
import shapely
from shapely.geometry import LineString
from pipeline import *
GRAF=HERE/'graph'
edges=json.load(gzip.open(GRAF/'edges.json.gz','rt',encoding='utf8'));nodes=json.load(gzip.open(GRAF/'nodes.json.gz','rt',encoding='utf8'))
sec=json.load(gzip.open(GRAF/'sectors.json.gz','rt',encoding='utf8'))
turns=json.load(gzip.open(GRAF/'turn-restrictions.json.gz','rt',encoding='utf8'))
profiles={};joint=collections.defaultdict(list);errors=[];worst=0.;control_min=1e9;legacy_excess=[];y_node={}
for i,e in enumerate(edges):
 if e['id']!=i:errors.append(('noncontiguous_id',i))
 geom=np.array(e['geometry_xz'],dtype=float);k=e['classification']
 for n,p,q,d in [(e['u'],geom[0],geom[1],1),(e['v'],geom[-1],geom[-2],-1)]:
  if k['kind']=='inactive':continue
  t=q-p;theta=math.atan2(t[1],t[0]);y=T.height(p.reshape(1,2))[0];joint[n].append({'edge':i,'outgoing_to_other_end_direction':d,'bearing_xz_rad':round(theta,8),'width_m':k['width_candidate_m'],'width_source':k['width_source'],'kind':k['kind'],'structure':k['structure'],'center_y_terrain':round(float(y),6),'candidate':e['profile'][0][3] is not None})
 if e['profile'][0][3] is None:continue
 if e['flags'] and set(e['flags']).intersection(('bridge_unknown','tunnel_unknown','independent_altimetry_discrepancy_zone','building_footprint_overlap_review','water_overlap_review')):errors.append(('blocked_candidate',i))
 # Legacy display samples quantized to mm; do not constrain tiny shape vertex intervals using those.
 ln=LineString(geom);L=ln.length;n=max(2,int(math.ceil(L/8))+1)
 s=np.linspace(0,L,n);step=s[1]-s[0]
 y=T.height(shapely.get_coordinates(shapely.line_interpolate_point(ln,s)))
 # Use a single shared node Y, not two rounded endpoints.
 for ix,key in [(0,e['u']),(-1,e['v'])]:
  if key not in y_node:
   y_node[key]=round(float(T.height(np.array(nodes[key]['xz']).reshape(1,2))[0]),8)
  y[ix]=y_node[key]
 slope=grade_limit(k['highway'])
 if abs(y[-1]-y[0])>slope*L+1e-8:
  errors.append(('candidate_became_infeasible_after_xz_rounding',i));continue
 sm=ndimage.gaussian_filter1d(y,min(20/step,3.),mode='nearest');sm[0]=y[0];sm[-1]=y[-1]
 sm=np.clip(sm,np.maximum(y[0]-slope*s,y[-1]-slope*(L-s)),np.minimum(y[0]+slope*s,y[-1]+slope*(L-s)))
 for j in range(1,len(sm)):sm[j]=np.clip(sm[j],sm[j-1]-slope*step,sm[j-1]+slope*step)
 for j in range(len(sm)-2,-1,-1):sm[j]=np.clip(sm[j],sm[j+1]-slope*step,sm[j+1]+slope*step)
 sm=np.round(sm,8);s=np.round(s,8)
 excess=max(abs(np.diff(sm)/np.diff(s)))-slope
 worst=max(worst,excess);control_min=min(control_min,float(min(np.diff(s))))
 if excess>2e-6:errors.append(('serialized_grade_excess',i,float(excess)))
 # Exactly one owner and endpoint continuity; future meshing interpolates these along exact xz geometry.
 profiles[str(i)]={'grade_cap_fraction':slope,'s_world_y':[[float(a),float(b)] for a,b in zip(s,sm)],'u':e['u'],'v':e['v']}
 if int(i)%10000==0:print('precision control',i,flush=True)
for k,ss in joint.items():
 # A shared OSM node is topology, not a guarantee of matching deck when structure differs.
 pass
junctions={k:{'xz':nodes[k]['xz'],'osm_node':nodes[k]['osm_node'],'tags':nodes[k]['tags'],'incident_edges':sorted(es,key=lambda x:(x['bearing_xz_rad'],x['edge'])),
             'motor_degree':sum(e['kind']=='motor' for e in es),'at_grade_candidate_degree':sum(e['candidate'] for e in es),'requires_structure_review':any(e['structure']!='at_grade' for e in es)}
           for k,es in joint.items() if len(es)>=3 or any(e['structure']!='at_grade' for e in es) or any(t in nodes[k]['tags'] for t in ('barrier','crossing'))}
owners=collections.Counter()
for i,es in sec['index'].items():
 for j in es:
  x,z=edges[j]['owner_sector']
  if i==f'{x},{z}':owners[j]+=1
bad=[i for i in range(len(edges)) if owners[i]!=1];errors.extend(('sector_owner_missing_or_duplicate',i) for i in bad)
end=collections.defaultdict(list)
for p in profiles.values():
 end[p['u']].append(p['s_world_y'][0][1]);end[p['v']].append(p['s_world_y'][-1][1])
spread=max(max(es)-min(es) for es in end.values())
if spread>1e-8:errors.append(('shared_node_y',spread))
zipj(GRAF/'candidate-control-profiles.json.gz',profiles)
zipj(GRAF/'junctions.json.gz',junctions)
q={'control_profiles':len(profiles),'minimum_control_interval_m':control_min,'worst_serialized_grade_excess_fraction':worst,'node_shared_y_spread_m':spread,
    'unique_sector_ownership_edges':len(edges)-len(bad),'junction_review_nodes':len(junctions),'errors':errors,
    'note':'Use s_world_y for longitudinal height interpolation, NOT millimetre-rounded display samples at tiny shape vertices. Values are candidate profile only. Junction plan uses actual OSM nodes and incident headings, for future shared geometric patch and clearance validation. Distinct elevation layers never inferred.'}
write(GRAF/'precision-qa.json',q);print(json.dumps(q,indent=2)[:2500],flush=True)
if errors:raise RuntimeError('precision QA has issues')
