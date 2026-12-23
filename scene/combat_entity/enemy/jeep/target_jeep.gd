extends EnemyBase
class_name TargetJeep

enum MovementMode {
	IDLE,
	PATROL_LINE,
	ORBIT
}

enum RobotBehaviorState {
	ORBIT,
	APPROACH,
	REVERSE_RETREAT
}

@export_group("Fahrverhalten (Patrouille)")
@export var movement_mode: MovementMode = MovementMode.PATROL_LINE
@export var move_speed: float = 4.5
@export var patrol_distance: float = 12.0
@export var patrol_axis: Vector3 = Vector3.FORWARD
@export var turn_smoothness: float = 4.5
@export var reference_drive_speed: float = 4.5

@export_group("Fahrzeugphysik (Ackermann / Wendekreis)")
@export var wheelbase: float = 1.05 ## Radstand in Metern (bestimmt den minimalen Wendekreis)
@export_range(10.0, 50.0, 1.0) var max_steer_angle_deg: float = 34.0 ## Maximaler Lenkeinschlag der Vorderräder
@export var steer_response: float = 5.0 ## Wie schnell das Lenkrad einschlägt
@export var throttle_acceleration: float = 6.5 ## Beschleunigung in Fahrtrichtung
@export var brake_deceleration: float = 11.0 ## Bremsverzögerung vor Richtungs-/Gangwechsel
@export var floor_align_speed: float = 10.0 ## Wie weich sich der Jeep an Hangneigungen anpasst

@export_group("Hindernis-Ausweichen (Felsen)")
@export var obstacle_avoidance_enabled: bool = true
@export var obstacle_detect_distance: float = 4.8 ## Reichweite der Fühler-Raycasts in Metern
@export var obstacle_whisker_angle_deg: float = 28.0 ## Öffnungswinkel der seitlichen Fühler
@export var obstacle_avoid_strength: float = 2.2 ## Stärke der Ausweichlenkung
@export var obstacle_ray_height: float = 0.42 ## Höhe der Fühler über dem Jeep-Bodenpunkt
@export var obstacle_max_slope_dot: float = 0.65 ## Flächen steiler als dieser Normalen-Y-Wert gelten als Hindernis

@export_group("Reaktion auf Roboter")
@export var react_to_robot: bool = true
@export var detection_radius: float = 16.0 ## Ab dieser Distanz reagiert der Jeep auf den Roboter
@export var preferred_orbit_radius: float = 8.0 ## Zielabstand beim Umkreisen
@export var retreat_distance: float = 5.5 ## Rest-Entfernung, ab der der Jeep rückwärts zurückweicht
@export var reverse_exit_distance: float = 9.0 ## Abstand, bis zu dem der Jeep rückwärts zurücksetzt
@export var retreat_speed_multiplier: float = 0.9 ## Rückwärtsfahrt etwas langsamer als Vorwärtsfahrt
@export var approach_speed_multiplier: float = 1.1
@export var approach_speed_threshold: float = 0.4 ## Ab dieser Annäherungsgeschwindigkeit des Roboters reagiert der Jeep früher
@export var orbit_direction: float = 1.0 ## 1.0 = gegen den Uhrzeigersinn, -1.0 = im Uhrzeigersinn
@export var approach_decision_interval: Vector2 = Vector2(3.0, 6.5) ## Zeitintervall (s) für Zufallsentscheidung
@export_range(0.0, 1.0, 0.05) var approach_chance: float = 0.45 ## Wahrscheinlichkeit, den Roboter direkt anzusteuern

@export_group("Spielfeldgrenzen")
@export var arena_half_extents: Vector2 = Vector2(20.0, 20.0) ## Halbe Größe von Floor (40x40)
@export var arena_margin: float = 1.5 ## Sicherheitsabstand zur Kante (Fahrzeuglänge ~1.43 m)

var _prev_robot_pos: Vector3 = Vector3.ZERO
var _has_prev_robot_pos: bool = false
var _active_orbit_dir: float = 1.0
var _robot_state: RobotBehaviorState = RobotBehaviorState.ORBIT
var _decision_timer: float = 0.0
var _signed_speed: float = 0.0
var _steer_angle: float = 0.0
var _avoid_side_bias: float = 1.0

@onready var jeep_model: Node3D = $JeepModel
var anim_player: AnimationPlayer
var body_meshes: Array[MeshInstance3D] = []
var original_materials: Array[Dictionary] = []
var _flash_material: StandardMaterial3D

func _init() -> void:
	max_hp = 200.0
	health_bar_height_offset = 1.75
	enemy_category = EnemyCategory.GROUND
	explosion_height_offset = 0.7
	explosion_radius = 0.65
	explosion_scale_multiplier = 3.8
	explosion_duration = 0.36
	explosion_particle_amount = 32
	explosion_particle_lifetime = 0.65
	explosion_particle_speed_min = 4.0
	explosion_particle_speed_max = 9.5
	explosion_spark_size = 0.11
	target_height_offset = 0.35

