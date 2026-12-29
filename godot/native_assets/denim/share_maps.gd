@tool
extends EditorScenePostImport
## Only share textures whose source and complete import settings match.
## Re-evaluate on import so independently authored changes remain distinct.

func _post_import(scene: Node) -> Object:
	var known := {}
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(index) as StandardMaterial3D
			if not material:
				continue
			for slot in [BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC]:
				var texture := material.get_texture(slot)
				if not texture or texture.resource_path.is_empty():
					continue
				var path := texture.resource_path
				var config := ConfigFile.new()
				if config.load(path + ".import") != OK or not config.has_section("params"):
					continue
				var digest := FileAccess.get_sha256(path)
				if digest.is_empty():
					continue
				var params := {}
				for key in config.get_section_keys("params"):
					params[key] = config.get_value("params", key)
				var signature := digest + var_to_str(params)
				if known.has(signature):
					material.set_texture(slot, known[signature])
				else:
					known[signature] = texture
	return scene
