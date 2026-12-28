"""Physics-curve experiment only. --chrono: compare to the unmodified upstream scalar kernel."""
import argparse,csv,hashlib,io,json,math,shutil,subprocess,tempfile,urllib.request
from pathlib import Path
from package_p1 import HERE,PIN,REPO,patch
KIND=("Sport","Hatch","Offroad"); MASS=(1450,1170,2250); GRIP=(1.16,1.02,0.94); FRONT=(.51,.61,.54)
INERTIA=(1.55,1.18,3.05); R=(.4317,.365,.4536); STOCK=((1.38,.82,.42),(1.46,.85,.35),(1.41,.86,.40))
SURF={"dry":1.0,"wet":.72,"gravel":.58,"grass":.48,"ice":.15}
PEAK=((.152,.195),(.166,.209),(.185,.230)); SLIDE=((.48,.54),(.50,.57),(.57,.64))
RES=((.82,.78),(.85,.82),(.86,.85)); LAT=(.98,.99,.97)
TAG="2617649bf687456328a122b63dc0bb64df91394a"
SOURCE=f"https://raw.githubusercontent.com/projectchrono/chrono/{TAG}/src/chrono_vehicle/wheeled_vehicle/tire/ChTMeasyTire.cpp"
SHA="0ccc035752649cb1de3501d42e2f9296b426247f6542ae3d77dc6b95f4e2666c"
def smooth(t):
    t=min(1.,max(0.,t));return t*t*(3.-2.*t)
def lerp(a,b,t):return a+(b-a)*t
def axes(k,bias,cs,wx):
    cap=lerp(LAT[k],1.,wx)
    p=lerp(PEAK[k][1]*cs,PEAK[k][0]*10.,wx)*(1.+.10*bias)
    p=min(2.8*cap,max(1.5*cap,p))
    ss=max(p+.001,lerp(SLIDE[k][1]*cs,SLIDE[k][0]*10.,wx)*(1.+.10*bias))
    fs=cap*lerp(RES[k][1],RES[k][0],wx)
    return p,cap,ss,fs
def stock(k,s):
    p,f,z=STOCK[k];a=2-p
    if s<=a:return s
    if s<p:return s-(s-a)**2/(2*(p-a))
    return f+(1-f)/(1+(s-p)**2*z)
def candidate(s,p,cap,ss,fs):
    if s<=p:
        t=s/p
        return s*((1-t)**2+cap/p*t*(3-2*t))
    return lerp(cap,fs,smooth((s-p)/(ss-p)))
def chrono_scalar(cases):
    # No downloaded application, build system or plugin is executed. Extract only
    # the pinned/ref-checked scalar force function; compile it as a tiny offline oracle.
    with urllib.request.urlopen(SOURCE,timeout=20) as f:b=f.read()
    assert hashlib.sha256(b).hexdigest()==SHA
    src=b.decode(); i=src.index("void ChTMeasyTire::tmxy_combined(");end=src.index("void ChTMeasyTire::AlignmentTorque",i) if "void ChTMeasyTire::AlignmentTorque" in src[i:] else src.index("double ChTMeasyTire::AlignmentTorque",i)
    body=src[i:end].replace("ChTMeasyTire::","",1)
    assert "#include" not in body and body.strip().endswith("}")
    with tempfile.TemporaryDirectory(prefix="unbound_p1_reference_") as t:
        p=Path(t); cpp=p/"test.cpp"; exe=p/"p1_ref.exe"
        cpp.write_text('#include <cmath>\n#include <algorithm>\n#include <iostream>\n#include <iomanip>\n'+body+
                      'int main(){double x,pk,fm,end,fs,f,g; std::cout<<std::setprecision(17); while(std::cin>>x>>pk>>fm>>end>>fs){tmxy_combined(f,g,x,1.,pk,fm,end,fs);std::cout<<f<<"\\n";}}',encoding="utf-8")
        cxx=shutil.which("g++") or shutil.which("clang++")
        if not cxx:raise RuntimeError("No existing C++ compiler, not installing one")
        subprocess.run([cxx,"-O1",str(cpp),"-o",str(exe)],check=True)
        args="".join(" ".join(format(v,".17g") for v in case)+"\n" for case in cases)
        rr=subprocess.run([str(exe)],input=args,text=True,capture_output=True,check=True)
        out=list(map(float,rr.stdout.split()))
    assert len(out)==len(cases)
    return dict(zip(cases,out))