func _on_enemy_ready() -> void:
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	_active_orbit_dir = -1.0 if orbit_direction < 0.0 else 1.0
	_avoid_side_bias = _active_orbit_dir
	_reset_decision_timer()
	_find_robot()

	_flash_material = StandardMaterial3D.new()
	_flash_material.albedo_color = Color(1.0, 0.25, 0.2)
	_flash_material.emission_enabled = true
	_flash_material.emission = Color(1.0, 0.15, 0.1)

	_setup_animations()
	_cache_meshes()

func _reset_decision_timer() -> void:
	var min_t := minf(approach_decision_interval.x, approach_decision_interval.y)
	var max_t := maxf(approach_decision_interval.x, approach_decision_interval.y)
	_decision_timer = randf_range(maxf(min_t, 0.2), maxf(max_t, 0.3))

func _setup_animations() -> void:
	if not jeep_model:
		return
	var players := jeep_model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	anim_player = players[0] as AnimationPlayer
	for clip_name in ["Vehicle_Idle", "Vehicle_Drive", "Wheels_Rotate"]:
		if anim_player.has_animation(clip_name):
			var anim := anim_player.get_animation(clip_name)
			if anim:
				anim.loop_mode = Animation.LOOP_LINEAR
	if anim_player.has_animation("Vehicle_Idle"):
		anim_player.play("Vehicle_Idle")

func _cache_meshes() -> void:
	if not jeep_model:
		return
	for child in jeep_model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		body_meshes.append(mi)
		original_materials.append({
			"mesh": mi,
			"override": mi.material_override
		})

