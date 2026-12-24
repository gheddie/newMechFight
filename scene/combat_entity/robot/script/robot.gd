extends CombatEntity
class_name Robot

const MechHudScript = preload("res://scene/combat_entity/robot/script/mech_hud.gd")
const MechInputScript = preload("res://scene/combat_entity/robot/script/mech_input.gd")
const MechTargetingScript = preload("res://scene/combat_entity/robot/script/mech_targeting.gd")
const MechWeaponsScript = preload("res://scene/combat_entity/robot/script/mech_weapons.gd")
const MechAnimatorScript = preload("res://scene/combat_entity/robot/script/mech_animator.gd")

@export_group("Aussehen & Details")
@export var use_mech_details: bool = true

@export_group("Scheinwerfer")
@export var headlights_enabled: bool = true
@export var headlight_energy: float = 8.0
@export var headlight_range: float = 28.0
@export var headlight_spot_angle_deg: float = 34.0
@export var headlight_color: Color = Color(0.88, 0.95, 1.0)
@export var headlight_toggle_key: Key = KEY_L
@export var headlight_offsets: Array[Vector3] = [
	Vector3(-0.24, 0.27, 0.315),
	Vector3(-0.14, 0.27, 0.315),
	Vector3(0.14, 0.27, 0.315),
	Vector3(0.24, 0.27, 0.315),
]

@export_group("Bewegung")
@export var max_speed: float = 3.0
@export var acceleration: float = 6.5
@export var lateral_grip: float = 18.0
@export var turn_speed: float = 2.2
@export var invert_turn_in_reverse: bool = true

@export_group("Temperatur & Überhitzung")
@export var max_heat: float = 100.0
@export_range(0.1, 1.0, 0.05) var sprint_heat_speed_ratio: float = 0.8
@export_range(0.0, 100.0, 0.1, "suffix:%/s") var sprint_heat_percent_per_overspeed_sec: float = 1.0
@export var missile_salvo_heat: float = 18.0
@export_range(0.0, 100.0, 0.5, "suffix:%/s") var cooling_rate_percent_per_sec: float = 2.0
@export_range(10.0, 100.0, 1.0, "suffix:%") var overheat_shutdown_percent: float = 90.0
@export_range(0.0, 60.0, 0.5, "suffix:s") var shutdown_min_duration: float = 5.0
@export var shutdown_pose_blend_speed: float = 4.5
@export var shutdown_spine_pitch_deg: float = 28.0
@export var shutdown_head_pitch_deg: float = 22.0
@export var shutdown_upper_arm_drop_deg: float = 12.0
@export var shutdown_forearm_drop_deg: float = 14.0
@export var shutdown_smoke_offset: Vector3 = Vector3(0.0, 0.28, 0.06)

@export_group("Gyro-Torso")
@export var torso_turn_speed: float = 1.8
@export var torso_pitch_speed: float = 0.55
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

@export_group("Audio")
@export var rocket_pitch_jitter: float = 0.06
@export var gun_pitch_jitter: float = 0.05

@export_group("Gegner-Radar")
@export var radar_range: float = 55.0

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var cockpit: Node3D = $CameraPivot/Cockpit
@onready var cockpit_camera: Camera3D = $CameraPivot/Cockpit/CockpitCamera
@onready var rocket_launch_player: AudioStreamPlayer3D = get_node_or_null("RocketLaunchPlayer3D")
@onready var autocannon_player: AudioStreamPlayer3D = get_node_or_null("AutocannonPlayer3D")

@export_group("Boden-Ausrichtung")
@export var align_model_to_slope: bool = true
@export var slope_align_speed: float = 10.0
@export_range(0.0, 45.0, 1.0) var max_model_slope_deg: float = 25.0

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

var current_heat: float = 0.0
var is_overheated: bool = false
var _shutdown_timer: float = 0.0
var shutdown_pose_weight: float = 0.0
var _head_bone_idx: int = -1
var _upper_arm_l_bone_idx: int = -1
var _upper_arm_r_bone_idx: int = -1
var _torso_smoke: CPUParticles3D = null
var _headlight_mount_spine: Node3D = null
var _headlight_rig: Node3D = null
var _headlight_spine_transform: Transform3D = Transform3D.IDENTITY
var _headlight_cockpit_transform: Transform3D = Transform3D.IDENTITY
var _headlights: Array[SpotLight3D] = []
var _headlight_meshes: Array[MeshInstance3D] = []
var _headlight_lens_mats: Array[StandardMaterial3D] = []
var _heat_ui_layer: CanvasLayer
var _heat_bar: ProgressBar
var _heat_fill_style: StyleBoxFlat
var _heat_status_label: Label
var _hp_ui_layer: CanvasLayer
var _hp_bar: ProgressBar
var _hp_fill_style: StyleBoxFlat
var _hp_status_label: Label

