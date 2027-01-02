extends RefCounted
## Pure visual instance-index bookkeeping. Same two MultiMeshes, mesh/material,
## tile transforms, custom data, near/far selection and visibility counts as T16.
## No physics, asset, shader or LOD rule changes; regular tile membership is immutable.
var regular:Dictionary={}
var slots:Array=[[],[]] # tile at each contiguous visible slot
var index:Array=[{},{}] # tile -> slot index, for each tier
var initialized:=false
var last_writes:=0
var writes_total:=0
var updates:=0
func _write(world:Node,renderers:Array[MultiMesh],tier:int,slot:int,cell:Vector2i)->void:
	var org:Vector2=world.corner(cell)
	var mm:MultiMesh=renderers[tier]
	mm.set_instance_transform(slot,Transform3D(Basis.IDENTITY,Vector3(org.x,0.,org.y)))
	mm.set_instance_custom_data(slot,Color(float(cell.x)/255.,float(cell.y)/255.,0.,1.))
	last_writes+=1
func _append(world:Node,renderers:Array[MultiMesh],tier:int,cell:Vector2i)->void:
	var array:Array=slots[tier];var table:Dictionary=index[tier]
	assert(not table.has(cell) and array.size()<renderers[tier].instance_count)
	var slot:=array.size();array.append(cell);table[cell]=slot
	_write(world,renderers,tier,slot,cell)
func _erase(world:Node,renderers:Array[MultiMesh],tier:int,cell:Vector2i)->void:
	var array:Array=slots[tier];var table:Dictionary=index[tier]
	assert(table.has(cell))
	var slot:=int(table[cell]);var last:=array.size()-1
	if slot!=last:
		var last_cell:Vector2i=array[last]
		array[slot]=last_cell;table[last_cell]=slot
		_write(world,renderers,tier,slot,last_cell)
	array.pop_back();table.erase(cell)
func sync(world:Node,renderers:Array[MultiMesh],wanted:Dictionary,cols:int,rows:int)->void:
	assert(renderers.size()==2)
	last_writes=0;updates+=1
	if not initialized:
		for z in rows:
			for x in cols:
				if world._kind(z*cols+x)!=1:continue
				var cell:=Vector2i(x,z);regular[cell]=true
				_append(world,renderers,int(wanted.has(cell)),cell)
		initialized=true
	else:
		# Departing near cells move to far first: no transient near-slot overflow
		# for a dual focus of up to 50 ordinary tiles, even on a teleport.
		var leave:Array=[]
		for cell:Vector2i in index[1]:
			if not wanted.has(cell):leave.append(cell)
		for cell:Vector2i in leave:
			_erase(world,renderers,1,cell);_append(world,renderers,0,cell)
		for cell:Vector2i in wanted:
			if not regular.has(cell) or index[1].has(cell):continue
			_erase(world,renderers,0,cell);_append(world,renderers,1,cell)
	for tier in 2:renderers[tier].visible_instance_count=slots[tier].size()
	assert(slots[0].size()+slots[1].size()==regular.size())
	writes_total+=last_writes
func stats()->Dictionary:return {"regular":regular.size(),"near":slots[1].size(),"far":slots[0].size(),"updates":updates,"last_writes":last_writes,"writes_total":writes_total}

