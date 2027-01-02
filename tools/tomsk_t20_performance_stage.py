"""Disk-light isolated T16 stage: copy project and required Godot import cache only."""
from pathlib import Path
import shutil,json,gzip,math,heapq
R=Path(__file__).resolve().parents[1];P=R/'godot';O=R/'build/tomsk_t20_performance';D=O/'project'
O.mkdir(exist_ok=True,parents=True)
if not (D/'project.godot').exists():
    shutil.copytree(P,D,ignore=shutil.ignore_patterns('.godot'),dirs_exist_ok=True)
    (D/'.godot').mkdir(exist_ok=True)
    shutil.copytree(P/'.godot/imported',D/'.godot/imported',dirs_exist_ok=True)
    for name in ['uid_cache.bin','global_script_class_cache.cfg','extension_list.cfg']:
        if (P/'.godot'/name).is_file():shutil.copyfile(P/'.godot'/name,D/'.godot'/name)
# Same OSM source path, undirected only for camera probe, no navigation claim.
E=json.load(gzip.open(R/'build/tomsk_t5_prep/graph/edges.json.gz'));T=json.load(gzip.open(R/'build/tomsk_t5_prep/graph/source-way-tags.json.gz'))
name='проспект Ленина';I={};E=[e for e in E if e['classification']['kind']=='motor' and e['classification']['structure']=='at_grade' and e['classification']['motor_candidate_public'] and any(-3400<q[0]<-1700 and -3100<q[1]<-500 for q in e['geometry_xz'])]
for e in E:
    p=e['geometry_xz'];I.setdefault(e['u'],[]).append((e['v'],e['length_m'],p,e['id']));I.setdefault(e['v'],[]).append((e['u'],e['length_m'],p[::-1],e['id']))
N={a:rows[0][2][0] for a,rows in I.items()}
def path(src,dst):
    dist={src:0.};parent={};heap=[(0.,src)]
    while heap:
        dd,n=heapq.heappop(heap)
        if n==dst:
            order=[];ids=[]
            while n!=src:
                prev,p,eid=parent[n];order.append(p);ids.append(eid);n=prev
            pts=[]
            for p in reversed(order):pts.extend(p if not pts else p[1:])
            return pts,ids[::-1],dd
        if dd!=dist[n]:continue
        for to,c,p,eid in I[n]:
            if dd+c<dist.get(to,float('inf')):dist[to]=dd+c;parent[to]=(n,p,eid);heapq.heappush(heap,(dd+c,to))
    return None
starts=sorted(N,key=lambda n:math.dist(N[n],(-2500,-2400)))[:5]
ends=sorted(N,key=lambda n:math.dist(N[n],(-2470,-1050)))[:5]
cand=[p for a in starts for b in ends if (p:=path(a,b)) and 900<p[2]<2200]
if not cand:raise RuntimeError('No connected Lenin Avenue track')
pts,ids,length=min(cand,key=lambda p:math.dist(p[0][0],(-2500,-2400))+math.dist(p[0][-1],(-2470,-1050)))
print('route',pts[0],pts[-1],len(ids),length)
(O/'route.json').write_text(json.dumps({'label':name,'points':pts,'edge_ids':ids,'distance_m':length,'purpose':'deterministic camera/focus traversal of real source road alignment, reverse stress; no actual player controls'},ensure_ascii=False,indent=2),'utf8')
shutil.copyfile(O/'route.json',D/'game/world/tomsk/TomskT20Route.json')
source=R/'tools/tomsk_t20_performance_probe.gd'
shutil.copyfile(source if source.is_file() else R/'docs/tomsk-t20-performance/TomskT20PerformanceProbe.gd',D/'tests/integration/TomskT20Probe.gd')
print('stage',D)