func _physics_process(delta: float) -> void:
	if is_destroyed:
		return

	time_passed += delta
	_update_hit_flash(delta)

	if not is_on_floor():
		velocity += get_gravity() * delta
	else:
		velocity.y = 0.0

	var max_x := maxf(arena_half_extents.x - arena_margin, 0.5)
	var max_z := maxf(arena_half_extents.y - arena_margin, 0.5)

	var handled_by_robot_ai := false
	var want_reverse := false
	var desired_travel_dir := Vector3.ZERO
	var desired_speed_mag := 0.0

	if react_to_robot and movement_mode != MovementMode.IDLE:
		var robot := _find_robot()
		if is_instance_valid(robot):
			var robot_vel := Vector3.ZERO
			if robot is CharacterBody3D:
				robot_vel = (robot as CharacterBody3D).velocity
			elif _has_prev_robot_pos:
				robot_vel = (robot.global_position - _prev_robot_pos) / maxf(delta, 0.0001)
			_prev_robot_pos = robot.global_position
			_has_prev_robot_pos = true

			var to_jeep := Vector3(global_position.x - robot.global_position.x, 0.0, global_position.z - robot.global_position.z)
			var dist := to_jeep.length()
			if dist <= detection_radius:
				handled_by_robot_ai = true
				var away_dir := to_jeep / maxf(dist, 0.001) if dist > 0.001 else Vector3.BACK
				var toward_robot := -away_dir
				var flat_robot_vel := Vector3(robot_vel.x, 0.0, robot_vel.z)
				var closing_speed := flat_robot_vel.dot(away_dir)
				var effective_retreat_dist := retreat_distance + (1.8 if closing_speed > approach_speed_threshold else 0.0)

				if dist < effective_retreat_dist:
					_robot_state = RobotBehaviorState.REVERSE_RETREAT
				elif _robot_state == RobotBehaviorState.REVERSE_RETREAT:
					if dist >= maxf(reverse_exit_distance, effective_retreat_dist + 1.0):
						_robot_state = RobotBehaviorState.ORBIT
						_reset_decision_timer()
				else:
					_decision_timer -= delta
					if _decision_timer <= 0.0:
						_reset_decision_timer()
						if _robot_state == RobotBehaviorState.ORBIT and randf() < approach_chance:
							_robot_state = RobotBehaviorState.APPROACH
						else:
							_robot_state = RobotBehaviorState.ORBIT
							if randf() < 0.35:
								_active_orbit_dir = -_active_orbit_dir

				match _robot_state:
					RobotBehaviorState.REVERSE_RETREAT:
						desired_travel_dir = away_dir
						want_reverse = true
						desired_speed_mag = move_speed * retreat_speed_multiplier
					RobotBehaviorState.APPROACH:
						desired_travel_dir = toward_robot
						desired_speed_mag = move_speed * approach_speed_multiplier
					RobotBehaviorState.ORBIT:
						var tangent := Vector3(-away_dir.z, 0.0, away_dir.x) * _active_orbit_dir
						var radius_error := clampf((preferred_orbit_radius - dist) / maxf(preferred_orbit_radius, 0.5), -0.8, 0.8)
						desired_travel_dir = (tangent + away_dir * radius_error).normalized()
						desired_speed_mag = move_speed

				var near_edge_x := (global_position.x <= -max_x + 1.5 and desired_travel_dir.x < 0.0) or (global_position.x >= max_x - 1.5 and desired_travel_dir.x > 0.0)
				var near_edge_z := (global_position.z <= -max_z + 1.5 and desired_travel_dir.z < 0.0) or (global_position.z >= max_z - 1.5 and desired_travel_dir.z > 0.0)
				if near_edge_x or near_edge_z:
					_active_orbit_dir = -_active_orbit_dir
					if _robot_state == RobotBehaviorState.REVERSE_RETREAT:
						_robot_state = RobotBehaviorState.ORBIT
						want_reverse = false
					var to_center := Vector3(-global_position.x, 0.0, -global_position.z).normalized()
					desired_travel_dir = (desired_travel_dir + to_center * 1.4).normalized()
			else:
				_robot_state = RobotBehaviorState.ORBIT

	if not handled_by_robot_ai and movement_mode != MovementMode.IDLE:
		var target_pos := spawn_position
		match movement_mode:
			MovementMode.PATROL_LINE:
				var world_axis := (spawn_basis * patrol_axis).normalized()
				var phase := sin(time_passed * (move_speed / maxf(patrol_distance, 0.1)))
				target_pos += world_axis * (phase * patrol_distance)
			MovementMode.ORBIT:
				var angle := time_passed * (move_speed / maxf(patrol_distance, 0.1))
				var orbit_offset := Vector3(cos(angle) * patrol_distance, 0.0, sin(angle) * patrol_distance)
				target_pos += spawn_basis * orbit_offset

		target_pos.x = clampf(target_pos.x, -max_x, max_x)
		target_pos.z = clampf(target_pos.z, -max_z, max_z)

		var horiz_delta := Vector3(target_pos.x - global_position.x, 0.0, target_pos.z - global_position.z)
		var dist_to_target := horiz_delta.length()
		if dist_to_target > 0.35:
			desired_travel_dir = horiz_delta / dist_to_target
			desired_speed_mag = minf(move_speed, dist_to_target * 2.5)

	var car_forward := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	if obstacle_avoidance_enabled and desired_speed_mag > 0.05 and desired_travel_dir.length_squared() > 0.001:
		var probe_forward := -car_forward if want_reverse else car_forward
		var avoid_result := _apply_obstacle_avoidance(desired_travel_dir, probe_forward, want_reverse)
		desired_travel_dir = avoid_result["dir"]
		want_reverse = avoid_result["reverse"]

	var target_signed_speed := 0.0
	var target_steer := 0.0
	var max_steer_rad := deg_to_rad(max_steer_angle_deg)

	if desired_speed_mag > 0.05 and desired_travel_dir.length_squared() > 0.001:
		var travel_dir := desired_travel_dir.normalized()
		if want_reverse:
			var rear_dir := -car_forward
			var steer_err := rear_dir.signed_angle_to(travel_dir, Vector3.UP)
			target_steer = clampf(-steer_err, -max_steer_rad, max_steer_rad)
			target_signed_speed = -desired_speed_mag
		else:
			var steer_err := car_forward.signed_angle_to(travel_dir, Vector3.UP)
			target_steer = clampf(steer_err, -max_steer_rad, max_steer_rad)
			var corner_factor := clampf(1.0 - (absf(steer_err) / PI) * 0.55, 0.35, 1.0)
			target_signed_speed = desired_speed_mag * corner_factor

	_steer_angle = lerpf(_steer_angle, target_steer, steer_response * delta)

	var reversing_momentum := (target_signed_speed * _signed_speed < -0.05) or (absf(target_signed_speed) < absf(_signed_speed))
	var accel_rate := brake_deceleration if reversing_momentum else throttle_acceleration
	_signed_speed = move_toward(_signed_speed, target_signed_speed, accel_rate * delta)

	var safe_wheelbase := maxf(wheelbase, 0.25)
	var yaw_rate := (_signed_speed / safe_wheelbase) * tan(_steer_angle)
	rotate_object_local(Vector3.UP, yaw_rate * delta)

	var updated_forward := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	velocity.x = updated_forward.x * _signed_speed
	velocity.z = updated_forward.z * _signed_speed

	move_and_slide()

	global_position.x = clampf(global_position.x, -max_x, max_x)
	global_position.z = clampf(global_position.z, -max_z, max_z)

	_align_to_floor(delta)
	_update_animation_state(absf(_signed_speed), _signed_speed < -0.05)

