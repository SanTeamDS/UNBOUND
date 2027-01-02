"""Summarize controlled T7 compact/hybrid measurements and make evidence plots."""
import json,sys
from pathlib import Path
import numpy as np
import tomsk_t7_ride_variant_analysis as v
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_world_patch as w
AB=v.AB;out=AB.parent/'patch-core-compact';dense=AB.parent/'patch-expanded';compact=AB.parent/'patch-compact';perf=out/'perf';read=v.read
spec=[('Басандайская','', 'local','baseline',(0,1)),('Басандайская','holdout-','holdout-local','holdout-baseline',(0,1)),('Тургенева 180 м','long-','long-expanded','long-baseline',(0,1)),('Тургенева 46 м','pilot-','patch','baseline',(2,3)),('Тургенева 46 м','pilot40-','turgenev-holdout-patch','turgenev-holdout-baseline',(2,3))]
rows=[];all_pairs={};exact=0;total=0
for title,pre,old,base,routes in spec:
    den,orig=read(old),read(base);com,hyb=read(pre+'compact'),read(pre+'hybrid')
    ds,dp=v.compare(den,hyb,routes);cs,cp=v.compare(den,com,routes);bs,bp=v.compare(orig,hyb,routes);cbs,cbp=v.compare(orig,com,routes)
    all_pairs[pre or 'basanda']={'hybrid_dense':dp,'compact_dense':cp,'hybrid_T6':bp,'compact_T6':cbp}
    lookup={v.a.key(r):r for r in den['runs']};exact+=sum(r['samples']==lookup[v.a.key(r)]['samples'] for r in hyb['runs']);total+=len(hyb['runs'])
    for r,s,b,c in zip(ds,cs,bs,cbs):
        rows.append(dict(road=title,route=r['route'],speed_kmh=r['speed_kmh'],matched=r['matched'],hybrid_dense={f:r[f]['median_paired_change_pct'] for f in v.a.FIELDS[:3]},compact_dense={f:s[f]['median_paired_change_pct'] for f in v.a.FIELDS[:3]},hybrid_T6={f:b[f]['median_paired_change_pct'] for f in v.a.FIELDS[:3]},compact_T6={f:c[f]['median_paired_change_pct'] for f in v.a.FIELDS[:3]}))
assert total==42 and exact>=39 and sum(r['matched'] for r in rows)==42
cpu={};render={}
def stat(vals):
    x=np.array(vals,float);return dict(median=float(np.median(x)),p95=float(np.quantile(x,.95)),p99=float(np.quantile(x,.99)),minimum=float(x.min()),maximum=float(x.max()))
for m in ('base','dense','compact','hybrid','hybrid-fast'):
    f=perf/('cpu-'+m+'.json')
    if not f.exists():continue
    d=json.loads(f.read_text('utf8'));assert d['failures']==0
    cpu[m]={'load_patch_us':stat(d['load_patch_us'][1:]),'coarse_refs':d['coarse_refs'],'fine_refs':d['fine_refs'],'sectors':{}}
    for i in (1459,872):
        r=[r for r in d['rows'] if r['repeat']>=2 and r['sector']==i];assert len(r)==9
        cpu[m]['sectors'][str(i)]={k:stat([x[k] for x in r]) for k in ('cold_shape_us','road_mesh_us','height_total_us','first_ray_us','shape_triangles','road_triangles')}
for m in ('base','dense','visual-only','hybrid'):
    f=perf/('render-'+m+'.json')
    if not f.exists():continue
    d=json.loads(f.read_text('utf8'));render[m]={'viewport':d['viewport'],'device':d['device'],'visual_sectors':d['visual_sectors'],'collision_sectors':d['collision_sectors'],'sectors':{}}
    for i in (1459,872):
        r=[r for r in d['rows'] if r['sector']==i];assert len(r)==180
        render[m]['sectors'][str(i)]={k:stat([x[k] for x in r]) for k in ('frame_wall_us','process_ms','physics_ms','primitives','draw_calls')}
