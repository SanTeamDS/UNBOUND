"""Read the closed REC snapshot once. No game, active recording or blind fields.
This replay changes a formula at *fixed recorded states*, not a predicted trajectory.
Usage: python -I -B replay.py [--write]"""
from pathlib import Path
import math,struct,json,csv,statistics as st,collections,argparse,random
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[3]
SNAP=ROOT/'QA/physics-modernization/P3/live-capture/rec-final-bounded-20261229-005700'
W=('FL','FR','RL','RR'); D=('RL','RR')
def ss(a,b,v):
    x=max(0.,min(1.,(v-a)/(b-a)));return x*x*(3-2*x)
def clamp(x,a,b):return max(a,min(b,x))
def gain(s,driver,steer_rack,beta,err,rear):
    b=.16+(.08-.16)*ss(4,9,s)
    return ss(.4,.9,driver)*ss(.04,.2,steer_rack)*ss(.5,2,s)*(1-ss(11,14,s))*(1-ss(b,b+.09,abs(beta)))*(1-ss(.12,.42,abs(err)))*(1-ss(.16,.29,abs(rear)))
def advance(old,target,dt):return min(clamp(target,0,1),clamp(old,0,1)+max(dt,0)*3)
def reserve_after(stock,demand,g):
    keep=1-.10*clamp(g,0,1)*ss(.8,1.2,abs(demand))
    return stock*keep*keep
def med(rs,key,fn=st.median):
    xs=[r[key] if isinstance(key,str) else key(r) for r in rs]
    xs=[x for x in xs if math.isfinite(x)]
    return round(fn(xs),5) if xs else None
def rows():
    meta=json.loads((SNAP/'schema.json').read_text(encoding='utf-8'));fields=meta['fields'];unpack=struct.Struct('<'+'f'*len(fields));assert unpack.size==meta['row_bytes']==1240
    base='tick seconds dt model drive_mode weather speed_forward side_speed plane_speed yaw beta az mass steer throttle brake handbrake drive service engine_demand rpm gear shift_time front_drive steering steering_limit correction stability esc_cut tcs engine_running aid_tcs_choice aid_tcs_enabled aid_tcs_strength aid_esc_choice aid_esc_enabled aid_esc_strength aid_start_enabled support_sum esc_yaw_error raw_torque after_rev launch_limit after_launch after_esc tcs_cap after_tcs engine_drag final_torque reset'.split()
    pick=base+[w+'_'+a for w in W for a in 'ground surface load limit side_response slip_angle slip longitudinal omega radius Fx Fy tcs_brake_Nm esc_brake_Nm base_brake_Nm'.split()]
    ids=[fields.index(f) for f in pick];out=[]
    for p in sorted(SNAP.glob('part_*.f32')):
        with p.open('rb') as f:
            n=p.stat().st_size//unpack.size;b=f.read(n*unpack.size)
        assert len(b)==n*unpack.size
        for line in unpack.iter_unpack(b):out.append({k:line[i] for k,i in zip(pick,ids)})
    assert len(out)==15417 and all(b['tick']==a['tick']+1 for a,b in zip(out,out[1:]));return out
def normal(r):
    return r['model']==0 and r['drive_mode']==3 and r['weather']==0 and r['front_drive']==0
def guard(r):
    if not normal(r) or not r['engine_running'] or r['gear']!=1 or r['shift_time']>0 or not r['aid_tcs_enabled'] or not r['aid_esc_enabled'] or not r['aid_start_enabled'] or r['aid_tcs_strength']<.99 or r['aid_esc_strength']<.99 or r['speed_forward']<=0 or r['drive']<.4 or r['service']>.05 or r['handbrake']>=.1:return 0.
    if any(not r[w+'_ground'] or r[w+'_surface']!=1 or r[w+'_load']<=0 or r[w+'_limit']<=0 for w in W):return 0.
    s=r['speed_forward'];lim=min(10,r['support_sum']/r['mass'])/max(1,s)
    err=r['yaw']+clamp(s*math.tan(r['steering'])/2.68012,-lim,lim)
    if math.isfinite(r['esc_yaw_error']) and s>4:err=r['esc_yaw_error']
    return gain(s,r['drive'],r['steer']*r['steering'],r['beta'],err,max(abs(r['RL_slip_angle']),abs(r['RR_slip_angle'])))*(1-ss(.10,.45,r['esc_cut']) if s>4 else 1.)
