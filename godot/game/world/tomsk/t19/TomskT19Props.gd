extends RefCounted
## Original metre-scale low-poly street furniture, all ground-pivoted.
## T9/T11 pivots/axes and existing anchor data are preserved. No physics or lights.
const TYPES: Array[String] = ["bench","street_lamp","fence_wood","fence_iron","fence_mesh","bus_shelter","stop_marker","signal","give_way","stop","waste_basket","waste_disposal","guard_rail","bollard","bicycle_parking","gate"]
static var cache: Dictionary={}
const STEEL:=Color("#566165")
const DARK:=Color("#343c41")
const GALV:=Color("#8d9494")
const WARM:=Color("#ae7a4c")
const LIGHT:=Color("#e6e5d7")
const GREEN:=Color("#457276")
const GLASS:=Color(0.39,.60,.63,.24)
const BLUE:=Color("#2b5790")
const RED:=Color("#ba3939")
class Builder:
	var st:=SurfaceTool.new()
	var glass:=SurfaceTool.new()
	var glass_count:=0
	var count:=0
	func _init()->void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES);glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	func triangle(a:Vector3,b:Vector3,c:Vector3,n:Vector3,col:Color,transparent:bool=false)->void:
		if (b-a).cross(c-a).length_squared()<0.000000000000001:return
		var tool:=glass if transparent else st
		var coords: Array=[a,b,c] if (b-a).cross(c-a).dot(n)<0. else [a,c,b]
		for v in coords:
			tool.set_normal(n.normalized());tool.set_color(col);tool.add_vertex(v)
		if transparent:glass_count+=1
		else:count+=1
	func quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,col:Color,transparent:bool=false)->void:
		triangle(a,b,c,n,col,transparent);triangle(a,c,d,n,col,transparent)
	func oct_ring(x:float,z:float,y:float,r:float)->Array[Vector3]:
		return [Vector3(-x+r,y,-z),Vector3(x-r,y,-z),Vector3(x,y,-z+r),Vector3(x,y,z-r),Vector3(x-r,y,z),Vector3(-x+r,y,z),Vector3(-x,y,z-r),Vector3(-x,y,-z+r)]
	func box(p:Vector3,siz:Vector3,col:Color,bevel:float=0.,rot_x:float=0.,transparent:bool=false)->void:
		# Bevel is real geometry at close distance; far boxes are six quads.
		var h:=siz*.5;var rot:=Basis(Vector3.RIGHT,rot_x)
		if bevel<=0.0001:
			var q: Array[Vector3]=[]
			for v:Vector3 in [Vector3(-1,-1,-1),Vector3(1,-1,-1),Vector3(1,1,-1),Vector3(-1,1,-1),Vector3(-1,-1,1),Vector3(1,-1,1),Vector3(1,1,1),Vector3(-1,1,1)]:q.append(p+rot*(v*h))
			var fs:= [[0,1,2,3,Vector3.FORWARD],[4,5,6,7,Vector3.BACK],[0,4,7,3,Vector3.LEFT],[1,5,6,2,Vector3.RIGHT],[0,1,5,4,Vector3.DOWN],[3,2,6,7,Vector3.UP]]
			for f:Array in fs:quad(q[f[0]],q[f[1]],q[f[2]],q[f[3]],rot*f[4],col,transparent)
			return
		var r:=minf(bevel,minf(h.x,minf(h.y,h.z))*.95)
		var lower: Array[Vector3]=oct_ring(h.x-r,h.z-r,-h.y,maxf(.0001,r*.27))
		var low: Array[Vector3]=oct_ring(h.x,h.z,-h.y+r,r)
		var high: Array[Vector3]=oct_ring(h.x,h.z,h.y-r,r)
		var upper: Array[Vector3]=oct_ring(h.x-r,h.z-r,h.y,maxf(.0001,r*.27))
		var rings:Array=[lower,low,high,upper]
		for i in 8:
			var j:=(i+1)%8
			for ri in 3:
				var a:Vector3=rings[ri][i];var b:Vector3=rings[ri][j];var c:Vector3=rings[ri+1][j];var d:Vector3=rings[ri+1][i]
				var n:Vector3=(b-a).cross(d-a).normalized()
				var out:Vector3=Vector3((a.x+b.x)*.5, (a.y+c.y)*.5 if ri!=1 else 0.,(a.z+b.z)*.5)
				if n.dot(out)<0.:n=-n
				quad(p+rot*a,p+rot*b,p+rot*c,p+rot*d,rot*n,col,transparent)
		for ring in [lower,upper]:
			var cy:float=ring[0].y
			for i in 6:triangle(p+rot*ring[0],p+rot*ring[i+1],p+rot*ring[i+2],rot*(Vector3.UP if cy>0. else Vector3.DOWN),col,transparent)
	func plank(p:Vector3,siz:Vector3,col:Color,vertical:bool=false,rot_x:float=0.)->void:
		# Chamfered 8-point cross-section extruded along long edge (28 triangles).
		var ax:=siz.y*.5 if vertical else siz.x*.5
		var hh:=siz.x*.5 if vertical else siz.y*.5;var hz:=siz.z*.5;var r:=minf(.005,minf(hh,hz)*.4)
		var cross: Array[Vector2]=[Vector2(-hh+r,-hz),Vector2(hh-r,-hz),Vector2(hh,-hz+r),Vector2(hh,hz-r),Vector2(hh-r,hz),Vector2(-hh+r,hz),Vector2(-hh,hz-r),Vector2(-hh,-hz+r)]
		var lo: Array[Vector3]=[];var hi: Array[Vector3]=[];var rot:=Basis(Vector3.RIGHT,rot_x)
		var axis:=Vector3.UP if vertical else Vector3.RIGHT
		for k in cross:
			var u:=Vector3(k.x,0,k.y) if vertical else Vector3(0,k.x,k.y)
			lo.append(p+rot*(u-axis*ax));hi.append(p+rot*(u+axis*ax))
		for i in 8:
			var j:=(i+1)%8
			var mid:Vector2=(cross[i]+cross[j])*.5;var n:=Vector3(mid.x/hh,0,mid.y/hz) if vertical else Vector3(0,mid.x/hh,mid.y/hz)
			quad(lo[i],lo[j],hi[j],hi[i],rot*n,col)
		for i in range(1,7):
			triangle(lo[0],lo[i],lo[i+1],rot*(-axis),col)
			triangle(hi[0],hi[i],hi[i+1],rot*axis,col)
	func tube(a:Vector3,b:Vector3,r0:float,r1:float,col:Color,sides:int=8,caps:bool=true)->void:
		var axis:=(b-a).normalized()
		if a.distance_squared_to(b)<.00001:return
		var u:=axis.cross(Vector3.FORWARD).normalized()
		if u.length_squared()<.2:u=axis.cross(Vector3.RIGHT).normalized()
		var v:=axis.cross(u).normalized()
		for i in sides:
			var t:=TAU*float(i)/sides;var t1:=TAU*float(i+1)/sides
			var d0:=cos(t)*u+sin(t)*v;var d1:=cos(t1)*u+sin(t1)*v
			var n:=((d0+d1)*.5).normalized()
			quad(a+d0*r0,a+d1*r0,b+d1*r1,b+d0*r1,n,col)
			if caps:
				triangle(a,a+d1*r0,a+d0*r0,-axis,col)
				triangle(b,b+d0*r1,b+d1*r1,axis,col)
	func sweep(points:Array,rad:float,col:Color,sides:int=8)->void:
		var rings:Array=[]
		for i in points.size():
			var d:Vector3
			if i==0:d=(points[1]-points[0]).normalized()
			elif i==points.size()-1:d=(points[i]-points[i-1]).normalized()
			else:d=((points[i]-points[i-1]).normalized()+(points[i+1]-points[i]).normalized()).normalized()
			var u:=d.cross(Vector3.FORWARD).normalized()
			if u.length_squared()<.2:u=d.cross(Vector3.RIGHT).normalized()
			var v:=d.cross(u).normalized();var ring:Array=[]
			for j in sides:
				var a:=TAU*float(j)/float(sides)
				ring.append(points[i]+(u*cos(a)+v*sin(a))*rad)
			rings.append(ring)
		for i in range(points.size()-1):
			for j in sides:
				var jj:=(j+1)%sides
				var a:Vector3=rings[i][j];var b:Vector3=rings[i][jj];var c:Vector3=rings[i+1][jj];var d:Vector3=rings[i+1][j]
				var n:Vector3=((a+b+c+d)*.25-(points[i]+points[i+1])*.5).normalized()
				quad(a,b,c,d,n,col)
	func pole(x:float,z:float,h:float,rad:float,col:Color,sides:int=8)->void:
		tube(Vector3(x,0,z),Vector3(x,h,z),rad,rad*.92,col,sides)
	func bolt(p:Vector3,dir:Vector3,r:float=.018)->void:
		tube(p,p+dir.normalized()*.018,r,r*.9,GALV,6)
	func disc_xy(center:Vector3,r:float,n:int,angle:float,col:Color,depth:float=.02)->void:
		for i in n:
			var a:=angle+TAU*float(i)/n;var next:=angle+TAU*float(i+1)/n
			var p:=center+Vector3(cos(a)*r,sin(a)*r,0)
			var q:=center+Vector3(cos(next)*r,sin(next)*r,0)
			triangle(center,p,q,Vector3.BACK,col)
			if depth>0.:
				triangle(center-Vector3.BACK*depth,p-Vector3.BACK*depth,q-Vector3.BACK*depth,Vector3.FORWARD,col.darkened(.22))
				var normal:=Vector3(cos((a+next)*.5),sin((a+next)*.5),0)
				quad(p,q,q-Vector3.BACK*depth,p-Vector3.BACK*depth,normal,col.darkened(.20))
	func finish()->ArrayMesh:
		var out:=ArrayMesh.new()
		if count>0:
			var m:=StandardMaterial3D.new();m.vertex_color_use_as_albedo=true;m.vertex_color_is_srgb=true
			m.roughness=.74;m.metallic=.07;st.set_material(m);st.commit(out)
		if glass_count>0:
			var g:=StandardMaterial3D.new();g.vertex_color_use_as_albedo=true;g.vertex_color_is_srgb=true;g.cull_mode=BaseMaterial3D.CULL_DISABLED
			g.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;g.roughness=.3;g.metallic=.07;glass.set_material(g);glass.commit(out)
		return out
