"""Prepare a second isolated QA snapshot with continuous telemetry. No active game mutation."""
from pathlib import Path
import datetime,hashlib,json,os,re,shutil,sys,tempfile
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[3]
OLD=Path(r"C:\Users\isaev\AppData\Local\Temp\UNBOUND-Physics-AB-Desktop-20261229-003109-956434")
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def patch_file(path,pairs):
    s=path.read_text(encoding="utf-8")
    for a,b in pairs:
        assert s.count(a)==1,(str(path),a,s.count(a))
        s=s.replace(a,b)
    path.write_text(s,encoding="utf-8",newline="\n")
    return sha(path)
def ins_after(s,line,new):
    return (s,s)  # documentation helper, unused
def main():
    temp=Path(tempfile.gettempdir()).resolve();assert OLD.resolve().parent==temp
    root=temp/("UNBOUND-Physics-AB-Live-"+datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    root.mkdir();game=root/"godot"
    src=OLD/"snapshot/godot"
    assert (src/"project.godot").is_file() and (src/"qa_ab/PhysicsAB.gd").is_file()
    assert sha(src/"qa_ab/PhysicsAB.gd")==json.loads((OLD/"player-receipt.json").read_text(encoding="utf-8-sig"))["source_hash"].lower()
    shutil.copytree(src,game,ignore=shutil.ignore_patterns("*.log","*.apk","*.keystore","*.p12","*.jks","*.pem"))
    # Project-only version; player saves/profile are not in this copy.
    qa=game/"qa_ab"
    shutil.copyfile(HERE/"LiveTrace.gd",qa/"LiveTrace.gd")
    common=qa/"PhysicsAB.gd"
    hashes={}
    hashes["qa_ab/PhysicsAB.gd"]=patch_file(common,[
      ('var qa: Node' if False else 'var lab: Node','var lab: Node\nvar live_logger: Node'),
      ('\t_build_panel()\n','\t_build_panel()\n\tlive_logger=load("res://qa_ab/LiveTrace.gd").new()\n\tadd_child(live_logger)\n\tlive_logger.begin(self)\n'),
      ('\tscene.hud._layout()\n\t_after_load.call_deferred(scene)','\tscene.hud._layout()\n\tif is_instance_valid(live_logger): live_logger.attach(scene)\n\t_after_load.call_deferred(scene)')])
    lab=game/"lab/DrivingLab.gd"
    hashes["lab/DrivingLab.gd"]=patch_file(lab,[
      ('func _input(event: InputEvent) -> void:\n','func _input(event: InputEvent) -> void:\n\tif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_F8:\n\t\tvar physics_qa := get_node_or_null("/root/QAPhysicsAB")\n\t\tif physics_qa and physics_qa.live_logger:\n\t\t\tphysics_qa.live_logger.mark()\n\t\t\tget_viewport().set_input_as_handled()\n\t\t\treturn\n')])
    ctrl=game/"vehicles/unbound/core/VehicleController.gd"
    # Exact local-value taps. No recomputation of friction/differentials,
    # no change to torque, steering, assist logic, timesteps, or forces.
    pairs=[
      ('var counter_enabled := true','var qa_trace: Dictionary = {}\nvar qa_logger: Node\nvar counter_enabled := true'),
      ('func _ready() -> void:\n','func _ready() -> void:\n\tvar qa := get_node_or_null("/root/QAPhysicsAB")\n\tif qa: qa_logger=qa.live_logger\n'),
      ('\tesc_torque_cut = 0.0\n\t# Keep the gearbox','\tesc_torque_cut = 0.0\n\tqa_trace["neutral_or_engine_off"]=int(not engine_running or gear==0)\n\tqa_trace["hand_cut"]=int(handbrake>0.2)\n\tqa_trace["service_cut"]=int(service>0.05)\n\t# Keep the gearbox'),
      ('\tvar output := absf(axle) * spec.final_drive * 60 / TAU','\tvar output := absf(axle) * spec.final_drive * 60 / TAU\n\tqa_trace["axle_rad_s"]=axle\n\tqa_trace["axle_output_rpm"]=output\n\tqa_trace["supported"]=int(supported)'),
      ('\tvar hold_gear := shift_enabled and _slide_hold > 0.0 and speed > 6.0','\tvar hold_gear := shift_enabled and _slide_hold > 0.0 and speed > 6.0\n\tqa_trace["gear_hold"]=int(hold_gear)'),
      ('\tvar request := 0.0 if handbrake > 0.2 or service > 0.05 else drive','\tvar request := 0.0 if handbrake > 0.2 or service > 0.05 else drive\n\tqa_trace["request"]=request\n\tqa_trace["gear_ratio"]=ratio'),
      ('\tvar torque := spec.torque(rpm) * engine_demand * ratio * spec.final_drive * spec.efficiency','\tvar torque := spec.torque(rpm) * engine_demand * ratio * spec.final_drive * spec.efficiency\n\tqa_trace["clutch_proxy_rpm"]=clutch\n\tqa_trace["raw_torque"]=torque'),
      ('\tvar headroom := (spec.redline - output * ratio)','\tqa_trace["after_antistall"]=torque\n\tvar headroom := (spec.redline - output * ratio)'),
      ('\ttorque = minf(torque, maxf(0.0, resistance + 2.0 * spec.wheel_inertia * headroom / dt))','\tqa_trace["limiter_headroom"]=headroom\n\tqa_trace["limiter_resistance"]=resistance\n\tqa_trace["limiter_cap"]=maxf(0.0, resistance + 2.0 * spec.wheel_inertia * headroom / dt)\n\ttorque = minf(torque, maxf(0.0, resistance + 2.0 * spec.wheel_inertia * headroom / dt))\n\tqa_trace["after_rev"]=torque'),
      ('\ttraction_control = false\n\tif handbrake > 0.2:','\tqa_trace["after_reverse"]=torque\n\ttraction_control = false\n\tif handbrake > 0.2:'),
      ('\tif start_enabled and torque > 0:','\tqa_trace["before_launch"]=torque\n\tif start_enabled and torque > 0:'),
      ('\t\ttorque = lerpf(minf(torque, launch_limit), torque, engagement)','\t\tqa_trace["launch_limit"]=launch_limit\n\t\tqa_trace["launch_engagement"]=engagement\n\t\ttorque = lerpf(minf(torque, launch_limit), torque, engagement)\n\tqa_trace["after_launch"]=torque'),
      ('\t\tesc_torque_cut = 0.96 * slide * moving * get_assist_strength("esc")','\t\tqa_trace["esc_rear_slip"]=rear_slip\n\t\tqa_trace["esc_slide"]=slide\n\t\tqa_trace["esc_moving"]=moving\n\t\tesc_torque_cut = 0.96 * slide * moving * get_assist_strength("esc")'),
      ('\tif tcs_enabled and torque > 0:','\tqa_trace["after_esc"]=torque\n\tif tcs_enabled and torque > 0:'),
      ('\t\ttraction_control = torque > capacity\n\t\ttorque = minf(torque, capacity)','\t\tqa_trace["tcs_split"]=split\n\t\tqa_trace["tcs_cap"]=capacity\n\t\ttraction_control = torque > capacity\n\t\ttorque = minf(torque, capacity)\n\tqa_trace["after_tcs"]=torque'),
      ('\tvar output_torque := (torque - drag) * signi(gear)','\tvar output_torque := (torque - drag) * signi(gear)\n\tqa_trace["engine_drag"]=drag\n\tqa_trace["output_torque"]=output_torque'),
      ('\treturn previous * outgoing + output_torque * incoming','\tqa_trace["shift_incoming"]=incoming\n\tqa_trace["shift_outgoing"]=outgoing\n\tqa_trace["shift_previous"]=previous\n\treturn previous * outgoing + output_torque * incoming'),
      ('\tvar lock := deg_to_rad(spec.steering_deg)\n\tvar max_angle := lock','\tvar lock := deg_to_rad(spec.steering_deg)\n\tqa_trace["lock"]=lock\n\tvar max_angle := lock'),
      ('\t\tmax_angle = steering_grip.update(dt, speed, steer, beta, lock, falloff, wheels[0], wheels[1])','\t\tmax_angle = steering_grip.update(dt, speed, steer, beta, lock, falloff, wheels[0], wheels[1])\n\t\tqa_trace["falloff"]=falloff\n\tqa_trace["limit_before_counter"]=max_angle'),
      ('\tvar counter_gain := get_assist_strength("counter") if p3_counter_strength and counter_enabled else 1.0','\tvar counter_gain := get_assist_strength("counter") if p3_counter_strength and counter_enabled else 1.0\n\tqa_trace["slide"]=slide\n\tqa_trace["assist_unclamped"]=assist\n\tqa_trace["counter_gain"]=counter_gain'),
      ('\tvar target := clampf(steer * max_angle + correction + align, -lock, lock)','\tvar target := clampf(steer * max_angle + correction + align, -lock, lock)\n\tqa_trace["caster"]=align\n\tqa_trace["rack_target_initial"]=target'),
      ('\tsteering = move_toward(steering, target, dt * rate * float(mode_profile.rack_rate))','\tqa_trace["rack_target_final"]=target\n\tqa_trace["rack_rate"]=rate*float(mode_profile.rack_rate)\n\tqa_trace["rack_response"]=response\n\tqa_trace["rack_return_gain"]=steering_rack.return_gain\n\tqa_trace["steering_reserve"]=steering_grip._reserve\n\tqa_trace["steering_scrub"]=steering_grip._scrub\n\tqa_trace["steering_transfer"]=steering_grip._transfer\n\tsteering = move_toward(steering, target, dt * rate * float(mode_profile.rack_rate))'),
      ('\tvar threshold := float(mode_profile.esc_threshold)\n\tstability =','\tvar threshold := float(mode_profile.esc_threshold)\n\tqa_trace["esc_yaw_limit"]=yaw_limit\n\tqa_trace["esc_yaw_error"]=yaw_error\n\tqa_trace["esc_threshold"]=threshold\n\tstability ='),
      ('\tif wheels.is_empty():\n\t\treturn\n\t# Jolt can integrate','\tif wheels.is_empty():\n\t\treturn\n\tqa_trace.clear()\n\tqa_trace["reset"]=int(pending_reset!=null)\n\t# Jolt can integrate'),
      ('\tvar esc_wheel := _stability_wheel(speed, yaw, curvature, available)','\tvar esc_wheel := _stability_wheel(speed, yaw, curvature, available)\n\tqa_trace["support_sum"]=available\n\tqa_trace["esc_wheel"]=esc_wheel'),
      ('\tbrake_system.update(dt, service, handbrake, speed, beta, drive_mode, int(parking_enabled))','\tqa_trace["final_torque"]=torque\n\tqa_trace["opposing"]=int(opposing)\n\tbrake_system.update(dt, service, handbrake, speed, beta, drive_mode, int(parking_enabled))'),
      ('\tfor i in 4:\n\t\tvar wheel := wheels[i]\n\t\tvar diff := front_diff','\tqa_trace["front_torque"]=front\n\tqa_trace["rear_torque"]=rear\n\tqa_trace["front_diff"]=front_diff\n\tqa_trace["rear_diff"]=rear_diff\n\tqa_trace["brake_bias"]=bias\n\tfor i in 4:\n\t\tvar wheel := wheels[i]\n\t\tvar diff := front_diff'),
      ('\t\tif (front if i < 2 else rear) != 0.0:\n','\t\tvar qa_prefix:String=["FL","FR","RL","RR"][i]\n\t\tvar qa_base:float=stopping\n\t\tqa_trace[qa_prefix+"_base"]=qa_base\n\t\tif (front if i < 2 else rear) != 0.0:\n'),
      ('\t\tif i == esc_wheel:\n\t\t\tstopping += absf(stability) * 1150','\t\tvar qa_before_esc:float=stopping\n\t\tqa_trace[qa_prefix+"_tcs"]=qa_before_esc-qa_base\n\t\tif i == esc_wheel:\n\t\t\tstopping += absf(stability) * 1150\n\t\tqa_trace[qa_prefix+"_esc"]=stopping-qa_before_esc'),
      ('\tstate.apply_central_force(-v * v.length() * spec.drag)','\tstate.apply_central_force(-v * v.length() * spec.drag)\n\tif is_instance_valid(qa_logger): qa_logger.capture(self,state,qa_trace)')]
    hashes["vehicles/unbound/core/VehicleController.gd"]=patch_file(ctrl,pairs)
    driver=game/"vehicles/unbound/core/DriverInput.gd"
    old='''\tvar left := Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or (held_mask & 1)!=0
\tvar right := Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or (held_mask & 2)!=0
\tvar target := float(right) - float(left)
\tvar precise := steering_finger >= 0
\tif precise:
\t\ttarget = analog
\tvar gas := float(Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or (held_mask & 4)!=0)
\tvar stop := float(Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or (held_mask & 8)!=0)
\tvar park := float(Input.is_key_pressed(KEY_SPACE) or (held_mask & 16)!=0)'''
    new='''\tvar key_left := Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
\tvar key_right := Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
\tvar left := key_left or (held_mask & 1)!=0
\tvar right := key_right or (held_mask & 2)!=0
\tvar target := float(right) - float(left)
\tqa_input["target_pre_pad"]=target
\tqa_input["raw_left"]=int(key_left)
\tqa_input["raw_right"]=int(key_right)
\tvar precise := steering_finger >= 0
\tif precise:
\t\ttarget = analog
\tvar key_gas := Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
\tvar key_brake := Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
\tvar key_hand := Input.is_key_pressed(KEY_SPACE)
\tvar gas := float(key_gas or (held_mask & 4)!=0)
\tvar stop := float(key_brake or (held_mask & 8)!=0)
\tvar park := float(key_hand or (held_mask & 16)!=0)
\tqa_input["raw_key_gas"]=int(key_gas)
\tqa_input["raw_key_brake"]=int(key_brake)
\tqa_input["raw_key_hand"]=int(key_hand)
\tqa_input["touch_mask"]=held_mask
\tqa_input["touch_active"]=int(precise)
\tqa_input["touch_axis"]=analog
\tqa_input["pad_present"]=int(pad>=0)
\tvar qa_source := int(key_left or key_right or key_gas or key_brake or key_hand) + 2*int(precise or held_mask!=0)'''
    hashes["vehicles/unbound/core/DriverInput.gd"]=patch_file(driver,[
      ('var steer := 0.0','var steer := 0.0\nvar qa_input: Dictionary = {}'),
      ('func _clear() -> void:\n','func _clear() -> void:\n\tqa_input.clear()\n'),
      ('\treturn clampf((Input.get_joy_axis(pad, axis) - trigger_zone) / (1.0 - trigger_zone), 0.0, 1.0)','\tvar raw := Input.get_joy_axis(pad,axis)\n\tqa_input["pad_raw_rt" if axis==JOY_AXIS_TRIGGER_RIGHT else "pad_raw_lt"]=raw\n\treturn clampf((raw - trigger_zone) / (1.0 - trigger_zone), 0.0, 1.0)'),
      ('func _physics_process(dt: float) -> void:\n\tif not enabled','func _physics_process(dt: float) -> void:\n\tqa_input.clear()\n\tqa_input["input_tick"]=Engine.get_physics_frames()\n\tqa_input["enabled"]=int(enabled)\n\tqa_input["focused"]=int(focused)\n\tif not enabled'),
      (old,new),
      ('\t\tvar axis := _axis_value(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), deadzone)','\t\tvar raw_axis := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)\n\t\tvar axis := _axis_value(raw_axis, deadzone)\n\t\tqa_input["pad_raw_axis"]=raw_axis\n\t\tqa_input["pad_axis_after_deadzone"]=axis'),
      ('\t\t\ttarget = axis\n\t\t_pad_steering','\t\t\ttarget = axis\n\t\t\tqa_source |= 4\n\t\t_pad_steering'),
      ('\t\tgas = maxf(gas, _pedal(JOY_AXIS_TRIGGER_RIGHT))\n\t\tstop = maxf(stop, _pedal(JOY_AXIS_TRIGGER_LEFT))','\t\tvar qa_pre_gas:=gas\n\t\tvar qa_pre_stop:=stop\n\t\tvar qa_pre_park:=park\n\t\tgas = maxf(gas, _pedal(JOY_AXIS_TRIGGER_RIGHT))\n\t\tstop = maxf(stop, _pedal(JOY_AXIS_TRIGGER_LEFT))'),
      ('\t\tpark = maxf(park, float(Input.is_joy_button_pressed(pad, JOY_BUTTON_A)))\n\tif not released:','\t\tpark = maxf(park, float(Input.is_joy_button_pressed(pad, JOY_BUTTON_A)))\n\t\tif gas>qa_pre_gas or stop>qa_pre_stop or park>qa_pre_park or qa_input.get("pad_raw_rt",0.0)>trigger_zone or qa_input.get("pad_raw_lt",0.0)>trigger_zone: qa_source |= 8\n\tqa_input["precise"]=int(precise)\n\tqa_input["source_mask"]=qa_source\n\tqa_input["target_after_devices"]=target\n\tqa_input["gas_after_devices"]=gas\n\tqa_input["brake_after_devices"]=stop\n\tqa_input["hand_after_devices"]=park\n\tqa_input["neutral_gate"]=int(not released)\n\tif not released:'),
      ('\tvar blend := _speed_blend()','\tvar blend := _speed_blend()\n\tqa_input["speed_blend"]=blend'),
      ('\t\tsteer = _digital_steer(target, dt, blend)\n\tif command_sink.is_valid():','\t\tsteer = _digital_steer(target, dt, blend)\n\tqa_input["sent_steer"]=steer\n\tif command_sink.is_valid():')])
    hashes["qa_ab/LiveTrace.gd"]=sha(qa/"LiveTrace.gd")
    record={"source_snapshot":str(src),"project":str(game),"root":str(root),"instrumentation_sha256":hashes,"scope":"separate QA snapshot only; no main or active game's files written"}
    (root/"prepare-receipt.json").write_text(json.dumps(record,indent=2),encoding="utf-8")
    (HERE/"prepared.json").write_text(json.dumps(record,indent=2),encoding="utf-8")
    print(json.dumps(record),flush=True)
if __name__=="__main__":main()
