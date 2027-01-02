from pathlib import Path
import math,json,statistics as st
O=Path(__file__).parent
def calc(rows):
    v=sorted(f[0]/1000 for f in rows)
    def pct(q):return round(v[max(0,math.ceil(q*len(v))-1)],3)
    return dict(n=len(v),median_ms=round(st.median(v),3),p95_ms=pct(.95),p99_ms=pct(.99),max_ms=round(v[-1],3),over16_7=sum(t>16.667 for t in v),over33_3=sum(t>33.333 for t in v),over50=sum(t>50 for t in v),median_draw_calls=st.median(f[5] for f in rows),median_primitives=st.median(f[6] for f in rows),duration_s=round(sum(v)/1000,3))
reports={}
for mode in ('base','urban','final'):
    d=json.loads((O/f'{mode}.json').read_text('utf8'))
    c=d['sector_changes']
    r={k:d[k] for k in ('passed','crossed','all_four_contact_pct','last_progress_m','target_m','max_lateral_m','viewport','device','physics_hz','visited_sectors')}
    r['all_frames']=calc(d['frames'])
    r['sectors']={str(s):calc([f for f in d['frames'] if f[2]==s]) for s in d['visited_sectors']}
    r['transition_window_pm_60ticks']=calc([f for f in d['frames'] if abs(f[1]-c[-1]['tick'])<=60])
    r['transitions']=c
    reports[mode]=r
delta={a+'_to_'+b:{k:round((reports[b]['all_frames'][k]/reports[a]['all_frames'][k]-1)*100,2) for k in ('median_ms','p95_ms','p99_ms','max_ms','median_draw_calls','median_primitives')} for a,b in [('base','urban'),('urban','final'),('base','final')]}
summary=dict(method='Real Vulkan Forward+, VSync disabled, uncapped frame_post_draw interval (not display refresh or GPU timer), 60Hz real-time physics without --fixed-fps, shared map streaming; ordinary vehicle adapter commands and diagnostic seated-focus camera. Short deterministic endpoint-constrained route segment. One run per variant, independent profiles. Background work can affect wall times. No Android conclusions.',base=reports['base'],urban=reports['urban'],final=reports['final'],delta_pct=delta)
(O/'summary-final.json').write_text(json.dumps(summary,indent=2),encoding='utf8')
print(json.dumps(summary,indent=2))

