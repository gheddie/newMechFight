class_name HomingMissile
extends Node3D

var target: Node3D
var shooter_rid: RID
var damage: float = 35.0
var speed: float = 22.0
var turn_rate: float = 6.5
var max_lifetime: float = 5.0
var proximity_radius: float = 0.85

var velocity: Vector3 = Vector3.FORWARD
var _age: float = 0.0
var _smoke_trail: CPUParticles3D

func _ready() -> void:
	_build_visuals()

func setup(
	p_target: Node3D,
	p_shooter_rid: RID,
	p_damage: float,
	p_speed: float,
	p_turn_rate: float,
	launch_dir: Vector3
) -> void:
	target = p_target
	shooter_rid = p_shooter_rid
	damage = p_damage
	speed = p_speed
	turn_rate = p_turn_rate
	velocity = launch_dir.normalized() * speed

func _get_target_aim_pos(node: Node3D) -> Vector3:
	if not is_instance_valid(node):
		return global_position
	if node.has_method("get_target_world_position"):
		return node.call("get_target_world_position")
	return node.global_position

func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= max_lifetime:
		_explode_and_free()
		return

	var current_dir := velocity.normalized() if velocity.length_squared() > 0.0001 else -global_transform.basis.z
	if is_instance_valid(target) and target.is_inside_tree():
		var target_pos := _get_target_aim_pos(target)
		var dist := global_position.distance_to(target_pos)
		var lead_time := clampf(dist / maxf(speed, 1.0), 0.0, 0.35)
		var intercept_pos := target_pos
		if target is CharacterBody3D:
			intercept_pos += (target as CharacterBody3D).velocity * lead_time
		var desired_dir := (intercept_pos - global_position).normalized()
		var blend := clampf(turn_rate * delta, 0.0, 1.0)
		current_dir = current_dir.slerp(desired_dir, blend).normalized()

	velocity = current_dir * speed
	var next_pos := global_position + velocity * delta

	if is_instance_valid(target) and target.is_inside_tree():
		var aim_pos := _get_target_aim_pos(target)
		var closest := Geometry3D.get_closest_point_to_segment(aim_pos, global_position, next_pos)
		if closest.distance_to(aim_pos) <= proximity_radius:
			_on_impact(target, closest)
			return

	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, next_pos)
	query.exclude = [shooter_rid]
	query.hit_back_faces = true
	var hit := space_state.intersect_ray(query)
	if hit:
		_on_impact(hit.get("collider"), hit.get("position", next_pos))
		return

	global_position = next_pos
	var up_ref := Vector3.UP if absf(current_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	look_at(global_position + current_dir, up_ref)

func _on_impact(collider: Object, hit_pos: Vector3) -> void:
	var root_target := MechTargeting.get_drone_root(collider)
	if root_target != null:
		_apply_damage(root_target, hit_pos)
	elif collider and collider.has_method("take_damage"):
		collider.call("take_damage", damage)
	_explode_and_free()

func _apply_damage(node: Node3D, hit_pos: Vector3) -> void:
	if not is_instance_valid(node):
		return
	if node.has_method("take_damage"):
		node.call("take_damage", damage)
	elif node.has_method("apply_damage"):
		node.call("apply_damage", damage)
	elif node.has_method("hit"):
		node.call("hit", damage, hit_pos)
	elif "health" in node:
		node.set("health", float(node.get("health")) - damage)
	elif "hp" in node:
		node.set("hp", float(node.get("hp")) - damage)

func _explode_and_free() -> void:
	if is_instance_valid(_smoke_trail) and is_inside_tree():
		var parent_node := get_parent()
		if is_instance_valid(parent_node):
			_smoke_trail.emitting = false
			_smoke_trail.reparent(parent_node, true)
			var cleanup_timer := parent_node.get_tree().create_timer(_smoke_trail.lifetime + 0.1)
			cleanup_timer.timeout.connect(func():
				if is_instance_valid(_smoke_trail):
					_smoke_trail.queue_free()
			)
	queue_free()

func _build_visuals() -> void:
	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.028
	body_mesh.bottom_radius = 0.034
	body_mesh.height = 0.36
	body_mesh.radial_segments = 12

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.82, 0.84, 0.86)
	body_mat.metallic = 0.65
	body_mat.roughness = 0.32
	body_mesh.material = body_mat

	var body := MeshInstance3D.new()
	body.name = "MissileBody"
	body.mesh = body_mesh
	body.rotation.x = PI * 0.5
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)

	var nose_mesh := CylinderMesh.new()
	nose_mesh.top_radius = 0.0
	nose_mesh.bottom_radius = 0.028
	nose_mesh.height = 0.1
	nose_mesh.radial_segments = 12

	var nose_mat := StandardMaterial3D.new()
	nose_mat.albedo_color = Color(0.85, 0.18, 0.14)
	nose_mat.roughness = 0.4
	nose_mesh.material = nose_mat

	var nose := MeshInstance3D.new()
	nose.name = "MissileNose"
	nose.mesh = nose_mesh
	nose.rotation.x = PI * 0.5
	nose.position = Vector3(0.0, 0.0, -0.23)
	nose.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(nose)

	_smoke_trail = CPUParticles3D.new()
	_smoke_trail.name = "SmokeTrail"
	_smoke_trail.position = Vector3(0.0, 0.0, 0.22)
	_smoke_trail.amount = 36
	_smoke_trail.lifetime = 0.85
	_smoke_trail.local_coords = false
	_smoke_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke_trail.direction = Vector3(0.0, 0.0, 1.0)
	_smoke_trail.spread = 8.0
	_smoke_trail.initial_velocity_min = 0.2
	_smoke_trail.initial_velocity_max = 0.6
	_smoke_trail.gravity = Vector3(0.0, 0.15, 0.0)
	_smoke_trail.scale_amount_min = 0.05
	_smoke_trail.scale_amount_max = 0.16

	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 0.25
	smoke_mesh.height = 0.5
	smoke_mesh.radial_segments = 6
	smoke_mesh.rings = 3

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.albedo_color = Color(0.75, 0.77, 0.8, 0.42)
	smoke_mat.roughness = 1.0
	smoke_mesh.material = smoke_mat

	_smoke_trail.mesh = smoke_mesh
	add_child(_smoke_trail)
