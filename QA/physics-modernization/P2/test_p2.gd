extends SceneTree
# Isolated dynamics harness. Does NOT load city/road assets or a second solver.
const E := preload("P2Powertrain.gd")
var checks := 0
var failures := 0
var max_energy_increase := 0.0
var max_abs_clutch := 0.0
var max_output_error := 0.0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12: print("FAIL ", label)

func near(a: float, b: float) -> bool:
	return absf(a - b) <= 1.0e-8 * maxf(1.0, maxf(absf(a),absf(b)))

func grid() -> void:
	for g: float in [-13.0,-5.0,0.0,3.8,14.4]:
		for eta: float in [0.82,1.0]:
			for f: float in [0.0,0.45,1.0]:
				for shift: float in [0.0,0.35,1.0]:
					for dt: float in [1.0/30,1.0/60,1.0/120]:
						for rpm: float in [0.0,900.0,4000.0,6700.0]:
							for a: float in [-120.0,0.0,8.0,150.0]:
								var ws := [a,a+6.0,a-1.0,a+3.0]
								var shares := [0.5*f,0.5*f,0.5*(1.0-f),0.5*(1.0-f)]
								var shaft := 0.0
								var rot_ke := 0.0
								var wi := 1.55
								var ei := 0.32
								for i in 4:
									shaft += ws[i]*shares[i]
									rot_ke += 0.5*wi*ws[i]*ws[i]
								var c := E.new()
								c.reset(rpm)
								var old_w := c.omega
								rot_ke += 0.5*ei*old_w*old_w
								var slip := old_w - g*shaft
								var u := c.predict(dt, shaft, g, f, ei, wi, 0.0, 620.0*shift, eta)
								var actual := c.commit(dt, u, u*0.73)
								var residual := c.omega
								var after := 0.5*ei*c.omega*c.omega
								for i in 4:
									var next_w: float = ws[i]+actual*shares[i]*dt/wi
									after += 0.5*wi*next_w*next_w
									residual -= g*next_w*shares[i]
								var err := after-rot_ke
								max_energy_increase = maxf(err,max_energy_increase)
								max_abs_clutch = maxf(absf(c.last_clutch_nm),max_abs_clutch)
								max_output_error = maxf(absf(actual-0.73*u),max_output_error)
								check(err <= 0.000001, "passive gear/coupling")
								check(absf(c.last_clutch_nm) <= 620.0*shift+1e-8, "clutch cap")
								check(c.omega >= 0.0 and is_finite(c.omega), "engine cannot reverse")
								check(slip*residual >= -1e-6 and absf(residual)<=absf(slip)+1e-8, "no overshoot")
								check(near(actual, u*0.73), "post-assist torque")
								check(near(ei*(c.omega-old_w), -dt*c.last_clutch_nm), "same engine reaction")
								if eta==1.0 and g!=0.0:
									check(near(actual, g*c.last_clutch_nm), "ideal gearbox reaction")
								if g==0.0 or shift==0.0:
									check(u==0.0 and near(c.omega, old_w),"disconnected")

func axles() -> void:
	for mode in 3:
		for delta: float in [-180.0,-1.0,0.0,1.0,180.0]:
			for axis: float in [-840.0,0.0,630.0]:
				for gear_sign: float in [-1.0,1.0]:
					var dt := 1.0/60
					var wi := 1.55
					var transfer := E.transfer(mode, axis, gear_sign, dt, 3.0, 3.0+delta, wi, 50.0, 0.26, 0.08)
					var left := 0.5*axis + transfer
					var right := 0.5*axis - transfer
					var enddiff := delta+dt*(right-left)/wi
					check(near(left+right,axis), "axle torque conserved")
					check(transfer*delta >= -1e-12 and enddiff*delta >= -1e-9, "no reverse overshoot")
					if mode==0: check(transfer==0.0, "open even with preload")
					if mode==1: check(absf(transfer)<=50.0+absf(axis)*(0.26 if axis*gear_sign>0 else 0.08)+1.0e-8, "LSD power/coast bound")
					if mode==2: check(near(enddiff,0.0), "locked unloaded pre-contact")

func split_contact() -> void:
	# After two independent contacts/brakes, only a driven locked axle is projected.
	# Split-mu surrogate external impulses, not a road test.
	for left: float in [-112.0,-3.0,0.0,2.0,88.0]:
		for right: float in [-126.0,-2.0,0.0,1.0,144.0]:
			var j := 1.55
			var x := E.spool_speed(left,right)
			check(near(j*(left+right),2.0*j*x),"spool momentum")
			var dissipated := 0.5*j*(left*left+right*right)-j*x*x
			check(dissipated >= -1e-10 and near(dissipated,0.25*j*(right-left)*(right-left)),"spool loses only differential energy")

func transients() -> void:
	var dt := 1.0/60
	var c := E.new()
	c.reset(900.0)
	for _i in 60:
		var net := E.net_torque(c.rpm_value(),1.0,330.0,42.0,6800.0)
		var u := c.predict(dt,0.0,0.0,0.0,0.32,1.55,net,720.0,0.9)
		check(c.commit(dt,u,u)==0.0,"neutral disconnect")
	check(c.rpm_value()>3000.0, "free rev increases independently")
	var before := c.rpm_value()
	var zero := c.predict(dt, 200.0, -13.0, 1.0, 0.21, 1.18, 0.0, 0.0, 0.9)
	check(c.commit(dt,zero,9000.0)==0.0 and near(before,c.rpm_value()),"shift gap cannot carry old torque")
	for g: float in [-12.0,12.0]:
		c.reset(3000.0)
		var wheels := 0.0
		for _i in 24:
			var u := c.predict(dt, wheels,g, 0.0,0.32,1.55,0.0,200.0,0.9)
			var actual := c.commit(dt,u,u)
			wheels += 0.5*actual*dt/1.55
		check(wheels*g>0 and c.rpm_value()<3000.0, "airborne signed transfer")
		c.reset(1000.0)
		var overrun := c.predict(dt,signf(g)*100.0,g,0.0,0.32,1.55,-4.0,720.0,0.9)
		check(overrun*g<0.0,"backdrive both directions")
		c.commit(dt,overrun,overrun)
		check(c.rpm_value()>1000.0,"wheel overrun drives flywheel")
	c.reset(1200)
	var requested := c.predict(dt,0,12,0,0.32,1.55,100.0,600.0,0.9)
	var wrong := c.commit(dt,requested, -10000.0)
	check(wrong==0 and near(c.omega,1200.0*TAU/60.0+dt*100.0/0.32),"blocked drive never drains engine")

func _init() -> void:
	grid()
	axles()
	split_contact()
	transients()
	print("P2_QA ", JSON.stringify({"checks": checks, "failures": failures, "max_passive_energy_increase_J": max_energy_increase, "max_clutch_abs_Nm_after_0.73_limit": max_abs_clutch, "max_output_error_Nm": max_output_error}))
	quit(0 if failures==0 else 1)
