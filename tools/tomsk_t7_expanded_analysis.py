"""Compare local Basanda and independent longer Turgen runs; generate visual evidence."""
import json,sys
from pathlib import Path
import numpy as np
import tomsk_t7_ride_variant_analysis as v
import tomsk_t7_ride_analysis as a
AB=a.AB;OUT=AB.parent/'patch-expanded';read=v.read
base,short=read('baseline'),read('local');b40,s40=read('holdout-baseline'),read('holdout-local')
local0,lp0=v.compare(base,short);local1,lp1=v.compare(b40,s40)
local=sorted(local0+local1,key=lambda x:(x['route'],x['speed_kmh']))
prev=read('variant-analysis')['scenarios'];assert len(local)==len(prev)==6
long,lg=v.compare(read('long-baseline'),read('long-expanded'))
fields=a.FIELDS[:3]
report=dict(status='isolated_experiment',basanda=local,turgenev_long=long,basanda_pairs=lp0+lp1,turgenev_pairs=lg,previous=prev,limits='Identical deterministic repeats; measured simulated ride, not surveyed altimetry. Long chord selected by geometry, not ride data. Basanda repeats known route, not independent holdout.')
(OUT/'ride-analysis.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':11,'figure.facecolor':'#101820','axes.facecolor':'#182630','axes.edgecolor':'#536b78','xtick.color':'#bdcdd5','ytick.color':'#bdcdd5','axes.labelcolor':'#bdcdd5','text.color':'#edf4f7','grid.color':'#415660'})
fig,axs=plt.subplots(2,2,figsize=(15,9),layout='constrained');fig.suptitle('UNBOUND / T7 — испытания уточнённой дороги',fontsize=23,fontweight='bold')
for col,(rows,label) in enumerate([(local,'Басандайская · 37,8 м'),(long,'Тургенева · 179,8 м (новый маршрут)')]):
 x=np.arange(len(rows));labels=[('→' if r['route']==0 else '←')+' '+str(int(r['speed_kmh']))+' км/ч' for r in rows]
 for k,f in enumerate(fields[:2]):
  ax=axs[k,col];new=[r.get(f,{}).get('median_paired_change_pct',np.nan) for r in rows]
  if col==0:
   old=[r[f]['full_pct'] for r in prev];half=[r[f]['half_pct'] for r in prev]
   ax.bar(x-.25,old,.23,color='#94b3dc',label='Предыдущая T7');ax.bar(x,half,.23,color='#eca75c',label='T7 50%');ax.bar(x+.25,new,.23,color='#6bd9c5',label='T7 локальная');ax.legend(loc='lower left',facecolor='#101820',labelcolor='white',fontsize=9)
  else:ax.bar(x,new,.55,color='#6bd9c5')
  ax.axhline(0,color='#dce8ed',lw=1);ax.axhline(3,color='#f3a55d',ls='--',lw=.8);ax.set_xticks(x,labels,rotation=15);ax.grid(axis='y',alpha=.25);ax.set_ylabel('Изменение от T6, %');ax.set_title(label+'\n'+('Вертикальное ускорение, RMS' if k==0 else 'Скорость хода подвески, RMS'),loc='left',fontweight='bold')
fig.savefig(OUT/'T7_expanded_ride.png',dpi=150,bbox_inches='tight');plt.close(fig)
from matplotlib.colors import TwoSlopeNorm
fig,ax=plt.subplots(1,2,figsize=(15,7.5),layout='constrained');fig.suptitle('UNBOUND / T7 — фактические поправки высоты',fontsize=22,fontweight='bold')
for a0,n,title in [(ax[0],'basanda-local-grid.npz','Басандайская · локальная форма'),(ax[1],'turgenev-expanded-grid.npz','Тургенева · +384 м нового коридора')]:
 d=dict(np.load(OUT/n));q=d['xz'];dv=d['delta']*100;bound=max(abs(dv).max(),.01)
 m=a0.pcolormesh(q[:,:,0],q[:,:,1],dv,cmap='coolwarm',norm=TwoSlopeNorm(vmin=-bound,vcenter=0,vmax=bound),shading='auto');a0.plot(d['center_xz'][:,0],d['center_xz'][:,1],color='#e7e8d0',lw=1,ls='--',label='ось дороги');a0.set_aspect('equal');a0.set_title(title,loc='left',fontweight='bold');a0.set_xlabel('World X, м');a0.set_ylabel('World Z, м');fig.colorbar(m,ax=a0,label='Поправка высоты, см',shrink=.8);a0.legend(facecolor='#101820',labelcolor='white')
 if 'turgenev' in n:
  r=json.loads((OUT/'long-fixture.json').read_text('utf8'))['runs'][0];p=np.array([r['start_xz'],r['end_xz']]);a0.plot(p[:,0],p[:,1],color='#76efd0',lw=2.2,label='Контрольный проезд 180 м');a0.legend(facecolor='#101820',labelcolor='white')
fig.savefig(OUT/'T7_expanded_geometry.png',dpi=150,bbox_inches='tight');plt.close(fig)
print(json.dumps({k:[dict(route=r['route'],speed=r['speed_kmh'],matched=r['matched'],changes=[round(r.get(f,{}).get('median_paired_change_pct',float('nan')),2) for f in fields],contact=r.get('all_four_contact_pct',{}).get('T7_median')) for r in rows] for k,rows in [('basanda',local),('long',long)]},indent=2))