static func wood(i:int)->Color:
	return [Color("#ac7545"),Color("#bd8954"),Color("#a57248"),Color("#b98452"),Color("#a66f42")][i%5]
static func bench(b:Builder,far:bool)->void:
	if far:
		b.box(Vector3(0,.45,.06),Vector3(1.70,.07,.53),WARM)
		b.box(Vector3(0,.766,-.195),Vector3(1.70,.35,.055),WARM,0.,-.12)
		for x in [-.63,.63]:
			for z in [-.145,.21]:b.box(Vector3(x,.23,z),Vector3(.07,.46,.07),DARK)
			b.box(Vector3(x,.67,-.23),Vector3(.065,.45,.05),DARK)
		return
	for i in 4:
		b.plank(Vector3(0,.455,-.145+i*.142),Vector3(1.70,.055,.130),wood(i))
	for i in 4:
		b.plank(Vector3(0,.588+i*.102,-.173-i*.020),Vector3(1.70,.09,.047),wood(i+1),false,-.19)
	for x in [-.665,.665]:
		for z in [-.145,.21]:
			b.tube(Vector3(x,.004,z),Vector3(x,.43,z*.80),.026,.025,DARK,8)
			b.box(Vector3(x,.019,z),Vector3(.116,.038,.105),DARK)
		b.box(Vector3(x,.42,.04),Vector3(.075,.054,.51),DARK)
		b.tube(Vector3(x,.41,-.19),Vector3(x,.914,-.25),.022,.021,DARK,8)
		b.tube(Vector3(x,.429,.255),Vector3(x,.665,.216),.024,.023,DARK,8)
		b.tube(Vector3(x,.665,.216),Vector3(x,.666,-.204),.021,.021,DARK,8)
		for z in [-.142,.142]:
			b.bolt(Vector3(x,.482,z),Vector3.UP,.012)
		for i in [0,2]:b.bolt(Vector3(x,.594+i*.106,-.141-i*.021),Vector3.BACK,.010)