func _cast_obstacle_ray(origin: Vector3, dir: Vector3, length: float, excludes: Array[RID]) -> float:
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * length, collision_mask, excludes)
	query.collide_with_areas = false
	var hit := space_state.intersect_ray(query)
	if hit.is_empty():
		return 0.0
	var hit_normal: Vector3 = hit["normal"]
	if hit_normal.y > obstacle_max_slope_dot:
		return 0.0
	var hit_dist := origin.distance_to(hit["position"])
	return clampf(1.0 - (hit_dist / maxf(length, 0.1)), 0.0, 1.0)

func _apply_obstacle_avoidance(desired_dir: Vector3, probe_forward: Vector3, want_reverse: bool) -> Dictionary:
	var excludes: Array[RID] = [get_rid()]
	var robot := _find_robot()
	if is_instance_valid(robot) and robot is CollisionObject3D:
		excludes.append((robot as CollisionObject3D).get_rid())

	var up_axis := global_transform.basis.y.normalized()
	var origin := global_position + up_axis * obstacle_ray_height
	var forward_3d := Vector3(probe_forward.x, 0.0, probe_forward.z).normalized()
	var right_3d := forward_3d.cross(Vector3.UP).normalized()
	var whisker_rad := deg_to_rad(obstacle_whisker_angle_deg)
	var left_dir := forward_3d.rotated(Vector3.UP, whisker_rad)
	var right_dir := forward_3d.rotated(Vector3.UP, -whisker_rad)

	var ray_len := maxf(obstacle_detect_distance, 1.0)
	var hit_center := _cast_obstacle_ray(origin, forward_3d, ray_len, excludes)
	var hit_left := _cast_obstacle_ray(origin, left_dir, ray_len * 0.9, excludes)
	var hit_right := _cast_obstacle_ray(origin, right_dir, ray_len * 0.9, excludes)

	if hit_center <= 0.001 and hit_left <= 0.001 and hit_right <= 0.001:
		return {"dir": desired_dir, "reverse": want_reverse}

	# Wenn beim Rückwärtsfahren ein Felsen direkt im Rücken steht, vorwärts ausweichen
	if want_reverse and hit_center > 0.65:
		_robot_state = RobotBehaviorState.ORBIT
		var escape_dir := (-forward_3d + right_3d * _avoid_side_bias).normalized()
		return {"dir": escape_dir, "reverse": false}

	var steer_side := _avoid_side_bias
	if hit_left > hit_right + 0.08:
		steer_side = 1.0
		_avoid_side_bias = 1.0
	elif hit_right > hit_left + 0.08:
		steer_side = -1.0
		_avoid_side_bias = -1.0

	var urgency := maxf(hit_center, maxf(hit_left, hit_right))
	var avoid_vec := right_3d * (steer_side * urgency * obstacle_avoid_strength)
	var blended := (desired_dir.normalized() + avoid_vec).normalized()
	return {"dir": blended, "reverse": want_reverse}

func _align_to_floor(delta: float) -> void:
	var target_normal := get_floor_normal() if is_on_floor() else Vector3.UP
	if target_normal.length_squared() < 0.001:
		target_normal = Vector3.UP
	target_normal = target_normal.normalized()

	var current_scale := scale
	var current_basis := global_transform.basis.orthonormalized()
	var forward := -current_basis.z
	var right := forward.cross(target_normal)
	if right.length_squared() < 0.0001:
		return
	right = right.normalized()
	var aligned_forward := target_normal.cross(right).normalized()
	var target_basis := Basis(right, target_normal, -aligned_forward).orthonormalized()

	var weight := clampf(floor_align_speed * delta, 0.0, 1.0)
	global_transform.basis = current_basis.slerp(target_basis, weight).scaled(current_scale)

func _update_animation_state(horiz_speed: float, is_reversing: bool = false) -> void:
	if not anim_player:
		return
	if horiz_speed > 0.15 and anim_player.has_animation("Vehicle_Drive"):
		if anim_player.current_animation != "Vehicle_Drive":
			anim_player.play("Vehicle_Drive")
		var speed_factor := clampf(horiz_speed / maxf(reference_drive_speed, 0.1), 0.25, 2.5)
		anim_player.speed_scale = -speed_factor if is_reversing else speed_factor
	elif anim_player.has_animation("Vehicle_Idle"):
		if anim_player.current_animation != "Vehicle_Idle":
			anim_player.play("Vehicle_Idle")
		anim_player.speed_scale = 1.0

func _apply_hit_flash(active: bool) -> void:
	if active:
		for mi in body_meshes:
			if is_instance_valid(mi):
				mi.material_override = _flash_material
	else:
		for entry in original_materials:
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.material_override = entry["override"]
