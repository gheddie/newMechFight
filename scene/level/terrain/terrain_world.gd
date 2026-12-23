@tool
extends BaseLevel
class_name TerrainWorld

@export_group("Landschafts-Größe")
@export var terrain_size: float = 160.0 ## Gesamtbreite und -tiefe der Landschaft in Metern
@export var subdivisions: int = 160 ## Auflösung des Gitters (höher = feinere Hügel & Mikrorelief)

@export_group("Hügel & Wellen")
@export var hill_height: float = 4.5 ## Maximale Höhe der sanften Hügel in Metern
@export var noise_frequency: float = 0.018 ## Größe der Hügel (kleiner = breitere, sanftere Hügel)
@export var detail_height: float = 0.35 ## Höhe der feinen Bodenunebenheiten / Wellen
@export var detail_frequency: float = 0.14 ## Frequenz der feinen Bodenstruktur
@export var flat_spawn_radius: float = 10.0 ## Radius um die Mitte (0,0), der komplett flach für den Start bleibt
@export var noise_seed: int = 42

@export_group("Felsen & Deckung")
@export var rock_count: int = 35 ## Anzahl der Felsen in der Landschaft
@export var min_rock_scale: float = 0.8 ## Minimale Größe eines Felsens
@export var max_rock_scale: float = 3.2 ## Maximale Größe eines Felsens (große Deckungsfelsen)
@export var rock_clear_radius: float = 14.0 ## Freier Radius um den Startpunkt ohne Felsen

@export_group("Loses Geröll")
@export var scree_count: int = 420 ## Anzahl kleiner Steine & Geröllbrocken (MultiMesh, ohne Kollision)
@export var min_scree_scale: float = 0.08 ## Minimale Größe eines Geröllsteins
@export var max_scree_scale: float = 0.34 ## Maximale Größe eines Geröllsteins
@export var scree_clear_radius: float = 6.5 ## Freier Radius um den Startpunkt ohne Geröll
@export var scree_rock_cluster_chance: float = 0.55 ## Anteil des Gerölls, der sich rund um große Felsen sammelt

@onready var terrain_mesh_instance: MeshInstance3D = $TerrainMesh
@onready var terrain_collision: CollisionShape3D = $TerrainBody/CollisionShape3D
@onready var rocks_container: Node3D = $Rocks
@onready var robot: CharacterBody3D = $Robot
@onready var target_jeep: CharacterBody3D = get_node_or_null("TargetJeep")

var _noise: FastNoiseLite
var _detail_noise: FastNoiseLite
var _rock_centers: Array[Dictionary] = []
var _cached_terrain_mesh: Mesh = null
var _cached_terrain_shape: Shape3D = null

func _ready() -> void:	
	super._ready()	
	_setup_noise()
	_generate_terrain()
	_spawn_rocks()
	_spawn_scree()
	if not Engine.is_editor_hint():
		if robot:
			robot.position = Vector3(0.0, 0.2, 0.0)
		if target_jeep:
			target_jeep.position.y = _get_height_at(target_jeep.position.x, target_jeep.position.z)
			align_node_to_terrain(target_jeep, 1.0)

func _notification(what: int) -> void:
	if not Engine.is_editor_hint():
		return
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		if is_instance_valid(terrain_mesh_instance):
			_cached_terrain_mesh = terrain_mesh_instance.mesh
			terrain_mesh_instance.mesh = null
		if is_instance_valid(terrain_collision):
			_cached_terrain_shape = terrain_collision.shape
			terrain_collision.shape = null
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		if is_instance_valid(terrain_mesh_instance) and _cached_terrain_mesh:
			terrain_mesh_instance.mesh = _cached_terrain_mesh
		if is_instance_valid(terrain_collision) and _cached_terrain_shape:
			terrain_collision.shape = _cached_terrain_shape

func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = noise_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = noise_frequency
	_noise.fractal_octaves = 4
	_noise.fractal_gain = 0.5

	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = noise_seed + 77
	_detail_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	_detail_noise.frequency = detail_frequency
	_detail_noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	_detail_noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB

func _get_edge_factor(x: float, z: float) -> float:
	var dist_from_center := Vector2(x, z).length()
	var edge_factor := clampf((dist_from_center - flat_spawn_radius) / 14.0, 0.0, 1.0)
	return smoothstep(0.0, 1.0, edge_factor)

func _get_height_at(x: float, z: float) -> float:
	var edge_factor := _get_edge_factor(x, z)
	var n := (_noise.get_noise_2d(x, z) + 1.0) * 0.5
	var detail := _detail_noise.get_noise_2d(x, z) * detail_height
	return (n * hill_height + detail) * edge_factor

