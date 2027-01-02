extends Control

const Models := preload("PadModels.gd")
const Print := preload("res://lab/SettingsPrint.gd")
const INK := Print.INK
const PAPER := Print.PAPER
const ORANGE := Print.ORANGE
const CANVAS := Vector2(660, 390)
const LT := 100 + JOY_AXIS_TRIGGER_LEFT
const RT := 100 + JOY_AXIS_TRIGGER_RIGHT

var _family := "Generic"
var _labels := {}
var _selected := -1
var _live := -1
var _rear := false
var held := {}
var sticks := Vector4.ZERO
var pressure := Vector2.ZERO
var probing := false

func set_signals(buttons:Dictionary, axes:Vector4, triggers:Vector2, testing:bool) -> void:
	if held == buttons and axes == sticks and triggers == pressure and testing == probing: return
	if held != buttons: held = buttons.duplicate()
	sticks = axes
	pressure = triggers
	probing = testing
	queue_redraw()

func update_view(family: String, labels: Dictionary, selected: int, live: int, rear: bool) -> void:
	_family = family
	_labels = labels
	_selected = selected
	_live = live
	_rear = rear and Models.rear_count(family) > 0
	mouse_filter = MOUSE_FILTER_IGNORE
	queue_redraw()

static func glyph(family: String, code: int) -> String:
	var ps := family in ["PlayStation","Edge"]
	var ns := family in ["Nintendo","Switch2"]
	match code:
		JOY_BUTTON_A: return "×" if ps else ("B" if ns else "A")
		JOY_BUTTON_B: return "○" if ps else ("A" if ns else "B")
		JOY_BUTTON_X: return "□" if ps else ("Y" if ns else "X")
		JOY_BUTTON_Y: return "△" if ps else ("X" if ns else "Y")
		JOY_BUTTON_BACK: return "Create" if ps else ("−" if ns else "View")
		JOY_BUTTON_START: return "Options" if ps else ("+" if ns else "Menu")
		JOY_BUTTON_GUIDE: return "PS" if ps else ("Home" if ns else "Guide")
		JOY_BUTTON_MISC1: return "Capture" if ns else "Share"
		JOY_BUTTON_TOUCHPAD: return "Touch"
		JOY_BUTTON_LEFT_STICK: return "L3" if ps else "LS"
		JOY_BUTTON_RIGHT_STICK: return "R3" if ps else "RS"
		JOY_BUTTON_LEFT_SHOULDER: return "L1" if ps else ("L" if ns else "LB")
		JOY_BUTTON_RIGHT_SHOULDER: return "R1" if ps else ("R" if ns else "RB")
		LT: return "L2" if ps else ("ZL" if ns else "LT")
		RT: return "R2" if ps else ("ZR" if ns else "RT")
		JOY_BUTTON_DPAD_UP: return "↑"
		JOY_BUTTON_DPAD_DOWN: return "↓"
		JOY_BUTTON_DPAD_LEFT: return "←"
		JOY_BUTTON_DPAD_RIGHT: return "→"
		JOY_BUTTON_PADDLE1, JOY_BUTTON_PADDLE2, JOY_BUTTON_PADDLE3, JOY_BUTTON_PADDLE4:
			return Models.extra_name(family,code)
		100 + JOY_AXIS_LEFT_X: return "LX"
		100 + JOY_AXIS_LEFT_Y: return "LY"
		100 + JOY_AXIS_RIGHT_X: return "RX"
		100 + JOY_AXIS_RIGHT_Y: return "RY"
	return ""

func _hot(code: int) -> bool:
	if held.has(code): return true
	if code == LT and pressure.x > 0.01: return true
	if code == RT and pressure.y > 0.01: return true
	if code >= 100 and code < 104 and absf(sticks[code-100]) > 0.025: return true
	return not probing and code == _selected

