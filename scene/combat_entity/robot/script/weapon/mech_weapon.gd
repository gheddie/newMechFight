class_name MechWeapon
extends Node

signal fired(projectile: Node3D)

@export var weapon_name: String = "Weapon"
@export var cooldown: float = 0.2
@export var requires_lock: bool = false
@export var uses_target_lock: bool = false
@export var fire_on_hold: bool = false
@export var shows_hit_diamond: bool = false
@export var heat_per_shot: float = 0.0
@export var aim_blend_target: float = 0.0

var cooldown_timer: float = 0.0
var is_firing_sequence: bool = false

func setup(_owner_body: CharacterBody3D) -> void:
	pass

func tick(delta: float, _owner_body: CharacterBody3D, _max_range: float) -> void:
	if cooldown_timer > 0.0:
		cooldown_timer = maxf(cooldown_timer - delta, 0.0)

func can_fire(context: Dictionary) -> bool:
	if is_firing_sequence or cooldown_timer > 0.0:
		return false
	if requires_lock:
		var target: Variant = context.get("target")
		return is_instance_valid(target) and target is Node3D
	return true

func try_fire(context: Dictionary) -> bool:
	if not can_fire(context):
		return false
	return _execute_fire(context)

func _execute_fire(_context: Dictionary) -> bool:
	return false

func get_cooldown_ratio() -> float:
	return 1.0 - (cooldown_timer / maxf(cooldown, 0.01))

func draw_icon(_ctrl: Control, _col: Color) -> void:
	pass

func is_rocket_propelled() -> bool:
	return false
