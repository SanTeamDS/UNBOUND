extends RefCounted
## Entry-only visual anti-penetration plane for adapted authored ledge clips.
## Runtime body translation only; no joint rotation or authored keys changed.
## 26-direction compact surface support subset of the fitted clothed slice
## body, generated OFFLINE (18 directions grouped by dominant bone).
## Unbound native body owns actual collisions separately. Exact weighted bind
## samples bound visible skin while mixing jump/gait to climb/mantle.
const VERTEX_COUNT:=16718
const REFERENCE_POSITIONS_SHA256:="5436d5ba3f2f1b0182a6e180e8c7a7f4c1a66c3bc6e866af9dab8a3f1199c589"
const SAMPLE_IDS=[357, 790, 804, 852, 976, 993, 1043, 1052, 1055, 1601, 1638, 1639, 1681, 1682, 1683, 1686, 1687, 1690, 1701, 1721, 1723, 1736, 1737, 1738, 1759, 1761, 1771, 1788, 1790, 1802, 1804, 1811, 1812, 1828, 1829, 1830, 1833, 1854, 1857, 1866, 1867, 1870, 1894, 1899, 1900, 1914, 1915, 1916, 1918, 1922, 1928, 1929, 1930, 1932, 1937, 1943, 1944, 1946, 1955, 1981, 1982, 1983, 1984, 1985, 1987, 1988, 2023, 2024, 2036, 2038, 2061, 2080, 2089, 2090, 2104, 2105, 2111, 2112, 2134, 2142, 2169, 2193, 2194, 2195, 2199, 2200, 2201, 2204, 2215, 2216, 2217, 2219, 2226, 2227, 2228, 2236, 2239, 2242, 2246, 2248, 2279, 2280, 2282, 2283, 2286, 2287, 2288, 2336, 2337, 2376, 2380, 2381, 2388, 2389, 2391, 2411, 2412, 2415, 2419, 2433, 2435, 2466, 2467, 2469, 2471, 2473, 2474, 2476, 2478, 2479, 2480, 2486, 2488, 2500, 2502, 2504, 2508, 2509, 2510, 2512, 2513, 2514, 2515, 2516, 2517, 2519, 2527, 2532, 2543, 2547, 2553, 2554, 2579, 2582, 2585, 2587, 2589, 2590, 2592, 2593, 2596, 2597, 2624, 2638, 2652, 2673, 2686, 2688, 2689, 2704, 2710, 2711, 2725, 2730, 2732, 2737, 2767, 2771, 2773, 2780, 2795, 2796, 2797, 2801, 2808, 2815, 2816, 2817, 2818, 2819, 2829, 2830, 2831, 2839, 2841, 2845, 2846, 2849, 2852, 2878, 2879, 2880, 2881, 2883, 2884, 2886, 2887, 2890, 2891, 2892, 2893, 2906, 2915, 2916, 2918, 2922, 2923, 2928, 2930, 2931, 2939, 2943, 2961, 2989, 2990, 2993, 3084, 3085, 3088, 3093, 3096, 3101, 3107, 3108, 3112, 3113, 3115, 3116, 3117, 3122, 3123, 3127, 3138, 3139, 3140, 3165, 3166, 3168, 3192, 3229, 3239, 3314, 3332, 3333, 3406, 3407, 3411, 3415, 3418, 3419, 3420, 3423, 3429, 3438, 3445, 3450, 3454, 3455, 3457, 3458, 3472, 3474, 3475, 3483, 3484, 3561, 3600, 3618, 3671, 3831, 3846, 5091, 5105, 5349, 5352, 5884, 5895, 5921, 5922, 5959, 5960, 5962, 5963, 5966, 5967, 5980, 6000, 6002, 6015, 6016, 6017, 6038, 6040, 6050, 6067, 6069, 6079, 6085, 6090, 6091, 6107, 6108, 6109, 6114, 6135, 6136, 6146, 6147, 6151, 6173, 6178, 6179, 6193, 6194, 6195, 6197, 6202, 6207, 6208, 6209, 6212, 6216, 6222, 6223, 6225, 6234, 6259, 6260, 6262, 6264, 6265, 6266, 6269, 6301, 6302, 6315, 6317, 6340, 6359, 6369, 6370, 6384, 6385, 6390, 6391, 6413, 6421, 6448, 6472, 6473, 6474, 6478, 6479, 6480, 6483, 6494, 6495, 6496, 6498, 6505, 6506, 6508, 6515, 6518, 6521, 6525, 6527, 6558, 6559, 6561, 6562, 6563, 6566, 6569, 6615, 6616, 6655, 6659, 6662, 6667, 6668, 6670, 6690, 6691, 6693, 6700, 6712, 6714, 6746, 6747, 6748, 6750, 6752, 6755, 6757, 6758, 6759, 6765, 6769, 6779, 6781, 6783, 6786, 6788, 6789, 6790, 6792, 6793, 6794, 6795, 6796, 6798, 6805, 6812, 6822, 6826, 6832, 6833, 6858, 6859, 6864, 6866, 6867, 6868, 6872, 6873, 6876, 6877, 6901, 6917, 6931, 6952, 6965, 6966, 6967, 6981, 6990, 6991, 7004, 7009, 7011, 7014, 7046, 7050, 7052, 7061, 7074, 7075, 7076, 7080, 7087, 7094, 7095, 7096, 7097, 7098, 7107, 7109, 7110, 7118, 7120, 7124, 7125, 7128, 7131, 7157, 7158, 7159, 7160, 7163, 7164, 7165, 7166, 7168, 7169, 7171, 7172, 7187, 7194, 7196, 7197, 7201, 7204, 7207, 7208, 7209, 7218, 7222, 7240, 7268, 7270, 7271, 7362, 7364, 7365, 7371, 7375, 7376, 7380, 7387, 7388, 7391, 7392, 7395, 7396, 7399, 7401, 7402, 7406, 7417, 7418, 7419, 7445, 7446, 7447, 7469, 7508, 7518, 7593, 7611, 7612, 7685, 7686, 7690, 7694, 7697, 7698, 7699, 7702, 7708, 7719, 7724, 7729, 7733, 7734, 7736, 7737, 7751, 7753, 7754, 7762, 7763, 7840, 7877, 7895, 7948, 8137, 8375, 8677, 8712, 8717, 8741, 8772, 8776, 8777, 8778, 8779, 8790, 8791, 8820, 8856, 8857, 8875, 8913, 8917, 8918, 8919, 8931, 8932, 8954, 8982, 8989, 9007, 9012, 9015, 9029, 9057, 9065, 9071, 9076, 9086, 9118, 9123, 9135, 9136, 9162, 9204, 9219, 9222, 9232, 9233, 9237, 9239, 9241, 9246, 9247, 9251, 9252, 9255, 9259, 9286, 9290, 9296, 9324, 9331, 9335, 9342, 9343, 9396, 9432, 9434, 9440, 9448, 9453, 9454, 9470, 9474, 9477, 9480, 9482, 9490, 9491, 9502, 9505, 9515, 9564, 9579, 9586, 9628, 9683, 9709, 9745, 9752, 9818, 9825, 9829, 9849, 9851, 9853, 9854, 9856, 9868, 9870, 9872, 9894, 9905, 9924, 9966, 9994, 10013, 10039, 10063, 10071, 10077, 10084, 10094, 10104, 10126, 10133, 10144, 10145, 10170, 10212, 10225, 10230, 10239, 10240, 10243, 10247, 10249, 10254, 10255, 10260, 10261, 10265, 10269, 10295, 10298, 10304, 10332, 10341, 10345, 10350, 10353, 10435, 10438, 10448, 10454, 10455, 10472, 10476, 10477, 10480, 10482, 10489, 10491, 10502, 10504, 10513, 10564, 10578, 10626, 10681, 10706, 10744, 10751, 10812, 10820, 10823, 10842, 10845, 10846, 10847, 10852, 10864, 10866, 10876, 10888, 10899, 10918, 11009, 11106, 11273, 11428, 11433, 11435, 11455, 11459, 11471, 11473, 11575, 11581, 11600, 11602, 11605, 11610, 11625, 11627, 11639, 11653, 11657, 11668, 11669, 11672, 11673, 11687, 11724, 11725, 11730, 11733, 11737, 11742, 11752, 11774, 11775, 11780, 11781, 11784, 11785, 11786, 11789, 11798, 11799, 11807, 11808, 11832, 11834, 11836, 11857, 11860, 11904, 11906, 11932, 11986, 12084, 12105, 12121, 12131, 12148, 12150, 12152, 12168, 12172, 12175, 12205, 12225, 12276, 12330, 12336, 12337, 12338, 12360, 12365, 12368, 12369, 12401, 12478, 12519, 12583, 12584, 12585, 12607, 12653, 12671, 12695, 12706, 12713, 12738, 12749, 12754, 12755, 12769, 12774, 12807, 12811, 12817, 12818, 12887, 12906, 12910, 12923, 12957, 12964, 13000, 13030, 13380, 13381, 13384, 13406, 13451, 13470, 13493, 13505, 13512, 13536, 13548, 13552, 13553, 13569, 13572, 13605, 13609, 13615, 13617, 13687, 13704, 13708, 13721, 13755, 13761, 13798, 13828, 14147, 14268, 14269, 14270, 14271, 14273, 14274, 14275, 14278, 14280, 14422, 14423, 14424, 14426, 14427, 14428, 14429, 14434, 14461, 14486, 14502, 14561, 14585, 14622, 14677, 14737, 15061, 15069, 15455, 15544, 15546, 15562, 15656, 15803, 15970, 16479]
const SURFACE_ALLOW:=.012
const VERTICAL_ALLOW:=.018
const MAX_RETREAT:=.25
const NEAR_WALL_RECOVERY_LIMIT:=.45
const RELEASE_RATE:=2.8
var _bind_ids:=PackedInt32Array()
var _local_points:=PackedVector3Array()
var _weights:=PackedFloat32Array()
var _starts:=PackedInt32Array()
var _offset:=0.0
var _valid:=false
var last_required:=0.0
var last_usec:=0
var last_sample_count:=0