var _base_mech_model_basis: Basis = Basis.IDENTITY

func _ready() -> void:
	super._ready()
	add_to_group("player")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	base_camera_pivot_pos = camera_pivot.position
	base_cockpit_camera_rot = cockpit_camera.rotation
	_base_mech_model_basis = mech_model.transform.basis

	_setup_heat_ui()
	_update_heat_ui()
	_setup_hp_ui()
	_update_hp_ui()

	active_camera = camera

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
	var launcher: MechWeapon = weapons.get_weapon_by_class(MissileLauncherWeapon) as MechWeapon
	if launcher:
		launcher.heat_per_shot = missile_salvo_heat
	weapons.weapon_fired.connect(_on_weapon_fired)

	animator = MechAnimatorScript.new()
	animator.name = "MechAnimator"
	add_child(animator)
	animator.setup(self, mech_model, use_mech_details, _on_mixer_applied)
	if animator.skeleton:
		_head_bone_idx = animator.skeleton.find_bone("Head")
		_upper_arm_l_bone_idx = animator.skeleton.find_bone("UpperArm.L")
		_upper_arm_r_bone_idx = animator.skeleton.find_bone("UpperArm.R")

	_setup_torso_smoke()
	_setup_chest_headlights()
	_apply_camera_mode()

func _setup_torso_smoke() -> void:
	var smoke_parent: Node3D = self
	if animator.skeleton and animator.skeleton.find_bone("Spine") != -1:
		var spine_att := BoneAttachment3D.new()
		spine_att.name = "TorsoOverheatSmokeAttachment"
		spine_att.bone_name = "Spine"
		animator.skeleton.add_child(spine_att)
		smoke_parent = spine_att

	_torso_smoke = CPUParticles3D.new()
	_torso_smoke.name = "TorsoOverheatSmoke"
	_torso_smoke.position = shutdown_smoke_offset if smoke_parent != self else Vector3(0.0, 1.25, 0.0)
	_torso_smoke.amount = 48
	_torso_smoke.lifetime = 1.65
	_torso_smoke.local_coords = false
	_torso_smoke.emitting = false
	_torso_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_torso_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_torso_smoke.emission_box_extents = Vector3(0.14, 0.05, 0.12)
	_torso_smoke.direction = Vector3(0.0, 1.0, 0.0)
	_torso_smoke.spread = 22.0
	_torso_smoke.initial_velocity_min = 0.55
	_torso_smoke.initial_velocity_max = 1.05
	_torso_smoke.gravity = Vector3(0.0, 0.45, 0.0)
	_torso_smoke.damping_min = 0.4
	_torso_smoke.damping_max = 0.9

	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.25))
	scale_curve.add_point(Vector2(0.4, 0.78))
	scale_curve.add_point(Vector2(1.0, 1.55))
	_torso_smoke.scale_amount_min = 0.14
	_torso_smoke.scale_amount_max = 0.24
	_torso_smoke.scale_amount_curve = scale_curve

	var color_ramp := Gradient.new()
	color_ramp.set_color(0, Color(0.28, 0.26, 0.25, 0.72))
	color_ramp.add_point(0.35, Color(0.45, 0.46, 0.48, 0.5))
	color_ramp.set_color(color_ramp.get_point_count() - 1, Color(0.65, 0.67, 0.7, 0.0))
	_torso_smoke.color_ramp = color_ramp

	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 0.28
	smoke_mesh.height = 0.56
	smoke_mesh.radial_segments = 8
	smoke_mesh.rings = 4

	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.roughness = 1.0
	smoke_mesh.material = smoke_mat

	_torso_smoke.mesh = smoke_mesh
	smoke_parent.add_child(_torso_smoke)

