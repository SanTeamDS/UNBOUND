from pathlib import Path
import json
s=Path('build/tomsk_t7_city_materials')
a=json.loads(Path('build/tomsk_t7_city_qa/fixture.json').read_text('utf8'))
b=json.loads((s/'city-landcover-report.json').read_text('utf8'))
items=[]
for i in [0,2,3,11]:
 r=a['sites'][i];items.append(dict(name=r['id'],kind='road',xz=r['focus_xz'],yaw=r['yaw'],camera_height=2.2))
for i,name in [(0,'grass_nw'),(2,'grass_south'),(4,'wood_nw'),(10,'park_center')]:
 r=b['fixtures'][i];items.append(dict(name=name,kind='grass',xz=r['xz'],yaw=.7,camera_height=2.1))
(s/'material-render-fixture.json').write_text(json.dumps(items,indent=2),encoding='utf8')

