extends BaseLevel
class_name Playground

const TargetDroneScene = preload("res://scene/combat_entity/enemy/drone/target_drone.tscn")
const TargetJeepScene = preload("res://scene/combat_entity/enemy/jeep/target_jeep.tscn")

@export_group("Drohnen-Spawner")
@export var drones_can_move: bool = true ## Vorbelegung: Drohnen bewegen sich
@export var spawn_area_x: Vector2 = Vector2(-15.0, 15.0)
@export var spawn_area_z: Vector2 = Vector2(-15.0, 15.0)
@export var spawn_height_range: Vector2 = Vector2(1.2, 4.5)
@export var min_distance_to_robot: float = 4.0

@onready var floor_mesh: CSGBox3D = $Floor
@onready var markers_node: Node3D = $Markers
@onready var robot_node: Node3D = get_node_or_null("Robot")
@onready var spawn_button: Button = $UI/SpawnDroneButton

func _ready() -> void:
	super._ready()
	_apply_calibration_grid()
	_spawn_distance_markers()
	get_tree().set_group("target_drones", "movement_enabled", drones_can_move)
	if spawn_button:
		spawn_button.pressed.connect(_on_spawn_drone_pressed)

func _unhandled_input(event: InputEvent) -> void:
	# Mit Taste 'T' zwischen Echtzeit und 25% Zeitlupe wechseln (ideal zum Prüfen der Füße)
	if event is InputEventKey and event.pressed and event.keycode == KEY_T:
		Engine.time_scale = 0.25 if Engine.time_scale == 1.0 else 1.0
		print("Zeitlupe aktiv: ", Engine.time_scale < 1.0)

func _on_spawn_drone_pressed() -> void:
	var drone := TargetDroneScene.instantiate()
	drone.set("movement_enabled", drones_can_move)
	var spawn_pos := _get_random_spawn_position()
	drone.position = spawn_pos
	add_child(drone)
	register_enemy(drone)

	var jeep := TargetJeepScene.instantiate()
	jeep.set("movement_enabled", drones_can_move)
	var jeep_pos := _get_random_spawn_position()
	jeep_pos.y = 0.0
	jeep.position = jeep_pos
	add_child(jeep)
	register_enemy(jeep)

func _get_random_spawn_position() -> Vector3:
	var robot_pos := robot_node.global_position if is_instance_valid(robot_node) else Vector3.ZERO
	var candidate := Vector3.ZERO

	for _attempt in range(25):
		var rx := randf_range(spawn_area_x.x, spawn_area_x.y)
		var rz := randf_range(spawn_area_z.x, spawn_area_z.y)
		var ry := randf_range(spawn_height_range.x, spawn_height_range.y)
		candidate = Vector3(rx, ry, rz)
		if Vector2(candidate.x, candidate.z).distance_to(Vector2(robot_pos.x, robot_pos.z)) >= min_distance_to_robot:
			break

	return candidate

func _apply_calibration_grid() -> void:
	# Erzeugt eine 100x100 Pixel Textur (1 Pixel = 1 cm auf einem 1x1m Kachel-Feld)
	var img := Image.create(100, 100, false, Image.FORMAT_RGB8)
	var col_light := Color(0.28, 0.30, 0.33)
	var col_dark := Color(0.22, 0.24, 0.27)
	var col_subgrid := Color(0.35, 0.38, 0.42)
	var col_border := Color(0.95, 0.55, 0.1) # Orange 1-Meter-Linie

	for x in range(100):
		for y in range(100):
			if x == 0 or y == 0:
				img.set_pixel(x, y, col_border)
			elif x % 10 == 0 or y % 10 == 0:
				img.set_pixel(x, y, col_subgrid)
			elif (x < 50 and y < 50) or (x >= 50 and y >= 50):
				img.set_pixel(x, y, col_light)
			else:
				img.set_pixel(x, y, col_dark)

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.uv1_triplanar = true # Sorgt dafür, dass 1 UV-Einheit exakt 1 Meter in der Welt entspricht!
	floor_mesh.material = mat

func _spawn_distance_markers() -> void:
	# Platziert alle 1 Meter kleine Markierungen entlang der Z-Achse (-20m bis +20m)
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.02
	post_mesh.bottom_radius = 0.02
	post_mesh.height = 0.4

	var mat_major := StandardMaterial3D.new()
	mat_major.albedo_color = Color(1.0, 0.4, 0.1) # Orange alle 5 Meter

	var mat_minor := StandardMaterial3D.new()
	mat_minor.albedo_color = Color(0.2, 0.8, 1.0) # Cyan jeden Meter

	for z in range(-18, 19):
		if z == 0:
			continue
		for x_side in [-1.2, 1.2]:
			var marker := MeshInstance3D.new()
			marker.mesh = post_mesh
			marker.position = Vector3(x_side, 0.2, z)
			marker.material_override = mat_major if z % 5 == 0 else mat_minor
			markers_node.add_child(marker)
