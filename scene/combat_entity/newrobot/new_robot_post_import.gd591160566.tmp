@tool
extends EditorScenePostImport

const REMOVE_ANIMS := ["default", "idle_loop", "tipple_loop"]
const LOOP_LENGTHS := {
	"StepInPlace": 45.0 / 30.0,
	"Walk": 85.0 / 30.0,
	"Idle": 121.0 / 30.0,
}
const EMISSION_ENERGY := 3.5

func _post_import(scene: Node) -> Object:
	var player := scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player:
		for lib_name in player.get_animation_library_list():
			var lib := player.get_animation_library(lib_name)
			for bad_name in REMOVE_ANIMS:
				if lib.has_animation(bad_name):
					lib.remove_animation(bad_name)
			for anim_name in LOOP_LENGTHS:
				if lib.has_animation(anim_name):
					var anim := lib.get_animation(anim_name)
					anim.length = LOOP_LENGTHS[anim_name]
					anim.loop_mode = Animation.LOOP_LINEAR

	_enable_light_emission(scene)
	return scene

func _enable_light_emission(node: Node) -> void:
	if node is MeshInstance3D and ".light." in node.name and node.mesh:
		for surface_idx in range(node.mesh.get_surface_count()):
			var base_mat := node.get_active_material(surface_idx)
			if base_mat is BaseMaterial3D:
				var light_mat := base_mat.duplicate() as BaseMaterial3D
				light_mat.emission_enabled = true
				light_mat.emission = light_mat.albedo_color
				light_mat.emission_energy_multiplier = EMISSION_ENERGY
				node.set_surface_override_material(surface_idx, light_mat)

	for child in node.get_children():
		_enable_light_emission(child)
