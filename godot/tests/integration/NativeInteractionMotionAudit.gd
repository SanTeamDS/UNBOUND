extends SceneTree
## Lightweight: no project world, vehicle simulation, renderer or imports.
const EXCHANGE=preload("res://game/player/native_item_exchange.gd")
const RIM=preload("res://game/interaction/steering_contact_frame.gd")
const SEAT=preload("res://game/interaction/vehicle_seat_pose.gd")
const BODY=preload("res://native_assets/native_body.scn")
var checks:=0
var failures:=0
var max_palm_error:=0.0
var max_rim_step:=0.0

func check(ok:bool,msg:String)->void:
	checks+=1
	if not ok:
		failures+=1
		if failures<=12:push_error(msg)

func _initialize()->void:
	call_deferred("run")

func exchange_test()->void:
	for hz:int in [20,30,60,90,120]:
		var swap:=EXCHANGE.new()
		swap.advance(1,0.,false)
		var prev:=1
		var changes:=0
		for i in range(1,hz+1):
			var t:=float(i)/hz
			var weight:=swap.advance(2,1./hz,false)
			if prev!=swap.displayed:changes+=1
			prev=swap.displayed
			check(weight>=0. and weight<=1.,"gesture weight")
			check(swap.displayed==(1 if t+.000001<EXCHANGE.LOWER_TIME else 2),"handoff timing %dHz"%hz)
		check(changes==1 and swap.displayed==2 and is_zero_approx(swap.dip),"single completed exchange")
		swap.advance(3,.035,false)
		var dip:=swap.dip
		swap.advance(0,0.,false)
		check(swap.displayed==2 and is_equal_approx(swap.dip,dip),"interrupt retains actual held item and pose")
		swap.advance(1,.012,true)
		check(swap.displayed==1 and is_zero_approx(swap.dip),"urgent action bypass")
		swap.suspend(1);swap.suspend(3)
		check(swap.displayed==0,"no item during traversal")
		swap.advance(3,1./hz,false)
		check(swap.displayed==0,"item must not pop on first grounded pose after landing")
		for tick in range(hz):swap.advance(3,1./hz,false)
		check(swap.displayed==3,"draw current selection after landing without stale item")
		swap.suspend(3);swap.advance(2,1./hz,true)
		check(swap.displayed==2,"urgent action resumes immediately after landing")

func rim_test()->void:
	var plane:=Basis(Vector3.RIGHT,RIM.TILT)
	var center:=Vector3(-.347,.942,.009)
	var old:=Vector3.INF
	var radius:=Vector2(.158,.022).length()
	for deg_i in range(-370,371):
		var raw:=deg_to_rad(float(deg_i))
		var b:=plane*Basis(Vector3.BACK,raw)
		var l:=center+b*Vector3(-.158,.022,.012)
		var r:=center+b*Vector3(.158,.022,.012)
		var out:=RIM.sample(l,r)
		for p in [out[0],out[1]]:
			var local:Vector3=plane.inverse()*(p-center)
			check(absf(local.z-.012)<.00001 and absf(Vector2(local.x,local.y).length()-radius)<.00001,"hand off real wheel circle")
		check(out[0].x<out[1].x-.10,"crossed forearms")
		check(absf(out[2].length()-1.)<.00001 and absf(out[3].length()-1.)<.00001,"palm directions not normalized")
		if absf(wrapf(raw,-PI,PI))<deg_to_rad(35.):
			check(out[0].distance_to(l)<.00001 and out[1].distance_to(r)<.00001,"lost physical marks on modest steering")
		if old.is_finite():max_rim_step=maxf(max_rim_step,out[0].distance_to(old))
		old=out[0]
	check(max_rim_step<.005,"discontinuous regrip")

func hand_test()->void:
	var body:Node3D=BODY.instantiate();root.add_child(body)
	var sk:=body as Skeleton3D if body is Skeleton3D else body.find_child("GeneralSkeleton",true,false) as Skeleton3D
	if sk==null:
		check(false,"native skeleton absent");body.free();return
	var seat:=SEAT.new();seat.sk=sk
	for i in sk.get_bone_count():seat.ids[String(sk.get_bone_name(i))]=i
	for side:String in ["Left","Right"]:
		var shoulder:=seat.world(side+"UpperArm")
		var wrist:=seat.world(side+"Hand")
		var knuckle:=seat.world(side+"MiddleProximal")
		var palm:=wrist.distance_to(knuckle)
		check(palm>0.02 and palm<.2,"actual rig has plausible palm span")
		var line:=(wrist-shoulder).normalized()
		var dir:=Basis(Vector3.UP,deg_to_rad(15.))*(knuckle-wrist).normalized()
		var target:=shoulder+line*(shoulder.distance_to(wrist)-.07)+dir*palm
		seat.hand(side,target,Vector3.DOWN,1.,dir)
		var err:=seat.world(side+"MiddleProximal").distance_to(target)
		max_palm_error=maxf(max_palm_error,err)
		check(err<.002,"representative native grip error %s %.5fm"%[side,err])
		# Perfectly collinear pole and coincident target must not produce NaNs.
		seat.chain(side,false,shoulder+line*.40,line,1.)
		seat.chain(side,false,shoulder,Vector3.DOWN,1.)
		check(seat.world(side+"Hand").is_finite(),"singular wrist NaN")
	body.free()

func run()->void:
	exchange_test();rim_test();hand_test()
	print("Interaction audit: ",checks," checks, ",failures," failures. Maximum native palm error: ",max_palm_error,"m; rim travel per degree: ",max_rim_step,"m")
	quit(1 if failures>0 else 0)
