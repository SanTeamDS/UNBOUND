"""Pure clutch-map shape and REC feed-forward replay; no runtime/engine access."""
from pathlib import Path
import math,json,struct,statistics,collections
HERE=Path(__file__).resolve().parent
REC=HERE.parents[1]/"P3/live-capture/rec-final-bounded-20261229-005700"
W=("FL","FR","RL","RR")
def lerp(a,b,p):return a+(b-a)*p
def smooth(x):x=max(0.,min(1.,x));return x*x*(3-2*x)
def axle_torque(raw,demand,ratio,final,eff,speed):
    if raw<=0 or speed>=10:return raw
    cap=200*max(0.,min(1.,demand))*abs(ratio*final)*eff
    return lerp(min(raw,cap),raw,smooth((speed-4)/6))
def med(values):return statistics.median(values) if values else None
def read():
    fields=json.loads((REC/"schema.json").read_text(encoding="utf-8"))["fields"]
    assert len(fields)==310
    hidden={"p1_active","p3_active","ab_label"};s=struct.Struct("<"+"f"*len(fields))
    return [{k:v for k,v in zip(fields,vals) if k not in hidden} for file in sorted(REC.glob("part_*.f32")) for vals in s.iter_unpack(file.read_bytes())]
def qualifying(r):
    return (r["drive_mode"]==2 and r["speed_forward"]>0 and r["throttle"]>.9 and abs(r["steer"])>.65 and r["handbrake"]<.1 and r["brake"]<.1 and all(r[w+"_ground"]>.5 for w in W))
def math_test():
    # Derive original Sport gear multiplier (after real geometry scale).
    ratio,final,eff=3.8,3.65*.4317/.34,.90
    tested=0
    for crank_torque in (40,100,150,200,300,460,560):
        prev=[0]*101
        for i in range(101):
            pedal=i/100
            raw=crank_torque*ratio*final*eff*pedal
            vals=[axle_torque(raw,pedal,ratio,final,eff,j/10) for j in range(101)]
            assert all(math.isfinite(x) and 0<=x<=raw+1e-8 for x in vals)
            assert all(b>=a-1e-9 for a,b in zip(vals,vals[1:]))
            assert all(b>=a-1e-9 for a,b in zip(prev,vals))
            assert vals[-1]==raw and (not pedal or vals[0]>0.)
            assert axle_torque(-100,pedal,ratio,final,eff,0)==-100
            for speed in (4.,10.):
                delta=1e-5;left=axle_torque(raw,pedal,ratio,final,eff,speed-delta)
                right=axle_torque(raw,pedal,ratio,final,eff,speed+delta)
                assert abs(right-left)<1e-5
            tested+=len(vals);prev=vals
    return tested

def report():
    rows=read(); report={"records":len(rows),"math_grid_cases":math_test(),"kind":"same recorded input/state only; not a new chassis trajectory","groups":{},"selected_ticks":[]}
    for lo,hi in ((1.5,3),(3,6),(6,10),(10,15),(15,25)):
        q=[r for r in rows if qualifying(r) and lo<=r["plane_speed"]<hi]
        if not q:continue
        rear=[(r,w) for r in q for w in W[2:]];front=[(r,w) for r in q for w in W[:2]]
        def use(rr,w,key):return abs(rr[w+key])/max(1.,rr[w+"_limit"])
        z={"ticks":len(q),"rear_contact_total_N":med([r["RL_load"]+r["RR_load"] for r in q]),"rear_slip_ratio":med([abs(r[w+"_slip"]) for r,w in rear]),"rear_longitudinal_slip_mps":med([abs(r[w+"_omega"]*r[w+"_radius"]-r[w+"_longitudinal"]) for r,w in rear]),"rear_lateral_slip_mps":med([abs(r[w+"_lateral"]) for r,w in rear]),"rear_longitudinal_force_fraction":med([use(r,w,"_Fx") for r,w in rear]),"rear_lateral_force_fraction":med([use(r,w,"_Fy") for r,w in rear]),"front_lateral_force_fraction":med([use(r,w,"_Fy") for r,w in front]),"rpm":med([r["rpm"] for r in q]),"raw_torque_nm":med([r["raw_torque"] for r in q]),"after_rev_nm":med([r["after_rev"] for r in q]),"actual_rack_deg":med([abs(math.degrees(r["steering"])) for r in q]),"target_rack_deg":med([abs(math.degrees(r["rack_target_final"])) for r in q]),"rack_sign_opposite_driver":sum(r["steer"]*r["steering"]<-.01 for r in q),"target_beta_12_32_ticks":sum(12<=abs(math.degrees(r["beta"]))<=32 for r in q),"source_mask_counts":dict(collections.Counter(int(r["source_mask"]) for r in q))}
        report["groups"][f"{lo}-{hi}m/s"]=z
    factor=3.8*3.65*.4317/.34*.90
    for r in rows:
        if int(r["tick"]) not in (8973,8976,8979,8982,8985,8988,8991,8994,8997,9000,9003,9030,9060,9090,10170,10200,10230,10260,10320,10410):continue
        gear=r["gear_ratio"];g=r["drive_mode"]==2 and r["gear"]==1 and not r["manual"] and not r["aid_start_enabled"] and not r["aid_tcs_enabled"]
        after=axle_torque(r["after_antistall"],r["engine_demand"],gear,3.65*.4317/.34,.9,r["plane_speed"]) if g else r["after_antistall"]
        z={"tick":int(r["tick"]),"plane_speed":r["plane_speed"],"body_forward":r["speed_forward"],"beta_deg":math.degrees(r["beta"]),"steer":r["steer"],"gas":r["throttle"],"raw_trigger":r["pad_raw_rt"],"stick":r["pad_raw_axis"],"engine_demand":r["engine_demand"],"rpm":r["rpm"],"shaft_equivalent_rpm":r["axle_output_rpm"]*gear,"handbrake":r["handbrake"],"raw_torque_nm":r["after_antistall"],"after_rev_nm":r["after_rev"],"proposed_clutch_same_state_nm":after,"rear_slip": [r[w+"_slip"] for w in W[2:]],"rear_load_N":[r[w+"_load"] for w in W[2:]],"rear_force_N":[[r[w+"_Fx"],r[w+"_Fy"]] for w in W[2:]]}
        report["selected_ticks"].append(z)
    (HERE/"launch-math-and-rec.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({"records":report["records"],"math_grid_cases":report["math_grid_cases"],"groups":list(report["groups"]),"selected_ticks":len(report["selected_ticks"])}))
if __name__=="__main__":report()