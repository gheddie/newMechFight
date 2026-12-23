extends EnemyBase
class_name TargetDrone

enum MovementMode {
	HOVER_IDLE,   ## Schwebt auf der Stelle und pendelt leicht
	PATROL_LINE,  ## Fliegt zwischen Startpunkt und patrullierender Achse hin und her
	ORBIT         ## Kreist um den Startpunkt
}

enum AIState {
	PATROL,       ## Normale Patrouille (HOVER_IDLE, PATROL_LINE oder ORBIT)
	COMBAT        ## Hat den Roboter entdeckt: kreist ausweichend und feuert zurück
}

@export_group("Flugverhalten (Patrouille)")
@export var movement_mode: MovementMode = MovementMode.PATROL_LINE
@export var move_speed: float = 1.4
@export var patrol_distance: float = 6.0 ## Halbe Strecke links/rechts (PATROL_LINE) oder Radius (ORBIT)
@export var patrol_axis: Vector3 = Vector3.RIGHT ## Bewegungsrichtung relativ zur Startausrichtung
@export var hover_amplitude: float = 0.15 ## Höhen-Pendeln in Metern
@export var hover_frequency: float = 1.2 ## Geschwindigkeit des Schwebe-Pendelns
@export var face_movement_dir: bool = true

@export_group("KI & Kampfverhalten")
@export var ai_enabled: bool = true ## Aktiviert Erkennung, Ausweichmanöver und Gegenfeuer
@export var detection_range: float = 38.0 ## Reichweite, ab der die Drohne den Roboter angreift (m)
@export var lose_target_range: float = 48.0 ## Reichweite, ab der die Drohne wieder auf Patrouille geht (m)
@export var preferred_combat_distance: float = 18.0 ## Bevorzugter Abstand zum Roboter im Kampf (m)
@export var combat_speed: float = 2.1 ## Fluggeschwindigkeit bei Ausweichmanövern (m/s)
@export var combat_hover_height: float = 2.2 ## Flughöhe über dem Roboter im Kampf (m)
@export var strafe_switch_interval: float = 5.5 ## Zeit (s) bis zum nächsten Richtungswechsel

@export_group("KI Bewaffnung")
@export var can_shoot: bool = true
@export var fire_interval: float = 2.0 ## Pause zwischen Salven (s)
@export var burst_count: int = 2 ## Schüsse pro Salve
@export var burst_delay: float = 0.18 ## Abstand zwischen Schüssen einer Salve (s)
@export var projectile_speed: float = 32.0 ## Geschwindigkeit der Laser-Geschosse (m/s)
@export var projectile_damage: float = 8.0 ## Schaden pro Treffer am Roboter
@export var aim_inaccuracy: float = 0.045 ## Leichte Streuung, damit der Roboter ausweichen kann

var movement_enabled: bool = true

var ai_state: AIState = AIState.PATROL
var target_robot: Node3D = null
var strafe_direction: float = 1.0
var smooth_strafe: float = 1.0
var strafe_timer: float = 0.0
var fire_timer: float = 1.2
var is_firing_burst: bool = false

var active_projectiles: Array[Dictionary] = []
var bolt_mesh: CylinderMesh
var bolt_material: StandardMaterial3D

@onready var mesh_instance: MeshInstance3D = $BodyMesh
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
var base_material: StandardMaterial3D

func _init() -> void:
	enemy_category = EnemyCategory.AIR
	target_height_offset = 0.0

func _on_enemy_ready() -> void:
	strafe_direction = 1.0 if randf() > 0.5 else -1.0
	smooth_strafe = strafe_direction
	strafe_timer = randf_range(2.5, strafe_switch_interval)

	if mesh_instance and mesh_instance.get_active_material(0) is StandardMaterial3D:
		base_material = mesh_instance.get_active_material(0).duplicate()
		mesh_instance.set_surface_override_material(0, base_material)

	_setup_projectile_resources()

func _setup_projectile_resources() -> void:
	bolt_mesh = CylinderMesh.new()
	bolt_mesh.top_radius = 0.028
	bolt_mesh.bottom_radius = 0.028
	bolt_mesh.height = 0.85
	bolt_mesh.radial_segments = 8

	bolt_material = StandardMaterial3D.new()
	bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bolt_material.albedo_color = Color(1.0, 0.22, 0.15, 1.0)
	bolt_material.emission_enabled = true
	bolt_material.emission = Color(1.0, 0.12, 0.08)
	bolt_material.emission_energy_multiplier = 3.0

