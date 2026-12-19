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
var aim_disc_pos: Vector2 = Vector2.ZERO
var is_using_hotas_aim: bool = false
var is_using_hotas_throttle: bool = false
var hotas_aim_velocity: Vector2 = Vector2.ZERO
var time_since_mouse_move: float = 0.0

func handle_unhandled_input(event: InputEvent, autocannon_mode: bool, clamp_autocannon_cb: Callable) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		is_using_hotas_aim = false
		hotas_aim_velocity = Vector2.ZERO
		if autocannon_mode:
			aim_disc_pos.y -= event.relative.y * mouse_aim_sensitivity
			clamp_autocannon_cb.call()
		else:
			aim_disc_pos.x += event.relative.x * mouse_aim_sensitivity
			aim_disc_pos.y -= event.relative.y * mouse_aim_sensitivity
			if aim_disc_pos.length() > 1.0:
				aim_disc_pos = aim_disc_pos.normalized()
		time_since_mouse_move = 0.0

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

func reset_throttle() -> void:
	is_using_hotas_throttle = false
	throttle = 0.0

func is_fire_held() -> bool:
	return (
		(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		or Input.is_action_pressed("fire_weapon")
	)

func poll_axes(delta: float, autocannon_mode: bool, clamp_autocannon_cb: Callable, on_aim_activity: Callable) -> void:
	_update_throttle(delta)
	_update_turn()
	_update_torso()
	_update_aim_disc(delta, autocannon_mode, clamp_autocannon_cb, on_aim_activity)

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

	if InputMap.has_action("turn_left") and InputMap.has_action("turn_right"):
		var hotas_turn := Input.get_axis("turn_right", "turn_left")
		if absf(hotas_turn) > hotas_deadzone:
			turn_input = hotas_turn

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

func _update_aim_disc(delta: float, autocannon_mode: bool, clamp_autocannon_cb: Callable, on_aim_activity: Callable) -> void:
	if InputMap.has_action("aim_up") and InputMap.has_action("aim_down"):
		var raw_y := Input.get_axis("aim_down", "aim_up")
		var raw_x := Input.get_axis("aim_left", "aim_right") if (InputMap.has_action("aim_left") and InputMap.has_action("aim_right")) else 0.0
		var dir := Vector2(
			signf(raw_x) if absf(raw_x) > hotas_deadzone else 0.0,
			signf(raw_y) if absf(raw_y) > hotas_deadzone else 0.0
		)
		if dir.length_squared() > 1.0:
			dir = dir.normalized()

		if dir != Vector2.ZERO:
			is_using_hotas_aim = true
			time_since_mouse_move = 0.0
			on_aim_activity.call()

		hotas_aim_velocity = hotas_aim_velocity.lerp(dir * hotas_aim_speed, clampf(hotas_aim_smoothing * delta, 0.0, 1.0))
		if hotas_aim_velocity.length_squared() > 0.00001:
			if autocannon_mode:
				aim_disc_pos.y += hotas_aim_velocity.y * delta
				clamp_autocannon_cb.call()
			else:
				aim_disc_pos = (aim_disc_pos + hotas_aim_velocity * delta).limit_length(1.0)
		elif dir == Vector2.ZERO:
			hotas_aim_velocity = Vector2.ZERO

	time_since_mouse_move += delta
	var allow_auto_return := (not is_using_hotas_aim) or hotas_aim_auto_center
	if allow_auto_return and not autocannon_mode and aim_return_speed > 0.0 and time_since_mouse_move >= aim_return_delay and aim_disc_pos.length_squared() > 0.0:
		aim_disc_pos = aim_disc_pos.lerp(Vector2.ZERO, aim_return_speed * delta)
		if aim_disc_pos.length() < 0.002:
			aim_disc_pos = Vector2.ZERO
