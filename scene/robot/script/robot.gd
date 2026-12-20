extends CharacterBody3D

const MechHudScript = preload("res://scene/robot/script/mech_hud.gd")
const MechInputScript = preload("res://scene/robot/script/mech_input.gd")
const MechTargetingScript = preload("res://scene/robot/script/mech_targeting.gd")
const MechWeaponsScript = preload("res://scene/robot/script/mech_weapons.gd")
const MechAnimatorScript = preload("res://scene/robot/script/mech_animator.gd")

@export_group("Aussehen & Details")
@export var use_mech_details: bool = true

@export_group("Bewegung")
@export var max_speed: float = 3.0
@export var acceleration: float = 6.5
@export var lateral_grip: float = 18.0
@export var turn_speed: float = 2.2
@export var invert_turn_in_reverse: bool = true

@export_group("Gyro-Torso")
@export var torso_turn_speed: float = 1.8
@export var torso_pitch_speed: float = 1.2
@export var torso_center_speed: float = 6.0
@export var torso_center_duration: float = 0.5
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0
@export_range(0.0, 45.0, 1.0) var max_torso_forward_pitch_deg: float = 15.0
@export_range(0.0, 45.0, 1.0) var max_torso_backward_pitch_deg: float = 5.0
@export var lock_on_time: float = 0.85

@export_group("Kamera")
@export var camera_default_pitch_deg: float = -12.0
@export var cockpit_toggle_joy_button: JoyButton = 7 as JoyButton

@export_group("Cockpit-Schrittbewegung")
@export var cockpit_step_frequency: float = 2.2
@export var cockpit_bob_amplitude: float = 0.045
@export var cockpit_sway_amplitude: float = 0.016
@export var cockpit_roll_deg: float = 1.1
@export var cockpit_bob_smoothing: float = 10.0

@export_group("Cockpit-Rundumsicht (Coolie-Hat)")
@export var cockpit_hat_up_button: JoyButton = JOY_BUTTON_DPAD_UP
@export var cockpit_hat_down_button: JoyButton = JOY_BUTTON_DPAD_DOWN
@export var cockpit_hat_left_button: JoyButton = JOY_BUTTON_DPAD_LEFT
@export var cockpit_hat_right_button: JoyButton = JOY_BUTTON_DPAD_RIGHT
@export var cockpit_look_yaw_deg: float = 75.0
@export var cockpit_look_up_deg: float = 40.0
@export var cockpit_look_down_deg: float = 30.0
@export var cockpit_look_speed: float = 8.0
@export var cockpit_look_return_speed: float = 6.0

@export_group("Cockpit-Raketenversatz")
@export var cockpit_missile_side_offset: float = 0.72
@export var cockpit_missile_up_offset: float = 0.36
@export var cockpit_missile_forward_offset: float = 0.65

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var cockpit: Node3D = $CameraPivot/Cockpit
@onready var cockpit_camera: Camera3D = $CameraPivot/Cockpit/CockpitCamera

var input_ctrl: MechInputScript
var targeting: MechTargetingScript
var weapons: MechWeaponsScript
var animator: MechAnimatorScript
var hud: CanvasLayer

