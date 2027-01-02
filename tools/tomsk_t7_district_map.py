"""Map of all 20 priority edges and accepted guarded corridor portions."""
import json,gzip,sys
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import LineCollection
ROOT=Path(__file__).resolve().parents[1];D=ROOT/'build/tomsk_t7_patch_world/district-candidates-guarded'
r=json.loads((D/'report.json').read_text('utf8'))
with gzip.open(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','rt',encoding='utf8') as f:edges=json.load(f)
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':11,'figure.facecolor':'#101820','axes.facecolor':'#182630','axes.edgecolor':'#536b78','xtick.color':'#bdcdd5','ytick.color':'#bdcdd5','axes.labelcolor':'#bdcdd5','text.color':'#edf4f7','grid.color':'#415660'})
fig,ax=plt.subplots(figsize=(11,12),layout='constrained');fig.suptitle('UNBOUND / T7 — 20 приоритетных дорожных рёбер',fontsize=20,fontweight='bold')
network=[np.array(e['geometry_xz']) for e in edges if e['classification']['highway'] in {'primary','secondary','tertiary','trunk','secondary_link'}];ax.add_collection(LineCollection(network,colors='#78919e',linewidths=.55,alpha=.27));ax.autoscale()
colors={'candidate_geometry_pass':'#6dd6c3','previous_pilot_sector_protected':'#92b5e5','no_safe_candidate':'#f3a55d','protected_structure_or_wet':'#ee7579'};groups={}
for e in r['reports']:
 q=np.array(e['centerline_xz']);c=colors[e['status']];mid=q[len(q)//2];ax.plot(q[:,0],q[:,1],color=c,linewidth=2.1,alpha=.8);ax.scatter(mid[0],mid[1],s=28,c=c,zorder=3)
 for s in e['segments']:
  if s['status']=='candidate_geometry_pass':
   d=np.load(D/(s['key']+'.npz'));q=d['center_xz'];ax.plot(q[:,0],q[:,1],color='#76efd0',lw=3.0,zorder=4);groups.setdefault(e['name'],[]).append(q)
for name,parts in groups.items():
 q=np.concatenate(parts);m=q.mean(axis=0);length=sum(np.linalg.norm(np.diff(a,axis=0),axis=1).sum() for a in parts);ax.annotate(name+'\n'+str(round(length))+' м',xy=m,xytext=(8,8),textcoords='offset points',color='#81f2dc',fontsize=10,fontweight='bold',bbox=dict(facecolor='#101820',alpha=.8,edgecolor='none'))
for label,c in [('Геометрический допуск: 5 частей / 1,07 км','#6dd6c3'),('Сохранённый пилот: 2 ребра','#92b5e5'),('Защищённые / отклонённые: 14 рёбер','#f3a55d')]:ax.plot([],[],color=c,lw=3,label=label)
ax.set_aspect('equal');ax.invert_yaxis();ax.grid(alpha=.2);ax.set_xlabel('World X, м');ax.set_ylabel('World Z, м');ax.legend(loc='lower left',facecolor='#101820',labelcolor='white');fig.savefig(D/'T7_district_priority_map.png',dpi=150,bbox_inches='tight');plt.close(fig)
print('saved priority map')
