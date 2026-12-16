extends Node3D
class_name HomingMissile

var target: Node3D = null
var shooter_rid: RID
var damage: float = 35.0
var speed: float = 22.0
var turn_rate: float = 6.5
var max_lifetime: float = 5.0
var initial_launch_time: float = 0.16 # Kurze Startphase, bevor scharf eingelenkt wird

var time_alive: float = 0.0
var velocity: Vector3 = Vector3.ZERO

func setup(p_target: Node3D, p_shooter_rid: RID, p_damage: float, p_speed: float, p_turn_rate: float, initial_dir: Vector3) -> void:
	target = p_target
	shooter_rid = p_shooter_rid
	damage = p_damage
	speed = p_speed
	turn_rate = p_turn_rate
	velocity = initial_dir.normalized() * speed

func _ready() -> void:
	_build_visuals()

func _build_visuals() -> void:
	# Raketenkörper (Zylinder entlang der -Z-Achse)
	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.025
	cyl.bottom_radius = 0.04
	cyl.height = 0.36
	body.mesh = cyl
	body.rotation_degrees.x = 90.0

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.22, 0.25, 0.28)
	body_mat.metallic = 0.7
	body_mat.roughness = 0.3
	body.material_override = body_mat
	add_child(body)

	# Glühender Triebwerks-Kern am Heck (+Z)
	var thruster := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.045
	sphere.height = 0.14
	thruster.mesh = sphere
	thruster.position = Vector3(0.0, 0.0, 0.2)

	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(1.0, 0.55, 0.1)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.45, 0.05)
	flame_mat.emission_energy_multiplier = 4.0
	thruster.material_override = flame_mat
	add_child(thruster)

func _physics_process(delta: float) -> void:
	time_alive += delta
	if time_alive >= max_lifetime:
		queue_free()
		return

	# Zielverfolgung nach kurzer Startphase aktivieren
	if time_alive > initial_launch_time and is_instance_valid(target) and target.is_inside_tree() and target.visible:
		var to_target := (target.global_position - global_position).normalized()
		var current_dir := velocity.normalized()
		var new_dir := current_dir.slerp(to_target, clampf(turn_rate * delta, 0.0, 1.0)).normalized()
		velocity = new_dir * speed

	var step := velocity * delta
	var next_pos := global_position + step

	# Raycast für präzise Treffererkennung ohne Tunneling bei hohen Geschwindigkeiten
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, next_pos)
	if shooter_rid.is_valid():
		query.exclude = [shooter_rid]

	var hit := space_state.intersect_ray(query)
	if hit:
		global_position = hit["position"]
		_on_impact(hit.get("collider"))
		return

	global_position = next_pos
	if velocity.length_squared() > 0.01:
		look_at(global_position + velocity, Vector3.UP)

func _on_impact(collider: Object) -> void:
	var drone := _find_drone(collider)
	if drone and drone.has_method("take_damage"):
		drone.take_damage(damage)
	queue_free()

func _find_drone(obj: Object) -> Node:
	if not obj is Node:
		return null
	var curr: Node = obj
	while curr:
		if curr.is_in_group("target_drones") or curr.has_method("take_damage"):
			return curr
		curr = curr.get_parent()
	return null