func _setup_chest_headlights() -> void:
	_headlight_mount_spine = mech_model
	if animator.skeleton and animator.skeleton.find_bone("Spine") != -1:
		var spine_att := BoneAttachment3D.new()
		spine_att.name = "ChestHeadlightsAttachment"
		spine_att.bone_name = "Spine"
		animator.skeleton.add_child(spine_att)
		_headlight_mount_spine = spine_att

	_headlight_rig = Node3D.new()
	_headlight_rig.name = "HeadlightRig"
	_headlight_mount_spine.add_child(_headlight_rig)

	_headlight_spine_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-4.0)) * Basis(Vector3.UP, PI), Vector3.ZERO)
	_headlight_cockpit_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-4.0)), Vector3(0.0, -0.49, -0.43))
	_headlight_rig.transform = _headlight_spine_transform

	var housing_mesh := CylinderMesh.new()
	housing_mesh.top_radius = 0.036
	housing_mesh.bottom_radius = 0.042
	housing_mesh.height = 0.05
	housing_mesh.radial_segments = 16

	var housing_mat := StandardMaterial3D.new()
	housing_mat.albedo_color = Color(0.11, 0.12, 0.14)
	housing_mat.metallic = 0.9
	housing_mat.roughness = 0.28
	housing_mesh.material = housing_mat

	var lens_mesh := CylinderMesh.new()
	lens_mesh.top_radius = 0.03
	lens_mesh.bottom_radius = 0.03
	lens_mesh.height = 0.01
	lens_mesh.radial_segments = 16

	for i in headlight_offsets.size():
		var fixture := Node3D.new()
		fixture.name = "Headlight_%d" % (i + 1)
		fixture.position = Vector3(-headlight_offsets[i].x, headlight_offsets[i].y, -headlight_offsets[i].z)
		_headlight_rig.add_child(fixture)

		var housing := MeshInstance3D.new()
		housing.mesh = housing_mesh
		housing.rotation.x = PI * 0.5
		housing.position.z = 0.015
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fixture.add_child(housing)
		_headlight_meshes.append(housing)

		var lens_mat := StandardMaterial3D.new()
		lens_mat.albedo_color = headlight_color
		lens_mat.emission_enabled = true
		lens_mat.emission = headlight_color
		lens_mat.emission_energy_multiplier = 4.5 if headlights_enabled else 0.0
		_headlight_lens_mats.append(lens_mat)

		var lens := MeshInstance3D.new()
		lens.mesh = lens_mesh
		lens.material_override = lens_mat
		lens.rotation.x = PI * 0.5
		lens.position.z = -0.012
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fixture.add_child(lens)
		_headlight_meshes.append(lens)

		var spot := SpotLight3D.new()
		spot.name = "SpotLight"
		spot.light_color = headlight_color
		spot.light_energy = headlight_energy
		spot.spot_range = headlight_range
		spot.spot_angle = headlight_spot_angle_deg
		spot.spot_attenuation = 1.15
		spot.spot_angle_attenuation = 0.85
		spot.shadow_enabled = (i == 1 or i == 2)
		spot.position.z = -0.025
		spot.visible = headlights_enabled
		fixture.add_child(spot)
		_headlights.append(spot)

func _apply_headlight_state() -> void:
	var active := headlights_enabled and not is_overheated
	for spot in _headlights:
		spot.visible = active
	for lens_mat in _headlight_lens_mats:
		lens_mat.emission_energy_multiplier = 4.5 if active else 0.0

func _setup_heat_ui() -> void:
	_heat_ui_layer = CanvasLayer.new()
	_heat_ui_layer.name = "HeatUI"
	_heat_ui_layer.layer = 6
	add_child(_heat_ui_layer)

	var container := VBoxContainer.new()
	container.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	container.offset_left = 20.0
	container.offset_right = 250.0
	container.offset_top = -68.0
	container.offset_bottom = -20.0
	container.grow_vertical = Control.GROW_DIRECTION_BEGIN
	container.add_theme_constant_override("separation", 4)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heat_ui_layer.add_child(container)

	_heat_status_label = Label.new()
	_heat_status_label.text = "TEMP: 0%"
	_heat_status_label.add_theme_font_size_override("font_size", 12)
	_heat_status_label.add_theme_color_override("font_color", Color(0.25, 0.92, 1.0, 0.95))
	_heat_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(_heat_status_label)

	_heat_bar = ProgressBar.new()
	_heat_bar.name = "TemperatureProgressBar"
	_heat_bar.min_value = 0.0
	_heat_bar.max_value = max_heat
	_heat_bar.value = 0.0
	_heat_bar.show_percentage = false
	_heat_bar.custom_minimum_size = Vector2(230.0, 20.0)
	_heat_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.12, 0.16, 0.65)
	bg_style.border_color = Color(0.15, 0.88, 1.0, 0.55)
	bg_style.set_border_width_all(1)
	bg_style.set_corner_radius_all(4)
	_heat_bar.add_theme_stylebox_override("background", bg_style)

	_heat_fill_style = StyleBoxFlat.new()
	_heat_fill_style.bg_color = Color(0.15, 0.88, 1.0, 0.9)
	_heat_fill_style.set_corner_radius_all(3)
	_heat_bar.add_theme_stylebox_override("fill", _heat_fill_style)

	container.add_child(_heat_bar)

func _get_heat_percent() -> float:
	return (current_heat / maxf(max_heat, 0.01)) * 100.0

func _add_heat(amount: float) -> void:
	if amount <= 0.0:
		return
	current_heat = clampf(current_heat + amount, 0.0, max_heat)
	if not is_overheated and _get_heat_percent() > overheat_shutdown_percent:
		_enter_overheat_shutdown()
	_update_heat_ui()