def write_csv(name,fields,rows):
    with (HERE/name).open("w",encoding="utf-8",newline="") as f:
        w=csv.writer(f);w.writerow(fields); w.writerows(rows)
def graph(rows):
    # Nominal front tire, straight trace only. N/limit N vs dimensionless slip.
    strings=['<svg xmlns="http://www.w3.org/2000/svg" width="900" height="340" viewBox="0 0 900 340"><rect width="900" height="340" fill="#162033"/>',
        '<g font-family="sans-serif" fill="#f3f5ff"><text x="20" y="26" font-size="18">Longitudinal force / contact capacity | nominal load, dry, 15 m/s</text>',
        '<text x="20" y="52" font-size="12">blue: stock    orange: P1    green dashed: Chrono scalar on the same adapted parameters (not a complete tire)</text>']
    for k in range(3):
        x0=38+k*294;y0=275;w=254;h=170
        strings += [f'<text x="{x0}" y="83">{KIND[k]}</text>',f'<path d="M{x0},{y0-h}V{y0}h{w}" stroke="#c3d1db" fill="none"/>',
                    f'<text x="{x0-20}" y="{y0-h+4}" font-size="11">1.0</text><text x="{x0}" y="{y0+16}" font-size="11">0</text><text x="{x0+w-35}" y="{y0+16}" font-size="11">κ = 0.9</text>']
        rr=[r for r in rows if r[0]==KIND[k]]
        for j,c in [(2,"#60adff"),(3,"#ffad52"),(4,"#73e5aa")]:
            if any(r[j] is None for r in rr):continue
            pts=" ".join(f"{x0+r[1]*w/.9:.2f},{y0-r[j]*h:.2f}" for r in rr)
            dash=' stroke-dasharray="4 3"' if j==4 else ''
            strings.append(f'<polyline points="{pts}" stroke="{c}" stroke-width="2.2" fill="none"{dash}/>')
    strings.append('<text x="20" y="326" font-size="12">Computed static envelopes, not car telemetry, tire-rig data, Android timings, or FPS.</text></g></svg>')
    (HERE/"curves.svg").write_text("\n".join(strings),encoding="utf-8")