var torso_yaw: float = 0.0
var torso_pitch: float = 0.0
var is_centering_torso: bool = false
var _torso_center_tween: Tween = null
var _last_rudder_step: int = 0
var is_cockpit_view: bool = false
var active_camera: Camera3D
var base_camera_pivot_pos: Vector3
var base_cockpit_camera_rot: Vector3
var step_phase: float = 0.0
var cockpit_bob_offset: Vector3 = Vector3.ZERO
var cockpit_bob_roll: float = 0.0
var cockpit_look_angles: Vector2 = Vector2.ZERO
var cockpit_hat_vec: Vector2 = Vector2.ZERO
var tracked_missiles: Dictionary = {}
var missile_pod_side: float = 1.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	base_camera_pivot_pos = camera_pivot.position
	base_cockpit_camera_rot = cockpit_camera.rotation

	active_camera = camera
	_apply_camera_mode()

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
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		is_cockpit_view = not is_cockpit_view
		_apply_camera_mode()
		return

	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == cockpit_toggle_joy_button:
			is_cockpit_view = not is_cockpit_view
			_apply_camera_mode()
			return
		if _is_coolie_hat_button(event.button_index):
			get_viewport().set_input_as_handled()
			return

	var autocannon_mode := (weapons.current_mode == MechWeaponsScript.WeaponMode.AUTOCANNON)
	input_ctrl.handle_unhandled_input(event, autocannon_mode, _clamp_autocannon_aim)
	input_ctrl.aim_disc_pos = Vector2.ZERO

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var raw_hat_vec := _read_coolie_hat()
	var hat_active := not raw_hat_vec.is_zero_approx()
	cockpit_hat_vec = raw_hat_vec if is_cockpit_view else Vector2.ZERO

	var autocannon_mode := (weapons.current_mode == MechWeaponsScript.WeaponMode.AUTOCANNON)
	input_ctrl.poll_axes(delta, autocannon_mode, _clamp_autocannon_aim, func():
		if not hat_active:
			_cancel_torso_center_tween()
	)
	input_ctrl.aim_disc_pos = Vector2.ZERO

	if hat_active:
		input_ctrl.torso_input = 0.0
		input_ctrl.torso_pitch_input = 0.0

	_update_torso(delta)

	if absf(input_ctrl.turn_input) > 0.01:
		rotate_y(input_ctrl.turn_input * turn_speed * delta)

	var forward_dir := -transform.basis.z
	var right_dir := transform.basis.x

	var forward_speed := velocity.dot(forward_dir)
	var lateral_speed := velocity.dot(right_dir)

	var target_forward_speed := input_ctrl.throttle * max_speed
	forward_speed = move_toward(forward_speed, target_forward_speed, acceleration * delta)
	lateral_speed = move_toward(lateral_speed, 0.0, lateral_grip * delta)

	velocity.x = forward_dir.x * forward_speed + right_dir.x * lateral_speed
	velocity.z = forward_dir.z * forward_speed + right_dir.z * lateral_speed
	move_and_slide()

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var signed_speed := forward_speed
	var anim_signed_speed := horiz_speed * (signf(forward_speed) if absf(forward_speed) > 0.01 else 1.0)

	_update_cockpit_step_bob(delta, signed_speed)
	_update_cockpit_look(delta, cockpit_hat_vec)

	camera_pivot.position = base_camera_pivot_pos + cockpit_bob_offset
	camera_pivot.rotation.y = torso_yaw
	var base_pitch := 0.0 if is_cockpit_view else deg_to_rad(camera_default_pitch_deg)
	camera_pivot.rotation.x = clampf(base_pitch + torso_pitch, deg_to_rad(-55.0), deg_to_rad(55.0))
	camera_pivot.rotation.z = cockpit_bob_roll

	animator.update_locomotion(delta, anim_signed_speed, max_speed, input_ctrl.turn_input)

	if targeting.locked_target != null and not is_instance_valid(targeting.locked_target):
		targeting.clear_lock()

	var lock_enabled := (weapons.current_mode == MechWeaponsScript.WeaponMode.MISSILES)
	targeting.update_targeting(delta, self, active_camera, torso_yaw, Vector2.ZERO, lock_enabled, torso_pitch)
	_handle_rudder_target_switch()
	_push_hud_telemetry(signed_speed)

	var nodes_before := _collect_scene_nodes()
	weapons.tick(delta, self, targeting.aim_range)
	_offset_new_cockpit_missiles(nodes_before)
	_prune_tracked_missiles()

	if input_ctrl.is_fire_held():
		weapons.try_fire_autocannon(
			self,
			animator.skeleton,
			animator.forearm_l_bone_idx,
			animator.forearm_r_bone_idx,
			torso_yaw,
			targeting.head_height
		)

func _handle_rudder_target_switch() -> void:
	if weapons.current_mode != MechWeaponsScript.WeaponMode.MISSILES:
		_last_rudder_step = 0
		return
	if not (InputMap.has_action("turn_left") and InputMap.has_action("turn_right")):
		return

	var rudder_axis := Input.get_axis("turn_left", "turn_right") # links = -1, rechts = +1
	var step := 0
	if rudder_axis >= 0.5:
		step = 1
	elif rudder_axis <= -0.5:
		step = -1
	elif absf(rudder_axis) > 0.25:
		step = _last_rudder_step

	if step != 0 and step != _last_rudder_step:
		targeting.cycle_target(step, self, torso_yaw)
	_last_rudder_step = step

