extends EnemyBase
class_name EnemyMech

const MechWeaponsScript = preload("res://scene/combat_entity/robot/script/mech_weapons.gd")

enum AIState {
	PATROL,
	COMBAT
}

@export_group("Aussehen & Erkennung")
@export var use_mech_details: bool = true
@export var enemy_accent_color: Color = Color(1.0, 0.22, 0.14) ## Visier-/Reaktor-Akzent zur Unterscheidung vom Spieler
@export var enemy_camo_tint: Color = Color(0.72, 0.48, 0.44) ## Leichte rötlich-dunkle Tönung auf dem Flecktarn

@export_group("Bewegung & Patrouille")
@export var max_speed: float = 2.6
@export var acceleration: float = 5.5
@export var lateral_grip: float = 16.0
@export var turn_speed: float = 1.9
@export var patrol_radius: float = 7.0
@export var patrol_pause_duration: float = 1.6

@export_group("Gyro-Torso")
@export var torso_turn_speed: float = 1.65
@export var torso_pitch_speed: float = 1.15
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0
@export_range(0.0, 45.0, 1.0) var max_torso_forward_pitch_deg: float = 15.0
@export_range(0.0, 45.0, 1.0) var max_torso_backward_pitch_deg: float = 10.0
@export var head_height: float = 1.45

@export_group("KI & Kampfverhalten")
@export var detection_range: float = 42.0
@export var lose_target_range: float = 54.0
@export var preferred_combat_distance: float = 16.0
@export var min_combat_distance: float = 9.0
@export var no_los_close_in_offset: float = 4.5 ## Verkürzt die Zieldistanz kurzzeitig bei verdeckter Sichtlinie
@export var strafe_switch_interval: Vector2 = Vector2(3.5, 6.5)
@export var hit_strafe_flip_delay: float = 0.45 ## Verzögerter Richtungswechsel nach einem Treffer
@export var weapon_range: float = 45.0
@export var autocannon_preferred_range: float = 19.0 ## Darunter wechselt die KI bevorzugt auf die Schnellfeuerkanone
@export var aim_fire_tolerance_deg: float = 10.0

@export_group("Bewaffnung (KI-Balancing)")
@export var missile_salvo_count: int = 2
@export var missile_cooldown: float = 4.2
@export var missile_damage: float = 14.0
@export var missile_speed: float = 19.0
@export var missile_turn_rate: float = 5.0
@export var autocannon_fire_rate: float = 5.5
@export var autocannon_damage: float = 6.0
@export var autocannon_spread_deg: float = 2.6

@export_group("Audio")
@export var rocket_pitch_jitter: float = 0.06
@export var gun_pitch_jitter: float = 0.05

@onready var mech_model: Node3D = $Mech_v5
@onready var rocket_launch_player: AudioStreamPlayer3D = get_node_or_null("RocketLaunchPlayer3D")
@onready var autocannon_player: AudioStreamPlayer3D = get_node_or_null("AutocannonPlayer3D")

var animator: MechAnimator
var weapons: MechWeaponsScript
var _missile_weapon: MechWeapon
var _autocannon_weapon: MechWeapon

var ai_state: AIState = AIState.PATROL
var torso_yaw: float = 0.0
var torso_pitch: float = 0.0
var target_world_pos: Vector3 = Vector3.ZERO

var _strafe_dir: float = 1.0
var _strafe_timer: float = 0.0
var _hit_flip_timer: float = -1.0
var _patrol_target: Vector3 = Vector3.ZERO
var _patrol_wait_timer: float = 0.0
var _flash_material: StandardMaterial3D
var _cached_meshes: Array[Dictionary] = []

func _init() -> void:
	enemy_category = EnemyCategory.GROUND
	max_hp = 300.0
	health_bar_height_offset = 1.95
	explosion_height_offset = 0.9
	explosion_radius = 0.72
	explosion_scale_multiplier = 4.0
	explosion_duration = 0.4
	explosion_particle_amount = 36
	explosion_particle_lifetime = 0.7
	explosion_particle_speed_min = 4.2
	explosion_particle_speed_max = 10.0
	explosion_spark_size = 0.12
	target_height_offset = 0.9

