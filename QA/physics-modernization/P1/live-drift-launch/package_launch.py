"""Standalone opt-in patch from pinned Git, never modify working runtime."""
import difflib,subprocess
from pathlib import Path
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[3]
PIN="78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
CORE="godot/vehicles/unbound/core/"; NAME="DriftLaunchClutchP1.gd"
def replace1(s,a,b):
    assert s.count(a)==1,a
    return s.replace(a,b)
def controller(before):
    c=replace1(before,'const Wheel := preload("Wheel.gd")','const Wheel := preload("Wheel.gd")\nconst P1Launch := preload("DriftLaunchClutchP1.gd")\nvar _p1_launch_clutch := OS.is_debug_build() and OS.get_cmdline_user_args().has("--unbound-p1-drift-launch")')
    c=replace1(c,'func _powertrain(dt: float, speed: float, beta: float) -> float:','func _powertrain(dt: float, speed: float, beta: float, plane_speed: float = -1.0) -> float:')
    c=replace1(c,'\t# Rev limiting must use axle speed even while the tachometer catches up.', '''\t# Experimental automatic launch coupling, not the explicit Start aid.
\t# Restrict to the measured RWD Sport in first, with TCS and Start off.
\t# Do not hide a limiter on deliberate manual shifts or other cars.
\tif _p1_launch_clutch and drive_mode == 2 and gear == 1 and not manual \\
\t\t\tand not start_enabled and not tcs_enabled and spec.front_drive == 0.0 and not spec.hatch and not spec.offroad:
\t\tvar road_speed := plane_speed if plane_speed >= 0.0 else absf(speed)
\t\ttorque = P1Launch.axle_torque(torque, engine_demand, ratio, spec.final_drive, spec.efficiency, road_speed)
\t# Rev limiting must use axle speed even while the tachometer catches up.''')
    c=replace1(c,'\tvar torque := _powertrain(dt, speed, beta)','\tvar torque := _powertrain(dt, speed, beta, Vector2(speed, side_speed).length())')
    return c

def main():
    before=subprocess.check_output(["git","-C",str(REPO),"show",PIN+":"+CORE+"VehicleController.gd"]).decode().replace("\r\n","\n")
    after=controller(before)
    patch=""
    for name,b,a in (("VehicleController.gd",before,after),(NAME,"",(HERE/NAME).read_text(encoding="utf-8"))):
        p=CORE+name;patch+=f"diff --git a/{p} b/{p}\n"
        if not b:patch+="new file mode 100644\n"
        patch+="".join(difflib.unified_diff(b.splitlines(True),a.splitlines(True),"a/"+p if b else "/dev/null","b/"+p))
    out=HERE/"P1-drift-launch-opt-in.patch";out.write_text(patch,encoding="utf-8",newline="\n")
    subprocess.run(["git","-C",str(REPO),"apply","--check",str(out)],check=True);print(out)
if __name__=="__main__":main()