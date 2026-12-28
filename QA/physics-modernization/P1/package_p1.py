"""Build the opt-in patch, or materialize a tiny test project outside production."""
from pathlib import Path
import difflib, subprocess, sys
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
PIN = "78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
CORE = "godot/vehicles/unbound/core/"
def blob(name):
    return subprocess.check_output(["git","-C",str(REPO),"show",f"{PIN}:{CORE}{name}"]).decode().replace("\r\n","\n")
def replace1(s, a, b):
    assert s.count(a) == 1,repr(a)
    return s.replace(a,b)
def wheel():
    s=blob("Wheel.gd")
    s=replace1(s,'const Suspension :=', 'const P1Curve := preload("TireCurveP1.gd")\nvar _p1_curve: P1Curve\n\nconst Suspension :=')
    s=replace1(s,'\tnode = target\n','\tif OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p1-tires"):\n\t\t_p1_curve = P1Curve.new()\n\tnode = target\n')
    s=replace1(s,'\tfor j in substeps:\n','\t# Keep stationary adhesion, reversing and the original stiffness cap. The\n\t# blend is even in speed to avoid a reverse-only calibration discontinuity.\n\tvar p1_mix := smoothstep(2.5, 5.0, absf(longitudinal)) if _p1_curve != null else 0.0\n\tif p1_mix > 0.0:\n\t\t_p1_curve.configure(tire_kind, load_n, reference_n, cornering_stiffness)\n\tfor j in substeps:\n')
    s=replace1(s,'\t\t_available_grip = minf(ceiling,','\t\tif p1_mix > 0.0:\n\t\t\tvar p1 := _p1_curve.factors(demand, magnitude)\n\t\t\tscale = lerpf(scale, p1.x, p1_mix)\n\t\t\tceiling = lerpf(ceiling, p1.y, p1_mix)\n\t\t_available_grip = minf(ceiling,')
    return s
def writelf(path,s):
    path.write_text(s,encoding="utf-8",newline="\n")
def patch():
    candidate=(HERE/"TireCurveP1.gd").read_text(encoding="utf-8")
    parts=[]
    for name,before,after in [("Wheel.gd",blob("Wheel.gd"),wheel()),("TireCurveP1.gd","",candidate)]:
        path=CORE+name
        parts+=["diff --git a/"+path+" b/"+path+"\n"]
        if not before: parts+=["new file mode 100644\n"]
        parts+=list(difflib.unified_diff(before.splitlines(True),after.splitlines(True),"a/"+path if before else "/dev/null","b/"+path))
    writelf(HERE/"P1-opt-in.patch","".join(parts))
def fixture(p):
    p.mkdir(parents=False,exist_ok=False)
    for name in ("Wheel.gd","TireFlex.gd","TireModel.gd","TireCondition.gd","SuspensionV2.gd","Unsprung.gd"):
        writelf(p/("StockWheel.gd" if name=="Wheel.gd" else name),blob(name))
    writelf(p/"Wheel.gd",wheel())
    writelf(p/"TireCurveP1.gd",(HERE/"TireCurveP1.gd").read_text(encoding="utf-8"))
    writelf(p/"WheelParityTest.gd",(HERE/"WheelParityTest.gd").read_text(encoding="utf-8"))
    writelf(p/"project.godot",'config_version=5\n[application]\nconfig/name="UNBOUND P1 independent tire QA"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
if __name__=="__main__":
    patch() if len(sys.argv)==1 else fixture(Path(sys.argv[1]))