func _update_heat_ui() -> void:
	if not _heat_bar:
		return
	_heat_bar.max_value = maxf(max_heat, 0.01)
	_heat_bar.value = current_heat
	var heat_pct := _get_heat_percent()
	var pct := int(round(heat_pct))
	var bar_col := Color(0.15, 0.88, 1.0, 0.92)
	if is_overheated or heat_pct > overheat_shutdown_percent:
		bar_col = Color(1.0, 0.2, 0.18, 0.98)
	elif heat_pct >= 70.0:
		bar_col = Color(1.0, 0.62, 0.12, 0.95)
	_heat_fill_style.bg_color = bar_col
	_heat_status_label.add_theme_color_override("font_color", bar_col)
	if is_overheated:
		if _shutdown_timer > 0.0:
			_heat_status_label.text = "TEMP: %d%% [OFF %.1fs]" % [pct, _shutdown_timer]
		else:
			_heat_status_label.text = "TEMP: %d%% [OFF]" % pct
	else:
		_heat_status_label.text = "TEMP: %d%%" % pct

func _update_temperature(delta: float, horiz_speed: float) -> void:
	var safe_max_heat := maxf(max_heat, 0.01)
	var cooling_amount := (cooling_rate_percent_per_sec / 100.0) * safe_max_heat
	var heat_delta := -cooling_amount

	var threshold_speed := max_speed * sprint_heat_speed_ratio
	if not is_overheated and horiz_speed > threshold_speed:
		var overspeed := horiz_speed - threshold_speed
		heat_delta += (sprint_heat_percent_per_overspeed_sec / 100.0) * safe_max_heat * overspeed

	current_heat = clampf(current_heat + heat_delta * delta, 0.0, max_heat)
	var heat_pct := _get_heat_percent()
	if is_overheated:
		_shutdown_timer = maxf(_shutdown_timer - delta, 0.0)
		if _shutdown_timer <= 0.0 and heat_pct <= overheat_shutdown_percent:
			is_overheated = false
			if is_instance_valid(_torso_smoke):
				_torso_smoke.emitting = false
			_apply_headlight_state()
	elif heat_pct > overheat_shutdown_percent:
		_enter_overheat_shutdown()

	var target_pose := 1.0 if is_overheated else 0.0
	shutdown_pose_weight = move_toward(shutdown_pose_weight, target_pose, shutdown_pose_blend_speed * delta)
	_update_heat_ui()

func _enter_overheat_shutdown() -> void:
	is_overheated = true
	_shutdown_timer = maxf(shutdown_min_duration, 0.0)
	_cancel_torso_center_tween()
	input_ctrl.reset_throttle()
	input_ctrl.turn_input = 0.0
	input_ctrl.torso_input = 0.0
	input_ctrl.torso_pitch_input = 0.0
	targeting.clear_lock()
	if is_instance_valid(_torso_smoke):
		_torso_smoke.emitting = true
	_apply_headlight_state()