func configure(sk:Skeleton3D,mi:MeshInstance3D)->bool:
	_valid=false;_offset=0.;last_required=0.;last_usec=0;last_sample_count=0
	_bind_ids.clear();_local_points.clear();_weights.clear();_starts.clear()
	if not is_instance_valid(sk) or not is_instance_valid(mi) or mi.mesh==null or mi.skin==null:return false
	var surfaces:Array=[]
	var count:=0
	var canonical:=true
	var bind_bones:=PackedInt32Array()
	for bind in mi.skin.get_bind_count():
		var bone:=sk.find_bone(mi.skin.get_bind_name(bind))
		if bone<0:bone=mi.skin.get_bind_bone(bind)
		bind_bones.append(bone if bone>=0 and bone<sk.get_bone_count() else -1)
	for surf in mi.mesh.get_surface_count():
		var a:Array=mi.mesh.surface_get_arrays(surf)
		if a[Mesh.ARRAY_VERTEX]==null:continue
		var vs:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		if vs.is_empty():continue
		if a[Mesh.ARRAY_BONES]==null or a[Mesh.ARRAY_WEIGHTS]==null:
			canonical=false;count+=vs.size();continue
		var bs:PackedInt32Array=a[Mesh.ARRAY_BONES];var ws:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
		if bs.is_empty() or bs.size()!=ws.size() or bs.size()%vs.size()!=0:return false
		@warning_ignore("integer_division")
		var per:int=bs.size()/vs.size()
		surfaces.append({"vs":vs,"bs":bs,"ws":ws,"per":per,"base":count})
		count+=vs.size()
	if surfaces.is_empty():return false
	var chosen:=PackedInt32Array()
	# Count alone is not a topology/position identifier: two costume meshes
	# can have the same size but a different vertex order or silhouette.
	if canonical and count==VERTEX_COUNT:
		var stamp:=HashingContext.new();stamp.start(HashingContext.HASH_SHA256)
		for part:Dictionary in surfaces:
			var vs:PackedVector3Array=part.vs
			stamp.update(vs.to_byte_array())
		canonical=stamp.finish().hex_encode()==REFERENCE_POSITIONS_SHA256
	if canonical and count==VERTEX_COUNT:
		# Known production mesh: preserve its offline support set exactly.
		chosen=PackedInt32Array(SAMPLE_IDS)
	else:
		# A different costume/LOD cannot safely use indices from the old skin.
		# 14 support directions per dominant bone, evaluated once per binding;
		# no full skin traversal, raycasts or allocations added to a frame.
		chosen=_support_ids(surfaces,mi.skin,bind_bones)
	var cursor:=0
	for part:Dictionary in surfaces:
		var vs:PackedVector3Array=part.vs;var bs:PackedInt32Array=part.bs;var ws:PackedFloat32Array=part.ws
		var base:int=part.base;var per:int=part.per
		while cursor<chosen.size() and chosen[cursor]<base+vs.size():
			var i:=chosen[cursor]-base
			if i<0:return false
			var start:=_bind_ids.size()
			for j in per:
				var k:=i*per+j
				if ws[k]<=.0001:continue
				var bind:=bs[k]
				if bind<0 or bind>=bind_bones.size() or bind_bones[bind]<0:return false
				_bind_ids.append(bind_bones[bind]);_local_points.append(mi.skin.get_bind_pose(bind)*vs[i]);_weights.append(ws[k])
			if _bind_ids.size()>start:_starts.append(start)
			cursor+=1
	_starts.append(_bind_ids.size());_valid=_starts.size()>1 and cursor==chosen.size()
	return _valid

