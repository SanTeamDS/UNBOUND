"""Generate review-only patches. No writes in godot/ or to Git; pin exact bytes."""
import difflib
import hashlib
import pathlib
import subprocess
HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASE = "78a60f8449ecc5e4d42e028eb3c6cc93936de74c"
WHEEL = "godot/vehicles/unbound/core/Wheel.gd"

def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])
def sha(b):
    return hashlib.sha256(b).hexdigest()
def diff(path, old, new, create=False):
    first = "/dev/null" if create else "a/" + path
    text = "diff --git a/{0} b/{0}\n".format(path)
    if create:
        text += "new file mode 100644\n"
    return text + "".join(difflib.unified_diff(old.splitlines(True), new.splitlines(True), fromfile=first,tofile="b/"+path))
def write(path, content):
    path.write_bytes(content.encode("utf-8"))
def main():
    if git("rev-parse","HEAD").decode().strip() != BASE:
        raise SystemExit("HEAD differs: pin a new baseline and review before generating")
    orig = git("show",BASE+":"+WHEEL).decode("utf-8")
    n = orig.count("space.intersect_ray(ray)")
    assert n == 6 and orig.count("var step := dt / (substeps * inertia)") == 1
    instrumented = orig.replace("space.intersect_ray(ray)","_p4_cast(space)")
    anchor = "var node: Node3D"
    assert instrumented.count(anchor) == 1
    instrumented = instrumented.replace(anchor, """# QA instrumented variant only. Counts performed calls/iterations, not estimates.
var p4_rays := 0
var p4_ray_us := 0
var p4_substeps := 0
var p4_probes := 0

func _p4_cast(space: PhysicsDirectSpaceState3D) -> Dictionary:
	var began := Time.get_ticks_usec()
	var result := space.intersect_ray(ray)
	p4_ray_us += Time.get_ticks_usec() - began
	p4_rays += 1
	return result

""" + anchor)
    instrumented = instrumented.replace("\tvar pose := state.transform","\tp4_probes += 1\n\tvar pose := state.transform")
    instrumented = instrumented.replace("\tvar step := dt / (substeps * inertia)","\tp4_substeps += substeps\n\tvar step := dt / (substeps * inertia)")
    assert instrumented.count("p4_probes += 1") == instrumented.count("p4_substeps += substeps") == 1
    assert instrumented.count("_p4_cast(space)") == n and instrumented.count("space.intersect_ray(ray)") == 1
    patches = {
       "p4_parking_bench.patch": "".join(diff("godot/tests/p4_parking/" + name, "", (HERE / name).read_text(encoding="utf-8"), True) for name in ("ParkingGate.gd","ParkingBench.gd","ParkingBench.tscn")),
       "p4_diagnostic_meter.patch": diff(WHEEL, orig, instrumented)
    }
    # Same tested fixture, loadable as a standalone --script against the pinned
    # project without writing into its runtime tree or duplicating imported assets.
    import textwrap
    def inner(name,base,body):
        return "class "+name+" extends "+base+":\n"+textwrap.indent(body.split("\n",1)[1],"\t")+"\n"
    gate=(HERE/"ParkingGate.gd").read_text(encoding="utf-8")
    bench=(HERE/"ParkingBench.gd").read_text(encoding="utf-8").replace('const GATE = preload("ParkingGate.gd")','const GATE = P4Gate')
    wrapper="extends SceneTree\n"+inner("P4Gate","RefCounted",gate)+inner("P4Bench","Node3D",bench)+"""
func _initialize() -> void:
	var prefix := OS.get_environment("P4_PROFILE").replace("\\\\","/").simplify_path().to_lower()
	var actual := ProjectSettings.globalize_path("user://").replace("\\\\","/").simplify_path().to_lower()
	if prefix.is_empty() or not actual.begins_with(prefix+"/"):
		printerr("P4 refused nonisolated user://"); quit(2); return
	_start.call_deferred()

func _start() -> void:
	root.add_child(P4Bench.new())
"""
    write(HERE/"run_fixture.gd",wrapper)
    for name,value in patches.items():
        dest = HERE/name
        write(dest,value)
        git("apply","--check","--whitespace=error-all",str(dest))
        print("PATCH_CHECK PASS",name,sha(dest.read_bytes()))
    print("SOURCE_SHA256",sha(orig.encode()),"query sites",n)
if __name__ == "__main__":
    main()
