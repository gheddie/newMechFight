extends Node3D
class_name HomingMissile

var target: Node3D = null
var shooter_rid: RID
var damage: float = 35.0
var speed: float = 22.0
var turn_rate: float = 6.5
var max_lifetime: float = 5.0
var initial_launch_time: float = 0.14
var proximity_radius: float = 0.65 ## Löst Treffer aus, wenn die Rakete nahe genug an der Drohne vorbeistreift

var time_alive: float = 0.0
var velocity: Vector3 = Vector3.ZERO
var _last_target_pos: Vector3 = Vector3.ZERO
var _has_last_pos: bool = false

func setup(p_target: Node3D, p_shooter_rid: RID, p_damage: float, p_speed: float, p_turn_rate: float, initial_dir: Vector3) -> void:
	target = p_target
	shooter_rid = p_shooter_rid
	damage = p_damage
	speed = p_speed
	turn_rate = p_turn_rate
	velocity = initial_dir.normalized() * speed
	if is_instance_valid(target):
		_last_target_pos = target.global_position
		_has_last_pos = true

func _ready() -> void:
	_build_visuals()

func _build_visuals() -> void:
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

	var target_valid := is_instance_valid(target) and target.is_inside_tree() and target.visible
	if target_valid and "is_destroyed" in target and target.get("is_destroyed"):
		target_valid = false

	if target_valid:
		# Zielgeschwindigkeit bestimmen (falls CharacterBody3D oder über Positionsänderung)
		var target_vel := Vector3.ZERO
		if target is CharacterBody3D:
			target_vel = target.velocity
		elif _has_last_pos:
			target_vel = (target.global_position - _last_target_pos) / maxf(delta, 0.0001)
		_last_target_pos = target.global_position
		_has_last_pos = true

		if time_alive > initial_launch_time:
			var to_target := target.global_position - global_position
			var dist := to_target.length()

			# 1. Vorhaltepunkt (Lead-Prediction) berechnen
			var time_to_impact := clampf(dist / maxf(speed, 1.0), 0.0, 1.5)
			var intercept_pos := target.global_position + target_vel * time_to_impact
			var desired_dir := (intercept_pos - global_position).normalized()
			var current_dir := velocity.normalized()

			# 2. Anti-Orbit-Boost: Im Nahbereich (< 10 m) Wendigkeit stark erhöhen,
			# damit der Wenderadius immer kleiner als der Abstand zum Ziel bleibt
			var effective_turn_rate := turn_rate
			if dist < 10.0:
				var close_factor := 1.0 - (dist / 10.0)
				effective_turn_rate += close_factor * 14.0

			# Nach 1.2 Sekunden Flugzeit zusätzlich progressive Lenkverstärkung für garantierte Treffer
			if time_alive > 1.2:
				effective_turn_rate += (time_alive - 1.2) * 8.0

			# Winkelbasierte Rotation (rotate_toward auf Einheitsvektor via slerp)
			var angle_to_target := current_dir.angle_to(desired_dir)
			var max_step := effective_turn_rate * delta
			var t := 1.0 if angle_to_target <= 0.0001 else clampf(max_step / angle_to_target, 0.0, 1.0)
			var new_dir := current_dir.slerp(desired_dir, t).normalized()
			velocity = new_dir * speed

	var step := velocity * delta
	var next_pos := global_position + step

	# 3. Raycast für direkte Treffer
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, next_pos)
	if shooter_rid.is_valid():
		query.exclude = [shooter_rid]

	var hit := space_state.intersect_ray(query)
	if hit:
		global_position = hit["position"]
		_on_impact(hit.get("collider"))
		return

	# 4. Annäherungszünder (Proximity Fuse): Verhindert knappes Vorbeifliegen im letzten Moment
	if target_valid and time_alive > initial_launch_time:
		var closest_pt := Geometry3D.get_closest_point_to_segment(target.global_position, global_position, next_pos)
		if closest_pt.distance_to(target.global_position) <= proximity_radius:
			global_position = closest_pt
			_on_impact(target)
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
