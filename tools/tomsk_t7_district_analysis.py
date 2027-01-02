"""District ride A/B results: include accepted ring retry, retain original failure."""
from pathlib import Path
import sys,json,numpy as np
import tomsk_t7_ride_analysis as a
P=a.AB.parent;S=P/'patch-district-safe';R=P/'patch-district-r075';load=lambda q:json.loads(q.read_text('utf8'))
fixture=load(S/'fixture.json');b=load(S/'qa/ride-baseline.json');raw=load(S/'qa/ride-district.json');retry=load(R/'qa/ride-ring.json');lookup={a.key(x):x for x in b['runs']};rows=[];old=[]
for x in raw['runs']:
 q,_,_=a.pair(lookup[a.key(x)],x,b,raw);old.append(q)
 if x['route'] not in (4,5):rows.append(q)
for x in retry['runs']:
 y=dict(x);y['route']+=4;q,_,_=a.pair(lookup[a.key(y)],y,b,retry);rows.append(q)
rows=sorted(rows,key=lambda x:(x['route'],x['speed_kmh']));assert len(rows)==30 and all(q['valid_matched'] for q in rows);assert all(q['relative_change_pct'][k]<0 for q in rows for k in a.FIELDS[:3])
tf=load(S/'transition-fixture.json');base=load(R/'qa/transition-base.json');new=load(R/'qa/transition-district.json');lu={a.key(x):x for x in base['runs']};cross=[]
for x in new['runs']:
 q,_,_=a.pair(lu[a.key(x)],x,base,new);q['visited_sectors']=x['visited_sectors'];cross.append(q)
assert len(cross)==18 and all(q['valid_matched'] for q in cross);assert all(q['relative_change_pct'][k]<0 for q in cross for k in a.FIELDS[:3])
for q in rows:q['label']=fixture['runs'][q['route']]['label'];q['edge']=fixture['runs'][q['route']]['edge']
for q in cross:q['label']=tf['runs'][q['route']]['label']
report=dict(status='validated_straight_A_B',initial_runs=60,ring_retry_runs=6,transition_runs=36,accepted_pairs=rows,initial_pairs=old,transition_pairs=cross,contact_min_pct=min(q['T7']['all_four_contact_pct'] for q in rows+cross),max_p95_pair_speed_difference=float(max(q['speed_pair_p95_diff_kmh'] for q in rows+cross)),max_p95_pair_lateral_difference=float(max(q['lateral_pair_p95_diff_m'] for q in rows+cross)))
(R/'ride-analysis.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8');print('DISTRICT A/B',len(rows),len(cross),'max speed diff',report['max_p95_pair_speed_difference'],'max lateral diff',report['max_p95_pair_lateral_difference'])
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':11,'figure.facecolor':'#101820','axes.facecolor':'#182630','axes.edgecolor':'#536b78','xtick.color':'#bdcdd5','ytick.color':'#bdcdd5','axes.labelcolor':'#bdcdd5','text.color':'#edf4f7','grid.color':'#415660'})
fig,axs=plt.subplots(2,2,figsize=(15,9),layout='constrained');fig.suptitle('UNBOUND / T7 — испытания расширенной дорожной сети',fontsize=22,fontweight='bold')
for col,(rs,labels) in enumerate([(rows,['Иркутский 430','Иркутский 431','Кольцевая 75%','Аркадия Иванова','Нахимова']),(cross,['Иркутский 398м','Аркадия Иванова 70м','Нахимова 398м'])]):
 for row,k in enumerate(a.FIELDS[:2]):
  ax=axs[row,col];mins=[];maxs=[];med=[]
  for i,label in enumerate(labels):
   x=[q['relative_change_pct'][k] for q in rs if q['route']//2==i];med.append(np.median(x));mins.append(min(x));maxs.append(max(x))
  x=np.arange(len(labels));ax.bar(x,med,color='#6dd6c3',width=.55);ax.errorbar(x,med,yerr=[np.array(med)-mins,np.array(maxs)-med],fmt='none',ecolor='#dce8ed',capsize=4);ax.axhline(0,color='#dce8ed',lw=.8);ax.set_xticks(x,labels,rotation=16,ha='right');ax.set_ylabel('Изменение от T6, %');ax.grid(axis='y',alpha=.25);ax.set_title(('Первый пакет · 30 пар' if col==0 else 'Стыки · 18 пар')+'\n'+('Вертикальное ускорение, RMS' if row==0 else 'Скорость хода подвески, RMS'),loc='left',fontweight='bold')
fig.savefig(R/'T7_district_AB.png',dpi=150,bbox_inches='tight');plt.close(fig)
