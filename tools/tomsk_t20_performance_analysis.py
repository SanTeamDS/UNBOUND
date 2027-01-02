"""Compare T20 paired route measurements and exact visual/physics snapshots."""
import json,math,statistics
from pathlib import Path
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t20_performance';D=R/'docs/tomsk-t20-performance'
def read(n):return json.loads((O/(n+'.json')).read_text('utf8'))
def pct(a,p):
    a=sorted(a);k=(len(a)-1)*p;lo=math.floor(k);hi=math.ceil(k)
    return a[lo]+(a[hi]-a[lo])*(k-lo)
def stats(a):return {str(k):round(pct(a,q),4) for k,q in [('p50',.5),('p95',.95),('p99',.99),('max',1)]}
def profile(d):
    r=d['rows']
    bounds=[z for z in r if z['boundary'] and z['frame']>0];after=[r[z['frame']+j] for z in bounds for j in range(0,min(5,len(r)-z['frame']))]
    def section(rr):return {k:stats([z[k] for z in rr]) for k in ('frame_ms','focus_ms')}
    out={'frame_count':len(r),'boundary_transitions':len(bounds),'whole':section(r),'boundary':section(bounds),'boundary_window':section(after),
         'frames_gt16p67':sum(z['frame_ms']>16.667 for z in r),'frames_gt33p33':sum(z['frame_ms']>33.333 for z in r),
         'memory_static_mb':stats([z['memory_static']/1048576 for z in r]),'video_mem_mb':stats([z['video_mem']/1048576 for z in r]),
         'draw_calls':stats([z['draw'] for z in r]),'primitives':stats([z['primitives'] for z in r]),
         'boundaries':[(z['frame'],z['sector'],z['frame_ms'],z['focus_ms'],z.get('terrain_slots')) for z in r if z['boundary']],
         't9_peak_cell_ms':d['final']['urban'].get('peak_cell_us',0)/1000,'t9_loaded_cells':d['final']['urban'].get('loaded_cells',0)}
    
    for k in ('viewport_cpu_ms','viewport_gpu_ms'):
        samples=[z[k] for z in r if k in z and z[k]>0.]
        if samples:out[k]=stats(samples)
    return out
def compare(a,b,visual):
    assert len(a['validation'])==len(b['validation'])>0
    total=0;slots=0;shape_n=0;write_counts=[]
    for x,y in zip(a['validation'],b['validation']):
        assert x['ok'] and y['ok'] and x['a']==y['a'] and x['b']==y['b'] and x['physics_shapes']==y['physics_shapes']
        shape_n+=len(x['physics_shapes']);total+=1
        if visual:
            assert x['near']==y['near'] and x['far']==y['far'] and x['slots']==y['slots']
            slots+=x['near']+x['far']
            if 'incremental' in y and y['incremental']:write_counts.append(y['incremental']['last_writes'])
    return {'focus_snapshots':total,'physics_shapes_byte_identical':shape_n,'visual_instances_equal':slots,'qa_write_counts':write_counts}
def main():
    a,b=read('gpu-base'),read('gpu-opt')
    assert all(x[k]==y[k] for x,y in zip(a['rows'],b['rows']) for k in ('leg','frame','distance','sector','boundary')) and len(a['rows'])==len(b['rows'])
    assert a['viewport']==b['viewport'] and a['device']==b['device'] and a['stride']==b['stride'] and a['route_length_m']==b['route_length_m']
    pa,pb=profile(a),profile(b)
    result={'device':a['device'],'viewport':a['viewport'],'renderer':'Forward+ Vulkan','route_km_round_trip':a['route_length_m']*2/1000.,'meters_per_render_sample':a['stride'],'baseline':pa,'optimized':pb,'visual_runtime_qa':compare(a,b,True),'headless_qa':compare(read('headless-base'),read('headless-opt'),False),'note':'Camera/focus stress benchmark on immutable OSM polyline, not a physical driving performance or mobile FPS claim. PNG readback after timing. T9 grass/vegetation asynchronous and draw counts not frame-identical; exact settled terrain slots are separately checked.'}
    # Final warm-frame pixel check (Pillow and NumPy from project-local tools).
    import sys
    sys.path[:0]=[str(R/'build/tomsk_t2/py'),str(R/'build/tomsk_py')]
    from PIL import Image
    import numpy as np
    images=[np.array(Image.open(O/(case+'-end.png')).convert('RGB')).astype('int16') for case in ('gpu-base','gpu-opt')]
    delta=abs(images[0]-images[1]);mx=np.max(delta,axis=2)
    result['final_frame_difference']={'width':int(delta.shape[1]),'height':int(delta.shape[0]),'identical_pixels_pct':float(np.mean(mx==0)*100),'rgb_mean_abs_0_255':float(delta.mean()),'rgb_max_abs_0_255':int(delta.max()),'pixels_diff_gt20':int(np.sum(mx>20))}
    D.mkdir(parents=True,exist_ok=True)
    (D/'performance-comparison.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),'utf8')
    print(json.dumps({k:v for k,v in result.items() if k not in ('baseline','optimized')},ensure_ascii=False,indent=2))
    print('baseline',pa['whole'],pa['boundary'],pa['frames_gt16p67'])
    print('optimized',pb['whole'],pb['boundary'],pb['frames_gt16p67'])
if __name__=='__main__':main()

