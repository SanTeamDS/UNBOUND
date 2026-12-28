"""Read-only bounded REC analysis and map plots. No engine/source writes."""
import numpy as np,json
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import LineCollection
from matplotlib.lines import Line2D
HERE=Path(__file__).resolve().parent
SRC=HERE/"live-capture/rec-final-bounded-20261229-005700"
OUT=HERE/"live-analysis-20261229-005700";OUT.mkdir(exist_ok=True)
schema=json.loads((SRC/"schema.json").read_text());names=schema["fields"]
a=np.concatenate([np.fromfile(p,dtype="<f4").reshape(-1,len(names)) for p in sorted(SRC.glob("part_*.f32"))])
d={k:a[:,i].astype(float) for i,k in enumerate(names) if k not in ("p1_active","p3_active")}
modes={0:"Comfort",1:"Sport",2:"Drift",3:"Normal"};colors={0:"#3677c1",1:"#b9415b",2:"#d18516",3:"#18794e"}
marks=[]
for line in (SRC/"events.jsonl").read_text().splitlines():
 try:e=json.loads(line)
 except ValueError:continue
 if e["event"]=="player_marker":marks.append((e["tick"],e["mode"],e["seconds"]))
t=d["tick"];sec=d["seconds"];x=d["x"];y=-d["z"];speed=d["plane_speed"]*3.6
raw=d["target_after_devices"];steer=d["steer"];lim=d["steering_limit"];corr=d["correction"];initial=d["rack_target_initial"];rack=d["steering"]
bya=steer*lim;rad=np.degrees;mode=d["drive_mode"]
def idx(tick):return int(np.argmin(abs(t-tick)))
def span(lo,hi):return (t>=lo)&(t<=hi)
def p(x):
 x=np.asarray(x);x=x[np.isfinite(x)]
 return [float(v) for v in np.percentile(x,[10,50,90])] if len(x) else []
def line_route(ax,q):
 j=np.where(q)[0]
 if len(j)<2:return
 xy=np.column_stack([x[j],y[j]]);seg=np.stack([xy[:-1],xy[1:]],axis=1)
 ok=(np.diff(j)==1)&(d["reset"][j[1:]]==0)&(np.hypot(np.diff(x[j]),np.diff(y[j]))<10)
 ax.add_collection(LineCollection(seg[ok],colors=[colors[int(m)] for m in mode[j[:-1]][ok]],linewidths=2,alpha=.87))
 ax.autoscale();ax.set_aspect("equal",adjustable="datalim");ax.grid(alpha=.22);ax.set_xlabel("X, м");ax.set_ylabel("−Z, м (север условно)")
def arrow(ax,i,scale=3,label=False):
 if d["plane_speed"][i]<.7:return
 p0=(x[i],y[i]);nose=(d["forward_x"][i],-d["forward_z"][i]);v=(d["world_vx"][i],-d["world_vz"][i]);mag=np.hypot(*v)
 if mag<.01:return
 ax.arrow(*p0,nose[0]*scale,nose[1]*scale,width=scale*.025,head_width=scale*.22,color="#e05221",length_includes_head=True,zorder=6)
 ax.arrow(*p0,v[0]/mag*scale,v[1]/mag*scale,width=scale*.025,head_width=scale*.22,color="#153f91",length_includes_head=True,zorder=6,alpha=.9)
 if label:ax.annotate(f"{sec[i]:.1f} с",(x[i],y[i]),xytext=(4,4),textcoords="offset points",fontsize=9,zorder=8,bbox=dict(facecolor="white",edgecolor="none",alpha=.7,pad=1))
def mark(ax,tick,label=None,offset=(5,7)):
 i=idx(tick);ax.scatter(x[i],y[i],c="#1b1b1b",s=58,marker="x",linewidth=2,zorder=10)
 ax.annotate(label or f"F8 {sec[i]:.1f} с",(x[i],y[i]),xytext=offset,textcoords="offset points",fontsize=9,zorder=11,bbox=dict(facecolor="white",edgecolor="#777",alpha=.87,pad=2))
def legends(ax,include_mode=False):
 l=[Line2D([0],[0],color="#e05221",lw=2,label="Куда смотрит кузов"),Line2D([0],[0],color="#153f91",lw=2,label="Куда движется")]
 if include_mode:l=[Line2D([0],[0],color=colors[m],lw=3,label=n) for m,n in modes.items()]+l
 ax.legend(handles=l,loc="best",fontsize=8,ncol=2 if include_mode else 1)
fig,ax=plt.subplots(figsize=(13,7.6));line_route(ax,np.ones(len(t),bool))
for tick in range(500,int(t[-1]),1100):arrow(ax,idx(tick),13)
for j,(tick,mo,ss) in enumerate(marks):mark(ax,tick,f"F8 {j+1}: {ss:.1f} с · {modes[mo]}",(6,7 if j%2==0 else -16))
ax.set_title("Фактический маршрут Sport на полигоне UNBOUND • 00:00–04:17");legends(ax,True)
fig.tight_layout();fig.savefig(OUT/"01_route_overview.png",dpi=135);plt.close(fig)