report=dict(status='validated_hybrid_isolated',runs_new=84,hybrid_runs=total,hybrid_exact_arrays=exact,hybrid_max_key_metric_delta_pct=max(abs(x) for r in rows for x in r['hybrid_dense'].values()),scenarios=rows,pairs=all_pairs,cpu=cpu,render=render,limits='Headless CPU component timings, not frame-rate estimates. Stationary offscreen Forward+ viewport frame-post-draw timings are not gameplay FPS. Repeated deterministic rides, not independent samples.')
(out/'final-analysis.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import LineCollection
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':11,'figure.facecolor':'#101820','axes.facecolor':'#182630','axes.edgecolor':'#536b78','xtick.color':'#bdcdd5','ytick.color':'#bdcdd5','axes.labelcolor':'#bdcdd5','text.color':'#edf4f7','grid.color':'#415660'})
fig,axs=plt.subplots(2,3,figsize=(17,10),layout='constrained');fig.suptitle('UNBOUND / T7 — адаптивная сетка с защищённой проезжей частью',fontsize=22,fontweight='bold')
for rr,file,sec,road in [(0,dense/'basanda-local-grid.npz',1459,'Басандайская'),(1,dense/'turgenev-expanded-grid.npz',872,'Тургенева · фрагмент')]:
 data=dict(np.load(file));ref=a.triangles(data['xz'],data['delta']);origin=data['center_xz'][len(data['s'])//2];name=file.stem+'-compact.npz';arrs=[ref,np.load(compact/name)['triangles'],np.load(out/name)['triangles']]
 for ax,x,caption in zip(axs[rr],arrs,['Плотная T7','Компактная визуальная','Гибридная физика']):
    q=x[:,:,[0,2]]-origin;center=q.mean(axis=1);mask=(abs(center[:,0])<35)&(abs(center[:,1])<35);q=q[mask]
    lines=LineCollection(np.concatenate([q,q[:,:1]],axis=1),linewidths=.32,colors='#83d8c6',alpha=.68);ax.add_collection(lines);ax.autoscale();ax.set_aspect('equal');ax.set_title(road+'\n'+caption+' · '+f'{len(x):,}'.replace(',',' ')+' треуг.',loc='left',fontweight='bold');ax.set_xlabel('локальный X, м');ax.set_ylabel('локальный Z, м');ax.grid(alpha=.2)
    c=data['center_xz']-origin;visible=(abs(c[:,0])<35)&(abs(c[:,1])<35);ax.plot(c[visible,0],c[visible,1],color='#e7e8d0',ls='--',lw=.8)
fig.savefig(out/'T7_hybrid_mesh.png',dpi=150,bbox_inches='tight');plt.close(fig)
fig,axes=plt.subplots(2,2,figsize=(15,9),layout='constrained');fig.suptitle('UNBOUND / T7 — меньше полигонов, прежняя физика',fontsize=22,fontweight='bold')
labels=['Басандайская','Тургенева'];ids=['1459','872'];x=np.arange(2)
for i in [0,1]:
    ax=axes[0,i];k='shape_triangles' if i==0 else 'road_triangles';modes=['dense','compact','hybrid-fast'];names=['Плотная T7','Компактная','Гибрид'];colors=['#95b6e4','#e9aa63','#6dd6c3']
    for j,m in enumerate(modes):
        if m not in cpu:continue
        vals=[cpu[m]['sectors'][s][k]['median'] for s in ids];bars=ax.bar(x+(j-1)*.25,vals,.23,color=colors[j],label=names[j]);ax.bar_label(bars,fmt='%.0f',fontsize=9,padding=2)
    ax.set_xticks(x,labels);ax.set_title('Треугольники физической опоры' if i==0 else 'Треугольники дорожного покрытия',loc='left',fontweight='bold');ax.grid(axis='y',alpha=.25);ax.legend(facecolor='#101820',labelcolor='white',fontsize=9)
for i,k in enumerate(['cold_shape_us','height_total_us']):
    ax=axes[1,i];modes=['dense','hybrid','hybrid-fast'];names=['Плотная T7','Гибрид','Гибрид + быстрый индекс'];colors=['#95b6e4','#e9aa63','#6dd6c3']
    for j,m in enumerate(modes):
        if m not in cpu:continue
        vals=[cpu[m]['sectors'][s][k]['median']/1000 for s in ids];bars=ax.bar(x+(j-1)*.25,vals,.23,color=colors[j],label=names[j]);ax.bar_label(bars,fmt='%.1f',fontsize=9,padding=2)
    ax.set_xticks(x,labels);ax.set_ylabel('мс');ax.set_title('Холодная регистрация формы Jolt' if i==0 else '1 203 вызова height_at()',loc='left',fontweight='bold');ax.grid(axis='y',alpha=.25);ax.legend(facecolor='#101820',labelcolor='white',fontsize=9)
fig.savefig(out/'T7_hybrid_performance.png',dpi=150,bbox_inches='tight');plt.close(fig)
print('HYBRID',total,'exact',exact,'max key change %',report['hybrid_max_key_metric_delta_pct']);print('CPU modes',list(cpu),'render modes',list(render));
for m in cpu:
 print(m,'load ms',cpu[m]['load_patch_us']['median']/1000,'refs',cpu[m]['coarse_refs'],cpu[m]['fine_refs'],[(i,[round(cpu[m]['sectors'][i][k]['median']/1000,3) for k in ['cold_shape_us','road_mesh_us','height_total_us']]) for i in ids])
for m in render:
 print('render',m,render[m]['viewport'],[(i,[round(render[m]['sectors'][i][k]['median'],3) for k in ['primitives','draw_calls','frame_wall_us']]) for i in ids])