static func lamp(b:Builder,far:bool)->void:
	var seg:=6 if far else 12
	b.tube(Vector3.ZERO,Vector3(0,.65,0),.15,.12,STEEL,seg);b.tube(Vector3(0,.65,0),Vector3(0,8.20,0),.093,.055,GALV,seg)
	if not far:
		b.tube(Vector3.ZERO,Vector3(0,.03,0),.18,.18,DARK,12)
		for x in [-.115,.115]:
			for z in [-.115,.115]:b.bolt(Vector3(x,.03,z),Vector3.UP,.019)
		b.box(Vector3(.092,1.0,0),Vector3(.018,.40,.105),STEEL,.006)
		for y in [.85,1.15]:b.bolt(Vector3(.10,y,0),Vector3.RIGHT,.010)
	var path:=[Vector3(0,8.13,0),Vector3(.28,8.40,0),Vector3(.92,8.70,0),Vector3(1.58,8.835,0),Vector3(2.16,8.86,0)]
	if far:path=[Vector3(0,8.13,0),Vector3(.86,8.70,0),Vector3(2.16,8.86,0)]
	b.sweep(path,.044,GALV,seg)
	b.box(Vector3(2.15,8.875,0),Vector3(1.15,.17,.308),STEEL,0. if far else .04)
	# Exact light attachment beneath original rim (x=2.16,y~8.76); no emission or light node.
	b.box(Vector3(2.16,8.779,0),Vector3(.90,.02,.22),Color("#c6cec5"),0. if far else .008)