func _collect_scene_nodes() -> Dictionary:
	var existing := {}
	var root := get_tree().current_scene
	if root:
		for child in root.get_children():
			existing[child.get_instance_id()] = true
	for child in weapons.get_children():
		existing[child.get_instance_id()] = true
	return existing

func _offset_new_cockpit_missiles(nodes_before: Dictionary) -> void:
	var candidates: Array[Node] = []
	var root := get_tree().current_scene
	if root:
		candidates.append_array(root.get_children())
	candidates.append_array(weapons.get_children())

	for node in candidates:
		var id := node.get_instance_id()
		if nodes_before.has(id) or tracked_missiles.has(id):
			continue
		if not (node is Node3D):
			continue
		var node_3d := node as Node3D
		var is_missile := (
			weapons.is_firing_salvo
			or node_3d.name.to_lower().contains("missile")
			or node_3d.name.to_lower().contains("rakete")
		)
		if not is_missile:
			continue
		tracked_missiles[id] = weakref(node_3d)
		if is_cockpit_view:
			var local_offset := Vector3(
				missile_pod_side * cockpit_missile_side_offset,
				cockpit_missile_up_offset,
				-cockpit_missile_forward_offset
			)
			missile_pod_side *= -1.0
			var torso_basis := Basis(Vector3.UP, rotation.y + torso_yaw)
			node_3d.global_position = camera_pivot.global_position + torso_basis * local_offset

func _prune_tracked_missiles() -> void:
	var expired: Array = []
	for id in tracked_missiles:
		var ref: WeakRef = tracked_missiles[id]
		if ref.get_ref() == null:
			expired.append(id)
	for id in expired:
		tracked_missiles.erase(id)

func _is_coolie_hat_button(button_index: JoyButton) -> bool:
	return (
		button_index == cockpit_hat_up_button
		or button_index == cockpit_hat_down_button
		or button_index == cockpit_hat_left_button
		or button_index == cockpit_hat_right_button
	)

func _read_coolie_hat() -> Vector2:
	var hat_vec := Vector2.ZERO
	for device_id in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(device_id, cockpit_hat_left_button):
			hat_vec.x -= 1.0
		if Input.is_joy_button_pressed(device_id, cockpit_hat_right_button):
			hat_vec.x += 1.0
		if Input.is_joy_button_pressed(device_id, cockpit_hat_up_button):
			hat_vec.y += 1.0
		if Input.is_joy_button_pressed(device_id, cockpit_hat_down_button):
			hat_vec.y -= 1.0
		if not hat_vec.is_zero_approx():
			break
	if hat_vec.length_squared() > 1.0:
		hat_vec = hat_vec.normalized()
	return hat_vec

func _update_cockpit_look(delta: float, hat_vec: Vector2) -> void:
	var target_yaw := -hat_vec.x * deg_to_rad(cockpit_look_yaw_deg)
	var max_pitch := deg_to_rad(cockpit_look_up_deg if hat_vec.y >= 0.0 else cockpit_look_down_deg)
	var target_pitch := hat_vec.y * max_pitch
	var target_angles := Vector2(target_pitch, target_yaw)

	var speed := cockpit_look_speed if not hat_vec.is_zero_approx() else cockpit_look_return_speed
	var blend := clampf(speed * delta, 0.0, 1.0)
	cockpit_look_angles = cockpit_look_angles.lerp(target_angles, blend)

	cockpit_camera.rotation = Vector3(
		base_cockpit_camera_rot.x + cockpit_look_angles.x,
		base_cockpit_camera_rot.y + cockpit_look_angles.y,
		base_cockpit_camera_rot.z
	)

