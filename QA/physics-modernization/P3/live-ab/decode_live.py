"""Read only schema + bounded complete records of the game's QA binary logs.
Usage: python -B decode_live.py <physics_live/session> --csv <new output.csv>
Do not print/reveal actual A/B mapping unless user asks, use --hide-variant.
"""
from pathlib import Path
import argparse,csv,json,math,struct
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("session",type=Path)
    p.add_argument("--csv",type=Path)
    p.add_argument("--hide-variant",action="store_true",default=True)
    p.add_argument("--reveal-variant",action="store_true",help="only after explicitly authorized reveal")
    a=p.parse_args()
    root=a.session.resolve(strict=True)
    meta=json.loads((root/"schema.json").read_text(encoding="utf-8"))
    fields=meta["fields"]; width=len(fields)*4
    assert width==meta["row_bytes"] and len(fields)==len(set(fields))
    hidden={"p1_active","p3_active"} if not a.reveal_variant else set()
    indices=[i for i,n in enumerate(fields) if n not in hidden]
    rows=0; last=None; gaps=0; parts=[]
    def iter_rows():
        nonlocal rows,last,gaps
        for path in sorted(root.glob("part_*.f32")):
            with path.open("rb") as f:
                # Take a bounded snapshot; never catch up to ongoing append.
                n=path.stat().st_size//width
                for _ in range(n):
                    data=f.read(width)
                    if len(data)!=width:break
                    line=struct.unpack("<"+"f"*len(fields),data)
                    tick=int(line[fields.index("tick")])
                    if last is not None and tick>last+1:gaps+=tick-last-1
                    last=tick;rows+=1
                    yield [line[i] if math.isfinite(line[i]) else "" for i in indices]
                parts.append({"name":path.name,"complete_rows_at_open":n})
    if a.csv:
        dest=a.csv.resolve()
        assert dest!=root and dest.suffix.lower()==".csv"
        with dest.open("x",encoding="utf-8",newline="") as out:
            w=csv.writer(out);w.writerow([fields[i] for i in indices]);w.writerows(iter_rows())
    else:
        for _ in iter_rows():pass
    print(json.dumps({"fields":len(fields),"rows":rows,"tick_gaps_including_pause":gaps,"last_tick":last,"parts":parts}))
if __name__=="__main__":main()