static func fence(b:Builder,k:String,far:bool)->void:
	# Local X pitch 2.2 m, centered segment. Only one full post to avoid shared-end double posts.
	var height:float=1.11 if k=="fence_wood" else 1.09 if k=="fence_mesh" else 1.15
	b.box(Vector3(-1.05,height*.5,0),Vector3(.080,height,.080),DARK,0. if far else .009)
	b.box(Vector3(-1.05,height+.022,0),Vector3(.11,.044,.11),STEEL,0. if far else .006)
	if k=="fence_wood":
		for y in [.26,.84]:b.box(Vector3(0,y,-.031),Vector3(2.20,.080,.045),DARK)
		var n:=6 if far else 12
		for i in n:
			var x:float=-.97+float(i)*(1.94/maxi(1,n-1));var width:float=.30 if far else .155
			if far:b.box(Vector3(x,.58,.033),Vector3(width,1.02,.045),wood(i))
			else:b.plank(Vector3(x,.58,.033),Vector3(width,1.02,.045),wood(i),true)
			if not far and i%2==0:
				for y in [.265,.835]:b.bolt(Vector3(x,y,.056),Vector3.BACK,.008)
	elif k=="fence_iron" or k=="gate":
		for y in [.22,.88]:b.box(Vector3(0,y,0),Vector3(2.2,.045,.045),DARK)
		for i in (7 if far else 13):
			var x:float=-.96+float(i)*(1.92/(6. if far else 12.))
			b.box(Vector3(x,.59,0),Vector3(.035,.87,.035),STEEL)
			if not far:
				b.tube(Vector3(x,1.025,0),Vector3(x,1.15,0),.031,.003,DARK,4)
	else:
		for y in [.11,.99]:b.box(Vector3(0,y,0),Vector3(2.2,.033,.036),GALV)
		# Real diagonal diamond wire, thickness budgeted. Near: bent chain; far: sparse X's.
		var steps:int=8 if not far else 5
		var dx:float=2.20/steps;var rows:int=3 if not far else 2
		for i in steps:
			for j in rows:
				var x:float=-1.10+i*dx;var y:float=.11+j*.88/rows;var dy:=.88/rows
				if far and j!=0:continue
				b.tube(Vector3(x,y,.013),Vector3(x+dx,y+dy,.013),.007,.007,GALV,4,false)
				b.tube(Vector3(x+dx,y,-.013),Vector3(x,y+dy,-.013),.007,.007,GALV,4,false)
