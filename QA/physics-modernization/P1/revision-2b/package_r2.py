"""Independent P1R2 patch from pinned source; never apply to production."""
from pathlib import Path
import difflib,sys
HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
import package_p1 as old
CORE,REPO,PIN,blob,replace1,writelf=old.CORE,old.REPO,old.PIN,old.blob,old.replace1,old.writelf
FLAG="--unbound-p1-tires-r2b"
MODEL="TireCurveP1R2B.gd"
def wheel():
    s=blob("Wheel.gd")
    s=replace1(s,'const Suspension :=', 'const P1Curve := preload("TireCurveP1R2B.gd")\nvar _p1_curve: P1Curve\n\nconst Suspension :=')
    s=replace1(s,'\tnode = target\n','\tif OS.is_debug_build() and OS.get_cmdline_user_args().has("'+FLAG+'"):\n\t\t_p1_curve = P1Curve.new()\n\tnode = target\n')
    s=replace1(s,'\tfor j in substeps:\n','\t# Stationary adhesion and the stock inertia cap are unchanged.\n\tvar p1_mix := smoothstep(2.5, 5.0, absf(longitudinal)) if _p1_curve != null else 0.0\n\tif p1_mix > 0.0:\n\t\t_p1_curve.configure(tire_kind, load_n, reference_n, surface, profile.x, curve)\n\tfor j in substeps:\n')
    s=replace1(s,'\t\t_available_grip = minf(ceiling,','\t\tif p1_mix > 0.0 and magnitude > curve.x:\n\t\t\tvar p1 := _p1_curve.sliding_fraction(demand, magnitude)\n\t\t\tceiling = lerpf(ceiling, p1, p1_mix)\n\t\t\tscale = ceiling / magnitude\n\t\t_available_grip = minf(ceiling,')
    return s

def patch():
    parts=[]
    for name,before,after in [("Wheel.gd",blob("Wheel.gd"),wheel()),(MODEL,"",(HERE/MODEL).read_text(encoding="utf-8"))]:
        path=CORE+name
        parts+=["diff --git a/"+path+" b/"+path+"\n"]
        if not before: parts+=["new file mode 100644\n"]
        parts+=list(difflib.unified_diff(before.splitlines(True),after.splitlines(True),"a/"+path if before else "/dev/null","b/"+path))
    p=HERE/"P1R2B-opt-in.patch";writelf(p,"".join(parts));return p

def fixture(p):
    p.mkdir(parents=False,exist_ok=False)
    for name in ("Wheel.gd","TireFlex.gd","TireModel.gd","TireCondition.gd","SuspensionV2.gd","Unsprung.gd"):
        writelf(p/("StockWheel.gd" if name=="Wheel.gd" else name),blob(name))
    writelf(p/"Wheel.gd",wheel())
    writelf(p/MODEL,(HERE/MODEL).read_text(encoding="utf-8"))
    script=(HERE.parent/"WheelParityTest.gd").read_text(encoding="utf-8").replace("--unbound-p1-tires",FLAG)
    # Exercise surface state in real Wheel kernel, not just load and limit.
    script=replace1(script,'\t\t\t\t\t\tw.load_n = load','\t\t\t\t\t\tw.load_n = load\n\t\t\t\t\t\tw.surface = "wet" if mu == 0.72 else ("ice" if mu == 0.15 else "dry")\n\t\t\t\t\t\tw.profile.x = mu')
    writelf(p/"WheelParityTest.gd",script)
    writelf(p/"project.godot",'config_version=5\n[application]\nconfig/name="UNBOUND P1 independent tire QA R2"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
if __name__=="__main__": print(patch())