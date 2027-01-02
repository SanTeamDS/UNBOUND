extends Node3D
## Optional ambient pedestrians, not a navigation graph, not interactive bodies.
## Attach this node under the untransformed map root; pass the walking viewpoint
## every time it changes. Second arg is API-compatible and intentionally ignored.
const DIR := "res://game/world/tomsk/"
const ACTIVE_LIMIT := 8
const VIS_M := 100.0
const CENTER_ALLOWANCE := 48.0
const CELL := 256.0
const SHIRTS := ["#507c81","#974f45","#426486","#b38953","#646b85","#64825f"]
const SKIN := ["#bd835f","#d4a47f","#9b674d","#e0bfa1"]
var manifest: Dictionary = {}
var pack: FileAccess
var cells: Dictionary = {}
var active: Dictionary = {}
var _meshes: Dictionary = {}
var _mats: Dictionary = {}
var _focus := Vector3.ZERO
var _focused := false
var sim_seconds := 0.0
var loaded_blocks := 0
var activated := 0
var _refresh := 0.0
var _last_focus := Vector2(INF, INF)

func _ready() -> void:
    name = "TomskT13Pedestrians"
    physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
    var d = JSON.parse_string(FileAccess.get_file_as_string(DIR+"TomskT13People.index.json"))
    if not d is Dictionary or int(d.get("schema",0))!=1 or int(d.get("cell_m",0))!=int(CELL):
        push_error("T13: missing or incompatible pedestrian index"); set_process(false); return
    pack = FileAccess.open(DIR+"TomskT13People.pack", FileAccess.READ)
    if pack == null: push_error("T13: missing corridor data"); set_process(false); return
    manifest = d["cells"]

func prepare_focus(foot: Vector3, _unused_observer := Vector3.ZERO) -> void:
    _focused = foot.is_finite()
    if not _focused: return
    _focus = foot
    var xz := Vector2(foot.x,foot.z)
    if not _last_focus.is_finite() or _last_focus.distance_squared_to(xz)>144.0:
        _last_focus = xz; _select()

func _cell_rows(k: String) -> Array:
    if cells.has(k):return cells[k]
    if not manifest.has(k):return []
    var entry: Array = manifest[k]
    pack.seek(int(entry[0]))
    var bb:=pack.get_buffer(int(entry[1]))
    var rows = JSON.parse_string(bb.get_string_from_utf8())
    if not rows is Array or rows.size()!=int(entry[2]) or rows.size()>3: return []
    var result := []
    for r in rows:
        var pts:=PackedVector3Array()
        var steps:=PackedFloat32Array([0.0])
        var l := 0.0
        for xyz in r["p"]:
            var p:=Vector3(float(xyz[0]),float(xyz[1]),float(xyz[2]))
            if not pts.is_empty():
                var a: Vector3=pts[-1]
                var dist:=Vector2(p.x-a.x,p.z-a.z).length()
                if dist<0.0001:continue
                l+=dist; steps.append(l)
            pts.append(p)
        if pts.size()>1 and l>1.0:
            var id:=int(r["id"])
            result.append({"id":id,"p":pts,"s":steps,"len":l,"center":pts[pts.size()>>1],"speed":1.1+float(id%11)*.043})
    cells[k]=result;loaded_blocks+=1
    return result

## Deterministic out-and-back measured by length (one walker per disjoint corridor).
## Slow near both ends, rotate while stopped instead of snapping to opposite heading.
func sample_at(r: Dictionary, seconds: float) -> Dictionary:
    var pts:PackedVector3Array=r["p"]; var steps:PackedFloat32Array=r["s"]
    var length:=float(r["len"]); var speed:=float(r["speed"])
    var mov:=length/speed; var dwell:=1.6
    var period:=2.0*(mov+dwell)
    var id:=int(r["id"])
    var t:=fposmod(seconds+float((id*2654435761)%100000)*.001*period,period)
    var back:=t>=mov+dwell
    var u:=t-(mov+dwell) if back else t
    var progress:=clampf(u/mov,0.0,1.0)
    # Use a short acceleration/deceleration ramp; distance traversed remains exact.
    var ramp:=minf(.6/mov,.12)
    var factor:=1.0/(1.0-ramp)
    if progress<ramp:progress=factor*progress*progress/(2.0*ramp)
    elif progress>1.0-ramp:progress=1.0-factor*(1.0-progress)*(1.0-progress)/(2.0*ramp)
    else:progress=factor*(progress-ramp*.5)
    var absolute:=length*(1.0-progress if back else progress)
    var k:=clampi(steps.bsearch(absolute)-1,0,pts.size()-2)
    var pos:=pts[k].lerp(pts[k+1],clampf((absolute-steps[k])/maxf(.0001,steps[k+1]-steps[k]),0.0,1.0))
    var d:=pts[k+1]-pts[k]
    var turn:=smoothstep(0.0,1.0,clampf((u-mov)/dwell,0.0,1.0))
    var yaw:=atan2(d.x,d.z)+(PI if back else 0.0)+turn*PI
    var stride_weight:=minf(smoothstep(0.0,.6,u),smoothstep(0.0,.6,mov-u))
    var stride:=sin(length*progress*4.8)*stride_weight
    return {"pos":pos,"yaw":yaw,"stride":stride}

