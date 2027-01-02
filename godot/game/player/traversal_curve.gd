extends RefCounted

## Curve derivative at a waypoint, measured in metres per normalized action.
## Repeated waypoints intentionally stop the climb at its grab/hang phase.
static func _curve_tangent(points: Array[Vector3], times: Array[float], i: int, start_tangent:Vector3=Vector3.ZERO,end_tangent:Vector3=Vector3.ZERO) -> Vector3:
	if i <= 0:return start_tangent
	if i >= points.size()-1:return end_tangent
	if points[i].distance_squared_to(points[i-1]) < 0.000001 or points[i].distance_squared_to(points[i+1]) < 0.000001:
		return Vector3.ZERO
	var before := (points[i] - points[i-1]) / maxf(times[i]-times[i-1],0.0001)
	var after := (points[i+1] - points[i]) / maxf(times[i+1]-times[i],0.0001)
	var tangent := (points[i+1] - points[i-1]) / maxf(times[i+1]-times[i-1],0.0001) * 0.50
	# Keep each axis within its neighbouring monotonic segment. In
	# particular, the foot-height derivative at the low plant must not
	# pull the initial capsule below the floor as the subsequent rise begins.
	for axis in range(3):
		if before[axis] * after[axis] <= 0.0:
			tangent[axis] = 0.0
		else:
			var limit := 1.5 * minf(absf(before[axis]),absf(after[axis]))
			tangent[axis] = clampf(tangent[axis],-limit,limit)
	return tangent.limit_length(10.0)

static func sample(points: Array[Vector3], times: Array[float], t: float, smooth: bool,start_tangent:Vector3=Vector3.ZERO,end_tangent:Vector3=Vector3.ZERO) -> Vector3:
	var seg := points.size()-2
	for k in range(points.size()-1):
		if t <= times[k+1]:
			seg = k
			break
	var dt := maxf(times[seg+1] - times[seg], 0.0001)
	var u := clampf((t - times[seg]) / dt, 0.0, 1.0)
	if not smooth:
		u = u*u*(3.0-2.0*u)
		return points[seg].lerp(points[seg+1],u)
	var u2 := u*u
	var u3 := u2*u
	var m0 := _curve_tangent(points,times,seg,start_tangent,end_tangent)*dt
	var m1 := _curve_tangent(points,times,seg+1,start_tangent,end_tangent)*dt
	return points[seg]*(2.0*u3-3.0*u2+1.0) + m0*(u3-2.0*u2+u) + points[seg+1]*(-2.0*u3+3.0*u2) + m1*(u3-u2)

## Entry/exit Hermite derivatives in normalized metres, constrained to
## the actual approved first/last segment. No overshoot into the wall.
static func endpoint_tangent(momentum:Vector3,segment:Vector3,span:float,duration:float)->Vector3:
	var tangent:=momentum*duration
	for axis in range(3):
		var limit:=maxf(0.0,2.7*absf(segment[axis])/maxf(span,.001))
		if tangent[axis]*segment[axis]<=0.0:tangent[axis]=0.0
		else:tangent[axis]=clampf(tangent[axis],-limit,limit)
	return tangent
