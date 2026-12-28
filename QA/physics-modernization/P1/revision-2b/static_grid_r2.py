"""Prescribed stationary slip grid, not a road prediction or tire-rig data."""
import csv,json,math,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
import compare as a
MIX=(-.012,-.008,-.006);FALL=(-.12,-.10,-.08);WET=(.035,.025,.018);LOAD=(.012,.010,.008)
def r2(k,s,wx,bias,wet):
    p,f,z=a.STOCK[k]
    if s<=p:return a.stock(k,s)
    q=4*wx*(1-wx)
    g=max(.70,min(.95,f-MIX[k]*q*(1-.65*wet)-WET[k]*wet*(.6+.4*(1-wx))-LOAD[k]*bias))
    h=z*(1+FALL[k]*q*(1-.65*wet)+.20*wet+.10*bias)
    return g+(1-g)/(1+(s-p)**2*h)
def main():
    data=[];n=0;shapes=0;meta={k:{"n":0,"max_change_fraction":0.,"max_change_n":0.,"dry_nominal_pure_exact":True,"peak_magnitude":0.} for k in a.KIND}
    for k in range(3):
      p=a.STOCK[k][0]
      for wx in (0.,.1,.25,.5,.75,.9,1.):
       for bias in (-.6,-.3333,0.,.3333,.6):
        for wet in (0.,.5,1.):
         def f(s):return r2(k,s,wx,bias,wet)
         pre=[f(p*i/100) for i in range(101)];post=[f(p+i*.05) for i in range(301)]
         assert all(x<=y+1e-12 for x,y in zip(pre,pre[1:])) and all(x>=y-1e-12 for x,y in zip(post,post[1:]))
         assert abs(f(p)-1)<1e-12 and max(pre+post)<=1.+1e-12
         assert abs(f(p+1e-5)-f(p-1e-5))<1e-8
         assert all(0<=v<=1 for v in pre+post)
         if wet==bias==0 and wx in (0,1):assert all(abs(f(s)-a.stock(k,s))<=1e-12 for s in (0,.5,1.,2.,3.,5.,8.))
         shapes+=1
      for ax,cs in (("front",8.),("rear",9.6)):
       ref=a.MASS[k]*9.81*(a.FRONT[k] if ax=="front" else 1-a.FRONT[k])*.5; ref4=a.MASS[k]*9.81*.25
       for lf in (.5,1.,2.):
        load=lf*ref;bias=(load-ref)/(load+ref)
        for surf,mu in dict(a.SURF,half_wet=.86).items():
         wet=(1-mu)/.28 if surf in ("wet","half_wet") else 0.
         limit=a.GRIP[k]*mu*load*(1.-2*.11*(load-ref4)/(load+ref4))
         for speed in (-15.,3.8,15.):
          stiffness=min(10.,max(abs(speed),2.5)*720*a.INERTIA[k]/(limit*a.R[k]**2))
          mix=a.smooth((abs(speed)-2.5)/2.5)
          for cam in (-3.,0.,3.):
           for angle in (-35.,-18.,-7.,0.,7.,18.,35.):
            dy=(.1*math.sin(math.radians(cam))-math.radians(angle))*cs*(1.-.18*bias)
            for slip in (-.9,-.55,-.16,-.05,0.,.05,.16,.55,.9):
             dx=slip*stiffness;s=math.hypot(dx,dy);wx=(dx/s)**2 if s else .5
             old=a.stock(k,s);r1=a.lerp(old,a.candidate(s,*a.axes(k,bias,cs,wx)),mix);new=a.lerp(old,r2(k,s,wx,bias,wet),mix)
             assert math.isfinite(new) and 0<=new<=1+1e-9
             if s<=p:assert old==new
             d=abs(old-new);m=meta[a.KIND[k]];m["n"]+=1;m["max_change_fraction"]=max(m["max_change_fraction"],d);m["max_change_n"]=max(m["max_change_n"],d*limit);m["peak_magnitude"]=max(m["peak_magnitude"],new);n+=1
             if ax=="rear" and speed==15 and cam==0 and surf in ("dry","wet") and angle>=0 and slip>=0:
                ux,uy=(dx/s,dy/s) if s else (0,0)
                data.append((a.KIND[k],lf,surf,angle,slip,limit,old*limit*ux,old*limit*uy,r1*limit*ux,r1*limit*uy,new*limit*ux,new*limit*uy,old,new))
    with (HERE/"surface.csv").open("w",encoding="utf-8",newline="") as f:
        w=csv.writer(f);w.writerow("class load_ratio surface slip_angle_deg kappa limit_n fx_stock_n fy_stock_n fx_r1_n fy_r1_n fx_r2_n fy_r2_n norm_stock norm_r2".split());w.writerows(data)
    out={"type":"stationary prescribed force curves not driving data","cases":n,"shapes":shapes,"csv_rows":len(data),"by_class":meta,"note":"Inherited stock load capacity, relaxation and low-speed adhesion; modified only beyond peak."}
    (HERE/"static-r2.json").write_text(json.dumps(out,indent=2)+"\n",encoding="utf-8");print(json.dumps(out))
if __name__=="__main__":main()