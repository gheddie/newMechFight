class_name MechWeapons
extends Node

enum WeaponMode { MISSILES, AUTOCANNON }

const HomingMissileScript = preload("res://scene/combat_entity/robot/script/homing_missile.gd")

@export_group("Zielsuchende Raketen (LRM)")
@export var missile_salvo_count: int = 4
@export var missile_salvo_interval: float = 0.09
@export var missile_cooldown: float = 2.2
@export var missile_damage: float = 35.0
@export var missile_speed: float = 22.0
@export var missile_turn_rate: float = 6.5
@export var require_lock_to_fire: bool = true

@export_group("Schnellfeuerkanone (Unterarme)")
@export var forearm_aim_blend_speed: float = 12.0
@export_range(0.0, 85.0, 1.0) var forearm_max_up_angle_deg: float = 30.0
@export_range(0.0, 85.0, 1.0) var forearm_max_down_angle_deg: float = 30.0
@export var autocannon_fire_rate: float = 9.0
@export var autocannon_damage: float = 18.0
@export var autocannon_projectile_speed: float = 75.0
@export var autocannon_spread_deg: float = 1.2
@export var forearm_muzzle_offset: float = 0.34

var current_mode: WeaponMode = WeaponMode.MISSILES
var missile_cooldown_timer: float = 0.0
var is_firing_salvo: bool = false
var autocannon_fire_timer: float = 0.0
var autocannon_next_left: bool = true
var forearm_aim_weight: float = 0.0

var weapon_ui_layer: CanvasLayer
var weapon_slot_panels: Array[PanelContainer] = []
var active_shells: Array[Dictionary] = []
var shell_mesh: CylinderMesh
var shell_material: StandardMaterial3D

func setup(owner_node: Node) -> void:
	shell_mesh = CylinderMesh.new()
	shell_mesh.top_radius = 0.025
	shell_mesh.bottom_radius = 0.025
	shell_mesh.height = 0.75
	shell_mesh.radial_segments = 8

	shell_material = StandardMaterial3D.new()
	shell_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shell_material.albedo_color = Color(1.0, 0.85, 0.3, 1.0)
	shell_material.emission_enabled = true
	shell_material.emission = Color(1.0, 0.65, 0.15)
	shell_material.emission_energy_multiplier = 2.5

	_setup_weapon_mode_ui(owner_node)

func tick(delta: float, owner_body: CharacterBody3D, max_range: float) -> void:
	if missile_cooldown_timer > 0.0:
		missile_cooldown_timer = maxf(missile_cooldown_timer - delta, 0.0)
	if autocannon_fire_timer > 0.0:
		autocannon_fire_timer = maxf(autocannon_fire_timer - delta, 0.0)

	var target_weight := 1.0 if current_mode == WeaponMode.AUTOCANNON else 0.0
	forearm_aim_weight = move_toward(forearm_aim_weight, target_weight, forearm_aim_blend_speed * delta)
	_update_shells(delta, owner_body, max_range)

func cycle_mode(step: int) -> WeaponMode:
	current_mode = posmod(int(current_mode) + step, 2) as WeaponMode
	_update_weapon_mode_ui()
	return current_mode

func clamp_autocannon_aim(aim_disc_pos: Vector2, cone_half_angle_deg: float) -> Vector2:
	var tan_cone := tan(deg_to_rad(cone_half_angle_deg))
	if tan_cone <= 0.0001:
		return Vector2.ZERO
	var max_y := clampf(tan(deg_to_rad(forearm_max_up_angle_deg)) / tan_cone, 0.0, 1.0)
	var min_y := -clampf(tan(deg_to_rad(forearm_max_down_angle_deg)) / tan_cone, 0.0, 1.0)
	return Vector2(0.0, clampf(aim_disc_pos.y, min_y, max_y))

func get_missile_cooldown_ratio() -> float:
	return 1.0 - (missile_cooldown_timer / maxf(missile_cooldown, 0.01))

func try_fire_missiles(owner_body: CharacterBody3D, torso_yaw: float, head_height: float, target: Node3D) -> bool:
	if current_mode != WeaponMode.MISSILES or is_firing_salvo or missile_cooldown_timer > 0.0:
		return false
	if require_lock_to_fire and not is_instance_valid(target):
		return false
	_fire_missile_salvo(owner_body, torso_yaw, head_height, target)
	return true

