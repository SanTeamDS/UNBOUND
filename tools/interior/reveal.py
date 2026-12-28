# Studio trim. Cross sections follow the inside edges of both glass apertures.
def sweep(rows):
 mesh=bpy.data.meshes.new("Reveal")
 n=len(rows[0])
 faces=[(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(len(rows)-1) for j in range(n)]
 faces += [tuple(reversed(range(n))),tuple(range((len(rows)-1)*n,len(rows)*n))]
 mesh.from_pydata([v for row in rows for v in row],[],faces)
 import bmesh
 bm=bmesh.new();bm.from_mesh(mesh);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(mesh);bm.free()
 for poly in mesh.polygons:poly.use_smooth=True
 mesh.materials.append(mats["Soft"])
 ob=bpy.data.objects.new("Reveal",mesh);bpy.context.scene.collection.objects.link(ob);groups["Cabin"].append(ob)
for side in [-1,1]:
 rows=[]
 for y in np.linspace(1.038,1.441,36):
  t=y-1.26
  a=Vector((.626-.50*t,-.077+1.20*t-.75*t*t))
  b=Vector((.557-.45*t,-.264+1.91*t+.7*t*t))
  row=[]
  for u,v in [(0,0),(.012,.009),(.04,.015),(.12,.019),(.5,.042),(.88,.024),(.96,.015),(.988,.009),(1,0),(.99,-.007),(.94,-.01),(.5,-.01),(.06,-.01),(.01,-.007)]:
   x,z=a.lerp(b,u)
   row.append((side*(x-v-max(0,1.14-y)*.34*math.sin(math.pi*u)),-z-.23*v,y))
  rows.append(row)
 sweep(rows)
rows=[]
for x in np.linspace(-.644,.644,81):
 z=-.609+.233*x*x
 y=1.125-.037*x*x
 rows.append([(x,-z-dz,y+dy) for dz,dy in [(-.03,-.05),(-.009,-.005),(-.005,-.001),(0,0),(.006,-.001),(.012,-.005),(.019,-.017),(.036,-.048),(.152,-.063),(.17,-.104),(.006,-.084)]])
sweep(rows)