func _support_ids(parts:Array,skin:Skin,bind_bones:PackedInt32Array)->PackedInt32Array:
	var dirs:=PackedVector3Array([Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.BACK,Vector3.FORWARD])
	for x in [-1,1]:
		for y in [-1,1]:
			for z in [-1,1]:dirs.append(Vector3(x,y,z))
	var values:Dictionary={};var selected:Dictionary={};var chosen:Dictionary={}
	for part:Dictionary in parts:
		var vs:PackedVector3Array=part.vs;var bs:PackedInt32Array=part.bs;var ws:PackedFloat32Array=part.ws
		var per:int=part.per;var base:int=part.base
		for i in vs.size():
			var k:=i*per;var dominant:=k
			for j in range(1,per):
				if ws[k+j]>ws[dominant]:dominant=k+j
			var bind:=bs[dominant]
			if ws[dominant]<=.0001 or bind<0 or bind>=bind_bones.size():continue
			var bone:=bind_bones[bind]
			if bone<0:continue
			if not values.has(bone):
				var maxima:Array[float]=[];maxima.resize(dirs.size());maxima.fill(-INF)
				var indices:Array[int]=[];indices.resize(dirs.size());indices.fill(-1)
				values[bone]=maxima;selected[bone]=indices
			var scores:Array=values[bone];var ids:Array=selected[bone]
			var v:=skin.get_bind_pose(bind)*vs[i]
			for d in dirs.size():
				var projected:float=v.dot(dirs[d])
				if projected>float(scores[d]):scores[d]=projected;ids[d]=base+i
	for ids:Array in selected.values():
		for i:int in ids:
			if i>=0:chosen[i]=true
	var result:=PackedInt32Array(chosen.keys());result.sort()
	return result

