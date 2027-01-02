"""Check T13 walkers against T11 real mesh envelopes (lights are not objects).
No writes; usable as python -B tools/tomsk_t13_pedestrians_t11.py after building.
"""
from pathlib import Path
import collections,gzip,json,sys
R=Path(__file__).resolve().parents[1]
sys.path.extend(str(R/v) for v in ('build/tomsk_py','build/tomsk_t2/py'))
import shapely as S
SRC=R/'docs/tomsk-t11-infrastructure/TomskT11Data.json.gz';DOC=R/'docs/tomsk-t13-pedestrians'
def features():
    with gzip.open(SRC,'rt',encoding='utf8') as fp:d=json.load(fp)
    obs=[];ids=[];counts=collections.Counter()
    for rows in d['cells'].values():
        for r in rows:
            i,k,x,y,z,yaw,faces=r;counts[k]+=1
            if k=='t9_light_socket':continue  # Light at fixture tip, not a second solid pole.
            if k in ('zebra','zebra_bicolour'):
                for face in faces:
                    g=S.Polygon([(x+v[0],z+v[2]) for v in face[1:]])
                    if not g.is_empty:obs.append(S.make_valid(g));ids.append((k,i))
            elif k=='bus_shelter':obs.append(S.Point(x,z).buffer(2.44));ids.append((k,i))
            elif k in ('stop','give_way','stop_marker','signal'):obs.append(S.Point(x,z).buffer(.52));ids.append((k,i))
            else:raise ValueError('unreviewed T11 model: '+k)
    return S.STRtree(obs),ids,counts
def conflicts(row,tree,ids):
    line=S.LineString([(x,z) for x,y,z in row['p']])
    return sorted({ids[int(i)] for i in tree.query(line,predicate='dwithin',distance=.70)})
def test():
    tree,ids,c=features();idx=json.loads((DOC/'TomskT13People.index.json').read_text('utf8'));b=(DOC/'TomskT13People.pack').read_bytes();failed=[]
    for o,n,cnt in idx['cells'].values():
        for r in json.loads(b[o:o+n]):
            h=conflicts(r,tree,ids)
            if h:failed.append([r['id'],h])
    print('T11 full corridor-geometry test:',idx['count'],'tested;',len(failed),'conflicts.',str(failed[:10]))
    return not failed
if __name__=='__main__':raise SystemExit(0 if test() else 1)
