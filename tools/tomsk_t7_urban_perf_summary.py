from pathlib import Path
import json, statistics,shutil
s=Path('build/tomsk_t7_urban'); d=Path('docs/tomsk-t7-urban')
rows=[]
for mode in ('forward_plus','mobile'):
 for variant in ('base','urban'):
  p=s/f'perf-{mode}-{variant}.json';a=json.loads(p.read_text('utf8'));shutil.copyfile(p,d/p.name)
  shutil.copyfile(p.with_suffix('.log'),d/p.with_suffix('.log').name)
  for id in sorted({r['sector'] for r in a['rows']}):
   q=[r for r in a['rows'] if r['sector']==id];v=sorted(r['frame_wall_us']/1000 for r in q)
   rows.append(dict(mode=mode,variant=variant,sector=id,viewport=a['viewport'],device=a['device'],samples=len(v),median_ms=round(statistics.median(v),3),p95_ms=round(v[int(len(v)*.95)-1],3),draw_calls_median=statistics.median(r['draw_calls'] for r in q),primitives_median=statistics.median(r['primitives'] for r in q)))
(s/'perf-summary.json').write_text(json.dumps(rows,indent=2),encoding='utf8');shutil.copyfile(s/'perf-summary.json',d/'perf-summary.json');shutil.copyfile(s/'perf-fixture.json',d/'perf-fixture.json')
for r in rows:print(r)

