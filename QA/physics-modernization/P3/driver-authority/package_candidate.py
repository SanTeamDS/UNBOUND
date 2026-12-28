"""Independent isolated patch against exact reviewed COMBINED-R2B stack; no source writes."""
from pathlib import Path
import difflib,hashlib,re,subprocess
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[3]
PIN="78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
COMBO=HERE.parents[1]/"COMBINED-R2B-review.patch"
COMBO_SHA="dbb28dd523e274700d0b12bd2dba54acf8a13e976a4514aba35450b3a648aeae"
CTRL="godot/vehicles/unbound/core/VehicleController.gd"
TELEM="godot/lab/telemetry/Telemetry.gd"
HELPER="godot/vehicles/unbound/core/DriverAuthority.gd"
def sha(b):return hashlib.sha256(b).hexdigest()
def pinned(rel):return subprocess.check_output(["git","-C",str(REPO),"show",PIN+":"+rel]).decode("utf-8").replace("\r\n","\n")
def combo_source(rel):
    raw=COMBO.read_bytes()
    assert sha(raw)==COMBO_SHA
    txt=raw.decode()
    match=re.search(r"^diff --git a/"+re.escape(rel)+r" b/"+re.escape(rel)+r"\n(.*?)(?=^diff --git |\Z)",txt,re.M|re.S)
    orig=pinned(rel)
    if not match:return orig
    lines=match.group(1).splitlines(keepends=True)
    before=orig.splitlines(keepends=True);result=[];i=0
    for line in lines:
        if line.startswith("@@"):
            h=re.match(r"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@",line)
            at=int(h.group(1))-1
            result+=before[i:at];i=at
        elif line.startswith(("--- ","+++ ","index ")):continue
        elif line.startswith(" "):
            assert before[i]==line[1:];result.append(before[i]);i+=1
        elif line.startswith("-"):
            assert before[i]==line[1:];i+=1
        elif line.startswith("+"):result.append(line[1:])
    result+=before[i:]
    return "".join(result)
def replace_once(s,old,new):
    assert s.count(old)==1,old
    return s.replace(old,new)
def controller(s):
    s=replace_once(s,'var counter_enabled := true','var counter_enabled := true\n# QA opt-in: Normal Auto only. No changes to explicit Full/Soft/Off.\nconst DriverAuthority := preload("DriverAuthority.gd")\nvar p3_auto_driver_authority := OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p3-driver-authority")')
    s=replace_once(s,'var correction := 0.0','var correction := 0.0\n# Applied countersteer contribution, separated from the slewed state.\nvar counter_applied := 0.0')
    s=replace_once(s,'\tif not counter_enabled:\n\t\tcorrection = 0.0','\tif not counter_enabled:\n\t\tcorrection = 0.0\n\t\tcounter_applied = 0.0')
    s=replace_once(s,'\tcorrection = 0\n\tstability = 0','\tcorrection = 0\n\tcounter_applied = 0\n\tstability = 0')
    s=replace_once(s,'\tcorrection = move_toward(correction, clampf(assist, -0.38, 0.38) * counter_gain, dt * 2.4 * counter_gain)','''\tvar requested_angle := steer * max_angle
\tvar priority := p3_auto_driver_authority and drive_mode == 3 and counter_enabled and int(assist_choices.get("aid_counter",0)) == 0
\tvar correction_target := clampf(assist, -0.38, 0.38) * counter_gain
\tif priority:
\t\tcorrection_target = DriverAuthority.protect(correction_target, steer, requested_angle)
\tcorrection = move_toward(correction, correction_target, dt * 2.4 * counter_gain)
\t# A quick intentional reversal can leave old state on the opposing side.
\t# Discard only the residual beyond the same envelope from the *target*;
\t# correction state and the actual rack keep their original slew limits.
\tcounter_applied = DriverAuthority.protect(correction, steer, requested_angle) if priority else correction''')
    s=replace_once(s,'\tvar target := clampf(steer * max_angle + correction + align, -lock, lock)','\tvar target := clampf(requested_angle + counter_applied + align, -lock, lock)')
    return s
def telemetry(s):
    return replace_once(s,'rad_to_deg(car.steering_limit), rad_to_deg(car.correction),','rad_to_deg(car.steering_limit), rad_to_deg(car.counter_applied),')
def get():
    h=(HERE/"DriverAuthority.gd").read_text(encoding="utf-8")
    a=combo_source(CTRL);b=controller(a);t=combo_source(TELEM);u=telemetry(t)
    return {CTRL:(a,b),TELEM:(t,u),HELPER:("",h)}
def main():
    pairs=get();out=""
    for rel,(a,b) in pairs.items():
        out+=f"diff --git a/{rel} b/{rel}\n"
        if not a:out+="new file mode 100644\n"
        out+="".join(difflib.unified_diff(a.splitlines(True),b.splitlines(True),fromfile="a/"+rel if a else "/dev/null",tofile="b/"+rel,n=3))
    dst=HERE/"driver_authority.patch"
    payload=out.encode()
    if dst.exists():assert dst.read_bytes()==payload,"Preserve previous candidate"
    else:
        with dst.open("xb") as f:f.write(payload)
    print("combined base SHA",sha(pairs[CTRL][0].encode()),"patch",sha(payload),"changed",sha(pairs[CTRL][1].encode()))
if __name__=="__main__":main()