func _select() -> void:
    if not _focused or pack==null:return
    var cx:=floori(_focus.x/CELL);var cz:=floori(_focus.z/CELL)
    var candidates:=[];var keep_cells:Dictionary={}
    var f:=Vector2(_focus.x,_focus.z)
    for dx in range(-1,2):
        for dz in range(-1,2):
            var k:="%d:%d"%[cx+dx,cz+dz];keep_cells[k]=true
            for r in _cell_rows(k):
                var c:Vector3=r["center"]
                if f.distance_to(Vector2(c.x,c.z))>VIS_M+CENTER_ALLOWANCE:continue
                var pp:Vector3=sample_at(r,sim_seconds)["pos"]
                var dd:=f.distance_squared_to(Vector2(pp.x,pp.z))
                if dd<=VIS_M*VIS_M:candidates.append([dd,int(r["id"]),r])
    for k in cells.keys():
        if not keep_cells.has(k):cells.erase(k)
    candidates.sort_custom(func(a,b):return a[1]<b[1] if a[0]==b[0] else a[0]<b[0])
    var want:Dictionary={}
    for i in mini(candidates.size(),ACTIVE_LIMIT):want[candidates[i][1]]=candidates[i][2]
    for id in active.keys():
        if not want.has(id):
            var n:Node3D=active[id]["node"]
            remove_child(n); n.queue_free(); active.erase(id)
    for id in want.keys():
        if not active.has(id):
            var a:=_model(int(id));a["route"]=want[id];active[id]=a;activated+=1
            _pose(a)

func _mesh(key:String,radius:float,h:float) -> Mesh:
    if not _meshes.has(key):
        var m:=CapsuleMesh.new();m.radial_segments=8;m.rings=2;m.radius=radius;m.height=h;_meshes[key]=m
    return _meshes[key]
func _part(parent:Node3D,label:String,key:String,rad:float,h:float,color:String,pos:Vector3,width:Vector3=Vector3.ONE) -> MeshInstance3D:
    var n:=MeshInstance3D.new();n.name=label;n.mesh=_mesh(key,rad,h)
    if not _mats.has(color):
        var mat:=StandardMaterial3D.new();mat.albedo_color=Color(color);mat.roughness=.91;_mats[color]=mat
    n.material_override=_mats[color];n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    n.scale=width;n.position=pos;parent.add_child(n);return n
func _hinge(n:Node3D,label:String,p:Vector3) -> Node3D:
    var h:=Node3D.new();h.name=label;h.position=p;n.add_child(h);return h
func _model(id:int) -> Dictionary:
    var n:=Node3D.new();n.name="Walker_%d"%id;add_child(n)
    var shirt:String=SHIRTS[id%SHIRTS.size()];var skin:String=SKIN[(id/7 as int)%SKIN.size()]
    var pants:="#36404c" if id%2==0 else "#504d4a"
    _part(n,"Coat","torso",.186,.67,shirt,Vector3(0,1.07,0),Vector3(1.11,1,.75))
    _part(n,"Head","head",.128,.302,skin,Vector3(0,1.55,0))
    _part(n,"Cap","cap",.132,.27,pants,Vector3(0,1.65,-.012),Vector3(1,.52,1))
    var arms:=[];var legs:=[]
    for j in 2:
        var side:=float(j*2-1)
        var a:=_hinge(n,"Shoulder%d"%j,Vector3(side*.207,1.278,0));arms.append(a)
        _part(a,"Sleeve","sleeve",.063,.465,shirt,Vector3(0,-.179,0))
        var leg:=_hinge(n,"Hip%d"%j,Vector3(side*.104,.752,0));legs.append(leg)
        _part(leg,"Trouser","leg",.082,.718,pants,Vector3(0,-.326,0))
        _part(leg,"Shoe","boot",.073,.20,"#393534",Vector3(0,-.675,.044),Vector3(.93,.65,1.5))
    n.scale=Vector3.ONE*(.94+.012*float(id%13))
    return {"node":n,"arms":arms,"legs":legs}
func _pose(a: Dictionary) -> void:
    var sample:=sample_at(a["route"],sim_seconds)
    var n:Node3D=a["node"];var step:=float(sample["stride"]);n.position=sample["pos"];n.rotation.y=float(sample["yaw"])
    for j in 2:
        var side:=1.0 if j==0 else -1.0
        a["legs"][j].rotation.x=step*.29*side
        a["arms"][j].rotation.x=-step*.30*side-.05
func _process(delta:float) -> void:
    if not _focused:return
    sim_seconds+=delta;_refresh+=delta
    if _refresh>=.5: _refresh=0.0;_select()
    for a in active.values():_pose(a)

func stats() -> Dictionary:
    return {"enabled":pack!=null,"errors":0 if pack!=null else 1,"pending":0,"active":active.size(),"active_cap":ACTIVE_LIMIT,"cached_cells":cells.size(),"decoded_blocks":loaded_blocks,"activations":activated}
