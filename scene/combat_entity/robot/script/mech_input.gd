class_name MechInput
extends Node

@export_group("Bewegung")
@export var throttle_rate: float = 0.85
@export var throttle_zero_snap: float = 0.04
@export var max_reverse_ratio: float = 0.6
@export var invert_turn_in_reverse: bool = true

@export_group("HOTAS Steuerung")
@export var use_hotas_absolute_throttle: bool = true
@export var hotas_throttle_center_deadzone: float = 0.08
@export var hotas_deadzone: float = 0.14
@export var hotas_aim_speed: float = 0.65
@export var hotas_aim_smoothing: float = 8.0
@export var hotas_aim_auto_center: bool = false

@export_group("Ziel-Kreisscheibe")
@export var mouse_aim_sensitivity: float = 0.0025
@export var aim_return_delay: float = 0.35
@export var aim_return_speed: float = 4.0

signal fire_pressed
signal cycle_weapon_requested(step: int)
signal center_torso_requested
signal stop_requested

var throttle: float = 0.0
var turn_input: float = 0.0
var torso_input: float = 0.0
var torso_pitch_input: float = 0.0
var mouse_torso_pitch_delta: float = 0.0
var aim_disc_pos: Vector2 = Vector2.ZERO
var is_using_hotas_aim: bool = false
var is_using_hotas_throttle: bool = false
var hotas_aim_velocity: Vector2 = Vector2.ZERO
var time_since_mouse_move: float = 0.0

func handle_unhandled_input(event: InputEvent, _autocannon_mode: bool, _clamp_autocannon_cb: Callable) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		is_using_hotas_aim = false
		hotas_aim_velocity = Vector2.ZERO
		aim_disc_pos = Vector2.ZERO
		time_since_mouse_move = 0.0
		mouse_torso_pitch_delta += -event.relative.y * mouse_aim_sensitivity

	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if event.button_index == MOUSE_BUTTON_LEFT:
				fire_pressed.emit()
			elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				cycle_weapon_requested.emit(1)
			elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
				cycle_weapon_requested.emit(-1)
		elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			center_torso_requested.emit()
		elif event.keycode == KEY_X:
			reset_throttle()
			stop_requested.emit()

	if event.is_action_pressed("fire_weapon"):
		fire_pressed.emit()
	elif event.is_action_pressed("cycle_weapon"):
		cycle_weapon_requested.emit(1)
	elif event.is_action_pressed("center_torso"):
		center_torso_requested.emit()
	elif event.is_action_pressed("stop_mech"):
		reset_throttle()
		stop_requested.emit()

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func consume_mouse_torso_pitch() -> float:
	var value := mouse_torso_pitch_delta
	mouse_torso_pitch_delta = 0.0
	return value

func reset_throttle() -> void:
	is_using_hotas_throttle = false
	throttle = 0.0

func is_fire_held() -> bool:
	return (
		(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		or Input.is_action_pressed("fire_weapon")
	)

func poll_axes(delta: float, _autocannon_mode: bool, _clamp_autocannon_cb: Callable, _on_aim_activity: Callable) -> void:
	_update_throttle(delta)
	_update_turn()
	_update_torso()
	_update_torso_pitch()
	aim_disc_pos = Vector2.ZERO
	hotas_aim_velocity = Vector2.ZERO

func _update_throttle(delta: float) -> void:
	var key_throttle := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		key_throttle += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		key_throttle -= 1.0

	var has_hotas := InputMap.has_action("throttle_forward") and InputMap.has_action("throttle_backward")
	var hotas_axis := Input.get_axis("throttle_backward", "throttle_forward") if has_hotas else 0.0

	if absf(key_throttle) > 0.01:
		is_using_hotas_throttle = false
		_step_incremental_throttle(key_throttle, delta)
	elif use_hotas_absolute_throttle and has_hotas:
		var target := 0.0
		if absf(hotas_axis) > hotas_throttle_center_deadzone:
			var active_range := maxf(1.0 - hotas_throttle_center_deadzone, 0.001)
			var norm_val := (absf(hotas_axis) - hotas_throttle_center_deadzone) / active_range
			target = norm_val if hotas_axis > 0.0 else -norm_val * max_reverse_ratio
		if absf(target - throttle) > 0.02 or is_using_hotas_throttle:
			is_using_hotas_throttle = true
			throttle = target
	elif has_hotas and absf(hotas_axis) > hotas_deadzone:
		is_using_hotas_throttle = true
		_step_incremental_throttle(hotas_axis, delta)

func _step_incremental_throttle(amount: float, delta: float) -> void:
	var prev := throttle
	throttle = clampf(throttle + amount * throttle_rate * delta, -max_reverse_ratio, 1.0)
	if ((prev > 0.0 and throttle < 0.0) or (prev < 0.0 and throttle > 0.0)) and absf(throttle) < throttle_zero_snap:
		throttle = 0.0

func _update_turn() -> void:
	turn_input = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		turn_input += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		turn_input -= 1.0

	if InputMap.has_action("aim_left") and InputMap.has_action("aim_right"):
		var hotas_stick_x := Input.get_axis("aim_right", "aim_left")
		if absf(hotas_stick_x) > hotas_deadzone:
			turn_input = hotas_stick_x

	if invert_turn_in_reverse and throttle < -0.01:
		turn_input = -turn_input

func _update_torso() -> void:
	torso_input = 0.0
	if Input.is_key_pressed(KEY_Q):
		torso_input += 1.0
	if Input.is_key_pressed(KEY_E):
		torso_input -= 1.0

	if InputMap.has_action("torso_left") and InputMap.has_action("torso_right"):
		var hotas_torso := Input.get_axis("torso_right", "torso_left")
		if absf(hotas_torso) > hotas_deadzone:
			torso_input = hotas_torso

func _update_torso_pitch() -> void:
	torso_pitch_input = 0.0
	if InputMap.has_action("aim_up") and InputMap.has_action("aim_down"):
		var hotas_stick_y := Input.get_axis("aim_down", "aim_up")
		if absf(hotas_stick_y) > hotas_deadzone:
			torso_pitch_input = hotas_stick_y
