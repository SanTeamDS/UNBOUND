import gzip,json
from pathlib import Path
import numpy as np
from math import hypot
R=Path(__file__).resolve().parents[1];G=R/'build/tomsk_t5_prep/graph';O=R/'build/tomsk_t7_pedestrian'
es={e['id']:e for e in json.load(gzip.open(G/'edges.json.gz','rt',encoding='utf8'))};v=[]
for i in [35633,6302,19190]:
 p=np.array(es[i]['geometry_xz']);d=np.linalg.norm(np.diff(p,axis=0),axis=1);j=int(np.argmax(d));m=(p[j]+p[j+1])*.5;direction=(p[j+1]-p[j])/d[j];v.append(dict(edge=i,xz=m.tolist(),direction=direction.tolist()))
(O/'walk-views.json').write_text(json.dumps(v),encoding='utf8')