func _physics_process(delta: float) -> void:
	_update_projectiles(delta)

	if is_destroyed:
		return

	time_passed += delta
	_update_hit_flash(delta)

	if ai_enabled:
		_update_ai_state()

	if not movement_enabled:
		velocity = Vector3.ZERO
		if ai_enabled and ai_state == AIState.COMBAT and is_instance_valid(target_robot):
			_aim_and_fire_at_robot(delta)
		return

	if ai_enabled and ai_state == AIState.COMBAT and is_instance_valid(target_robot):
		_process_combat_movement(delta)
	else:
		_process_patrol_movement(delta)

func _update_ai_state() -> void:
	if not is_instance_valid(target_robot):
		target_robot = _find_robot()

	if not is_instance_valid(target_robot):
		ai_state = AIState.PATROL
		return

	var dist := global_position.distance_to(target_robot.global_position)
	if ai_state == AIState.PATROL:
		if dist <= detection_range and _has_line_of_sight(target_robot):
			_enter_combat_state()
	elif ai_state == AIState.COMBAT:
		if dist > lose_target_range:
			ai_state = AIState.PATROL
			_restore_default_color()

func _enter_combat_state() -> void:
	if ai_state == AIState.COMBAT:
		return
	ai_state = AIState.COMBAT
	fire_timer = randf_range(0.5, fire_interval * 0.8)
	_restore_default_color()

func _process_patrol_movement(delta: float) -> void:
	var hover_offset := Vector3.UP * sin(time_passed * hover_frequency) * hover_amplitude
	var target_pos := spawn_position + hover_offset

	match movement_mode:
		MovementMode.HOVER_IDLE:
			pass

		MovementMode.PATROL_LINE:
			var world_axis := (spawn_basis * patrol_axis).normalized()
			var phase := sin(time_passed * (move_speed / maxf(patrol_distance, 0.1)))
			target_pos += world_axis * (phase * patrol_distance)

		MovementMode.ORBIT:
			var angle := time_passed * (move_speed / maxf(patrol_distance, 0.1))
			var orbit_offset := Vector3(cos(angle) * patrol_distance, 0.0, sin(angle) * patrol_distance)
			target_pos += spawn_basis * orbit_offset

	var move_delta := target_pos - global_position
	var desired_vel := move_delta / maxf(delta, 0.0001)
	velocity = velocity.lerp(desired_vel, 2.5 * delta)
	move_and_slide()

	if face_movement_dir:
		var flat_vel := Vector3(velocity.x, 0.0, velocity.z)
		if flat_vel.length_squared() > 0.05:
			var look_target := global_position + flat_vel
			var target_basis := global_transform.looking_at(look_target, Vector3.UP).basis
			global_transform.basis = global_transform.basis.slerp(target_basis, 4.0 * delta).orthonormalized()

func _process_combat_movement(delta: float) -> void:
	strafe_timer -= delta
	if strafe_timer <= 0.0:
		if randf() > 0.45:
			strafe_direction = -strafe_direction
		strafe_timer = randf_range(strafe_switch_interval * 0.8, strafe_switch_interval * 1.4)

	smooth_strafe = lerpf(smooth_strafe, strafe_direction, 1.4 * delta)

	var to_robot := target_robot.global_position - global_position
	var horiz_to_robot := Vector3(to_robot.x, 0.0, to_robot.z)
	var dist := horiz_to_robot.length()

	var forward_dir := horiz_to_robot.normalized() if dist > 0.01 else -global_transform.basis.z
	var right_dir := forward_dir.cross(Vector3.UP).normalized()

	var radial_factor := clampf((dist - preferred_combat_distance) * 0.18, -0.7, 0.7)
	var desired_y := target_robot.global_position.y + combat_hover_height + sin(time_passed * hover_frequency) * hover_amplitude

	var move_vec := forward_dir * radial_factor + right_dir * smooth_strafe * 0.85
	if move_vec.length() > 1.0:
		move_vec = move_vec.normalized()

	var desired_vel := move_vec * combat_speed
	desired_vel.y = (desired_y - global_position.y) * 1.5

	velocity = velocity.lerp(desired_vel, 1.8 * delta)
	move_and_slide()

	_aim_and_fire_at_robot(delta)

