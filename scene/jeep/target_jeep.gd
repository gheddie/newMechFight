extends CharacterBody3D
class_name TargetJeep

signal hit_received(damage: float, current_hp: float, max_hp: float)
signal destroyed(jeep: Node3D)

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

@export_group("Lebenspunkte & Treffer")
@export var max_hp: float = 200.0
@export var hit_flash_duration: float = 0.12
@export var health_bar_height_offset: float = 1.75
@export var show_health_bar_when_full: bool = true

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

@export_group("Reaktion auf Roboter")
@export var react_to_robot: bool = true
@export var robot_node_path: NodePath = NodePath("../Robot")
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

var current_hp: float = 200.0
var spawn_position: Vector3
var spawn_basis: Basis
var time_passed: float = 0.0
var is_destroyed: bool = false
var flash_timer: float = 0.0
var _robot: Node3D = null
var _prev_robot_pos: Vector3 = Vector3.ZERO
var _has_prev_robot_pos: bool = false
var _active_orbit_dir: float = 1.0
var _robot_state: RobotBehaviorState = RobotBehaviorState.ORBIT
var _decision_timer: float = 0.0
var _signed_speed: float = 0.0
var _steer_angle: float = 0.0

@onready var jeep_model: Node3D = $JeepModel
var anim_player: AnimationPlayer
var body_meshes: Array[MeshInstance3D] = []
var original_materials: Array[Dictionary] = []

var hp_viewport: SubViewport
var hp_progress_bar: ProgressBar
var hp_fill_style: StyleBoxFlat
var hp_sprite: Sprite3D

func _ready() -> void:
	add_to_group("target_drones")
	spawn_position = global_position
	spawn_basis = global_transform.basis
	current_hp = max_hp
	_active_orbit_dir = -1.0 if orbit_direction < 0.0 else 1.0
	_reset_decision_timer()
	_resolve_robot()

	_setup_animations()
	_cache_meshes()
	_setup_health_bar()
	_update_health_bar()

func _reset_decision_timer() -> void:
	var min_t := minf(approach_decision_interval.x, approach_decision_interval.y)
	var max_t := maxf(approach_decision_interval.x, approach_decision_interval.y)
	_decision_timer = randf_range(maxf(min_t, 0.2), maxf(max_t, 0.3))

func _resolve_robot() -> Node3D:
	if is_instance_valid(_robot):
		return _robot
	if not robot_node_path.is_empty():
		_robot = get_node_or_null(robot_node_path) as Node3D
	if not is_instance_valid(_robot) and get_parent():
		_robot = get_parent().get_node_or_null("Robot") as Node3D
	return _robot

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

func _setup_health_bar() -> void:
	hp_viewport = SubViewport.new()
	hp_viewport.name = "HealthBarViewport"
	hp_viewport.size = Vector2i(120, 16)
	hp_viewport.transparent_bg = true
	hp_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(hp_viewport)

	hp_progress_bar = ProgressBar.new()
	hp_progress_bar.name = "HealthProgressBar"
	hp_progress_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_progress_bar.show_percentage = false
	hp_progress_bar.min_value = 0.0
	hp_progress_bar.max_value = max_hp
	hp_progress_bar.value = current_hp

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.08, 0.11, 0.85)
	bg_style.set_border_width_all(2)
	bg_style.border_color = Color(0.15, 0.88, 1.0, 0.7)
	bg_style.set_corner_radius_all(3)

	hp_fill_style = StyleBoxFlat.new()
	hp_fill_style.bg_color = Color(0.25, 1.0, 0.45, 0.95)
	hp_fill_style.set_corner_radius_all(2)

	hp_progress_bar.add_theme_stylebox_override("background", bg_style)
	hp_progress_bar.add_theme_stylebox_override("fill", hp_fill_style)
	hp_viewport.add_child(hp_progress_bar)

	hp_sprite = Sprite3D.new()
	hp_sprite.name = "HealthBarSprite"
	hp_sprite.texture = hp_viewport.get_texture()
	hp_sprite.position = Vector3(0.0, health_bar_height_offset, 0.0)
	hp_sprite.pixel_size = 0.0085
	hp_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hp_sprite.no_depth_test = true
	hp_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hp_sprite)

