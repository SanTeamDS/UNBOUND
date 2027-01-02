"""Derive explicit accessibility/vertical/entrance review from final packed graph."""
from pathlib import Path
from collections import Counter
import gzip,json
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t23_walk_framework';D=R/'docs'
def main():
    ix=json.loads((O/'TomskT23Walk.index.json').read_text('utf8'));b=(O/'TomskT23Walk.pack').read_bytes();chunks=[json.loads(gzip.decompress(b[o:o+n])) for o,n,*_ in ix['sectors'].values()]
    rows=[r for c in chunks for r in c['edges']];feat=[f for c in chunks for f in c['features']]
    steps=[r for r in rows if r['kind']=='stairs'];inclined=[r for r in rows if 'incline' in r['tags']];ramp=[r for r in rows if any(k in r['tags'] and r['tags'][k] not in ('no','none','false') for k in ('ramp','ramp:wheelchair','ramp:bicycle'))]
    kerb=[f for f in feat if f['kind']=='kerb'];positive_gates=[f for f in feat if f['kind']=='barrier_gate' and f['access_state']=='explicit_passage'];missing_cross=[f for f in feat if f.get('t11_crossing',{}).get('status')=='render' and f.get('graph_connection')!='two_supported_source_walk_arms_opposite_road_sides']
    widths=Counter(r['width_basis'] for r in rows);surfaces=Counter(r['surface'] for r in rows)
    # This inventory keeps source metadata and exact XYZ, but no accessibility
    # certification from terrain slope alone; risers/clearance/kerb ramp are unsurveyed.
    report={'source_stair_segments':len(steps),'source_stair_ways':len({r['way'] for r in steps}),'stair_step_count_tagged_segments':sum('step_count' in r['tags'] for r in steps),'stair_incline_tagged_segments':sum('incline' in r['tags'] for r in steps),'stair_geometry_authorized':0,
      'positive_ramp_tagged_segments':len(ramp),'source_incline_tagged_segments':len(inclined),'kerb_feature_count':len(kerb),'kerb_tags':dict(Counter(f['tags'].get('kerb','unspecified') for f in kerb)),'kerb_height_tagged':sum('kerb:height' in f['tags'] for f in kerb),
      'width_sources':dict(widths),'surface_tags':dict(surfaces),'grade_gt15deg_source_rows':sum(r['grade_max_deg'] is not None and r['grade_max_deg']>15 for r in rows),'source_wheelchair_yes_rows':sum(r['tags'].get('wheelchair')=='yes' for r in rows),'source_wheelchair_no_rows':sum(r['tags'].get('wheelchair')=='no' for r in rows),
      'explicit_open_gate_no_two_arms':sum(f.get('graph_connection')!='source_gate_explicit_access_with_two_support_arms' for f in positive_gates),'T11_rendered_no_two_arms':len(missing_cross),
      'limits':'No wheelchair accessibility certification; ground proxy is not surveyed stair elevation/riser/pitch/landing geometry. Two-source-arm crossing evidence is not legal crossing authorization.'}
    (O/'accessibility-review.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),'utf8')
    fields=('id','way','source_edge','source_u','source_v','state','kind','tags','width_m','width_basis','grade_max_deg','cross_grade_max_deg','coords','reasons')
    todo={'crossings_without_confirmed_arms':missing_cross,'open_gate_without_two_source_arms':[f for f in positive_gates if f.get('graph_connection')!='source_gate_explicit_access_with_two_support_arms'],'stairs_survey':[ {k:r[k] for k in fields if k in r} for r in steps ],'ramp_tagged_review':[ {k:r[k] for k in fields if k in r} for r in ramp ],'priorities':['P0: validate explicit marked crossings lacking two mapped/physically sampled approaches; inspect exact OSM shared node and actual same-level kerbs, no blind welding','P0: verify explicitly unlocked/access-permitted gates with missing source approach, barrier opening location and legal public access','P1: 42 near endpoint pairs need same-level/source linkage review; conditional local alternatives lower priority','P1: map exact staircase landings and rise/riser depth; verify ramp geometry, kerb height and width; use T7 stair-evidence audit, not DEM estimates','P2: audit withheld building/water/vertical/grade sources and visual width bottlenecks before any safe separate patch']}
    (O/'priority-repairs.json.gz').write_bytes(gzip.compress(json.dumps(todo,ensure_ascii=False,separators=(',',':')).encode(),mtime=0))
    print(report)
if __name__=='__main__':main()

