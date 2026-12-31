extends RefCounted
## Experimental isolated integration contract. Never update gameplay/driver pose.
enum Owner { NONE, GROUND, JUMP, PARKOUR, SEAT }
var _rig: Node3D
var _player: CharacterBody3D
var _session: Node
var _solvers: Array = []
var balance := preload("res://game/player/denim_balance.gd").new()
var reach := preload("res://game/player/denim_wall_reach.gd").new()
var owner: int = Owner.NONE

func configure(display: Node3D, rig: Node3D, player: CharacterBody3D, session: Node, ground, jump, parkour, seat) -> void:
    reset()
    balance.configure(display,player,rig)
    _rig=rig; _player=player; _session=session
    _solvers=[null, ground, jump, parkour, seat]
    for solver in _solvers:
        if solver != null: solver.configure(display,rig,player,session)

func reset() -> void:
    balance.reset()
    reach.reset()
    if owner!=Owner.NONE and owner<_solvers.size() and _solvers[owner]!=null:
        _solvers[owner].reset()
    owner=Owner.NONE

func classify() -> int:
    if not is_instance_valid(_rig) or not is_instance_valid(_player): return Owner.NONE
    if is_instance_valid(_session) and _session.state in ["enter","drive","exit"]: return Owner.SEAT
    if _rig._park_active or _player._air_hanging: return Owner.PARKOUR
    # _leaving_parkour stays true past blend completion: never gate on flag alone.
    if _rig._leaving_parkour and _rig._blend_elapsed < _rig._blend_duration: return Owner.PARKOUR
    var key: String = _rig._state_key
    if _rig._landing_visual or key.begins_with("jump/") or not _player.grounded: return Owner.JUMP
    if key=="ground" or key.begins_with("gear/"): return Owner.GROUND
    return Owner.NONE

func apply(delta: float) -> void:
    var next:=classify()
    if next!=owner:
        reset()
        owner=next
    if owner!=Owner.NONE and _solvers[owner]!=null: _solvers[owner].apply(delta)

    if owner in [Owner.GROUND,Owner.JUMP] and (not is_instance_valid(_session) or _session.state=="foot"):
        balance.apply(_solvers[Owner.GROUND],delta)
    else:
        balance.reset()

    if owner==Owner.GROUND and (not is_instance_valid(_session) or _session.state=="foot"):
        reach.apply(_solvers[Owner.PARKOUR],delta)
    else:
        reach.reset()

    # During approach/boarding or a braced hand-on-floor landing the wall guard
    # does not own those arms. Else it may act only on a fresh physical wall.
    if owner==Owner.GROUND or owner==Owner.JUMP:
        if is_instance_valid(_session) and _session.state!="foot":return
        if _rig._landing_visual and _player._landing_variant=="brace":return
        if _solvers[Owner.PARKOUR]!=null:_solvers[Owner.PARKOUR].apply_wall_guard(delta)