func _input(event: InputEvent) -> void:
	var toggle_pressed: bool = InputMap.has_action("toggle_headlights") and event.is_action_pressed("toggle_headlights")
	if not toggle_pressed and event is InputEventKey:
		var key_event := event as InputEventKey
		toggle_pressed = (
			key_event.pressed
			and not key_event.echo
			and (key_event.keycode == headlight_toggle_key or key_event.physical_keycode == headlight_toggle_key)
		)
	if toggle_pressed:
		headlights_enabled = not headlights_enabled
		_apply_headlight_state()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		is_cockpit_view = not is_cockpit_view
		_apply_camera_mode()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_R or event.physical_keycode == KEY_R):
		if hud and hud.has_method("toggle_radar_expanded"):
			hud.toggle_radar_expanded()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == cockpit_toggle_joy_button:
			is_cockpit_view = not is_cockpit_view
			_apply_camera_mode()
			return
		if _is_coolie_hat_button(event.button_index):
			get_viewport().set_input_as_handled()
			return

	var active: MechWeapon = weapons.get_active_weapon()
	var hold_weapon_mode: bool = active != null and active.fire_on_hold
	input_ctrl.handle_unhandled_input(event, hold_weapon_mode, _clamp_autocannon_aim)
	input_ctrl.aim_disc_pos = Vector2.ZERO

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	var raw_hat_vec := _read_coolie_hat()
	var hat_active := not raw_hat_vec.is_zero_approx()
	cockpit_hat_vec = raw_hat_vec if is_cockpit_view else Vector2.ZERO

	var active: MechWeapon = weapons.get_active_weapon()
	var hold_weapon_mode: bool = active != null and active.fire_on_hold
	input_ctrl.poll_axes(delta, hold_weapon_mode, _clamp_autocannon_aim, func():
		if not hat_active and not is_overheated:
			_cancel_torso_center_tween()
	)
	input_ctrl.aim_disc_pos = Vector2.ZERO

	if is_overheated:
		input_ctrl.reset_throttle()
		input_ctrl.turn_input = 0.0
		input_ctrl.torso_input = 0.0
		input_ctrl.torso_pitch_input = 0.0
	elif hat_active:
		input_ctrl.torso_input = 0.0
		input_ctrl.torso_pitch_input = 0.0

	_update_torso(delta)

	if not is_overheated and absf(input_ctrl.turn_input) > 0.01:
		rotate_y(input_ctrl.turn_input * turn_speed * delta)

	var forward_dir := -transform.basis.z
	var right_dir := transform.basis.x

	if is_overheated:
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		var forward_speed := velocity.dot(forward_dir)
		var lateral_speed := velocity.dot(right_dir)
		var target_forward_speed := input_ctrl.throttle * max_speed
		forward_speed = move_toward(forward_speed, target_forward_speed, acceleration * delta)
		lateral_speed = move_toward(lateral_speed, 0.0, lateral_grip * delta)
		velocity.x = forward_dir.x * forward_speed + right_dir.x * lateral_speed
		velocity.z = forward_dir.z * forward_speed + right_dir.z * lateral_speed
	move_and_slide()
	_update_model_slope_alignment(delta)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var signed_speed := 0.0 if is_overheated else velocity.dot(forward_dir)
	var anim_signed_speed := 0.0 if is_overheated else horiz_speed * (signf(signed_speed) if absf(signed_speed) > 0.01 else 1.0)

	_update_temperature(delta, horiz_speed)
	_update_cockpit_step_bob(delta, signed_speed)
	_update_cockpit_look(delta, cockpit_hat_vec)

	var effective_aim_pitch: float = torso_pitch + _get_model_slope_pitch()
	var model_slope_roll: float = _get_model_slope_roll()

	camera_pivot.position = base_camera_pivot_pos + cockpit_bob_offset
	camera_pivot.rotation.y = torso_yaw
	var base_pitch := 0.0 if is_cockpit_view else deg_to_rad(camera_default_pitch_deg)
	var shutdown_cam_pitch := -deg_to_rad(shutdown_spine_pitch_deg) * shutdown_pose_weight
	camera_pivot.rotation.x = clampf(base_pitch + effective_aim_pitch + shutdown_cam_pitch, deg_to_rad(-55.0), deg_to_rad(55.0))
	camera_pivot.rotation.z = cockpit_bob_roll + model_slope_roll

	animator.update_locomotion(delta, anim_signed_speed, max_speed, 0.0 if is_overheated else input_ctrl.turn_input)

	if targeting.locked_target != null and not is_instance_valid(targeting.locked_target):
		targeting.clear_lock()

	var lock_enabled := (not is_overheated and active != null and active.uses_target_lock)
	targeting.update_targeting(delta, self, active_camera, torso_yaw, Vector2.ZERO, lock_enabled, effective_aim_pitch)
	_handle_rudder_target_switch(active)

	if hud.has_method("set_autocannon_hit_diamond"):
		var show_hit_diamond := (
			not is_overheated
			and active != null
			and active.shows_hit_diamond
			and is_instance_valid(targeting.hovered_drone)
		)
		hud.set_autocannon_hit_diamond(show_hit_diamond)

	_push_hud_telemetry(signed_speed)

	weapons.tick(delta, self, targeting.aim_range)
	if not is_overheated and active != null and active.fire_on_hold and input_ctrl.is_fire_held():
		if weapons.try_fire_active(_build_weapon_context()):
			_add_heat(active.heat_per_shot)

			
func _update_model_slope_alignment(delta: float) -> void:
	if not align_model_to_slope or not is_instance_valid(mech_model):
		return

	var target_normal: Vector3 = get_floor_normal() if is_on_floor() else Vector3.UP
	var max_rad: float = deg_to_rad(max_model_slope_deg)
	var slope_angle: float = Vector3.UP.angle_to(target_normal)
	if slope_angle > max_rad and slope_angle > 0.0001:
		target_normal = Vector3.UP.slerp(target_normal, max_rad / slope_angle).normalized()

	var desired_world_basis: Basis = Math3D.align_basis_to_normal(
		global_transform.basis * _base_mech_model_basis,
		target_normal,
		1.0
	)
	var desired_local_basis: Basis = (global_transform.basis.inverse() * desired_world_basis).orthonormalized()
	var blend: float = clampf(slope_align_speed * delta, 0.0, 1.0)
	mech_model.transform.basis = mech_model.transform.basis.orthonormalized().slerp(desired_local_basis, blend)