func _on_enemy_ready() -> void:
	_strafe_dir = 1.0 if randf() > 0.5 else -1.0
	_reset_strafe_timer()
	_pick_new_patrol_target()

	_flash_material = StandardMaterial3D.new()
	_flash_material.albedo_color = Color(1.0, 0.25, 0.2)
	_flash_material.emission_enabled = true
	_flash_material.emission = Color(1.0, 0.15, 0.1)

	animator = MechAnimator.new()
	animator.name = "MechAnimator"
	add_child(animator)
	animator.setup(self, mech_model, use_mech_details, _on_mixer_applied)

	weapons = MechWeaponsScript.new()
	weapons.name = "MechWeapons"
	weapons.missile_salvo_count = missile_salvo_count
	weapons.missile_cooldown = missile_cooldown
	weapons.missile_damage = missile_damage
	weapons.missile_speed = missile_speed
	weapons.missile_turn_rate = missile_turn_rate
	weapons.autocannon_fire_rate = autocannon_fire_rate
	weapons.autocannon_damage = autocannon_damage
	weapons.autocannon_spread_deg = autocannon_spread_deg
	weapons.require_lock_to_fire = true
	add_child(weapons)
	weapons.setup(self)
	weapons.weapon_fired.connect(_on_weapon_fired)
	_missile_weapon = weapons.get_weapon_by_class(MissileLauncherWeapon) as MechWeapon
	_autocannon_weapon = weapons.get_weapon_by_class(AutocannonWeapon) as MechWeapon

	if is_instance_valid(weapons.weapon_ui_layer):
		weapons.weapon_ui_layer.queue_free()
		weapons.weapon_ui_layer = null
	weapons.weapon_slot_panels.clear()

	_apply_enemy_visual_tint()
	_cache_mech_meshes()

