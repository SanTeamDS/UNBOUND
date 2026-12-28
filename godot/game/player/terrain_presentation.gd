extends RefCounted
## Collision capsule follows true treads. Smooth only the independent
## presentation height: the body remains swept against the real staircase.
## No extra casts, artificial collision ramps or changes to jump momentum.
var y:=0.0
var _physical_y:=0.0
var _vertical_rate:=0.0
var _stair_rate:=0.0
var _active:=false
var _initialized:=false

func reset(physical_y:float)->void:
 y=physical_y
 _physical_y=physical_y
 _vertical_rate=0.0
 _stair_rate=0.0
 _active=false
 _initialized=true

func offset()->float:return y-_physical_y
func smoothing()->bool:return _active or absf(offset())>.001

func advance(physical_y:float,dt:float,grounded:bool,stair:bool,parkour:bool,speed:float)->float:
 if not _initialized or absf(physical_y-_physical_y)>1.25:
  reset(physical_y)
  return y
 var delta:=clampf(dt,.001,.1)
 var diff:=physical_y-_physical_y
 var prior_offset:=offset()
 _physical_y=physical_y
 # Stairs may be detected by the validated step solver itself before the
 # next low-frequency terrain probe. Only the terrain view is filtered.
 _active=grounded and stair and not parkour
 if _active:
  _stair_rate=lerpf(_stair_rate,clampf(diff/delta,-5.0,5.0),1.0-exp(-8.0*delta))
  # Extrapolate a short fraction of the measured path to remove most
  # running ramp lag. Unlike clamping the camera to each geometric riser,
  # this critically damped response has a continuous vertical velocity.
  var omega:=lerpf(19.0,30.0,smoothstep(1.0,5.0,speed))
  var target:=physical_y+_stair_rate*.025
  var x:=y-target
  var j:=_vertical_rate+omega*x
  var decay:=exp(-omega*delta)
  y=target+(x+j*delta)*decay
  _vertical_rate=(_vertical_rate-omega*j*delta)*decay
 else:
  # On a real jump/slope, preserve actual motion. Release only the residual
  # presentation offset, rather than filtering the whole ballistic path.
  y=physical_y+prior_offset*exp(-20.0*delta)
  if absf(y-physical_y)<.00025:y=physical_y
  _vertical_rate=diff/delta
  _stair_rate=lerpf(_stair_rate,0.0,1.0-exp(-12.0*delta))
 return y