func _text(at: Vector2, value: String, width: int, px: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := Print.Fonts.font()
	while px > 10 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	var baseline := at.y + (font.get_ascent(px) - font.get_descent(px)) * 0.5
	draw_string(font, Vector2(at.x - width * 0.5, baseline), value, align, width, px, color)

const FACE := Color("292825")
const GRIP := Color("201f1d")
const LINE := Color("989187")
const FAINT := Color("544f48")

func _disc(p: Vector2, r: float, fill: Color, edge: Color, stroke := 1.4) -> void:
	draw_circle(p,r,fill,true,-1,true)
	draw_circle(p,r,edge,false,stroke,true)

func _shape(points: PackedVector2Array, fill: Color, edge: Color, stroke := 1.5) -> void:
	draw_colored_polygon(points,fill)
	points.append(points[0])
	draw_polyline(points,edge,stroke,true)

func _curve(path: PackedVector2Array, a: Vector2, b: Vector2, end: Vector2) -> void:
	var start := path[-1]
	for i in range(1,21):
		path.append(start.bezier_interpolate(a,b,end,i/20.0))

func _mirror(path: PackedVector2Array) -> PackedVector2Array:
	var result := path.duplicate()
	for i in range(path.size()-2,0,-1):
		result.append(path[i]*Vector2(-1,1))
	return result

func _shell() -> void:
	var ps := _family in ["PlayStation","Edge"]
	var ns := _family in ["Nintendo","Switch2"]
	var xbox := _family in ["Xbox","Elite"]
	# Separate mirrored cubic profiles. The waist and shoulder span define each silhouette.
	var half := PackedVector2Array()
	if ps:
		half.append(Vector2(0,81))
		_curve(half,Vector2(66,81),Vector2(123,58),Vector2(146,109))
		_curve(half,Vector2(169,162),Vector2(190,273),Vector2(166,297))
		_curve(half,Vector2(143,318),Vector2(128,251),Vector2(105,239))
		_curve(half,Vector2(82,219),Vector2(76,254),Vector2(37,237))
		_curve(half,Vector2(23,231),Vector2(11,231),Vector2(0,231))
	elif ns:
		half.append(Vector2(0,86))
		_curve(half,Vector2(89,86),Vector2(136,60),Vector2(155,132))
		_curve(half,Vector2(172,196),Vector2(192,271),Vector2(153,287))
		_curve(half,Vector2(126,298),Vector2(115,255),Vector2(94,248))
		_curve(half,Vector2(75,242),Vector2(40,246),Vector2(0,246))
	elif xbox:
		half.append(Vector2(0,81))
		_curve(half,Vector2(38,81),Vector2(60,77),Vector2(92,78))
		_curve(half,Vector2(142,79),Vector2(150,112),Vector2(163,157))
		_curve(half,Vector2(181,218),Vector2(194,271),Vector2(165,292))
		_curve(half,Vector2(132,316),Vector2(120,244),Vector2(77,244))
		_curve(half,Vector2(46,244),Vector2(21,245),Vector2(0,245))
	else:
		half.append(Vector2(0,85))
		_curve(half,Vector2(81,85),Vector2(142,56),Vector2(159,133))
		_curve(half,Vector2(174,201),Vector2(196,286),Vector2(155,294))
		_curve(half,Vector2(122,301),Vector2(121,252),Vector2(84,252))
		_curve(half,Vector2(55,252),Vector2(25,249),Vector2(0,249))
	var outline := _mirror(half)
	_shape(outline,Color("d9cdbd") if ps else GRIP,PAPER,2.4)
	if ps and not _rear:
		var insert := PackedVector2Array([Vector2(0,83),Vector2(58,81)])
		_curve(insert,Vector2(67,121),Vector2(41,162),Vector2(107,177))
		_curve(insert,Vector2(145,186),Vector2(146,267),Vector2(160,295))
		_curve(insert,Vector2(145,298),Vector2(133,256),Vector2(105,236))
		_curve(insert,Vector2(79,217),Vector2(69,247),Vector2(40,234))
		_curve(insert,Vector2(25,228),Vector2(15,228),Vector2(0,228))
		_shape(_mirror(insert),GRIP,INK,2)
	elif not ps:
		var plate := PackedVector2Array([Vector2(0,87 if ns else 83)])
		_curve(plate,Vector2(59,plate[0].y),Vector2(101,65),Vector2(131,94))
		_curve(plate,Vector2(161,123),Vector2(151,168),Vector2(134,189))
		_curve(plate,Vector2(108,221),Vector2(92,232),Vector2(76,242))
		_curve(plate,Vector2(55,242),Vector2(30,242),Vector2(0,242))
		_shape(_mirror(plate),FACE,FAINT,1.3)
		for s in [-1,1]:
			for i in 12:
				for j in 5:
					var p := Vector2(s*(126+j*6+i*1.25),201+i*6)
					draw_circle(p,1.05 if _family == "Elite" else 0.7,FAINT,true,-1,true)
	outline.append(outline[0])
	draw_polyline(outline,PAPER,2,true)

func _lead(code: int, side: int, row: int, start: Vector2, bend: Vector2) -> void:
	var label := str(_labels.get(code,""))
	if label.is_empty(): return
	var hot := _hot(code)
	var end := Vector2(side*191,row)
	var color := ORANGE if hot else LINE
	var route := PackedVector2Array([start])
	if start != bend: route.append(bend)
	route.append(end)
	draw_polyline(route,INK,4.2,true)
	draw_polyline(route,color,2.3 if hot else 1.25,true)
	draw_circle(end,3 if hot else 2,color,true,-1,true)
	_text(Vector2(side*258,row),label,118,15,ORANGE if hot else PAPER,
		HORIZONTAL_ALIGNMENT_LEFT if side>0 else HORIZONTAL_ALIGNMENT_RIGHT)

func _shoulders(s: int) -> void:
	var left := s > 0 if _rear else s < 0
	var ps := _family in ["PlayStation","Edge"]
	var trigger := LT if left else RT
	var bumper := JOY_BUTTON_LEFT_SHOULDER if left else JOY_BUTTON_RIGHT_SHOULDER
	var amount := pressure.x if left else pressure.y
	var center := 110 if ps else 97
	for code in [trigger,bumper]:
		var upper: bool = code == trigger
		var row := 42 if upper else 68
		var path := PackedVector2Array()
		if upper:
			var w := 24 if ps else 21
			var top := 26.0 + amount * 10
			path.append(Vector2(center-w,58))
			_curve(path,Vector2(center-w,top+3),Vector2(center-w+4,top),Vector2(center,top))
			_curve(path,Vector2(center+w-6,top),Vector2(center+w,top+5),Vector2(center+w,59))
			_curve(path,Vector2(center+8,54),Vector2(center-12,54),path[0])
		else:
			path.append(Vector2(72 if ps else 50,87 if _family in ["Nintendo","Switch2"] else 80))
			path.append(Vector2(78 if ps else 61,61))
			_curve(path,Vector2(94,51),Vector2(130,53),Vector2(137,90))
			var base := 83 if _family in ["Nintendo","Switch2"] else 76
			_curve(path,Vector2(119,base),Vector2(91,base),path[0])
		path.remove_at(path.size()-1)
		for j in path.size(): path[j].x *= s
		_lead(code,s,row,Vector2(center*s,row),Vector2(149*s,row))
		var fill := FACE.lerp(ORANGE,amount*.65) if upper else (ORANGE if _hot(code) else FACE)
		_shape(path,fill,ORANGE if _hot(code) else PAPER)
		_text(Vector2(center*s,row+(amount*5 if upper else 0)),glyph(_family,code),36,13,PAPER)
		if upper and amount > 0:
			var origin := Vector2(138*s,53)
			draw_line(origin,origin+Vector2(46*s,0),FAINT,4,true)
			draw_line(origin,origin+Vector2(46*s*amount,0),ORANGE,4,true)

func _axis(side:int) -> Vector2:
	return (Vector2(sticks.x,sticks.y) if side < 0 else Vector2(sticks.z,sticks.w)).limit_length()

func _meters() -> void:
	for i in 4:
		var amount:float = [pressure.x,_axis(-1).length(),_axis(1).length(),pressure.y][i]
		var code:int = [LT,JOY_BUTTON_LEFT_STICK,JOY_BUTTON_RIGHT_STICK,RT][i]
		var x := -312+i*161
		_text(Vector2(x+71,358),glyph(_family,code),142,15,PAPER,HORIZONTAL_ALIGNMENT_LEFT)
		_text(Vector2(x+71,358),"%d %%" % roundi(amount*100),142,15,ORANGE if amount>0.01 else LINE,HORIZONTAL_ALIGNMENT_RIGHT)
		if i in [1,2]:
			var center := Vector2(x+60,357)
			var direction := _axis(-1 if i==1 else 1)
			_disc(center,13,GRIP,LINE,1)
			draw_line(center-Vector2(11,0),center+Vector2(11,0),FAINT,1)
			draw_line(center-Vector2(0,11),center+Vector2(0,11),FAINT,1)
			draw_circle(center+direction*10,3.3,ORANGE if amount>.01 else PAPER,true,-1,true)
		for tick in 20:
			var segment := Rect2(x+tick*7.2,375,5.6,7)
			draw_rect(segment,FAINT)
			segment.size.x *= clampf(amount*20-tick,0,1)
			if segment.size.x > 0: draw_rect(segment,ORANGE)

func _stick(s: int, low: bool) -> void:
	var at := Vector2(54*s,198 if _family in ["PlayStation","Edge"] else 201) if low else Vector2(104*s,140)
	var press := JOY_BUTTON_LEFT_STICK if s < 0 else JOY_BUTTON_RIGHT_STICK
	var axis := 100 + (JOY_AXIS_LEFT_X if s < 0 else JOY_AXIS_RIGHT_X)
	var rows := [225,257,287] if low else [114,146,176]
	for i in 3:
		var code: int = [axis,press,axis+1][i]
		_lead(code,s,rows[i],at+Vector2(0,(i-1)*21),Vector2(s*(132 if low else 153),rows[i]))
	var hot := _hot(press) or _hot(axis) or _hot(axis+1)
	_disc(at,32,INK,ORANGE if hot else LINE,1.6)
	var movement := _axis(s)
	if movement.length() > .025:
		var angle := movement.angle()
		var span := .12 + .48*movement.length()
		draw_arc(at,35,angle-span,angle+span,24,ORANGE,4,true)
		var unit := movement.normalized()
		var normal := unit.orthogonal()*5
		draw_colored_polygon([at+unit*42,at+unit*34-normal,at+unit*34+normal],ORANGE)
	at += movement*11
	_disc(at,24,FACE,ORANGE if hot else PAPER,2)
	for i in 32:
		var v := Vector2.from_angle(i*TAU/32)
		draw_line(at+v*20,at+v*23,LINE,1,true)
	_disc(at,17,ORANGE if _hot(press) else GRIP,FAINT)
	_text(at,glyph(_family,press),33,13,INK if _hot(press) else PAPER)

func _face_button(code: int, at: Vector2) -> void:
	var hot := _hot(code)
	var ink := INK if held.has(code) else (ORANGE if hot else PAPER)
	if held.has(code): draw_circle(at,17,ORANGE,false,2,true)
	_disc(at,13.5,ORANGE if held.has(code) else INK,ORANGE if hot else PAPER,2.4 if hot else 1.6)
	var caption := glyph(_family,code)
	match caption:
		"○": draw_circle(at,5.6,ink,false,1.8,true)
		"□": draw_rect(Rect2(at-Vector2(5,5),Vector2(10,10)),ink,false,1.8,true)
		"△":
			var top := at+Vector2(0,-6)
			draw_polyline([top,at+Vector2(6,4),at+Vector2(-6,4),top],ink,1.8,true)
		"×":
			for x in [-1,1]:
				var v := Vector2(4.5*x,4.5)
				draw_line(at-v,at+v,ink,2,true)
		_: _text(at,caption,24,16,ink)

func _cluster(s: int, low: bool) -> void:
	var at := Vector2(56*s,201) if low else Vector2(108*s,135 if _family in ["PlayStation","Edge"] else 140)
	var codes := [JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_DPAD_RIGHT] if s<0 else [JOY_BUTTON_Y,JOY_BUTTON_B,JOY_BUTTON_A,JOY_BUTTON_X]
	var rows := [201,230,260,293] if low else [106,140,172,198]
	var dirs := [Vector2.UP,Vector2(s,0),Vector2.DOWN,Vector2(-s,0)]
	for i in 4:
		var p: Vector2 = at+dirs[i]*(20 if s<0 else 28)
		var elbow := Vector2(s*(124 if low else 152),rows[i])
		if i == 3:
			elbow.x = p.x if low else s*94
		_lead(codes[i],s,rows[i],p,elbow)
	if s > 0:
		for i in 4: _face_button(codes[i],at+dirs[i]*28)
		return
	if _family in ["Nintendo","Switch2","Generic","Other2","Other4"]:
		var cross := PackedVector2Array()
		for i in 4:
			var v := Vector2.UP.rotated(i*PI/2)
			var n := -v.orthogonal()
			cross.append(at+v*10-n*10)
			cross.append(at+v*30-n*10)
			cross.append(at+v*30+n*10)
		_shape(cross,INK,PAPER,1.8)
		for i in 4:
			var v: Vector2 = dirs[i]
			var n := v.orthogonal()
			draw_colored_polygon([at+v*25,at+v*15-n*6,at+v*15+n*6],ORANGE if _hot(codes[i]) else PAPER)
		return
	if _family == "Elite":
		var rim := PackedVector2Array()
		for i in 16: rim.append(at+Vector2.from_angle((i+.5)*TAU/16)*33)
		_shape(rim,LINE,PAPER)
		for i in 8:
			var v := Vector2.from_angle(i*TAU/8)
			var tone := Color("65605b") if i%2 else GRIP
			for j in 4:
				if _hot(codes[j]) and v.dot(dirs[j]) > .99: tone = ORANGE
			_shape([at,at+v.rotated(-PI/8)*31,at+v.rotated(PI/8)*31],tone,LINE,1)
		_disc(at,12,FACE,LINE)
		return
	if _family in ["Xbox"]:
		_disc(at,33,INK,LINE)
		for i in 8:
			var v := Vector2.from_angle(i*TAU/8)
			var n:= v.orthogonal()
			var hot := false
			for j in 4:
				if _hot(codes[j]) and v.dot(dirs[j])>.99: hot = true
			_shape([at+v*12-n*5,at+v*29-n*12,at+v*29+n*12,at+v*12+n*5],ORANGE if hot else (FACE if i%2 else FAINT),LINE,1)
		_disc(at,12,FACE,LINE)
		return
	_disc(at,33,INK,LINE)
	for i in 4:
		var v: Vector2 = dirs[i]
		var n := v.orthogonal()
		var hot := _hot(codes[i])
		_shape([at+v*3,at+v*12-n*9,at+v*26-n*9,at+v*26+n*9,at+v*12+n*9],
			ORANGE if hot else FACE,ORANGE if hot else PAPER,1.3)
		draw_colored_polygon([at+v*22,at+v*17-n*3,at+v*17+n*3],INK if hot else PAPER)

func _center() -> void:
	if _family in ["Xbox","Elite"]:
		var brow := PackedVector2Array([Vector2(0,82),Vector2(87,79)])
		_curve(brow,Vector2(44,81),Vector2(45,116),Vector2(17,117))
		brow.append(Vector2(0,117))
		_shape(_mirror(brow),GRIP,FAINT)
	var ps := _family in ["PlayStation","Edge"]
	for s in [-1,1]:
		var code := JOY_BUTTON_BACK if s < 0 else JOY_BUTTON_START
		var p := Vector2(s*(65 if ps else 42),112 if ps else 132)
		_lead(code,s,22,p,Vector2(p.x,22))
		if ps:
			draw_line(p-Vector2(0,5),p+Vector2(0,5),PAPER,10,true)
			for offset in [-5,5]: draw_circle(p+Vector2(0,offset),5,PAPER,true,-1,true)
			draw_line(p-Vector2(0,6),p+Vector2(0,6),ORANGE if _hot(code) else INK,6,true)
			continue
		_disc(p,10,ORANGE if _hot(code) else INK,PAPER)
		if _family in ["Nintendo","Switch2"]:
			_text(p,glyph(_family,code),20,17,PAPER)
			continue
		if s < 0:
			for offset in [Vector2(-2,-2),Vector2(2,2)]:
				draw_rect(Rect2(p+offset-Vector2(4,3),Vector2(8,6)),PAPER,false,1.3,true)
		else:
			for y in [-4,0,4]: draw_line(p+Vector2(-5,y),p+Vector2(5,y),PAPER,1.5,true)
	if ps or _labels.has(JOY_BUTTON_TOUCHPAD) or _hot(JOY_BUTTON_TOUCHPAD):
		_lead(JOY_BUTTON_TOUCHPAD,1,326,Vector2(17,145),Vector2(17,326))
		var touch := PackedVector2Array([Vector2(0,86),Vector2(52,86)])
		_curve(touch,Vector2(58,86),Vector2(49,121),Vector2(44,138))
		_curve(touch,Vector2(42,146),Vector2(34,146),Vector2(0,146))
		_shape(_mirror(touch),ORANGE if _hot(JOY_BUTTON_TOUCHPAD) else FACE,PAPER)
		for j in 3:
			draw_line(Vector2(-9+j*6,186),Vector2(-5+j*6,186),LINE,2,true)
		for i in 9:
			for j in 4: draw_circle(Vector2(-24+6*i,116+6*j),0.8,LINE)
	if _labels.has(JOY_BUTTON_MISC1) or _hot(JOY_BUTTON_MISC1):
		_lead(JOY_BUTTON_MISC1,-1,326,Vector2(-16,192),Vector2(-16,326))
		_disc(Vector2(-16,192),8,ORANGE if _hot(JOY_BUTTON_MISC1) else INK,PAPER)
	var guide := JOY_BUTTON_GUIDE
	var pos := Vector2(0,164 if ps or _labels.has(JOY_BUTTON_TOUCHPAD) or _hot(JOY_BUTTON_TOUCHPAD) else 101)
	if _family in ["Nintendo","Switch2"]:
		pos = Vector2(26,155)
		_disc(Vector2(-26,155),10,INK,LINE)
		draw_rect(Rect2(-31,150,10,10),PAPER,false,1.3,true)
	_disc(pos,12,ORANGE if _hot(guide) else PAPER,INK)
	if ps:
		_text(pos,"PS",24,13,INK)
	elif _family in ["Xbox","Elite"]:
		for s in [-1,1]:
			var line := PackedVector2Array([pos+Vector2(-8*s,8)])
			_curve(line,pos+Vector2(-6*s,-1),pos+Vector2(3*s,-8),pos+Vector2(9*s,-9))
			draw_polyline(line,INK,3,true)
	else:
		if _family in ["Nintendo","Switch2"]:
			_shape([pos+Vector2(-7,0),pos+Vector2(0,-7),pos+Vector2(7,0),pos+Vector2(5,0),pos+Vector2(5,6),pos+Vector2(-5,6),pos+Vector2(-5,0)],INK,INK,1)
		else: _text(pos,"U",24,18,INK)
	if _family == "Elite":
		_disc(Vector2(0,146),7,INK,LINE)
		for i in 3:
			draw_line(Vector2(-6,160+5*i),Vector2(6,160+5*i),LINE,2,true)
	elif _family == "Edge":
		for s in [-1,1]:
			var code := JOY_BUTTON_PADDLE3 if s>0 else JOY_BUTTON_PADDLE4
			var fn := Vector2(s*54,240)
			_lead(code,s,315,fn,Vector2(s*57,315))
			_shape([fn+Vector2(-13,-12),fn+Vector2(13,-12),fn+Vector2(10,9),fn+Vector2(-10,9)],ORANGE if _hot(code) else INK,PAPER)
			_text(fn,"Fn",22,12,PAPER)

func _back() -> void:
	var count := Models.rear_count(_family)
	var elite := _family == "Elite"
	var edge := _family == "Edge"
	if elite:
		_shape(_mirror([Vector2(0,100),Vector2(60,100),Vector2(53,155),Vector2(0,155)]),GRIP,FAINT)
		for i in 3: _disc(Vector2(-7+i*7,135),1.6,LINE,LINE,1)
	if edge:
		_shape(_mirror([Vector2(0,88),Vector2(59,88),Vector2(64,144),Vector2(40,190),Vector2(0,190)]),GRIP,FAINT)
		draw_line(Vector2(-19,172),Vector2(19,172),LINE,4,true)
	for s in [-1,1]:
		if edge or elite:
			var stop := Vector2(128*s,113)
			draw_line(stop,stop+Vector2(0,21),INK,9,true)
			for j in 3: draw_line(stop+Vector2(-4,j*10),stop+Vector2(4,j*10),LINE,2,true)
		for i in range(count >> 1):
			var code := JOY_BUTTON_PADDLE1 + (1 if s>0 else 0) + 2*i
			var hot := _hot(code)
			var p := Vector2(s*(82-11*i),157+50*i) if count==4 else Vector2(s*87,180)
			var row := (141+89*i) if count==4 else 180
			var path := PackedVector2Array()
			if elite:
				if i == 0:
					p = Vector2(72*s,151)
					path.append(Vector2(34,139))
					_curve(path,Vector2(60,139),Vector2(80,129),Vector2(99,137))
					_curve(path,Vector2(110,142),Vector2(119,163),Vector2(110,167))
					_curve(path,Vector2(103,173),Vector2(93,159),Vector2(80,159))
					_curve(path,Vector2(61,159),Vector2(48,162),Vector2(34,160))
				else:
					p = Vector2(83*s,202)
					path.append(Vector2(32,171))
					_curve(path,Vector2(68,164),Vector2(91,163),Vector2(99,183))
					_curve(path,Vector2(104,195),Vector2(98,228),Vector2(89,231))
					_curve(path,Vector2(75,235),Vector2(76,214),Vector2(73,201))
					_curve(path,Vector2(73,186),Vector2(51,188),Vector2(32,189))
			elif edge:
				p = Vector2(91*s,178)
				path.append(Vector2(58,150))
				_curve(path,Vector2(73,150),Vector2(103,133),Vector2(110,159))
				_curve(path,Vector2(114,174),Vector2(110,205),Vector2(101,211))
				_curve(path,Vector2(85,221),Vector2(85,190),Vector2(72,178))
				_curve(path,Vector2(62,170),Vector2(50,171),Vector2(58,150))
				path.remove_at(path.size()-1)
			else:
				path.append(Vector2(60,p.y-13))
				_curve(path,Vector2(142,p.y-30),Vector2(142,p.y+30),Vector2(60,p.y+13))
			for j in path.size(): path[j].x *= s
			_lead(code,s,row,p,Vector2(145*s,row))
			_shape(path,ORANGE if held.has(code) else FACE,ORANGE if hot else PAPER,2.5 if hot else 1.8)
			if elite:
				draw_line(Vector2(43*s,143+31*i),Vector2(43*s,157+29*i),FAINT,2,true)
			_text(p+Vector2(4*s,-1),glyph(_family,code),36,14,INK if held.has(code) else (ORANGE if hot else PAPER))

func _draw() -> void:
	var k := minf(size.x/CANVAS.x,size.y/CANVAS.y)
	if k <= 0: return
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	draw_set_transform(Vector2(size.x/2,(size.y-k*CANVAS.y)/2),0,Vector2.ONE*k)
	for x in range(-9,10):
		for y in range(2,17):
			draw_circle(Vector2(x*20,y*20),0.85,FAINT)
	_shell()
	for s in [-1,1]:
		_shoulders(s)
	if _rear:
		_back()
	else:
		_center()
		for s in [-1,1]:
			var low: bool = s > 0 or _family in ["PlayStation","Edge"]
			_cluster(s,not low)
			_stick(s,low)
	draw_line(Vector2(-313,338),Vector2(313,338),FAINT,1)
	if probing:
		var active := PackedStringArray()
		for id in held:
			var legend := glyph(_family,id)
			if legend in ["○","×","□","△"]: legend = ["Крест","Круг","Квадрат","Треугольник"][id]
			active.append(legend if not legend.is_empty() else "№ %d" % (id-1000 if id>=1000 else id))
		_text(Vector2(0,317),"  +  ".join(active) if not active.is_empty() else "Кнопки отпущены",350,15,ORANGE if not active.is_empty() else LINE)
	if probing or sticks.length_squared() > .001 or pressure.length_squared() > .001:
		_meters()
		return
	var code:int = held.keys().back() if not held.is_empty() else _selected
	var key := glyph(_family,code)
	if key in ["○","×","□","△"]: key = ["Крест","Круг","Квадрат","Треугольник"][code]
	if code >= 100 and code < 132 and key.is_empty(): key = "Ось %d" % (code-100)
	if key.is_empty() and code >= 0: key = "№ %d" % (code-1000 if code>=1000 else code)
	var title := ("ЗАДНИЕ КНОПКИ  ·  %d" % Models.rear_count(_family)) if _rear else "ГЕЙМПАД"
	if code >= 0 and (not _rear or Models.rear_button(_family,code) or code in [LT,RT,JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]):
		title = str(_labels.get(code,"Не назначено"))
		draw_rect(Rect2(-313,351,113,31),ORANGE)
		_text(Vector2(-256,366),key,106,16,INK)
		_text(Vector2(56,366),title,484,17,PAPER,HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_text(Vector2(0,366),title,626,16,PAPER)