static func shelter(b:Builder,far:bool)->void:
	# 3.55m x 1.62m, street-facing +Z, back at negative Z. Old T11 footprint retained.
	for x in [-1.52,1.52]:
		for z in [-1.51,-.14]:
			b.box(Vector3(x,1.15,z),Vector3(.085,2.30,.085),DARK,0. if far else .009)
			if not far:b.box(Vector3(x,.021,z),Vector3(.16,.042,.16),STEEL,.006)
	b.box(Vector3(0,2.355,-.82),Vector3(3.55,.105,1.62),STEEL,0. if far else .022)
	b.box(Vector3(0,2.292,-.034),Vector3(3.53,.125,.065),GREEN,0. if far else .008)
	b.box(Vector3(0,2.28,-1.59),Vector3(3.35,.055,.039),STEEL)
	for y in [.22,1.08,2.21]:
		b.box(Vector3(0,y,-1.51),Vector3(3.04,.046,.048),STEEL)
	if not far:
		for x in [-.52,.52]:b.box(Vector3(x,1.27,-1.51),Vector3(.04,1.94,.04),STEEL)
		for x in [-1.015,0.,1.015]:
			b.box(Vector3(x,1.275,-1.514),Vector3(.975,1.83,.012),GLASS,0.,0.,true)
		for x in [-1.52,1.52]:
			b.box(Vector3(x,1.275,-.91),Vector3(.012,1.83,1.14),GLASS,0.,0.,true)
			for y in [.22,2.21]:b.box(Vector3(x,y,-.80),Vector3(.042,.046,1.3),STEEL)
		# Frosted safety band on clear panels, representative only.
		for x in [-1.015,0.,1.015]:b.box(Vector3(x,1.12,-1.502),Vector3(.96,.060,.003),Color("#769390"))
		for i in 3:b.plank(Vector3(-.26,.473,-1.33+i*.126),Vector3(2.15,.05,.115),wood(i))
		b.box(Vector3(-.26,.665,-1.44),Vector3(2.15,.13,.047),wood(2),.006,-.08)
		for x in [-1.18,.62]:b.box(Vector3(x,.23,-1.18),Vector3(.055,.46,.055),DARK)
	else:
		b.box(Vector3(0,1.27,-1.515),Vector3(2.97,1.82,.012),GLASS,0.,0.,true)
		b.box(Vector3(-.26,.47,-1.18),Vector3(2.15,.06,.36),WARM)
		for x in [-1.18,.62]:b.box(Vector3(x,.23,-1.18),Vector3(.060,.46,.060),DARK)
	# Timetable case, non-legible representative linework (no fabricated routes).
	b.box(Vector3(1.12,1.43,-1.422),Vector3(.50,.70,.051),DARK,0. if far else .011)
	b.box(Vector3(1.12,1.43,-1.391),Vector3(.438,.636,.009),LIGHT)
	for i in (3 if far else 8):b.box(Vector3(1.12,1.661-.060*i,-1.385),Vector3(.31-(i%3)*.035,.010,.003),STEEL)
static func marker(b:Builder,far:bool)->void:
	b.pole(0,0,2.09,.046,GALV,6 if far else 8)
	b.box(Vector3(0,2.36,-.032),Vector3(.080,.54,.035),GALV)
	b.box(Vector3(0,2.39,0),Vector3(.48,.58,.050),BLUE,0. if far else .014)
	b.box(Vector3(0,2.405,.027),Vector3(.37,.45,.005),LIGHT)
	# Simple transit pictogram, never a vehicle entity.
	b.box(Vector3(0,2.435,.032),Vector3(.252,.208,.006),DARK,0. if far else .015)
	b.box(Vector3(0,2.472,.036),Vector3(.190,.084,.003),LIGHT)
	for x in [-.076,.076]:
		b.box(Vector3(x,2.321,.037),Vector3(.047,.045,.004),DARK)
		b.box(Vector3(x,2.381,.037),Vector3(.039,.025,.004),LIGHT)
