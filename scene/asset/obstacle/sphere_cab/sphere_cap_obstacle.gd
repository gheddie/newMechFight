@tool
extends StaticBody3D
class_name SphereCapObstacle

@export var radius: float = 5.0:
	set(value):
		radius = maxf(value, 0.1)
		if is_node_ready():
			_rebuild()

@export_range(0.01, 2.0, 0.01) var height_ratio_of_radius: float = 0.2:
	set(value):
		height_ratio_of_radius = clampf(value, 0.01, 2.0)
		if is_node_ready():
			_rebuild()

@export_range(8, 64, 1) var radial_segments: int = 32:
	set(value):
		radial_segments = maxi(value, 8)
		if is_node_ready():
			_rebuild()

@export_range(2, 32, 1) var ring_segments: int = 10:
	set(value):
		ring_segments = maxi(value, 2)
		if is_node_ready():
			_rebuild()

@export var surface_color: Color = Color(0.52, 0.5, 0.46, 1.0):
	set(value):
		surface_color = value
		if is_node_ready():
			_rebuild()

@onready var _mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var _collision_shape: CollisionShape3D = $CollisionShape3D

func _ready() -> void:
	_rebuild()

func _rebuild() -> void:
	var h: float = radius * height_ratio_of_radius
	var y_cut: float = radius - h
	var theta_max: float = acos(clampf(y_cut / radius, -1.0, 1.0))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = surface_color
	mat.roughness = 0.85
	st.set_material(mat)

	var apex := Vector3(0.0, h, 0.0)
	var rings: Array[Array] = []

	for r in range(1, ring_segments + 1):
		var theta: float = theta_max * (float(r) / float(ring_segments))
		var ring_r: float = radius * sin(theta)
		var y: float = radius * cos(theta) - y_cut
		var ring_pts: Array[Vector3] = []
		for s in range(radial_segments):
			var phi: float = TAU * (float(s) / float(radial_segments))
			ring_pts.append(Vector3(cos(phi) * ring_r, y, sin(phi) * ring_r))
		rings.append(ring_pts)

	# Oberste Kappe um den Scheitelpunkt
	var first_ring: Array = rings[0]
	for s in range(radial_segments):
		var next_s: int = (s + 1) % radial_segments
		st.add_vertex(apex)
		st.add_vertex(first_ring[next_s])
		st.add_vertex(first_ring[s])

	# Zwischenringe der Kugelkappe
	for r in range(rings.size() - 1):
		var upper: Array = rings[r]
		var lower: Array = rings[r + 1]
		for s in range(radial_segments):
			var next_s: int = (s + 1) % radial_segments
			st.add_vertex(upper[s])
			st.add_vertex(upper[next_s])
			st.add_vertex(lower[s])

			st.add_vertex(upper[next_s])
			st.add_vertex(lower[next_s])
			st.add_vertex(lower[s])

	# Flache Schnittfläche unten bei y = 0
	var base_center := Vector3.ZERO
	var bottom_ring: Array = rings[rings.size() - 1]
	for s in range(radial_segments):
		var next_s: int = (s + 1) % radial_segments
		st.add_vertex(base_center)
		st.add_vertex(bottom_ring[s])
		st.add_vertex(bottom_ring[next_s])

	st.generate_normals()
	var arr_mesh := st.commit()
	_mesh_instance.mesh = arr_mesh
	_collision_shape.shape = arr_mesh.create_convex_shape()