def wheel(r,prev,w,g):
    d=abs(r[w+'_side_response']);side=min(1.,d)
    stock=.72+.26*ss(.72,1.4,d)
    target=.66-.30*(1-r['aid_tcs_strength'])
    stock+=(min(stock,target)-stock)*ss(5,11,abs(r[w+'_longitudinal']))*(1-ss(1.05,1.55,d))
    selected=reserve_after(stock,d,g)
    orig_lat=math.sqrt(max(0,1-stock*side*side));new_lat=math.sqrt(max(0,1-selected*side*side))
    spin=(prev[w+'_omega']*r[w+'_radius']-r[w+'_longitudinal'])/max(9.,abs(r[w+'_longitudinal']))
    spinfac=1-.8*ss(.14,.29,spin)
    raw=r[w+'_limit']*r[w+'_radius']
    return orig_lat,new_lat,spin,spinfac,raw,raw*orig_lat*spinfac,raw*new_lat*spinfac
def combine(rs):
    return {f:med(rs,f) for f in 'raw_torque after_rev launch_limit after_launch esc_cut after_esc tcs_cap after_tcs final_torque rpm steering'.split()}
def schema_summary(rs):
    if not rs:return {}
    return {'ticks':[int(rs[0]['tick']),int(rs[-1]['tick'])],'n':len(rs),'gear_counts':dict(collections.Counter(int(r['gear']) for r in rs)),'seconds_tick60':[rs[0]['tick']/60,rs[-1]['tick']/60],'signed_speed_start_end_mps':[round(rs[0]['speed_forward'],4),round(rs[-1]['speed_forward'],4)],'median_stages_Nm_and_flags':combine(rs),'mean_esc_brake_Nm':med(rs,lambda r:sum(r[w+'_esc_brake_Nm'] for w in W),st.mean),'mean_tcs_brake_Nm':med(rs,lambda r:sum(r[w+'_tcs_brake_Nm'] for w in W),st.mean),'mean_base_brake_Nm':med(rs,lambda r:sum(r[w+'_base_brake_Nm'] for w in W),st.mean),'rear_force_N_median':med(rs,lambda r:r['RL_Fx']+r['RR_Fx']),'rear_long_slip_abs_median':med(rs,lambda r:(abs(r['RL_slip'])+abs(r['RR_slip']))*.5),'beta_abs_deg_median':med(rs,lambda r:abs(math.degrees(r['beta']))),'rack_abs_deg_median':med(rs,lambda r:abs(math.degrees(r['steering']))),'yaw_error_abs_median':med(rs,lambda r:abs(r['esc_yaw_error'])),'yaw_abs_deg_s_median':med(rs,lambda r:abs(math.degrees(r['yaw']))),'gain_median':med(rs,'qa_gain'),'gain_peak':med(rs,'qa_gain',max),'replayed_tcs_cap_median_Nm':med(rs,'qa_cap'),'replay_after_tcs_median_Nm':med(rs,'qa_after_tcs'),'cap_reconstruction_error_peak_Nm':med(rs,'rebuild_error',max),'wheel':{w:{name:med(rs,w+'_'+name) for name in ('lateral_factor_orig','spin_factor','pre_spin','side_response','slip_angle','load','limit','axle_capacity_base')} for w in D}}