func try_fire_autocannon(
	owner_body: CharacterBody3D,
	skeleton: Skeleton3D,
	forearm_l_idx: int,
	forearm_r_idx: int,
	torso_yaw: float,
	head_height: float
) -> void:
	if current_mode != WeaponMode.AUTOCANNON or autocannon_fire_timer > 0.0 or forearm_aim_weight < 0.75:
		return

	autocannon_fire_timer = 1.0 / maxf(autocannon_fire_rate, 0.1)
	var bone_idx := forearm_l_idx if autocannon_next_left else forearm_r_idx
	autocannon_next_left = not autocannon_next_left

	var head_basis := owner_body.global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var torso_forward := -head_basis.z
	var torso_right := head_basis.x

	var side_offset := -0.38 if not autocannon_next_left else 0.38
	var spawn_pos := owner_body.global_position + Vector3.UP * (head_height - 0.35) + torso_right * side_offset + torso_forward * 0.45
	var shoot_dir := torso_forward

	if skeleton and bone_idx != -1:
		var bone_global := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
		var arm_dir := (-bone_global.basis.y).normalized()
		spawn_pos = bone_global.origin + arm_dir * forearm_muzzle_offset
		shoot_dir = arm_dir

	if autocannon_spread_deg > 0.0:
		var spread_rad := deg_to_rad(autocannon_spread_deg)
		shoot_dir = (shoot_dir + torso_right * randf_range(-spread_rad, spread_rad) + Vector3.UP * randf_range(-spread_rad, spread_rad)).normalized()

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = shell_mesh
	mesh_inst.material_override = shell_material
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	owner_body.get_parent().add_child(mesh_inst)
	mesh_inst.global_position = spawn_pos

	var up_ref := Vector3.UP if absf(shoot_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	mesh_inst.look_at(spawn_pos + shoot_dir, up_ref)
	mesh_inst.rotate_object_local(Vector3.RIGHT, PI * 0.5)

	active_shells.append({
		"node": mesh_inst,
		"pos": spawn_pos,
		"dir": shoot_dir,
		"traveled": 0.0
	})

func _fire_missile_salvo(owner_body: CharacterBody3D, torso_yaw: float, head_height: float, target_node) -> void:
	is_firing_salvo = true
	missile_cooldown_timer = missile_cooldown

	for i in range(missile_salvo_count):
		if not is_instance_valid(owner_body) or not owner_body.is_inside_tree():
			break

		var head_basis := owner_body.global_transform.basis.rotated(Vector3.UP, torso_yaw)
		var forward := -head_basis.z
		var right := head_basis.x
		var side := -1.0 if (i % 2 == 0) else 1.0
		var spawn_pos := owner_body.global_position + Vector3.UP * (head_height + 0.12) + right * (side * 0.42) + forward * 0.25
		var launch_dir := (forward + right * (side * randf_range(0.08, 0.22)) + Vector3.UP * randf_range(0.12, 0.26)).normalized()

		var safe_target: Node3D = target_node as Node3D if (is_instance_valid(target_node) and target_node is Node3D) else null

		var missile := HomingMissileScript.new()
		owner_body.get_parent().add_child(missile)
		missile.global_position = spawn_pos
		missile.look_at(spawn_pos + launch_dir, Vector3.UP)
		missile.setup(safe_target, owner_body.get_rid(), missile_damage, missile_speed, missile_turn_rate, launch_dir)

		if i < missile_salvo_count - 1:
			await owner_body.get_tree().create_timer(missile_salvo_interval).timeout

	is_firing_salvo = false

func _update_shells(delta: float, owner_body: CharacterBody3D, max_range: float) -> void:
	if active_shells.is_empty():
		return

	var space_state := owner_body.get_world_3d().direct_space_state
	var max_dist := max_range * 1.25
	var exclude := [owner_body.get_rid()]

	for i in range(active_shells.size() - 1, -1, -1):
		var shell := active_shells[i]
		var mesh_inst: MeshInstance3D = shell["node"]
		if not is_instance_valid(mesh_inst):
			active_shells.remove_at(i)
			continue

		var pos: Vector3 = shell["pos"]
		var dir: Vector3 = shell["dir"]
		var step_dist := autocannon_projectile_speed * delta
		var next_pos := pos + dir * step_dist

		var query := PhysicsRayQueryParameters3D.create(pos, next_pos)
		query.exclude = exclude
		query.hit_back_faces = true
		var hit := space_state.intersect_ray(query)

		if hit:
			var collider: Object = hit.get("collider")
			var drone := MechTargeting.get_drone_root(collider)
			if drone != null:
				_apply_damage(drone, hit.get("position", next_pos))
			elif collider and collider.has_method("take_damage"):
				collider.call("take_damage", autocannon_damage)
			mesh_inst.queue_free()
			active_shells.remove_at(i)
			continue

		shell["pos"] = next_pos
		shell["traveled"] += step_dist
		if shell["traveled"] >= max_dist:
			mesh_inst.queue_free()
			active_shells.remove_at(i)
		else:
			mesh_inst.global_position = next_pos

func _apply_damage(drone: Node3D, hit_pos: Vector3) -> void:
	if not is_instance_valid(drone):
		return
	if drone.has_method("take_damage"):
		drone.call("take_damage", autocannon_damage)
	elif drone.has_method("apply_damage"):
		drone.call("apply_damage", autocannon_damage)
	elif drone.has_method("hit"):
		drone.call("hit", autocannon_damage, hit_pos)
	elif "health" in drone:
		drone.set("health", float(drone.get("health")) - autocannon_damage)
	elif "hp" in drone:
		drone.set("hp", float(drone.get("hp")) - autocannon_damage)

func _setup_weapon_mode_ui(owner_node: Node) -> void:
	weapon_ui_layer = CanvasLayer.new()
	weapon_ui_layer.name = "WeaponModeUI"
	weapon_ui_layer.layer = 5
	owner_node.add_child(weapon_ui_layer)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_END
	hbox.add_theme_constant_override("separation", 10)
	hbox.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hbox.offset_top = 18.0
	hbox.offset_right = -18.0
	hbox.offset_left = -140.0
	hbox.offset_bottom = 70.0
	hbox.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_ui_layer.add_child(hbox)

	weapon_slot_panels.clear()
	for i in range(2):
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(52, 52)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var icon := Control.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.draw.connect(_draw_weapon_icon.bind(icon, i))
		panel.add_child(icon)

		hbox.add_child(panel)
		weapon_slot_panels.append(panel)

	_update_weapon_mode_ui()

func _draw_weapon_icon(ctrl: Control, mode_idx: int) -> void:
	var c := ctrl.size * 0.5
	var col := Color(0.95, 0.98, 1.0) if int(current_mode) == mode_idx else Color(0.65, 0.72, 0.78)
	if mode_idx == 0:
		ctrl.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -14), c + Vector2(6, -5), c + Vector2(-6, -5)]), col)
		ctrl.draw_rect(Rect2(c.x - 4, c.y - 5, 8, 15), col)
		ctrl.draw_line(c + Vector2(-4, 6), c + Vector2(-9, 12), col, 2.5)
		ctrl.draw_line(c + Vector2(4, 6), c + Vector2(9, 12), col, 2.5)
	else:
		for offset_x in [-9.0, 0.0, 9.0]:
			ctrl.draw_rect(Rect2(c.x + offset_x - 2.5, c.y - 10, 5, 20), col)

func _update_weapon_mode_ui() -> void:
	for i in range(weapon_slot_panels.size()):
		var panel := weapon_slot_panels[i]
		var is_selected := (i == int(current_mode))
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(6)
		style.set_border_width_all(2)
		style.bg_color = Color(0.12, 0.48, 0.65, 0.85) if is_selected else Color(0.08, 0.1, 0.14, 0.55)
		style.border_color = Color(0.35, 0.9, 1.0, 1.0) if is_selected else Color(0.3, 0.35, 0.42, 0.7)
		panel.add_theme_stylebox_override("panel", style)
		if panel.get_child_count() > 0:
			(panel.get_child(0) as Control).queue_redraw()
