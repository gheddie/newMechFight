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
var _smoke_trail: CPUParticles3D = null

func setup(p_target, p_shooter_rid: RID, p_damage: float, p_speed: float, p_turn_rate: float, initial_dir: Vector3) -> void:
	target = p_target as Node3D if (is_instance_valid(p_target) and p_target is Node3D) else null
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

	_setup_smoke_trail()

func _setup_smoke_trail() -> void:
	_smoke_trail = CPUParticles3D.new()
	_smoke_trail.name = "SmokeTrail"
	_smoke_trail.position = Vector3(0.0, 0.0, 0.22)
	_smoke_trail.amount = 75
	_smoke_trail.lifetime = 1.15
	_smoke_trail.local_coords = false
	_smoke_trail.emitting = true
	_smoke_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Leichte Ausstoß-Geschwindigkeit nach hinten + dezente Verwirbelung
	_smoke_trail.direction = Vector3(0.0, 0.0, 1.0)
	_smoke_trail.spread = 18.0
	_smoke_trail.initial_velocity_min = 0.6
	_smoke_trail.initial_velocity_max = 1.4
	_smoke_trail.gravity = Vector3(0.0, 0.35, 0.0) # Rauch steigt ganz leicht auf
	_smoke_trail.damping_min = 1.2
	_smoke_trail.damping_max = 2.0

	# Rauchwolken dehnen sich auf und lösen sich sanft auf
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.35, 0.85))
	scale_curve.add_point(Vector2(1.0, 1.45))
	_smoke_trail.scale_amount_min = 0.18
	_smoke_trail.scale_amount_max = 0.28
	_smoke_trail.scale_amount_curve = scale_curve

	var color_ramp := Gradient.new()
	color_ramp.set_color(0, Color(1.0, 0.82, 0.55, 0.85))   # Warmes Mündungsglühen direkt hinter der Düse
	color_ramp.add_point(0.15, Color(0.82, 0.84, 0.86, 0.62)) # Dichter hellgrauer Rauch
	color_ramp.set_color(color_ramp.get_point_count() - 1, Color(0.75, 0.78, 0.82, 0.0)) # Transparentes Ausblenden
	_smoke_trail.color_ramp = color_ramp

	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 0.35
	smoke_mesh.height = 0.7
	smoke_mesh.radial_segments = 8
	smoke_mesh.rings = 4

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.roughness = 1.0
	smoke_mesh.material = smoke_mat

	_smoke_trail.mesh = smoke_mesh
	add_child(_smoke_trail)

func _physics_process(delta: float) -> void:
	time_alive += delta
	if time_alive >= max_lifetime:
		_cleanup_and_free()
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
	_cleanup_and_free()

func _cleanup_and_free() -> void:
	# Rauchspur vor dem Löschen der Rakete abkoppeln, damit sie noch realistisch ausklingt
	if is_instance_valid(_smoke_trail) and get_parent():
		var trail := _smoke_trail
		_smoke_trail = null
		var trail_pos := trail.global_position
		remove_child(trail)
		get_parent().add_child(trail)
		trail.global_position = trail_pos
		trail.emitting = false
		get_tree().create_timer(trail.lifetime + 0.1).timeout.connect(func():
			if is_instance_valid(trail):
				trail.queue_free()
		)
	queue_free()

func _find_drone(obj: Object) -> Node:
	if not obj is Node:
		return null
	var curr: Node = obj
	while curr:
		if curr is EnemyBase or curr.is_in_group("enemies") or curr.is_in_group("target_drones") or curr.has_method("take_damage"):
			return curr
		curr = curr.get_parent()
	return null