func _physics_process(delta: float) -> void:
	if is_destroyed:
		return

	time_passed += delta
	_update_hit_flash(delta)

	if _hit_flip_timer >= 0.0:
		_hit_flip_timer -= delta
		if _hit_flip_timer <= 0.0:
			_hit_flip_timer = -1.0
			_strafe_dir = -_strafe_dir
			_reset_strafe_timer()

	if not is_on_floor():
		velocity += get_gravity() * delta

	var robot := _find_robot()
	_update_ai_state(robot)

	var desired_move_dir := Vector3.ZERO
	var desired_speed_ratio := 0.0
	var desired_torso_yaw := 0.0
	var desired_torso_pitch := 0.0
	var has_los := false

	if ai_state == AIState.COMBAT and is_instance_valid(robot):
		target_world_pos = robot.global_position + Vector3.UP * robot_aim_height_offset
		has_los = _has_line_of_sight(robot)

		var aim_origin := global_position + Vector3.UP * head_height
		var to_target := target_world_pos - aim_origin
		var local_target := global_transform.basis.inverse() * to_target
		var horiz_local := Vector2(local_target.x, -local_target.z)
		if horiz_local.length_squared() > 0.0001:
			desired_torso_yaw = atan2(-local_target.x, -local_target.z)
			var raw_pitch := atan2(local_target.y, horiz_local.length())
			desired_torso_pitch = clampf(
				raw_pitch,
				-deg_to_rad(max_torso_forward_pitch_deg),
				deg_to_rad(max_torso_backward_pitch_deg)
			)

		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_dir = -_strafe_dir
			_reset_strafe_timer()

		var flat_to_robot := Vector3(robot.global_position.x - global_position.x, 0.0, robot.global_position.z - global_position.z)
		var dist := flat_to_robot.length()
		var dir_to_robot := flat_to_robot / maxf(dist, 0.001)
		var right_of_robot := Vector3(-dir_to_robot.z, 0.0, dir_to_robot.x)

		var effective_pref_dist: float = preferred_combat_distance if has_los else maxf(min_combat_distance, preferred_combat_distance - no_los_close_in_offset)
		var radial := 0.0
		if dist > effective_pref_dist + 2.5:
			radial = 0.85
		elif dist < min_combat_distance:
			radial = -0.75

		desired_move_dir = (dir_to_robot * radial + right_of_robot * (_strafe_dir * 0.7)).normalized()
		desired_speed_ratio = 0.85 if has_los else 1.0
	else:
		var to_patrol := Vector3(_patrol_target.x - global_position.x, 0.0, _patrol_target.z - global_position.z)
		if to_patrol.length() <= 0.8:
			_patrol_wait_timer -= delta
			if _patrol_wait_timer <= 0.0:
				_pick_new_patrol_target()
		else:
			desired_move_dir = to_patrol.normalized()
			desired_speed_ratio = 0.55

	var turn_input := 0.0
	var signed_target_speed := 0.0
	var forward_dir := -transform.basis.z
	var right_dir := transform.basis.x

	if desired_speed_ratio > 0.01 and desired_move_dir.length_squared() > 0.001:
		var angle_diff := forward_dir.signed_angle_to(desired_move_dir, Vector3.UP)
		if absf(angle_diff) > PI * 0.65 and ai_state == AIState.COMBAT:
			var rear_diff := (-forward_dir).signed_angle_to(desired_move_dir, Vector3.UP)
			turn_input = clampf(rear_diff * 2.0, -1.0, 1.0)
			signed_target_speed = -max_speed * desired_speed_ratio * 0.6
		else:
			turn_input = clampf(angle_diff * 2.0, -1.0, 1.0)
			var align_factor := clampf(cos(angle_diff), 0.15, 1.0)
			signed_target_speed = max_speed * desired_speed_ratio * align_factor

	if absf(turn_input) > 0.01:
		rotate_y(turn_input * turn_speed * delta)
		forward_dir = -transform.basis.z
		right_dir = transform.basis.x

	var forward_speed := move_toward(velocity.dot(forward_dir), signed_target_speed, acceleration * delta)
	var lateral_speed := move_toward(velocity.dot(right_dir), 0.0, lateral_grip * delta)
	velocity.x = forward_dir.x * forward_speed + right_dir.x * lateral_speed
	velocity.z = forward_dir.z * forward_speed + right_dir.z * lateral_speed
	move_and_slide()

	var max_torso_rad := deg_to_rad(max_torso_angle_deg)
	var clamped_yaw := clampf(desired_torso_yaw, -max_torso_rad, max_torso_rad)
	torso_yaw = move_toward(torso_yaw, clamped_yaw, torso_turn_speed * delta)
	torso_pitch = move_toward(torso_pitch, desired_torso_pitch, torso_pitch_speed * delta)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var signed_speed := velocity.dot(forward_dir)
	var anim_signed_speed := horiz_speed * (signf(signed_speed) if absf(signed_speed) > 0.01 else 1.0)
	animator.update_locomotion(delta, anim_signed_speed, max_speed, turn_input)

	weapons.tick(delta, self, weapon_range)
	if ai_state == AIState.COMBAT and has_los and is_instance_valid(robot):
		_update_combat_weapons(robot, desired_torso_yaw)

func _update_ai_state(robot: Node3D) -> void:
	if not is_instance_valid(robot):
		ai_state = AIState.PATROL
		return

	var dist := global_position.distance_to(robot.global_position)
	if ai_state == AIState.PATROL:
		if dist <= detection_range and _has_line_of_sight(robot):
			ai_state = AIState.COMBAT
	elif dist > lose_target_range:
		ai_state = AIState.PATROL