static func signal_model(b:Builder,far:bool)->void:
	b.pole(0,0,3.535,.080,GALV,6 if far else 10)
	b.box(Vector3(0,3.162,0),Vector3(.355,.875,.242),DARK,0. if far else .019)
	for i in 3:
		var y:float=3.43-i*.27
		var shade:Color=[Color("#783e39"),Color("#8b7141"),Color("#42604b")][i]
		b.disc_xy(Vector3(0,y,.126),.109,8 if far else 16,0.,DARK,.015)
		b.disc_xy(Vector3(0,y,.132),.090,8 if far else 16,0.,shade,0.)
		# Hood above each unlit lens. Rounded shell built only in the upper half.
		var seg:=4 if far else 8
		for j in seg:
			var a:=PI*float(j)/seg;var z:=PI*float(j+1)/seg
			var p:=Vector3(cos(a)*.11,y+sin(a)*.11,.134);var q:=Vector3(cos(z)*.11,y+sin(z)*.11,.134)
			b.quad(p,q,q+Vector3.BACK*.105,p+Vector3.BACK*.105,Vector3(cos((a+z)*.5),sin((a+z)*.5),0),DARK)
static func sign_model(b:Builder,k:String,far:bool)->void:
	b.pole(0,0,2.14 if k=="give_way" else 2.19,.056,GALV,6 if far else 8)
	b.box(Vector3(0,2.47,-.032),Vector3(.075,.70,.035),GALV)
	if k=="give_way":
		b.disc_xy(Vector3(0,2.63,.017),.480,3,-PI*.5,RED,.02)
		b.disc_xy(Vector3(0,2.63,.022),.342,3,-PI*.5,LIGHT,0.)
	else:
		b.disc_xy(Vector3(0,2.59,.017),.420,8,PI/8.,LIGHT,.021)
		b.disc_xy(Vector3(0,2.59,.022),.382,8,PI/8.,RED,0.)
		var letters:Dictionary={"S":[Vector2(1,1),Vector2(0,1),Vector2(0,.5),Vector2(1,.5),Vector2(1,0),Vector2(0,0)],"T":[Vector2(0,1),Vector2(1,1),Vector2(.5,1),Vector2(.5,0)],"O":[Vector2(0,0),Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)],"P":[Vector2(0,0),Vector2(0,1),Vector2(1,1),Vector2(1,.45),Vector2(0,.45)]}
		for i in 4:
			var pts:Array=letters["STOP"[i]]
			for j in range(pts.size()-1):
				var aa:Vector2=pts[j]*Vector2(.087,.146);var dd:Vector2=pts[j+1]*Vector2(.087,.146)-aa
				var p:=Vector3(-.229+i*.121+aa.x,2.52+aa.y,.026)
				b.tube(p,p+Vector3(dd.x,dd.y,0),.010,.010,LIGHT,4,false)
	if not far:b.box(Vector3(0,2.63,-.036),Vector3(.11,.13,.026),STEEL,.004)
static func bin_model(b:Builder,far:bool,large:bool)->void:
	if large:
		for x in [-.48,.48]:
			for z in [-.32,.32]:b.tube(Vector3(x-.04,.085,z),Vector3(x+.04,.085,z),.085,.085,DARK,6)
		b.box(Vector3(0,.605,0),Vector3(1.30,.88,.86),Color("#546e65"),0. if far else .03)
		b.box(Vector3(0,1.075,0),Vector3(1.34,.08,.91),DARK,0. if far else .022)
		b.box(Vector3(0,.94,.442),Vector3(.45,.04,.055),GALV)
		return
	var n:=8 if far else 12
	b.tube(Vector3(0,0,0),Vector3(0,.10,0),.17,.17,DARK,n)
	b.tube(Vector3(0,.10,0),Vector3(0,.65,0),.18,.205,Color("#526362"),n,false)
	b.tube(Vector3(0,.645,0),Vector3(0,.665,0),.225,.21,DARK,n,false)
	if far:b.tube(Vector3(0,.60,0),Vector3(0,.62,0),.185,.185,DARK,n)
	else:
		# True hollow opening and ring lip, no heavy alpha or fake cap.
		for i in n:
			var a:=TAU*float(i)/n;var next:=TAU*float(i+1)/n
			var v:=Vector3(cos(a),0,sin(a));var q:=Vector3(cos(next),0,sin(next))
			b.quad(v*.210+Vector3.UP*.665,q*.210+Vector3.UP*.665,q*.182+Vector3.UP*.665,v*.182+Vector3.UP*.665,Vector3.UP,DARK)
			b.quad(v*.182+Vector3.UP*.665,q*.182+Vector3.UP*.665,q*.151+Vector3.UP*.21,v*.151+Vector3.UP*.21,-(v+q).normalized(),DARK)
		b.tube(Vector3(0,.18,0),Vector3(0,.21,0),.151,.151,DARK,n)
	if not far:
		for i in 8:
			var a:=TAU*i/8.;var at:=Vector3(cos(a),0,sin(a))
			b.tube(at*.181+Vector3.UP*.15,at*.204+Vector3.UP*.615,.008,.008,GALV,4,false)
