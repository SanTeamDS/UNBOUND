#!/usr/bin/env python3
"""Read and query the ODbL machine-readable Tomsk building database. Stdlib only."""
import argparse, gzip, hashlib, json
from pathlib import Path
HERE = Path(__file__).resolve().parent
P = argparse.ArgumentParser(description=__doc__)
P.add_argument('--db', type=Path, default=HERE/'buildings-integrated.odbl.json.gz')
P.add_argument('--id', help='OSM identifier, e.g. w123597910')
P.add_argument('--tile', help='owner sector X-Z, e.g. 20-21')
P.add_argument('--all', action='store_true', help='print complete database as plain JSON')
a = P.parse_args()
with gzip.open(a.db,'rt',encoding='utf-8') as f: d = json.load(f)
assert d['schema_version']==1
assert len(d['row_fields'])==13 and len(d['slab_fields'])==4
assert sum(len(rows) for rows in d['tiles'].values())==d['records']
assert sum(len(r[-1]) for rows in d['tiles'].values() for r in rows)==d['prisms']
if a.all:
    out = d
elif a.id or a.tile:
    out = {k:[dict(zip(d['row_fields'],r)) for r in rows if not a.id or r[0]==a.id] for k,rows in d['tiles'].items() if not a.tile or k==a.tile}
    out = {k:v for k,v in out.items() if v}
else:
    out = {k:v for k,v in d.items() if k!='tiles'}
    out.update(owners=len(d['tiles']), sha256_gzip=hashlib.sha256(a.db.read_bytes()).hexdigest())
print(json.dumps(out,ensure_ascii=True,indent=2))
