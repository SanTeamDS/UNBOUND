"""Summarize measured digital/manual traces (existing data only) into small SVG/CSV."""
import json,csv,math
from pathlib import Path
HERE=Path(__file__).resolve().parent
RAD=HERE.parent/"revision-2/runs"
R1=RAD/"20261229-000911-074483"; R2=RAD/"20261229-001114-253323"; R2B=HERE/"runs/20261229-001227-348774"
VERSIONS={"Stock":(R1,"A"),"R1":(R1,"R1"),"R2":(R2,"R2"),"R2B":(R2B,"R2")}
def rows(version,mode):
    p,tag=VERSIONS[version];name="maneuvers" if mode=="digital" else "manual"
    return [v for v in map(json.loads,(p/f"{tag}_physics_p1_trace_{name}.jsonl").read_text(encoding="utf-8").splitlines()) if v["test"]==mode and v["dir"]==1]

def main():
    report={};data=[]
    for name,(p,tag) in VERSIONS.items():
        x=json.loads((p/"receipt.json").read_text(encoding="utf-8"))["traces"][tag]
        for k,r in x.items():data.append({"version":name,"case":k,**r})
        report[name]=x
    with (HERE/"comparison.csv").open("w",encoding="utf-8",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(data[0]));w.writeheader();w.writerows(data)
    W,H=1000,690;left,right=80,950;pw=right-left
    svg=[f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}"><rect width="100%" height="100%" fill="#13202c"/><g fill="#f2f6ff" font-family="Arial,sans-serif">', '<text x="30" y="32" font-size="20">UNBOUND - measured Godot/Jolt Sport drift (right turn)</text>', '<text x="30" y="56" font-size="12">Actual native chassis at fixed 60 Hz. Existing driver sequence; no Android/FPS measurement.</text>']
    colors={"Stock":"#60baff","R1":"#f19d38","R2":"#e57a9a","R2B":"#65e6aa"}
    for j,(name,c) in enumerate(colors.items()):svg.append(f'<path d="M{40+j*180} 82h35" stroke="{c}" stroke-width="3"/><text x="{82+j*180}" y="87" font-size="12">{name}</text>')
    for panel,mode in enumerate(("digital","manual")):
        top=125+panel*272;ph=210;bottom=top+ph;tmax=7.0 if mode=="manual" else 6.0;lo=-5.;hi=35.
        sx=lambda t:left+(t+.5)/(tmax+.5)*pw
        sy=lambda a:bottom-(a-lo)/(hi-lo)*ph
        svg+=[f'<text x="30" y="{top-12}" font-size="15">{mode} / beta angle (deg)</text>',f'<rect x="{left}" y="{sy(32)}" width="{pw}" height="{sy(12)-sy(32)}" fill="#245840" opacity=".55"/>',f'<rect x="{left}" y="{top}" width="{pw}" height="{ph}" fill="none" stroke="#8193a6"/>']
        for angle in (0,12,20,32):svg+=[f'<path d="M{left} {sy(angle)}H{right}" stroke="#8493a3" opacity=".5" stroke-dasharray="3 4"/>',f'<text x="{left-33}" y="{sy(angle)+4}" font-size="11">{angle}</text>']
        for t in range(int(tmax)+1):svg+=[f'<path d="M{sx(t)} {top}V{bottom}" stroke="#8493a3" opacity=".3"/>',f'<text x="{sx(t)-6}" y="{bottom+16}" font-size="11">{t}s</text>']
        for name,c in colors.items():
            v=rows(name,mode);pts=' '.join(f'{sx(r["tick"]/60):.2f},{sy(-r["beta"]):.2f}' for r in v)
            svg.append(f'<polyline points="{pts}" fill="none" stroke="{c}" stroke-width="{3 if name=="R2B" else 1.7}" opacity=".95"/>')
        gas=[r for r in rows("Stock",mode) if r["gas"]>0];svg.append(f'<path d="M{sx(gas[0]["tick"]/60)} {bottom+24}H{sx(gas[-1]["tick"]/60)}" stroke="#f9f09c" stroke-width="4"/><text x="{sx(gas[0]["tick"]/60)}" y="{bottom+39}" font-size="10">Throttle on (same phase)</text>')
    svg.append('</g></svg>');(HERE/"drift-curves.svg").write_text('\n'.join(svg),encoding="utf-8")
if __name__=="__main__":main()