func _aim_and_fire_at_robot(delta: float) -> void:
	var robot_center := target_robot.global_position + Vector3.UP * robot_aim_height_offset
	var aim_dir := robot_center - global_position
	if aim_dir.length_squared() > 0.001:
		var target_basis := global_transform.looking_at(global_position + aim_dir, Vector3.UP).basis
		global_transform.basis = global_transform.basis.slerp(target_basis, 5.0 * delta).orthonormalized()

	if can_shoot and not is_firing_burst:
		fire_timer -= delta
		if fire_timer <= 0.0:
			fire_timer = fire_interval
			if _has_line_of_sight(target_robot):
				_fire_burst()

func _fire_burst() -> void:
	is_firing_burst = true
	for i in range(burst_count):
		if is_destroyed or not is_inside_tree() or not is_instance_valid(target_robot):
			break

		var forward := -global_transform.basis.z
		var spawn_pos := global_position + forward * 0.45 - Vector3.UP * 0.08
		var target_point := target_robot.global_position + Vector3.UP * robot_aim_height_offset
		var shoot_dir := (target_point - spawn_pos).normalized()

		if aim_inaccuracy > 0.0:
			shoot_dir = (shoot_dir + Vector3(
				randf_range(-aim_inaccuracy, aim_inaccuracy),
				randf_range(-aim_inaccuracy * 0.7, aim_inaccuracy * 0.7),
				randf_range(-aim_inaccuracy, aim_inaccuracy)
			)).normalized()

		var bolt := MeshInstance3D.new()
		bolt.mesh = bolt_mesh
		bolt.material_override = bolt_material
		bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(bolt)
		bolt.global_position = spawn_pos

		var up_ref := Vector3.UP if absf(shoot_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
		bolt.look_at(spawn_pos + shoot_dir, up_ref)
		bolt.rotate_object_local(Vector3.RIGHT, PI * 0.5)

		active_projectiles.append({
			"node": bolt,
			"pos": spawn_pos,
			"dir": shoot_dir,
			"traveled": 0.0
		})

		if i < burst_count - 1:
			await get_tree().create_timer(burst_delay).timeout

	is_firing_burst = false

func _update_projectiles(delta: float) -> void:
	if active_projectiles.is_empty():
		return

	var space_state := get_world_3d().direct_space_state
	var max_dist := lose_target_range * 1.3

	for i in range(active_projectiles.size() - 1, -1, -1):
		var proj := active_projectiles[i]
		var bolt: MeshInstance3D = proj["node"]
		if not is_instance_valid(bolt):
			active_projectiles.remove_at(i)
			continue

		var pos: Vector3 = proj["pos"]
		var dir: Vector3 = proj["dir"]
		var step := projectile_speed * delta
		var next_pos := pos + dir * step

		var query := PhysicsRayQueryParameters3D.create(pos, next_pos)
		query.exclude = [get_rid()]
		var hit := space_state.intersect_ray(query)

		if hit:
			var collider: Object = hit.get("collider")
			if collider and not (collider is Node and (collider as Node).is_in_group("enemies")):
				if collider.has_method("take_damage"):
					collider.call("take_damage", projectile_damage)
			bolt.queue_free()
			active_projectiles.remove_at(i)
			continue

		proj["pos"] = next_pos
		proj["traveled"] += step
		if proj["traveled"] >= max_dist:
			bolt.queue_free()
			active_projectiles.remove_at(i)
		else:
			bolt.global_position = next_pos

func _on_enemy_damage_taken(_amount: float) -> void:
	if ai_enabled:
		if not is_instance_valid(target_robot):
			target_robot = _find_robot()
		_enter_combat_state()
		if strafe_timer < 1.5:
			strafe_timer = 2.5

func _apply_hit_flash(active: bool) -> void:
	if not base_material:
		return
	if active:
		base_material.albedo_color = Color(1.0, 0.25, 0.2)
		base_material.emission_enabled = true
		base_material.emission = Color(1.0, 0.15, 0.1)
	else:
		_restore_default_color()

func _restore_default_color() -> void:
	if not base_material:
		return
	if ai_state == AIState.COMBAT:
		base_material.albedo_color = Color(0.85, 0.35, 0.18)
		base_material.emission_enabled = true
		base_material.emission = Color(0.55, 0.15, 0.05)
	else:
		base_material.albedo_color = Color(0.18, 0.55, 0.95)
		base_material.emission_enabled = true
		base_material.emission = Color(0.05, 0.25, 0.6)
