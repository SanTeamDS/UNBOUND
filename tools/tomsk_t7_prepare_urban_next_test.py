from pathlib import Path
r=Path('.');t=(r/'tools/tomsk_t7_urban_test.gd').read_text('utf-8-sig')
t=t.replace('var failures:=0','var failures:=0\nvar green_rows:Array=[]\nvar shader_rows:Array=[]')
old='{"name":"soviet","xz":[-2109.7668,1648.7196],"camera":[60,27,42],"look":12}'
assert old in t
t=t.replace(old,'{"name":"wood","xz":[-2821,2290],"camera":[100,70,-70],"look":7},{"name":"park","xz":[-1646,2247],"camera":[65,40,-65],"look":5},{"name":"park974","xz":[-2800,1458],"camera":[70,35,-55],"look":5}')
old='\t\t\tvar im:=root.get_texture().get_image();im.save_png(output.get_basename()+"_"+str(v.name)+".png");print("URBAN RENDER ",v.name)'
assert old in t
t=t.replace(old,old+'''
\t\t\tvar g:Node=t.find_child("TomskT7ProceduralGreenery",true,false)
\t\t\tif g!=null:
\t\t\t\tvar stats:Dictionary=g.call("stats");check(int(stats.physics_nodes)==0,"greenery physics-free");green_rows.append({"view":v.name,"stats":stats})
\t\t\t\tif str(v.name)=="wood":check(int(stats.active_procedural_plants)>0,"wood active")
\t\t\tvar road_count:=0;var facade_count:=0
\t\t\tfor n:Node in t.roads.get_children():
\t\t\t\tif n is MeshInstance3D and n.mesh!=null:
\t\t\t\t\tfor i in n.mesh.get_surface_count():
\t\t\t\t\t\tvar mat:Material=n.mesh.surface_get_material(i)
\t\t\t\t\t\tif mat is ShaderMaterial and mat.shader.resource_path.ends_with("TomskT7UrbanRoadSurface.gdshader"):road_count+=1
\t\t\tfor n:Node in t.buildings.get_children():
\t\t\t\tif n is MeshInstance3D and n.mesh!=null:
\t\t\t\t\tvar mat:Material=n.mesh.surface_get_material(0)
\t\t\t\t\tif mat is ShaderMaterial and mat.shader.resource_path.ends_with("TomskT7UrbanFacadeNext.gdshader"):facade_count+=1
\t\t\tif OS.get_cmdline_user_args().has("--tomsk-t7-urban-road-materials"):check(road_count>0,"road next shader active")
\t\t\tif OS.get_cmdline_user_args().has("--tomsk-t7-urban-facade-next"):check(facade_count>0,"facade next shader active")
\t\t\tshader_rows.append({"view":v.name,"road_surfaces":road_count,"facade_meshes":facade_count})''')
old='"failures":failures,"urban":urban';assert old in t;t=t.replace(old,'"failures":failures,"greenery":green_rows,"shaders":shader_rows,"urban":urban')
(r/'tools/tomsk_t7_urban_next_test.gd').write_text(t,encoding='utf8')
(r/'build/tomsk_t7_patch_world/project/tests/integration/TomskT7UrbanNextTest.gd').write_text(t,encoding='utf8')