func _update_cockpit_step_bob(delta: float, signed_speed: float) -> void:
	var speed_ratio := clampf(absf(signed_speed) / maxf(max_speed, 0.001), 0.0, 1.0)
	var target_offset := Vector3.ZERO
	var target_roll := 0.0

	if is_cockpit_view and is_on_floor() and speed_ratio > 0.02:
		step_phase = fmod(step_phase + delta * cockpit_step_frequency * lerpf(0.55, 1.0, speed_ratio) * TAU, TAU)
		var step_dip := pow(absf(sin(step_phase * 0.5)), 1.6)
		var vertical_bob := (0.5 - step_dip) * 2.0 * cockpit_bob_amplitude * speed_ratio
		var lateral_sway := sin(step_phase * 0.5) * cockpit_sway_amplitude * speed_ratio
		target_offset = Vector3(lateral_sway, vertical_bob, 0.0)
		target_roll = -sin(step_phase * 0.5) * deg_to_rad(cockpit_roll_deg) * speed_ratio

	var blend := clampf(cockpit_bob_smoothing * delta, 0.0, 1.0)
	cockpit_bob_offset = cockpit_bob_offset.lerp(target_offset, blend)
	cockpit_bob_roll = lerpf(cockpit_bob_roll, target_roll, blend)

func _apply_camera_mode() -> void:
	cockpit.visible = is_cockpit_view
	mech_model.visible = not is_cockpit_view
	camera.current = not is_cockpit_view
	cockpit_camera.current = is_cockpit_view
	active_camera = cockpit_camera if is_cockpit_view else camera
	if not is_cockpit_view:
		cockpit_bob_offset = Vector3.ZERO
		cockpit_bob_roll = 0.0
		cockpit_look_angles = Vector2.ZERO
		cockpit_hat_vec = Vector2.ZERO
		cockpit_camera.rotation = base_cockpit_camera_rot

func _cancel_torso_center_tween() -> void:
	if _torso_center_tween != null and _torso_center_tween.is_valid():
		_torso_center_tween.kill()
	_torso_center_tween = null
	is_centering_torso = false

func _update_torso(delta: float) -> void:
	if is_centering_torso:
		return

	if absf(input_ctrl.torso_input) > 0.01:
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clampf(torso_yaw + input_ctrl.torso_input * torso_turn_speed * delta, -max_rad, max_rad)
	if absf(input_ctrl.torso_pitch_input) > 0.01:
		var min_pitch := -deg_to_rad(max_torso_forward_pitch_deg)
		var max_pitch := deg_to_rad(max_torso_backward_pitch_deg)
		torso_pitch = clampf(torso_pitch + input_ctrl.torso_pitch_input * torso_pitch_speed * delta, min_pitch, max_pitch)

func _clamp_autocannon_aim() -> void:
	input_ctrl.aim_disc_pos = Vector2.ZERO

func _on_fire_pressed() -> void:
	var valid_target: Node3D = null
	if is_instance_valid(targeting.locked_target):
		valid_target = targeting.locked_target
	else:
		targeting.clear_lock()

	var nodes_before := _collect_scene_nodes()
	if weapons.try_fire_missiles(self, torso_yaw, targeting.head_height, valid_target):
		_offset_new_cockpit_missiles(nodes_before)

func _on_cycle_weapon(step: int) -> void:
	var new_mode := weapons.cycle_mode(step)
	if new_mode != MechWeaponsScript.WeaponMode.MISSILES:
		targeting.clear_lock()
		_clamp_autocannon_aim()

func _on_center_torso() -> void:
	if not is_zero_approx(torso_yaw) or not is_zero_approx(torso_pitch) or not input_ctrl.aim_disc_pos.is_zero_approx():
		_cancel_torso_center_tween()
		is_centering_torso = true
		_torso_center_tween = create_tween()
		_torso_center_tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		_torso_center_tween.set_parallel(true)
		_torso_center_tween.set_trans(Tween.TRANS_SINE)
		_torso_center_tween.set_ease(Tween.EASE_IN_OUT)
		_torso_center_tween.tween_property(self, "torso_yaw", 0.0, torso_center_duration)
		_torso_center_tween.tween_property(self, "torso_pitch", 0.0, torso_center_duration)
		_torso_center_tween.tween_property(input_ctrl, "aim_disc_pos", Vector2.ZERO, torso_center_duration)
		_torso_center_tween.chain().tween_callback(func():
			torso_yaw = 0.0
			torso_pitch = 0.0
			input_ctrl.aim_disc_pos = Vector2.ZERO
			is_centering_torso = false
			_torso_center_tween = null
		)

func _on_mixer_applied() -> void:
	animator.apply_bone_overrides(
		self,
		torso_yaw,
		torso_pitch,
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
	if hud.has_method("set_locked_target_screen_positions"):
		hud.set_locked_target_screen_positions(targeting.locked_screen_positions)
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