func _build_weapon_context(target_node: Node3D = null) -> Dictionary:
	var effective_aim_pitch: float = torso_pitch + _get_model_slope_pitch()
	return {
		"owner_body": self,
		"torso_yaw": torso_yaw,
		"torso_pitch": effective_aim_pitch,
		"head_height": targeting.head_height,
		"target": target_node,
		"target_world_pos": targeting.current_target_world_pos,
		"skeleton": animator.skeleton,
		"forearm_l_idx": animator.forearm_l_bone_idx,
		"forearm_r_idx": animator.forearm_r_bone_idx,
		"is_cockpit_view": is_cockpit_view,
		"cockpit_pivot": camera_pivot,
		"cockpit_side_offset": cockpit_missile_side_offset,
		"cockpit_up_offset": cockpit_missile_up_offset,
		"cockpit_forward_offset": cockpit_missile_forward_offset,
	}

func _on_weapon_fired(weapon: MechWeapon, _projectile: Node3D) -> void:
	if weapon is MissileLauncherWeapon:
		_play_rocket_launch_sound()
	elif weapon is AutocannonWeapon or weapon is ShotgunWeapon:
		_play_autocannon_sound()

func _handle_rudder_target_switch(active: MechWeapon) -> void:
	if is_overheated or active == null or not active.uses_target_lock:
		_last_rudder_step = 0
		return
	if not (InputMap.has_action("turn_left") and InputMap.has_action("turn_right")):
		return

	var rudder_axis := Input.get_axis("turn_left", "turn_right")
	var step := 0
	if rudder_axis >= 0.5:
		step = 1
	elif rudder_axis <= -0.5:
		step = -1
	elif absf(rudder_axis) > 0.25:
		step = _last_rudder_step

	if step != 0 and step != _last_rudder_step:
		var effective_aim_pitch: float = torso_pitch + _get_model_slope_pitch()
		targeting.cycle_target(step, self, torso_yaw, effective_aim_pitch)
	_last_rudder_step = step

func _play_rocket_launch_sound() -> void:
	if not rocket_launch_player or not rocket_launch_player.stream:
		return
	rocket_launch_player.pitch_scale = clampf(1.0 + randf_range(-rocket_pitch_jitter, rocket_pitch_jitter), 0.75, 1.3)
	rocket_launch_player.play()

func _play_autocannon_sound() -> void:
	if not autocannon_player or not autocannon_player.stream:
		return
	autocannon_player.pitch_scale = clampf(1.0 + randf_range(-gun_pitch_jitter, gun_pitch_jitter), 0.75, 1.3)
	autocannon_player.play()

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

func _set_mech_meshes_visible(node: Node, should_show: bool) -> void:
	if node.name == "ChestHeadlightsAttachment":
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visible = should_show
	for child in node.get_children():
		_set_mech_meshes_visible(child, should_show)

func _apply_camera_mode() -> void:
	cockpit.visible = is_cockpit_view
	mech_model.visible = true
	_set_mech_meshes_visible(mech_model, not is_cockpit_view)
	for mesh in _headlight_meshes:
		if is_instance_valid(mesh):
			mesh.visible = not is_cockpit_view
	if is_instance_valid(_headlight_rig):
		var target_parent: Node3D = camera_pivot if is_cockpit_view else _headlight_mount_spine
		if _headlight_rig.get_parent() != target_parent:
			_headlight_rig.reparent(target_parent, false)
		_headlight_rig.transform = _headlight_cockpit_transform if is_cockpit_view else _headlight_spine_transform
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
	if is_overheated:
		input_ctrl.consume_mouse_torso_pitch()
		return

	var mouse_pitch_delta := input_ctrl.consume_mouse_torso_pitch()
	if is_centering_torso:
		if not is_zero_approx(mouse_pitch_delta):
			_cancel_torso_center_tween()
		else:
			return

	var min_pitch := -deg_to_rad(max_torso_forward_pitch_deg)
	var max_pitch := deg_to_rad(max_torso_backward_pitch_deg)

	if absf(input_ctrl.torso_pitch_input) > 0.01:
		torso_pitch = clampf(torso_pitch + input_ctrl.torso_pitch_input * torso_pitch_speed * delta, min_pitch, max_pitch)
	elif not is_zero_approx(mouse_pitch_delta):
		torso_pitch = clampf(torso_pitch + mouse_pitch_delta, min_pitch, max_pitch)

	if absf(input_ctrl.torso_input) > 0.01:
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clampf(torso_yaw + input_ctrl.torso_input * torso_turn_speed * delta, -max_rad, max_rad)

func _clamp_autocannon_aim() -> void:
	input_ctrl.aim_disc_pos = Vector2.ZERO

