extends StaticBody3D

enum LightEffect {
	PULSE,
	FLICKER,
}

@export var light_color: Color = Color(1.0, 0.45, 0.05, 1.0)
@export_range(0.1, 20.0, 0.1) var energy_multiplier: float = 3.0
@export_range(0.5, 20.0, 0.1) var emission_strength: float = 4.0
@export_range(1.0, 10.0, 0.1) var range_multiplier: float = 1.5
@export var effect_mode: LightEffect = LightEffect.PULSE
@export_range(0.2, 10.0, 0.1) var pulse_speed: float = 2.0
@export_range(0.0, 1.0, 0.05) var min_brightness: float = 0.25

var lights: Array[Light3D] = []
var base_light_energies: Array[float] = []
var emissive_materials: Array[StandardMaterial3D] = []
var base_emission_energies: Array[float] = []

var _time: float = 0.0
var _noise: FastNoiseLite = FastNoiseLite.new()

func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 6.5

	for node: Node in find_children("*Light*", "", true, false):
		print("Treffer: ", get_path_to(node), " -> ", node.get_class())
		_setup_node(node)
		for child: Node in node.find_children("*", "", true, false):
			_setup_node(child)

	print("Aktiviert: ", lights.size(), " Light3D, ", emissive_materials.size(), " leuchtende Materialien")

func _setup_node(node: Node) -> void:
	if node is Light3D:
		var light: Light3D = node as Light3D
		if lights.has(light):
			return
		light.visible = true
		light.light_color = light_color
		var boosted_energy: float = maxf(light.light_energy, 1.0) * energy_multiplier
		light.light_energy = boosted_energy
		if light is OmniLight3D:
			var omni: OmniLight3D = light as OmniLight3D
			omni.omni_range = maxf(omni.omni_range, 4.0) * range_multiplier
		elif light is SpotLight3D:
			var spot: SpotLight3D = light as SpotLight3D
			spot.spot_range = maxf(spot.spot_range, 4.0) * range_multiplier
		lights.append(light)
		base_light_energies.append(boosted_energy)
	elif node is MeshInstance3D:
		_boost_mesh_emission(node as MeshInstance3D)

func _boost_mesh_emission(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance.mesh == null:
		return
	for surface: int in mesh_instance.mesh.get_surface_count():
		var src_mat: Material = mesh_instance.get_active_material(surface)
		var unique_mat: StandardMaterial3D
		if src_mat is StandardMaterial3D:
			unique_mat = (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		else:
			unique_mat = StandardMaterial3D.new()

		if emissive_materials.has(unique_mat):
			continue

		unique_mat.albedo_color = light_color
		unique_mat.emission_enabled = true
		unique_mat.emission = light_color
		unique_mat.emission_energy_multiplier = emission_strength
		mesh_instance.set_surface_override_material(surface, unique_mat)
		emissive_materials.append(unique_mat)
		base_emission_energies.append(emission_strength)

func _process(delta: float) -> void:
	_time += delta
	var factor: float = 1.0

	if effect_mode == LightEffect.PULSE:
		var wave: float = (sin(_time * pulse_speed) + 1.0) * 0.5
		factor = lerpf(min_brightness, 1.0, wave)
	else:
		var raw: float = (_noise.get_noise_1d(_time) + 1.0) * 0.5
		factor = lerpf(min_brightness, 1.0, raw)
		if raw < 0.18:
			factor *= 0.25

	for i: int in lights.size():
		lights[i].light_energy = base_light_energies[i] * factor

	for i: int in emissive_materials.size():
		emissive_materials[i].emission_energy_multiplier = base_emission_energies[i] * factor
