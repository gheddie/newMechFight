@tool
extends Node3D

@export_group("Landschafts-Größe")
@export var terrain_size: float = 160.0 ## Gesamtbreite und -tiefe der Landschaft in Metern
@export var subdivisions: int = 120 ## Auflösung des Gitters (höher = feinere Hügel)

@export_group("Hügel & Wellen")
@export var hill_height: float = 4.5 ## Maximale Höhe der sanften Hügel in Metern
@export var noise_frequency: float = 0.018 ## Größe der Hügel (kleiner = breitere, sanftere Hügel)
@export var flat_spawn_radius: float = 10.0 ## Radius um die Mitte (0,0), der komplett flach für den Start bleibt
@export var noise_seed: int = 42

@export_group("Felsen & Deckung")
@export var rock_count: int = 35 ## Anzahl der Felsen in der Landschaft
@export var min_rock_scale: float = 0.8 ## Minimale Größe eines Felsens
@export var max_rock_scale: float = 3.2 ## Maximale Größe eines Felsens (große Deckungsfelsen)
@export var rock_clear_radius: float = 14.0 ## Freier Radius um den Startpunkt ohne Felsen

@onready var terrain_mesh_instance: MeshInstance3D = $TerrainMesh
@onready var terrain_collision: CollisionShape3D = $TerrainBody/CollisionShape3D
@onready var rocks_container: Node3D = $Rocks
@onready var robot: CharacterBody3D = $Robot
@onready var target_jeep: CharacterBody3D = get_node_or_null("TargetJeep")

var _noise: FastNoiseLite

func _ready() -> void:
	_setup_noise()
	_generate_terrain()
	_spawn_rocks()
	if not Engine.is_editor_hint():
		if robot:
			robot.position = Vector3(0.0, 0.2, 0.0)
		if target_jeep:
			target_jeep.position.y = _get_height_at(target_jeep.position.x, target_jeep.position.z)
			align_node_to_terrain(target_jeep, 1.0)

func _setup_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = noise_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = noise_frequency
	_noise.fractal_octaves = 3
	_noise.fractal_gain = 0.45

func _get_height_at(x: float, z: float) -> float:
	var dist_from_center := Vector2(x, z).length()
	var edge_factor := clampf((dist_from_center - flat_spawn_radius) / 14.0, 0.0, 1.0)
	edge_factor = smoothstep(0.0, 1.0, edge_factor)
	var n := (_noise.get_noise_2d(x, z) + 1.0) * 0.5
	return n * hill_height * edge_factor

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
	var col_mid := Color(0.34, 0.36, 0.30)
	var col_ridge := Color(0.45, 0.44, 0.41)

	for i in range(vertices.size()):
		var v := vertices[i]
		var h := _get_height_at(v.x, v.z)
		v.y = h
		vertices[i] = v
		
		var height_ratio := clampf(h / maxf(hill_height, 0.01), 0.0, 1.0)
		if height_ratio < 0.5:
			colors[i] = col_valley.lerp(col_mid, height_ratio * 2.0)
		else:
			colors[i] = col_mid.lerp(col_ridge, (height_ratio - 0.5) * 2.0)

	mesh_data[Mesh.ARRAY_VERTEX] = vertices
	mesh_data[Mesh.ARRAY_COLOR] = colors

	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_data)

	var final_st := SurfaceTool.new()
	final_st.create_from(array_mesh, 0)
	final_st.generate_normals()
	var final_mesh := final_st.commit()

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.88
	mat.metallic = 0.05
	final_mesh.surface_set_material(0, mat)

	terrain_mesh_instance.mesh = final_mesh
	terrain_collision.shape = final_mesh.create_trimesh_shape()

func _spawn_rocks() -> void:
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
		placed += 1

func _create_procedural_rock_mesh(rock_seed: int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 1.6
	sphere.radial_segments = 10
	sphere.rings = 6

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
