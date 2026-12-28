"""Independent double-precision oracle for P2; NOT a game/engine/device run.
Run: python -I -B reference.py. Prints rerunnable synthetic metrics.
"""
import json
from itertools import product
from math import tau, isfinite
from random import Random

def clamp(x, low, high): return max(low, min(x, high))

def step(w, ws, dt, g, f, ie, iw, cap, eta, ext=0., fraction=1.):
    # State equations written separately from the GDScript under test.
    we = max(0., w + dt*ext/ie)
    weights = (f/2, f/2, (1-f)/2, (1-f)/2)
    d = we - g*sum(a*b for a,b in zip(weights,ws))
    k = eta if d >= 0 else 1/eta
    ce = (1/ie + (k*g*g/iw)*sum(x*x for x in weights))
    j = clamp(d/ce, -cap*dt, min(cap*dt, we*ie)) * fraction if g and dt else 0.
    return (we-j/ie, tuple(s+(g*k*j/iw)*a for s,a in zip(ws,weights)), j, g*k*j, d)

def kinetic(o, wheels, ie, iw): return 0.5*(ie*o*o + iw*sum(w*w for w in wheels))

def smooth(a,b,x):
    t = clamp((x-a)/(b-a),0.,1.); return t*t*(3.-2.*t)

def throttle_torque(rpm,gas,load,coast,redline):
    idle=(1.-smooth(770,920,rpm))*min(0.36*load,140.)
    limit=1.-smooth(redline-120,redline,rpm)
    return max(load*gas,idle)*limit-coast*clamp(rpm/redline,0.,2.)*(1.-gas)

def diff(mode, a, direction, dt, vl, vr, iw, pre, power, coast):
    target=(vr-vl)*iw/(2*dt)
    cap=pre+abs(a)*(power if a*direction>0 else coast)
    return (0.,clamp(target,-cap,cap),target)[mode]

def main():
    rg=Random(6202)
    cases=0; max_gain=max_reaction=max_slip_gain=0.
    for _ in range(12000):
        ie=rg.uniform(.12,.8); iw=rg.uniform(.6,4)
        g=rg.choice([-15,-8,-2,0,2,7,17]); f=rg.choice([0,.45,1])
        eta=rg.uniform(.78,1); cap=rg.uniform(0,860); dt=rg.choice([1/30,1/60,1/120])
        w=rg.uniform(0,780); ws=tuple(rg.uniform(-230,230) for _ in range(4))
        frac=rg.choice([0,.18,.73,1])
        wn,vel,j,jo,slip=step(w,ws,dt,g,f,ie,iw,cap,eta,fraction=frac)
        weights=(f/2,f/2,(1-f)/2,(1-f)/2)
        new_slip=wn-g*sum(a*b for a,b in zip(weights,vel))
        energy=kinetic(wn,vel,ie,iw)-kinetic(w,ws,ie,iw)
        err=abs(ie*(wn-w)+j)
        max_gain=max(max_gain,energy); max_reaction=max(max_reaction,err)
        max_slip_gain=max(max_slip_gain,abs(new_slip)-abs(slip))
        assert energy<=1e-7 and err<=1e-10
        assert abs(j)<=cap*dt+1e-10 and wn>=-1e-10
        assert new_slip*slip>=-1e-7 and abs(new_slip)<=abs(slip)+1e-9
        assert abs(iw*sum(y-x for x,y in zip(ws,vel))-jo)<1e-9
        cases+=1
    diffs=0
    for m,wr,g,a in product(range(3),[-180,-2,0,2,180],[-1,1],[-600,0,600]):
        t=diff(m,a,g,1/60,0,wr,1.55,50,.26,.08)
        assert abs(t)<=abs(wr)*1.55*30+1e-12
        if m==0: assert t==0
        if m==1: assert abs(t)<=50+abs(a)*(.26 if a*g>0 else .08)
        if m==2: assert abs(wr-2*t/1.55/60)<1e-10
        diffs+=1
    air={}
    for name,f,ie,iw,ratio,eta in [('Sport RWD',0,.32,1.55,3.8*3.65,.9),('Hatch FWD',1,.21,1.18,3.54*4.12,.9),('Offroad AWD',.45,.52,3.05,4.05*3.82,.9)]:
        w=3000*tau/60; ws=(0,0,0,0)
        for _ in range(24): w,ws,*_=step(w,ws,1/60,ratio,f,ie,iw,200,eta)
        assert all(isfinite(x) for x in [w,*ws]); assert 0<w<3000*tau/60
        air[name]={'rpm':round(w*60/tau,3),'wheel_rad_s':[round(v,5) for v in ws]}
    print(json.dumps({'type':'independent synthetic scalar oracle; no Godot/Jolt, no tire or ground load, stock nominal G before radius adjustment','seed':6202,'random_cases':cases,'axle_cases':diffs,'max_passive_kinetic_gain_J':max_gain,'max_engine_impulse_residual_Nms':max_reaction,'max_abs_slip_gain_rad_s':max_slip_gain,'airborne_0.4s_no_engine_input_from_3000rpm':air},indent=2,ensure_ascii=True))

if __name__=='__main__': main()
