class_name MissileLauncherWeapon
extends MechWeapon

const HomingMissileScript = preload("res://scene/combat_entity/robot/script/homing_missile.gd")
const VfxBoostScene: PackedScene = preload("res://scene/asset/booster/vfx_boost.tscn")

@export var salvo_count: int = 4
@export var salvo_interval: float = 0.09
@export var damage: float = 35.0
@export var projectile_speed: float = 22.0
@export var turn_rate: float = 6.5

var _cockpit_pod_side: float = 1.0

func _init() -> void:
	weapon_name = "LRM"
	cooldown = 2.2
	requires_lock = true
	uses_target_lock = true
	fire_on_hold = false
	shows_hit_diamond = false
	heat_per_shot = 18.0
	aim_blend_target = 0.0

func _execute_fire(context: Dictionary) -> bool:
	var owner_body := context.get("owner_body") as CharacterBody3D
	if not is_instance_valid(owner_body):
		return false
	var torso_yaw: float = context.get("torso_yaw", 0.0)
	var head_height: float = context.get("head_height", 1.45)
	var target: Node3D = context.get("target") as Node3D
	_fire_salvo(owner_body, torso_yaw, head_height, target, context)
	return true

func _fire_salvo(
	owner_body: CharacterBody3D,
	torso_yaw: float,
	head_height: float,
	target_node: Node3D,
	context: Dictionary
) -> void:
	is_firing_sequence = true
	cooldown_timer = cooldown

	var is_cockpit: bool = context.get("is_cockpit_view", false)
	var cockpit_pivot := context.get("cockpit_pivot") as Node3D
	var side_offset: float = context.get("cockpit_side_offset", 0.72)
	var up_offset: float = context.get("cockpit_up_offset", 0.36)
	var fwd_offset: float = context.get("cockpit_forward_offset", 0.65)

	for i in range(salvo_count):
		if not is_instance_valid(owner_body) or not owner_body.is_inside_tree():
			break

		var head_basis := Math3D.build_torso_basis(owner_body.global_transform.basis, torso_yaw)
		var forward := -head_basis.z
		var right := head_basis.x
		var side := -1.0 if (i % 2 == 0) else 1.0
		var spawn_pos := owner_body.global_position + Vector3.UP * (head_height + 0.12) + right * (side * 0.42) + forward * 0.25

		if is_cockpit and is_instance_valid(cockpit_pivot):
			var local_offset := Vector3(_cockpit_pod_side * side_offset, up_offset, -fwd_offset)
			_cockpit_pod_side *= -1.0
			var torso_basis := Basis(Vector3.UP, owner_body.rotation.y + torso_yaw)
			spawn_pos = cockpit_pivot.global_position + torso_basis * local_offset

		var launch_dir := (forward + right * (side * randf_range(0.08, 0.22)) + Vector3.UP * randf_range(0.12, 0.26)).normalized()
		var safe_target: Node3D = target_node if is_instance_valid(target_node) else null

		var missile := HomingMissileScript.new()
		owner_body.get_parent().add_child(missile)
		missile.global_position = spawn_pos
		missile.look_at(spawn_pos + launch_dir, Vector3.UP)
		missile.setup(safe_target, owner_body.get_rid(), damage, projectile_speed, turn_rate, launch_dir)
		fired.emit(missile)

		if i < salvo_count - 1:
			await owner_body.get_tree().create_timer(salvo_interval).timeout

	is_firing_sequence = false

func draw_icon(ctrl: Control, col: Color) -> void:
	var c := ctrl.size * 0.5
	ctrl.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(6, -5), c + Vector2(-6, -5)]), col)
	ctrl.draw_rect(Rect2(c.x - 4, c.y - 5, 8, 15), col)
	ctrl.draw_line(c + Vector2(-4, 6), c + Vector2(-9, 12), col, 2.5)
	ctrl.draw_line(c + Vector2(4, 6), c + Vector2(9, 12), col, 2.5)

func is_rocket_propelled() -> bool:
	return true