func _update_health_bar() -> void:
	if not hp_progress_bar or not hp_sprite:
		return
	hp_progress_bar.max_value = max_hp
	hp_progress_bar.value = current_hp

	var ratio := clampf(current_hp / maxf(max_hp, 0.01), 0.0, 1.0)
	hp_sprite.visible = show_health_bar_when_full or (ratio < 0.999)

	if hp_fill_style:
		if ratio > 0.5:
			hp_fill_style.bg_color = Color(0.25, 1.0, 0.45, 0.95)
		elif ratio > 0.25:
			hp_fill_style.bg_color = Color(1.0, 0.72, 0.12, 0.95)
		else:
			hp_fill_style.bg_color = Color(1.0, 0.18, 0.18, 0.98)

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
		var robot := _resolve_robot()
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
						# Rückwärts wegfahren (Heck zeigt in Fluchtrichtung, Front bleibt zum Roboter)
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

				# An Spielfeldrändern nach innen lenken (beim Rückwärtsfahren wieder in Orbit wechseln)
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

	# Einspur-/Ackermann-Modell: Fahrzeug dreht sich nur proportional zur gefahrenen Strecke
	var car_forward := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	var target_signed_speed := 0.0
	var target_steer := 0.0
	var max_steer_rad := deg_to_rad(max_steer_angle_deg)

	if desired_speed_mag > 0.05 and desired_travel_dir.length_squared() > 0.001:
		var travel_dir := desired_travel_dir.normalized()
		if want_reverse:
			# Im Rückwärtsgang soll das Heck (-car_forward) in travel_dir zeigen
			var rear_dir := -car_forward
			var steer_err := rear_dir.signed_angle_to(travel_dir, Vector3.UP)
			# Bei negativem _signed_speed dreht yaw_rate = (_signed_speed / wheelbase) * tan(steer) umgekehrt
			target_steer = clampf(-steer_err, -max_steer_rad, max_steer_rad)
			target_signed_speed = -desired_speed_mag
		else:
			var steer_err := car_forward.signed_angle_to(travel_dir, Vector3.UP)
			target_steer = clampf(steer_err, -max_steer_rad, max_steer_rad)
			# In engen Kurven automatisch etwas Gas wegnehmen, damit der Wendekreis realistisch bleibt
			var corner_factor := clampf(1.0 - (absf(steer_err) / PI) * 0.55, 0.35, 1.0)
			target_signed_speed = desired_speed_mag * corner_factor

	_steer_angle = lerpf(_steer_angle, target_steer, steer_response * delta)

	# Vor Richtungs-/Gangwechsel erst abbremsen statt sofort umzuspringen
	var reversing_momentum := (target_signed_speed * _signed_speed < -0.05) or (absf(target_signed_speed) < absf(_signed_speed))
	var accel_rate := brake_deceleration if reversing_momentum else throttle_acceleration
	_signed_speed = move_toward(_signed_speed, target_signed_speed, accel_rate * delta)

	# Gierwinkel-Änderung nur bei tatsächlicher Fahrt (kein Drehen auf der Stelle!)
	var safe_wheelbase := maxf(wheelbase, 0.25)
	var yaw_rate := (_signed_speed / safe_wheelbase) * tan(_steer_angle)
	rotate_y(yaw_rate * delta)

	var updated_forward := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
	velocity.x = updated_forward.x * _signed_speed
	velocity.z = updated_forward.z * _signed_speed

	move_and_slide()

	global_position.x = clampf(global_position.x, -max_x, max_x)
	global_position.z = clampf(global_position.z, -max_z, max_z)

	_update_animation_state(absf(_signed_speed), _signed_speed < -0.05)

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

func take_damage(amount: float) -> void:
	if is_destroyed:
		return

	current_hp = maxf(current_hp - amount, 0.0)
	_update_health_bar()

	flash_timer = hit_flash_duration
	var flash_mat := StandardMaterial3D.new()
	flash_mat.albedo_color = Color(1.0, 0.25, 0.2)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.15, 0.1)
	for mi in body_meshes:
		if is_instance_valid(mi):
			mi.material_override = flash_mat

	hit_received.emit(amount, current_hp, max_hp)

	if current_hp <= 0.0:
		_destroy_jeep()

func _update_hit_flash(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0:
			for entry in original_materials:
				var mi: MeshInstance3D = entry["mesh"]
				if is_instance_valid(mi):
					mi.material_override = entry["override"]

func _spawn_explosion() -> void:
	var root := get_parent()
	if not root:
		return

	var pos := global_position + Vector3.UP * 0.7

	var fireball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.65
	sphere.height = 1.3
	fireball.mesh = sphere
	fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var fb_mat := StandardMaterial3D.new()
	fb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb_mat.albedo_color = Color(1.0, 0.65, 0.15, 0.95)
	fireball.material_override = fb_mat

	root.add_child(fireball)
	fireball.global_position = pos

	var tween := fireball.create_tween()
	tween.set_parallel(true)
	tween.tween_property(fireball, "scale", Vector3.ONE * 3.8, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(fb_mat, "albedo_color", Color(1.0, 0.2, 0.05, 0.0), 0.36)
	tween.chain().tween_callback(fireball.queue_free)

	var particles := CPUParticles3D.new()
	particles.emitting = true
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.amount = 32
	particles.lifetime = 0.65
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = 4.0
	particles.initial_velocity_max = 9.5
	particles.gravity = Vector3(0.0, -9.8, 0.0)
	particles.scale_amount_min = 0.7
	particles.scale_amount_max = 1.5

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.11, 0.11, 0.11)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.78, 0.2)
	spark_mesh.material = spark_mat
	particles.mesh = spark_mesh

	root.add_child(particles)
	particles.global_position = pos

	particles.get_tree().create_timer(0.9).timeout.connect(func():
		if is_instance_valid(particles):
			particles.queue_free()
	)

func _destroy_jeep() -> void:
	is_destroyed = true
	_spawn_explosion()
	destroyed.emit(self)
	queue_free()