func _on_fire_pressed() -> void:
	if is_overheated:
		return
	var active: MechWeapon = weapons.get_active_weapon()
	if active == null or active.fire_on_hold:
		return

	var valid_target: Node3D = targeting.locked_target if is_instance_valid(targeting.locked_target) else null
	if valid_target == null:
		targeting.clear_lock()

	if weapons.try_fire_active(_build_weapon_context(valid_target)):
		_add_heat(active.heat_per_shot)

func _on_cycle_weapon(step: int) -> void:
	if is_overheated:
		return
	var active: MechWeapon = weapons.cycle_weapon(step)
	if active == null or not active.uses_target_lock:
		targeting.clear_lock()
		_clamp_autocannon_aim()

func _on_center_torso() -> void:
	if is_overheated:
		return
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
	var effective_pitch := torso_pitch + _get_model_slope_pitch() - deg_to_rad(shutdown_spine_pitch_deg) * shutdown_pose_weight
	var effective_forearm_weight := weapons.forearm_aim_weight * (1.0 - shutdown_pose_weight)
	animator.apply_bone_overrides(
		self,
		torso_yaw,
		effective_pitch,
		effective_forearm_weight,
		targeting.current_target_world_pos,
		input_ctrl.aim_disc_pos.y,
		targeting.cone_half_angle_deg,
		weapons.forearm_max_up_angle_deg,
		weapons.forearm_max_down_angle_deg
	)
	_stabilize_spine_vertical()
	if shutdown_pose_weight > 0.001 and animator.skeleton:
		_apply_shutdown_pose(shutdown_pose_weight)
		
func _stabilize_spine_vertical() -> void:
	if not align_model_to_slope or not animator or not animator.skeleton:
		return
	var spine_idx: int = animator.skeleton.find_bone("Spine")
	if spine_idx == -1:
		return

	# Reine Kippung im Skelett-Raum (inkl. der 180°-Grunddrehung von Mech_v5)
	var model_tilt_in_skeleton: Basis = (_base_mech_model_basis.inverse() * mech_model.transform.basis).orthonormalized()
	var tilt_euler: Vector3 = model_tilt_in_skeleton.get_euler(EULER_ORDER_YXZ)
	# Nur Vor-/Rückwärtsneigung (Pitch um X) ausgleichen, Roll (Z) und Yaw (Y) verwerfen
	var pitch_only_tilt: Basis = Basis(Vector3.RIGHT, tilt_euler.x)

	var parent_idx: int = animator.skeleton.get_bone_parent(spine_idx)
	var parent_basis: Basis = (
		animator.skeleton.get_bone_global_pose(parent_idx).basis
		if parent_idx != -1
		else Basis.IDENTITY
	)

	var counter_basis_local: Basis = (parent_basis.inverse() * pitch_only_tilt.inverse() * parent_basis).orthonormalized()
	var counter_rot: Quaternion = counter_basis_local.get_rotation_quaternion()
	var current_spine_rot: Quaternion = animator.skeleton.get_bone_pose_rotation(spine_idx)
	animator.skeleton.set_bone_pose_rotation(spine_idx, (counter_rot * current_spine_rot).normalized())

func _apply_shutdown_pose(weight: float) -> void:
	var skel := animator.skeleton
	if _head_bone_idx != -1:
		var head_rot := skel.get_bone_pose_rotation(_head_bone_idx)
		var head_droop := Quaternion(Vector3.RIGHT, deg_to_rad(shutdown_head_pitch_deg))
		skel.set_bone_pose_rotation(_head_bone_idx, head_rot.slerp(head_droop * head_rot, weight))

	for arm_info in [
		[_upper_arm_l_bone_idx, -1.0],
		[_upper_arm_r_bone_idx, 1.0]
	]:
		var bone_idx: int = arm_info[0]
		var side_sign: float = arm_info[1]
		if bone_idx != -1:
			var anim_rot := skel.get_bone_pose_rotation(bone_idx)
			var drop_rot := Quaternion(Vector3.FORWARD, side_sign * deg_to_rad(shutdown_upper_arm_drop_deg)) * Quaternion(Vector3.RIGHT, deg_to_rad(shutdown_forearm_drop_deg))
			skel.set_bone_pose_rotation(bone_idx, anim_rot.slerp(drop_rot * anim_rot, weight))

	for forearm_idx in [animator.forearm_l_bone_idx, animator.forearm_r_bone_idx]:
		if forearm_idx != -1:
			var anim_rot := skel.get_bone_pose_rotation(forearm_idx)
			var hang_rot := Quaternion(Vector3.RIGHT, deg_to_rad(shutdown_forearm_drop_deg * 0.6))
			skel.set_bone_pose_rotation(forearm_idx, anim_rot.slerp(hang_rot * anim_rot, weight))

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
		var launcher: MechWeapon = weapons.get_weapon_by_class(MissileLauncherWeapon)
		var cooldown_ratio: float = launcher.get_cooldown_ratio() if launcher else 1.0
		var firing_salvo: bool = launcher.is_firing_sequence if launcher else false
		hud.set_missile_status(cooldown_ratio, targeting.is_aiming_at_drone, firing_salvo)

	if hud.has_method("set_radar_data"):
		var radar_entries: Array[Dictionary] = []
		for node in get_tree().get_nodes_in_group("enemies"):
			var enemy := node as Node3D
			if not is_instance_valid(enemy) or not enemy.is_inside_tree() or not enemy.visible:
				continue
			if "is_destroyed" in enemy and enemy.get("is_destroyed"):
				continue
			radar_entries.append({
				"pos": enemy.global_position,
				"locked": enemy == targeting.locked_target,
			})
		hud.set("radar_range", radar_range)
		hud.set_radar_data(global_position, rotation.y + torso_yaw, radar_entries)

	if hud.has_method("set_crosshair_roll"):
		hud.set_crosshair_roll(_get_model_slope_roll())

	hud.update_telemetry(
		rotation.y,
		torso_yaw,
		max_torso_angle_deg,
		signed_speed,
		max_speed,
		targeting.aim_screen_pos,
		targeting.aim_dist
	)