func align_node_to_terrain(target: Node3D, align_speed: float = 1.0) -> void:
	var p := target.global_position
	var eps := 0.35

	var h_l := _get_height_at(p.x - eps, p.z)
	var h_r := _get_height_at(p.x + eps, p.z)
	var h_b := _get_height_at(p.x, p.z - eps)
	var h_f := _get_height_at(p.x, p.z + eps)

	var tangent_x := Vector3(eps * 2.0, h_r - h_l, 0.0)
	var tangent_z := Vector3(0.0, h_f - h_b, eps * 2.0)
	var floor_normal := tangent_z.cross(tangent_x).normalized()

	var current_scale := target.scale
	var current_basis := target.global_transform.basis.orthonormalized()
	var forward := -current_basis.z
	var right := forward.cross(floor_normal).normalized()
	if right.length_squared() < 0.0001:
		return
	var aligned_forward := floor_normal.cross(right).normalized()
	var target_basis := Basis(right, floor_normal, -aligned_forward).orthonormalized()

	var blended_basis: Basis
	if align_speed >= 1.0:
		blended_basis = target_basis
	else:
		blended_basis = current_basis.slerp(target_basis, align_speed)

	target.global_transform.basis = blended_basis.scaled(current_scale)

func _create_terrain_material() -> StandardMaterial3D:
	var surface_noise := FastNoiseLite.new()
	surface_noise.seed = noise_seed + 211
	surface_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	surface_noise.frequency = 0.09
	surface_noise.fractal_octaves = 4
	surface_noise.fractal_gain = 0.55

	var albedo_tex := NoiseTexture2D.new()
	albedo_tex.width = 512
	albedo_tex.height = 512
	albedo_tex.seamless = true
	albedo_tex.noise = surface_noise
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([
		Color(0.72, 0.71, 0.68),
		Color(0.92, 0.91, 0.88),
		Color(1.0, 0.99, 0.96)
	])
	albedo_tex.color_ramp = ramp

	var bump_tex := NoiseTexture2D.new()
	bump_tex.width = 512
	bump_tex.height = 512
	bump_tex.seamless = true
	bump_tex.as_normal_map = true
	bump_tex.bump_strength = 6.5
	bump_tex.noise = surface_noise

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = albedo_tex
	mat.normal_enabled = true
	mat.normal_texture = bump_tex
	mat.normal_scale = 0.85
	mat.uv1_scale = Vector3(26.0, 26.0, 26.0)
	mat.roughness = 0.92
	mat.metallic = 0.04
	return mat

func _generate_terrain() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(terrain_size, terrain_size)
	plane.subdivide_width = subdivisions
	plane.subdivide_depth = subdivisions

	var st := SurfaceTool.new()
	st.create_from(plane, 0)
	var mesh_data := st.commit_to_arrays()
	var vertices: PackedVector3Array = mesh_data[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(vertices.size())

	var col_valley := Color(0.24, 0.28, 0.22)
	var col_mid := Color(0.35, 0.36, 0.30)
	var col_ridge := Color(0.46, 0.44, 0.40)
	var col_gravel := Color(0.41, 0.39, 0.36)

	for i in range(vertices.size()):
		var v := vertices[i]
		var h := _get_height_at(v.x, v.z)
		v.y = h
		vertices[i] = v

		var height_ratio := clampf(h / maxf(hill_height, 0.01), 0.0, 1.0)
		var base_col: Color
		if height_ratio < 0.5:
			base_col = col_valley.lerp(col_mid, height_ratio * 2.0)
		else:
			base_col = col_mid.lerp(col_ridge, (height_ratio - 0.5) * 2.0)

		var gravel_patch := clampf((_detail_noise.get_noise_2d(v.x * 1.4, v.z * 1.4) + 0.2) * 1.1, 0.0, 1.0)
		colors[i] = base_col.lerp(col_gravel, gravel_patch * 0.55)

	mesh_data[Mesh.ARRAY_VERTEX] = vertices
	mesh_data[Mesh.ARRAY_COLOR] = colors

	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_data)

	var final_st := SurfaceTool.new()
	final_st.create_from(array_mesh, 0)
	final_st.generate_normals()
	final_st.generate_tangents()
	var final_mesh := final_st.commit()
	final_mesh.surface_set_material(0, _create_terrain_material())

	terrain_mesh_instance.mesh = final_mesh
	terrain_collision.shape = final_mesh.create_trimesh_shape()