func _update_combat_weapons(robot: Node3D, desired_torso_yaw: float) -> void:
	var dist: float = global_position.distance_to(robot.global_position)
	if dist > weapon_range:
		return

	var yaw_error_deg: float = rad_to_deg(absf(wrapf(desired_torso_yaw - torso_yaw, -PI, PI)))
	if yaw_error_deg > aim_fire_tolerance_deg:
		return

	var missiles_cooling: bool = _missile_weapon != null and _missile_weapon.cooldown_timer > 0.25
	var want_autocannon: bool = dist <= autocannon_preferred_range or missiles_cooling
	var chosen: MechWeapon = _autocannon_weapon if want_autocannon else _missile_weapon
	if chosen == null:
		return

	weapons.select_weapon(chosen)
	weapons.try_fire_active({
		"owner_body": self,
		"torso_yaw": torso_yaw,
		"head_height": head_height,
		"target": robot,
		"target_world_pos": target_world_pos,
		"skeleton": animator.skeleton,
		"forearm_l_idx": animator.forearm_l_bone_idx,
		"forearm_r_idx": animator.forearm_r_bone_idx,
	})

func _on_weapon_fired(weapon: MechWeapon, _projectile: Node3D) -> void:
	if weapon is MissileLauncherWeapon:
		if rocket_launch_player and rocket_launch_player.stream:
			rocket_launch_player.pitch_scale = clampf(1.0 + randf_range(-rocket_pitch_jitter, rocket_pitch_jitter), 0.75, 1.3)
			rocket_launch_player.play()
	elif weapon is AutocannonWeapon:
		if autocannon_player and autocannon_player.stream:
			autocannon_player.pitch_scale = clampf(1.0 + randf_range(-gun_pitch_jitter, gun_pitch_jitter), 0.75, 1.3)
			autocannon_player.play()

func _reset_strafe_timer() -> void:
	var min_t := minf(strafe_switch_interval.x, strafe_switch_interval.y)
	var max_t := maxf(strafe_switch_interval.x, strafe_switch_interval.y)
	_strafe_timer = randf_range(maxf(min_t, 0.5), maxf(max_t, 0.6))

func _pick_new_patrol_target() -> void:
	var angle := randf_range(0.0, TAU)
	var radius := randf_range(patrol_radius * 0.35, patrol_radius)
	_patrol_target = spawn_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	_patrol_wait_timer = patrol_pause_duration

func _on_enemy_damage_taken(_amount: float) -> void:
	ai_state = AIState.COMBAT
	if _hit_flip_timer < 0.0:
		_hit_flip_timer = maxf(hit_strafe_flip_delay, 0.05)

func _apply_enemy_visual_tint() -> void:
	if not animator or not animator.skeleton:
		return
	for node in animator.skeleton.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.material_override is StandardMaterial3D:
			var mat := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			if mat.emission_enabled:
				mat.albedo_color = enemy_accent_color
				mat.emission = enemy_accent_color * 0.85
			mi.material_override = mat
		elif mi.mesh:
			for surf_idx in range(mi.mesh.get_surface_count()):
				var active_mat := mi.get_active_material(surf_idx)
				if active_mat is ShaderMaterial:
					var sm := (active_mat as ShaderMaterial).duplicate() as ShaderMaterial
					sm.set_shader_parameter("col_ochre", Vector3(enemy_camo_tint.r, enemy_camo_tint.g, enemy_camo_tint.b))
					mi.set_surface_override_material(surf_idx, sm)

func _cache_mech_meshes() -> void:
	_cached_meshes.clear()
	for node in mech_model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		_cached_meshes.append({
			"mesh": mi,
			"override": mi.material_override
		})

func _apply_hit_flash(active: bool) -> void:
	if active:
		for entry in _cached_meshes:
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.material_override = _flash_material
	else:
		for entry in _cached_meshes:
			var mi: MeshInstance3D = entry["mesh"]
			if is_instance_valid(mi):
				mi.material_override = entry["override"]

func _on_mixer_applied() -> void:
	animator.apply_bone_overrides(
		self,
		torso_yaw,
		torso_pitch,
		weapons.forearm_aim_weight,
		target_world_pos,
		0.0,
		30.0,
		weapons.forearm_max_up_angle_deg,
		weapons.forearm_max_down_angle_deg
	)