func _setup_hp_ui() -> void:
	_hp_ui_layer = CanvasLayer.new()
	_hp_ui_layer.name = "HealthUI"
	_hp_ui_layer.layer = 6
	add_child(_hp_ui_layer)

	var container := VBoxContainer.new()
	container.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	container.offset_left = -250.0
	container.offset_right = -20.0
	container.offset_top = -68.0
	container.offset_bottom = -20.0
	container.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	container.grow_vertical = Control.GROW_DIRECTION_BEGIN
	container.add_theme_constant_override("separation", 4)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_ui_layer.add_child(container)

	_hp_status_label = Label.new()
	_hp_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hp_status_label.add_theme_font_size_override("font_size", 12)
	_hp_status_label.add_theme_color_override("font_color", Color(0.25, 1.0, 0.45, 0.95))
	_hp_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(_hp_status_label)

	_hp_bar = ProgressBar.new()
	_hp_bar.name = "HealthProgressBar"
	_hp_bar.min_value = 0.0
	_hp_bar.max_value = maxf(max_hp, 0.01)
	_hp_bar.value = current_hp
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(230.0, 20.0)
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.12, 0.16, 0.65)
	bg_style.border_color = Color(0.15, 0.88, 1.0, 0.55)
	bg_style.set_border_width_all(1)
	bg_style.set_corner_radius_all(4)
	_hp_bar.add_theme_stylebox_override("background", bg_style)

	_hp_fill_style = StyleBoxFlat.new()
	_hp_fill_style.bg_color = Color(0.25, 1.0, 0.45, 0.95)
	_hp_fill_style.set_corner_radius_all(3)
	_hp_bar.add_theme_stylebox_override("fill", _hp_fill_style)

	container.add_child(_hp_bar)

func _update_hp_ui() -> void:
	if not _hp_bar:
		return
	var safe_max := maxf(max_hp, 0.01)
	_hp_bar.max_value = safe_max
	_hp_bar.value = current_hp

	var ratio := clampf(current_hp / safe_max, 0.0, 1.0)
	var bar_col := Color(0.25, 1.0, 0.45, 0.95)
	if ratio <= 0.25:
		bar_col = Color(1.0, 0.2, 0.18, 0.98)
	elif ratio <= 0.5:
		bar_col = Color(1.0, 0.62, 0.12, 0.95)

	_hp_fill_style.bg_color = bar_col
	_hp_status_label.add_theme_color_override("font_color", bar_col)
	_hp_status_label.text = "HP: %d / %d" % [int(ceil(current_hp)), int(round(safe_max))]

func _on_damage_taken(_amount: float) -> void:
	_update_hp_ui()

func _on_destroyed() -> void:
	_update_hp_ui()
	var level := get_tree().current_scene
	if is_instance_valid(level):
		if level.has_method("_fail_level"):
			level.call("_fail_level")
		elif level.has_method("FailLevel"):
			level.call("FailLevel")

func _get_model_slope_pitch() -> float:
	if not align_model_to_slope or not is_instance_valid(mech_model):
		return 0.0
	var model_tilt: Basis = (_base_mech_model_basis.inverse() * mech_model.transform.basis).orthonormalized()
	return -model_tilt.get_euler(EULER_ORDER_YXZ).x
	
func _get_model_slope_roll() -> float:
	if not align_model_to_slope or not is_instance_valid(mech_model):
		return 0.0
	var model_tilt: Basis = (_base_mech_model_basis.inverse() * mech_model.transform.basis).orthonormalized()
	return model_tilt.get_euler(EULER_ORDER_YXZ).z