def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--write',action='store_true');opt=parser.parse_args()
    rs=rows();prev=rs[0];g=0.
    for r in rs:
        if r['reset']>0:g=0
        g=advance(g,guard(r),r['dt'])
        r.update(qa_gain=g,qa_cap=math.nan,qa_after_tcs=math.nan,rebuild_error=math.nan)
        for w in D:
            for a in ('lateral_factor_orig','spin_factor','pre_spin','axle_capacity_base'):r[w+'_'+a]=math.nan
        if normal(r) and r['gear']>0 and math.isfinite(r['tcs_cap']):
            wc=[wheel(r,prev,w,g) for w in D]
            for w,(lat,new,spin,spinfac,raw,o,n) in zip(D,wc):
                r[w+'_lateral_factor_orig']=lat;r[w+'_spin_factor']=spinfac;r[w+'_pre_spin']=spin;r[w+'_axle_capacity_base']=raw
            # Only same dry surface is used in selected windows; preserve split coefficient generally.
            contrast=abs(r['RL_surface']-r['RR_surface'])
            if contrast==0:
                old=sum(w[5] for w in wc);new=sum(w[6] for w in wc)
                r['rebuild_error']=abs(old-r['tcs_cap']);r['qa_cap']=r['tcs_cap'] if g==0 else new
                if math.isfinite(r['after_esc']):r['qa_after_tcs']=min(r['after_esc'],r['qa_cap'])
        prev=r
    windows=[('launch-turn',598,725),('steady-turn-1',10712,10803),('steady-turn-2',10808,10910),('steady-turn-3',11306,11402),('higher-speed-esc-transition',11629,11712),('high-slip-esc-recovery',11720,11898),('post-slide-low-speed',11999,12027),('release-steer',12039,12058),('straight-launch-after-mark',12272,12314),('straight-matched-speed',12341,12365)]
    output={'snapshot':SNAP.name,'rows':len(rs),'status':'Open-loop replay only, not a new game trajectory','windows':{}}
    chosen=[]
    for label,a,b in windows:
        subset=[r for r in rs if a<=r['tick']<=b]
        output['windows'][label]=schema_summary(subset)
        assert output['windows'][label]['cap_reconstruction_error_peak_Nm']<.001,label
        chosen.extend(dict(window=label,**r) for r in subset)
    # Independent deterministic property check; real game acceptance still needed.
    prng=random.Random(6203)
    for i in range(12000):
        s=prng.uniform(0,40);d=prng.uniform(0,1);sr=prng.uniform(-.6,.6)
        b=prng.uniform(-.8,.8);err=prng.uniform(-1,1);a=prng.uniform(-.8,.8)
        x=gain(s,d,sr,b,err,a);assert 0<=x<=1
        assert gain(s,d,sr,b,err,a)==gain(s,d,sr,-b,-err,-a)
        if s<=.5 or s>=14 or abs(err)>=.42 or abs(a)>=.29 or sr<=.04:assert x==0
        assert advance(.4,0,1/60)==0 and advance(0,1,1/60)<=.05000000000001
        reserve=prng.uniform(.66,.98);side=prng.uniform(0,4)
        after=reserve_after(reserve,side,x)
        assert .81*reserve-1e-12<=after<=reserve+1e-12 and reserve_after(reserve,side,0)==reserve
        # The unchanged longitudinal spin factor applies multiplicatively to both; no extra force law.
        assert math.sqrt(1-after*min(1,side)**2)<=1
    output['scalar_property_samples']=12000
    txt=json.dumps(output,indent=2,ensure_ascii=False,allow_nan=False)
    if opt.write:
        (HERE/'causal-summary.json').write_text(txt+'\n',encoding='utf-8')
        pick='window tick speed_forward side_speed drive_mode gear steering throttle steer engine_demand rpm raw_torque after_rev after_launch esc_cut after_esc tcs_cap after_tcs final_torque RL_side_response RR_side_response RL_lateral_factor_orig RR_lateral_factor_orig RL_spin_factor RR_spin_factor RL_Fx RR_Fx RL_Fy RR_Fy RL_tcs_brake_Nm RR_tcs_brake_Nm qa_gain qa_cap qa_after_tcs'.split()
        with (HERE/'evidence-windows.csv').open('w',encoding='utf-8',newline='') as f:
            wr=csv.DictWriter(f,fieldnames=pick,extrasaction='ignore');wr.writeheader();wr.writerows(chosen)
    for name,w in output['windows'].items():
        print(name,'ticks',w['ticks'],'stock cap',w['median_stages_Nm_and_flags']['tcs_cap'],'replay cap',w['replayed_tcs_cap_median_Nm'],'gain',w['gain_median'],'max rebuild error',w['cap_reconstruction_error_peak_Nm'])
    print('12,000 scalar property samples passed')
if __name__=='__main__':main()