fig,axes=plt.subplots(2,2,figsize=(14,9.5),gridspec_kw={"width_ratios":[1.05,1.3]})
for row,(lo,hi,focus,title) in enumerate([(11640,11940,[11665,11712,11765,11810,11880],"Normal • полный газ, руль вправо/влево"),(12600,12880,[12615,12650,12720,12785,12830],"Normal • руль против траектории, газ отпущен")]):
 ax,panel=axes[row];q=span(lo,hi);line_route(ax,q)
 for j in focus:arrow(ax,idx(j),4.5,True)
 ax.set_title(title+"\nТраектория, стрелки корпуса и движения");legends(ax)
 time=sec[q];panel.plot(time,rad(bya[q]),color="#374151",lw=1.6,label="Запрошенный угол руля")
 panel.plot(time,rad(corr[q]),color="#e05221",lw=1.4,label="Auto контрруление")
 panel.plot(time,rad(rack[q]),color="#18794e",lw=2,label="Фактический угол колёс")
 panel.plot(time,rad(initial[q]),color="#8c63ad",lw=1,ls="--",label="Целевой после ассиста")
 panel.axhline(0,color="#777",lw=.8);panel.fill_between(time,-40,40,where=(bya[q]*initial[q]<0),color="#f5a3a3",alpha=.24,label="Целевой угол против команды")
 panel.set_ylim(-39,39);panel.grid(alpha=.25);panel.set_ylabel("Руль, градусы");panel.set_xlabel("Время с начала заезда, с")
 speedax=panel.twinx();speedax.plot(time,speed[q],color="#2164ac",ls=":",lw=1.0);speedax.set_ylabel("Скорость, км/ч",color="#2164ac")
 panel.legend(loc="upper left",fontsize=8)
fig.suptitle("Normal: команда водителя и автоматический помощник конфликтуют",fontsize=16,y=.995)
fig.tight_layout();fig.savefig(OUT/"02_normal_authority.png",dpi=135);plt.close(fig)

fig,axes=plt.subplots(1,2,figsize=(13,6.6))
for j,(lo,hi,focus,mt,title) in enumerate([(8867,9300,[8987,9040,9130,9190,9250],8867,"После F8 №1: старт и удержанный занос"),(9930,10410,[9971,10046,10110,10170,10230],10410,"Перед F8 №2: перерастание заноса в разворот")]):
 ax=axes[j];line_route(ax,span(lo,hi))
 for k in focus:arrow(ax,idx(k),4.5,True)
 mark(ax,mt,f"F8 {sec[idx(mt)]:.1f} с");ax.set_title(title);legends(ax)
fig.suptitle("Drift: движение и направление корпуса — это не одно и то же",fontsize=15,y=.99)
fig.tight_layout();fig.savefig(OUT/"03_drift_path.png",dpi=135);plt.close(fig)

norm=mode==3;mask=norm&(d["speed_forward"]>10)&(abs(raw)>.8)&(abs(steer)>.8)
steady=np.zeros(len(t),bool);run=0
for i in range(len(t)):
 run=run+1 if mask[i] and (i==0 or (np.sign(steer[i])==np.sign(steer[i-1]) and mask[i-1])) else (1 if mask[i] else 0)
 steady[i]=run>=18
q=span(668,1128)
turn_m={"rows":int(mask.sum()),"steady_rows":int(steady.sum()),"opposing_target_steady":int(np.sum(steady&(initial*steer<0))),"opposing_actual_steady":int(np.sum(steady&(rack*steer<0))),"opposing_correction_gt25pct_steady":int(np.sum(steady&(corr*np.sign(steer)<-.25*abs(bya))))}
r={"record_rows":len(t),"modes":{modes[int(k)]:int(np.sum(mode==k)) for k in np.unique(mode)},"map":{"id":int(d["map_id"][0]),"course":bool(d["course_present"][0]),"range_x_m":[float(x.min()),float(x.max())],"range_z_m":[float((-y).min()),float((-y).max())]},"marks":[{"tick":k,"seconds":s,"mode":modes[int(m)],"x":float(x[idx(k)]),"z":float(-y[idx(k)]),"speed_kmh":float(speed[idx(k)])} for k,m,s in marks],"normal_driver_authority":turn_m,"normal_long_turn":{"ticks":[668,1128],"duration_s":461/60,"speed_start_kmh":float(speed[idx(668)]),"speed_end_kmh":float(speed[idx(1128)]),"raw_torque_percentiles":p(d["raw_torque"][q]),"after_launch_torque_percentiles":p(d["after_launch"][q]),"after_tcs_torque_percentiles":p(d["after_tcs"][q]),"tcs_fraction":float(np.mean(d["tcs"][q]))}}
(OUT/"metrics.json").write_text(json.dumps(r,indent=2),encoding="utf-8")
print(OUT,flush=True)
print(json.dumps(r,ensure_ascii=False),flush=True)
