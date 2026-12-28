import json,struct,numpy as np
from pathlib import Path
from scipy.spatial import cKDTree
H=Path(__file__).resolve().parent
src=Path('D:/DS/Work/Projects/Slipstream/godot/art/cars_hd/sport/sport_3.glb')
target=H.parents[1]/'godot/vehicles/unbound/view/sport97.glb'
class Mesh:
 def __init__(self,path):
  self.data=bytearray(path.read_bytes())
  a=struct.unpack_from('<I',self.data,12)[0]
  self.d=json.loads(self.data[20:20+a])
  self.base=28+a
  self.parts={self.d['materials'][p['material']]['name']:p for p in self.d['meshes'][0]['primitives']}
 def arr(self,j):
  x=self.d['accessors'][j];v=self.d['bufferViews'][x['bufferView']]
  return np.frombuffer(self.data,{5125:'<u4',5123:'<u2',5126:'<f4'}[x['componentType']],x['count']*(3 if x['type']=='VEC3' else 1),self.base+v.get('byteOffset',0)+x.get('byteOffset',0)).reshape((-1,3))
 def part(self,k):
  p=self.parts[k]
  return self.arr(p['attributes']['POSITION']),self.arr(p['attributes']['NORMAL']),self.arr(p['indices'])
old=Mesh(H/'before.glb')
new=Mesh(src)