def main(do_chrono):
    patch();rows=[];cases=set();traces=[];observed=0;worst=0.; by={k:{"max_delta_fraction":0.0,"n":0} for k in KIND}
    # A prescribed steady, rolling slip snapshot. No reverse traction sign hack:
    # v regularization and axle reference use UNBOUND's own conventions.
    for k in range(3):
      for ax,cs in (("front",8.),("rear",9.6)):
       ref=MASS[k]*9.81*(FRONT[k] if ax=="front" else 1.-FRONT[k])*.5; ref4=MASS[k]*9.81*.25
       for lf in (.5,1.,2.):
        load=lf*ref; bias=(load-ref)/(load+ref)
        for surface,mu in SURF.items():
         limit=GRIP[k]*mu*load*(1.-2*.11*(load-ref4)/(load+ref4))
         for speed in (-15.,3.8,15.):
          stiffness=min(10.,max(abs(speed),2.5)*720.*INERTIA[k]/(limit*R[k]**2))
          mix=smooth((abs(speed)-2.5)/2.5)
          for cam in (-3.,0.,3.):
           for angle in (-18.,-7.,0.,7.,18.):
            dy=(.1*math.sin(math.radians(cam))-math.radians(angle))*cs*(1.-.18*bias)
            for ratio in (-.55,-.16,-.05,0.,.05,.16,.55):
             dx=ratio*stiffness;s=math.hypot(dx,dy);wx=(dx/s)**2 if s>0 else .5
             p,fm,ss,fs=axes(k,bias,cs,wx);case=(s,p,fm,ss,fs);cases.add(case)
             st=stock(k,s);ex=lerp(st,candidate(*case),mix);d=abs(st-ex);worst=max(worst,d)
             assert 0<=ex<=1.+1e-10 and math.isfinite(ex)
             observed+=1;res=by[KIND[k]];res["n"]+=1;res["max_delta_fraction"]=max(res["max_delta_fraction"],d)
             # Representative mixed-slip rows across every vehicle, load, surface, camber.
             if ax=="front" and speed==15 and ((angle==7 and ratio in (.05,.16)) or (angle==0 and ratio==-.55)):
                rows.append([KIND[k],ax,lf,surface,cam,angle,ratio,round(load,4),round(limit,4),round(dx/s*st*limit,3),round(dy/s*st*limit,3),round(dx/s*ex*limit,3),round(dy/s*ex*limit,3),case,dx/s,dy/s])
    for k in range(3):
        for i in range(91):
            ratio=i/100.;s=10*ratio;case=(s,*axes(k,0.,8.,1.));cases.add(case)
            traces.append([KIND[k],ratio,stock(k,s),candidate(*case),case])
    oracle=chrono_scalar(sorted(cases)) if do_chrono else {}
    for r in rows:
        case,ux,uy=r[-3:];del r[-3:];mag=oracle.get(case)
        r += [round(mag*r[8]*ux,3) if mag is not None else "",round(mag*r[8]*uy,3) if mag is not None else ""]
    for r in traces:r[-1]=oracle.get(r[-1])
    write_csv("selected-grid.csv","class axle load_ratio surface camber_deg slip_angle_deg kappa load_n limit_n stock_fx_n stock_fy_n p1_fx_n p1_fy_n chrono_scalar_fx_n chrono_scalar_fy_n".split(),rows)
    write_csv("pure-longitudinal.csv",["class","kappa","stock_fraction","p1_fraction","chrono_scalar_fraction"],traces)
    graph(traces)
    shape_checks=0
    for k in range(3):
      for wx in (0.,.25,.5,.75,1.):
       for cs in (8.,9.6):
        for bias in (-.5,0,.5):
         p,fm,ss,fs=axes(k,bias,cs,wx); args=p,fm,ss,fs;eps=1e-5
         assert abs(candidate(0,*args))<1e-9 and abs(candidate(eps,*args)/eps-1)<1e-4
         assert abs(candidate(p,*args)-fm)<1e-9 and abs(candidate(ss,*args)-fs)<1e-9
         assert abs((candidate(p+eps,*args)-candidate(p-eps,*args))/(2*eps))<1e-4
         a=[candidate(p*i/100,*args) for i in range(101)];b=[candidate(p+(ss-p)*i/100,*args) for i in range(101)]
         assert all(0<=y-x<=p/100+1e-9 for x,y in zip(a,a[1:]));assert all(x>=y-1e-9 for x,y in zip(b,b[1:]))
         shape_checks+=1
    summary={"kind":"prescribed_steady_math_grid_not_vehicle_measurements","pin":PIN,"elapsed_cpu_or_fps":None,"cases":observed,"shapes_tested":shape_checks,"selected_csv_rows":len(rows),"chrono_tag":"9.0.1","chrono_commit":TAG,"chrono_source_sha256":SHA,"chrono_unmodified_scalar_unique_inputs":len(oracle),"maximum_candidate_vs_chrono_scalar_difference_in_friction_units":max((abs(candidate(*c)-v) for c,v in oracle.items()),default=None),"max_candidate_vs_stock_delta_fraction":worst,"by_class":by}
    (HERE/"static-results.json").write_text(json.dumps(summary,indent=2)+"\n",encoding="utf-8");print(json.dumps(summary))
if __name__=="__main__":
    a=argparse.ArgumentParser();a.add_argument("--chrono",action="store_true");main(a.parse_args().chrono)