func reset()->void:
	_offset=0.;last_required=0.;last_sample_count=0;last_usec=0

func correction(rig:Node3D,sk:Skeleton3D,edge_local:Vector3,forward_local:Vector3,dt:float,allow_recovery:bool=false)->Vector3:
	if not _valid:return Vector3.ZERO
	var t0:=Time.get_ticks_usec()
	var d:=Vector3(forward_local.x,0.,forward_local.z).normalized()
	if d.length_squared()<.99:d=Vector3.FORWARD
	var poses:Array[Transform3D]=[]
	var transform:=rig.global_transform.affine_inverse()*sk.global_transform
	for i in sk.get_bone_count():poses.append(transform*sk.get_bone_global_pose(i))
	var required:=0.0
	for i in range(_starts.size()-1):
		var v:=Vector3.ZERO
		for j in range(_starts[i],_starts[i+1]):
			v+=(poses[_bind_ids[j]]*_local_points[j])*_weights[j]
		# Only geometry below ledge top can be inside the wall. Fingers
		# crossing into its upper airspace are legitimate authored support.
		if v.y<edge_local.y-VERTICAL_ALLOW:
			required=maxf(required,(v-edge_local).dot(d)-SURFACE_ALLOW)
	# Root setback restores quickly when wall no longer threatens. Never
	# alter the finished source position/contact interval.
	last_required=required
	_offset=minf(NEAR_WALL_RECOVERY_LIMIT if allow_recovery else MAX_RETREAT,maxf(required,move_toward(_offset,0.,maxf(dt,0.)*RELEASE_RATE)))
	last_usec=Time.get_ticks_usec()-t0;last_sample_count=_starts.size()-1
	return -d*_offset

func is_releasing()->bool:return _offset>.0001
