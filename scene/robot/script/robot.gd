extends CharacterBody3D

const MechHudScript = preload("res://scene/robot/script/mech_hud.gd")
const MechInputScript = preload("res://scene/robot/script/mech_input.gd")
const MechTargetingScript = preload("res://scene/robot/script/mech_targeting.gd")
const MechWeaponsScript = preload("res://scene/robot/script/mech_weapons.gd")
const MechAnimatorScript = preload("res://scene/robot/script/mech_animator.gd")

@export_group("Aussehen & Details")
@export var use_mech_details: bool = true

@export_group("Bewegung")
@export var max_speed: float = 2.0
@export var acceleration: float = 4.0
@export var turn_speed: float = 2.2
@export var invert_turn_in_reverse: bool = true

@export_group("Gyro-Torso")
@export var torso_turn_speed: float = 1.8
@export var torso_center_speed: float = 6.0
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0
@export var lock_on_time: float = 0.85

@export_group("Kamera")
@export var camera_default_pitch_deg: float = -12.0

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var input_ctrl: MechInputScript
var targeting: MechTargetingScript
var weapons: MechWeaponsScript
var animator: MechAnimatorScript
var hud: CanvasLayer

var torso_yaw: float = 0.0
var is_centering_torso: bool = false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())

	hud = MechHudScript.new()
	hud.name = "MechHUD"
	add_child(hud)

	input_ctrl = MechInputScript.new()
	input_ctrl.name = "MechInput"
	input_ctrl.invert_turn_in_reverse = invert_turn_in_reverse
	add_child(input_ctrl)
	input_ctrl.fire_pressed.connect(_on_fire_pressed)
	input_ctrl.cycle_weapon_requested.connect(_on_cycle_weapon)
	input_ctrl.center_torso_requested.connect(_on_center_torso)

	targeting = MechTargetingScript.new()
	targeting.name = "MechTargeting"
	targeting.lock_on_time = lock_on_time
	add_child(targeting)
	targeting.setup_cone_visual(self)

	weapons = MechWeaponsScript.new()
	weapons.name = "MechWeapons"
	add_child(weapons)
	weapons.setup(self)

	animator = MechAnimatorScript.new()
	animator.name = "MechAnimator"
	add_child(animator)
	animator.setup(self, mech_model, use_mech_details, _on_mixer_applied)

func _unhandled_input(event: InputEvent) -> void:
	var autocannon_mode := (weapons.current_mode == MechWeaponsScript.WeaponMode.AUTOCANNON)
	input_ctrl.handle_unhandled_input(event, autocannon_mode, _clamp_autocannon_aim)

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var autocannon_mode := (weapons.current_mode == MechWeaponsScript.WeaponMode.AUTOCANNON)
	input_ctrl.poll_axes(delta, autocannon_mode, _clamp_autocannon_aim, func(): is_centering_torso = false)

	_update_torso(delta)

	if absf(input_ctrl.turn_input) > 0.01:
		rotate_y(input_ctrl.turn_input * turn_speed * delta)

	var desired_velocity := -transform.basis.z * (input_ctrl.throttle * max_speed)
	velocity.x = move_toward(velocity.x, desired_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, desired_velocity.z, acceleration * delta)
	move_and_slide()

	camera_pivot.rotation.y = torso_yaw
	camera_pivot.rotation.x = clampf(deg_to_rad(camera_default_pitch_deg), deg_to_rad(-55.0), deg_to_rad(55.0))

	var signed_speed := velocity.dot(-transform.basis.z)
	animator.update_locomotion(delta, signed_speed, max_speed, input_ctrl.turn_input)

	var lock_enabled := (weapons.current_mode == MechWeaponsScript.WeaponMode.MISSILES)
	targeting.update_targeting(delta, self, camera, torso_yaw, input_ctrl.aim_disc_pos, lock_enabled)
	_push_hud_telemetry(signed_speed)

	weapons.tick(delta, self, targeting.aim_range)
	if input_ctrl.is_fire_held():
		weapons.try_fire_autocannon(
			self,
			animator.skeleton,
			animator.forearm_l_bone_idx,
			animator.forearm_r_bone_idx,
			torso_yaw,
			targeting.head_height
		)

func _update_torso(delta: float) -> void:
	if absf(input_ctrl.torso_input) > 0.01:
		is_centering_torso = false
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clampf(torso_yaw + input_ctrl.torso_input * torso_turn_speed * delta, -max_rad, max_rad)
	elif is_centering_torso:
		torso_yaw = move_toward(torso_yaw, 0.0, torso_center_speed * delta)
		input_ctrl.aim_disc_pos = input_ctrl.aim_disc_pos.move_toward(Vector2.ZERO, torso_center_speed * delta)
		if is_zero_approx(torso_yaw) and input_ctrl.aim_disc_pos.is_zero_approx():
			torso_yaw = 0.0
			input_ctrl.aim_disc_pos = Vector2.ZERO
			is_centering_torso = false

func _clamp_autocannon_aim() -> void:
	input_ctrl.aim_disc_pos = weapons.clamp_autocannon_aim(input_ctrl.aim_disc_pos, targeting.cone_half_angle_deg)

func _on_fire_pressed() -> void:
	if weapons.try_fire_missiles(self, torso_yaw, targeting.head_height, targeting.locked_target):
		targeting.clear_lock()

func _on_cycle_weapon(step: int) -> void:
	var new_mode := weapons.cycle_mode(step)
	if new_mode != MechWeaponsScript.WeaponMode.MISSILES:
		targeting.clear_lock()
		_clamp_autocannon_aim()

func _on_center_torso() -> void:
	if absf(torso_yaw) > 0.001 or input_ctrl.aim_disc_pos.length_squared() > 0.0001:
		is_centering_torso = true

func _on_mixer_applied() -> void:
	animator.apply_bone_overrides(
		self,
		torso_yaw,
		weapons.forearm_aim_weight,
		targeting.current_target_world_pos,
		input_ctrl.aim_disc_pos.y,
		targeting.cone_half_angle_deg,
		weapons.forearm_max_up_angle_deg,
		weapons.forearm_max_down_angle_deg
	)

func _push_hud_telemetry(signed_speed: float) -> void:
	if not hud:
		return
	if hud.has_method("set_lock_progress"):
		hud.set_lock_progress(targeting.lock_progress)
	if hud.has_method("set_locked_target_screen_pos"):
		hud.set_locked_target_screen_pos(targeting.locked_screen_pos)
	if hud.has_method("set_target_locked"):
		hud.set_target_locked(targeting.is_aiming_at_drone)
	elif "target_locked" in hud:
		hud.set("target_locked", targeting.is_aiming_at_drone)
	if hud.has_method("set_missile_status"):
		hud.set_missile_status(weapons.get_missile_cooldown_ratio(), targeting.is_aiming_at_drone, weapons.is_firing_salvo)
	hud.update_telemetry(
		rotation.y,
		torso_yaw,
		max_torso_angle_deg,
		signed_speed,
		max_speed,
		targeting.aim_screen_pos,
		targeting.aim_dist
	)