func _spawn_rocks() -> void:
	_rock_centers.clear()
	for child in rocks_container.get_children():
		child.queue_free()

	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed + 100

	var rock_variants: Array[ArrayMesh] = []
	var collision_variants: Array[ConvexPolygonShape3D] = []
	for v_idx in range(3):
		var rock_mesh := _create_procedural_rock_mesh(noise_seed + v_idx * 31)
		rock_variants.append(rock_mesh)
		collision_variants.append(rock_mesh.create_convex_shape())

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.38, 0.37, 0.35)
	rock_mat.roughness = 0.92
	rock_mat.metallic = 0.05

	var half_limit := (terrain_size * 0.5) - 8.0
	var placed := 0
	var attempts := 0

	while placed < rock_count and attempts < rock_count * 10:
		attempts += 1
		var rx := rng.randf_range(-half_limit, half_limit)
		var rz := rng.randf_range(-half_limit, half_limit)

		if Vector2(rx, rz).length() < rock_clear_radius:
			continue

		var ry := _get_height_at(rx, rz)
		var variant_idx := rng.randi_range(0, rock_variants.size() - 1)
		var base_s := rng.randf_range(min_rock_scale, max_rock_scale)
		var rock_scale := Vector3(
			base_s * rng.randf_range(0.85, 1.35),
			base_s * rng.randf_range(0.65, 1.25),
			base_s * rng.randf_range(0.85, 1.35)
		)

		var rock_body := StaticBody3D.new()
		rock_body.name = "Rock_%d" % placed
		rock_body.position = Vector3(rx, ry - 0.15 * rock_scale.y, rz)
		rock_body.rotation = Vector3(
			rng.randf_range(-0.15, 0.15),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.15, 0.15)
		)
		rock_body.scale = rock_scale

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = rock_variants[variant_idx]
		mesh_inst.material_override = rock_mat
		rock_body.add_child(mesh_inst)

		var col_shape := CollisionShape3D.new()
		col_shape.shape = collision_variants[variant_idx]
		rock_body.add_child(col_shape)

		rocks_container.add_child(rock_body)
		_rock_centers.append({
			"pos": Vector2(rx, rz),
			"radius": maxf(rock_scale.x, rock_scale.z)
		})
		placed += 1

func _spawn_scree() -> void:
	if scree_count <= 0:
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed + 303

	var scree_mesh := _create_procedural_rock_mesh(noise_seed + 509, 6, 4)
	var scree_mat := StandardMaterial3D.new()
	scree_mat.vertex_color_use_as_albedo = true
	scree_mat.roughness = 0.94
	scree_mat.metallic = 0.04

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = scree_mesh
	multimesh.instance_count = scree_count

	var palette := PackedColorArray([
		Color(0.33, 0.32, 0.30),
		Color(0.41, 0.39, 0.36),
		Color(0.47, 0.44, 0.40),
		Color(0.29, 0.29, 0.27)
	])

	var half_limit := (terrain_size * 0.5) - 3.0
	var placed := 0
	var attempts := 0

	while placed < scree_count and attempts < scree_count * 8:
		attempts += 1
		var sx := 0.0
		var sz := 0.0

		if not _rock_centers.is_empty() and rng.randf() < scree_rock_cluster_chance:
			var rock_info: Dictionary = _rock_centers[rng.randi_range(0, _rock_centers.size() - 1)]
			var center: Vector2 = rock_info["pos"]
			var rock_r: float = rock_info["radius"]
			var angle := rng.randf_range(0.0, TAU)
			var dist := rock_r + rng.randf_range(0.35, 4.8)
			sx = clampf(center.x + cos(angle) * dist, -half_limit, half_limit)
			sz = clampf(center.y + sin(angle) * dist, -half_limit, half_limit)
		else:
			sx = rng.randf_range(-half_limit, half_limit)
			sz = rng.randf_range(-half_limit, half_limit)

		if Vector2(sx, sz).length() < scree_clear_radius:
			continue

		var sy := _get_height_at(sx, sz)
		var base_s := rng.randf_range(min_scree_scale, max_scree_scale)
		var piece_scale := Vector3(
			base_s * rng.randf_range(0.75, 1.45),
			base_s * rng.randf_range(0.45, 0.95),
			base_s * rng.randf_range(0.75, 1.45)
		)

		var basis := Basis.from_euler(Vector3(
			rng.randf_range(-0.4, 0.4),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.4, 0.4)
		)).scaled(piece_scale)

		var xform := Transform3D(basis, Vector3(sx, sy - 0.18 * piece_scale.y, sz))
		multimesh.set_instance_transform(placed, xform)
		multimesh.set_instance_color(placed, palette[rng.randi_range(0, palette.size() - 1)])
		placed += 1

	multimesh.visible_instance_count = placed

	var scree_instance := MultiMeshInstance3D.new()
	scree_instance.name = "LooseScree"
	scree_instance.multimesh = multimesh
	scree_instance.material_override = scree_mat
	rocks_container.add_child(scree_instance)

func _create_procedural_rock_mesh(rock_seed: int, radial_segs: int = 10, ring_count: int = 6) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 1.6
	sphere.radial_segments = radial_segs
	sphere.rings = ring_count

	var st := SurfaceTool.new()
	st.create_from(sphere, 0)
	var arrays := st.commit_to_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]

	var rock_noise := FastNoiseLite.new()
	rock_noise.seed = rock_seed
	rock_noise.frequency = 1.4

	for i in range(verts.size()):
		var v := verts[i]
		var n := rock_noise.get_noise_3dv(v * 1.8)
		v *= (0.85 + n * 0.35)
		if v.y < 0.0:
			v.y *= 0.55
		verts[i] = v

	arrays[Mesh.ARRAY_VERTEX] = verts
	var raw_mesh := ArrayMesh.new()
	raw_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var flat_st := SurfaceTool.new()
	flat_st.create_from(raw_mesh, 0)
	flat_st.deindex()
	flat_st.generate_normals()
	return flat_st.commit()