static func guard(b:Builder,far:bool)->void:
	# W-profile galvanized guardrail, 2.2m section, center pivot, left single post.
	b.box(Vector3(-1.05,.37,0),Vector3(.095,.74,.12),STEEL,0. if far else .008)
	var yz:=[Vector2(.48,-.045),Vector2(.53,.04),Vector2(.58,-.045),Vector2(.67,.04),Vector2(.73,-.045)]
	if far:yz=[Vector2(.48,-.045),Vector2(.60,.044),Vector2(.73,-.045)]
	for i in range(yz.size()-1):
		var a:Vector2=yz[i];var c:Vector2=yz[i+1]
		var nor:=Vector3(0.,-(c.y-a.y),c.x-a.x).normalized()
		b.quad(Vector3(-1.1,a.x,a.y),Vector3(1.1,a.x,a.y),Vector3(1.1,c.x,c.y),Vector3(-1.1,c.x,c.y),nor,GALV)
		b.quad(Vector3(-1.1,a.x,a.y-.010),Vector3(1.1,a.x,a.y-.010),Vector3(1.1,c.x,c.y-.010),Vector3(-1.1,c.x,c.y-.010),-nor,GALV.darkened(.10))
	if not far:
		for y in [.54,.66]:b.bolt(Vector3(-1.05,y,.050),Vector3.BACK,.019)
static func bollard(b:Builder,far:bool)->void:
	var n:=6 if far else 10
	b.tube(Vector3.ZERO,Vector3(0,.07,0),.095,.095,DARK,n)
	b.tube(Vector3(0,.07,0),Vector3(0,.79,0),.078,.075,STEEL,n)
	b.tube(Vector3(0,.79,0),Vector3(0,.84,0),.075,.05,DARK,n)
	b.tube(Vector3(0,.64,0),Vector3(0,.70,0),.078,.078,LIGHT,n,false)
static func bicycle(b:Builder,far:bool)->void:
	for x in [-.45,.45]:
		var points:=[Vector3(x,0,-.275),Vector3(x,.67,-.275),Vector3(x,.79,-.17),Vector3(x,.79,.17),Vector3(x,.67,.275),Vector3(x,0,.275)]
		if far:points=[Vector3(x,0,-.275),Vector3(x,.72,-.275),Vector3(x,.72,.275),Vector3(x,0,.275)]
		b.sweep(points,.031,GALV,6 if far else 10)
static func mesh(kind:String,far:bool=false)->ArrayMesh:
	var k:=kind+(":far" if far else ":near")
	if cache.has(k):return cache[k]
	var b:=Builder.new()
	match kind:
		"bench":bench(b,far)
		"street_lamp":lamp(b,far)
		"fence_wood","fence_iron","fence_mesh","gate":fence(b,kind,far)
		"bus_shelter":shelter(b,far)
		"stop_marker":marker(b,far)
		"signal":signal_model(b,far)
		"give_way","stop":sign_model(b,kind,far)
		"waste_basket":bin_model(b,far,false)
		"waste_disposal":bin_model(b,far,true)
		"guard_rail":guard(b,far)
		"bollard":bollard(b,far)
		"bicycle_parking":bicycle(b,far)
		_:return null
	var out:=b.finish()
	cache[k]=out
	return out
