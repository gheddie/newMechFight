class_name ShotgunWeapon
extends MechWeapon

@export var pellet_count: int = 8
@export var damage_per_pellet: float = 12.0 ## 8 x 12 = 96 Gesamtschaden auf kurze Distanz
@export var spread_deg: float = 6.5
@export var projectile_speed: float = 68.0
@export var max_pellet_distance: float = 24.0
@export var forearm_muzzle_offset: float = 0.34
@export var min_aim_weight_to_fire: float = 0.75
@export var muzzle_flash_energy: float = 12.0
@export var muzzle_flash_range: float = 7.5
@export var muzzle_flash_duration: float = 0.09

var _next_left: bool = true
var _active_pellets: Array[Dictionary] = []
var _pellet_mesh: SphereMesh
var _pellet_material: StandardMaterial3D

func _init() -> void:
	weapon_name = "SG"
	cooldown = 2.8
	requires_lock = false
	uses_target_lock = false
	fire_on_hold = false
	shows_hit_diamond = true
	heat_per_shot = 16.0
	aim_blend_target = 1.0

func setup(_owner_body: CharacterBody3D) -> void:
	_pellet_mesh = SphereMesh.new()
	_pellet_mesh.radius = 0.028
	_pellet_mesh.height = 0.056
	_pellet_mesh.radial_segments = 6
	_pellet_mesh.rings = 3

	_pellet_material = StandardMaterial3D.new()
	_pellet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pellet_material.albedo_color = Color(1.0, 0.72, 0.25, 1.0)
	_pellet_material.emission_enabled = true
	_pellet_material.emission = Color(1.0, 0.52, 0.12)
	_pellet_material.emission_energy_multiplier = 3.0

func can_fire(context: Dictionary) -> bool:
	if float(context.get("forearm_aim_weight", 1.0)) < min_aim_weight_to_fire:
		return false
	return super.can_fire(context)

func _execute_fire(context: Dictionary) -> bool:
	var owner_body := context.get("owner_body") as CharacterBody3D
	if not is_instance_valid(owner_body):
		return false

	cooldown_timer = cooldown

	var skeleton := context.get("skeleton") as Skeleton3D
	var forearm_l_idx: int = context.get("forearm_l_idx", -1)
	var forearm_r_idx: int = context.get("forearm_r_idx", -1)
	var torso_yaw: float = context.get("torso_yaw", 0.0)
	var head_height: float = context.get("head_height", 1.45)

	var bone_idx := forearm_l_idx if _next_left else forearm_r_idx
	_next_left = not _next_left

	var head_basis := Math3D.build_torso_basis(owner_body.global_transform.basis, torso_yaw)
	var torso_forward := -head_basis.z
	var torso_right := head_basis.x
	var torso_up := head_basis.y

	var side_offset := -0.38 if not _next_left else 0.38
	var spawn_pos := owner_body.global_position + Vector3.UP * (head_height - 0.35) + torso_right * side_offset + torso_forward * 0.45
	var base_dir := torso_forward

	if skeleton and bone_idx != -1:
		var bone_global := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
		var arm_dir := (-bone_global.basis.y).normalized()
		spawn_pos = bone_global.origin + arm_dir * forearm_muzzle_offset
		base_dir = arm_dir

	var target_world_pos: Variant = context.get("target_world_pos")
	if target_world_pos is Vector3:
		var to_aim: Vector3 = target_world_pos - spawn_pos
		if to_aim.length_squared() > 0.01 and to_aim.dot(torso_forward) > 0.0:
			base_dir = to_aim.normalized()

	var parent_node := owner_body.get_parent()
	var spread_rad := deg_to_rad(spread_deg)

	for _i in range(maxi(pellet_count, 1)):
		var angle := randf_range(0.0, TAU)
		var radius := tan(spread_rad) * sqrt(randf())
		var dir := (base_dir + torso_right * (cos(angle) * radius) + torso_up * (sin(angle) * radius)).normalized()

		var mesh_inst := MeshInstance3D.new()
		mesh_inst.mesh = _pellet_mesh
		mesh_inst.material_override = _pellet_material
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent_node.add_child(mesh_inst)
		mesh_inst.global_position = spawn_pos

		_active_pellets.append({
			"node": mesh_inst,
			"pos": spawn_pos,
			"dir": dir,
			"traveled": 0.0
		})

	_spawn_muzzle_flash(parent_node, spawn_pos)
	fired.emit(null)
	return true

func _spawn_muzzle_flash(parent_node: Node, pos: Vector3) -> void:
	if not is_instance_valid(parent_node) or muzzle_flash_duration <= 0.0:
		return

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.72, 0.28)
	flash.light_energy = muzzle_flash_energy
	flash.omni_range = muzzle_flash_range
	flash.shadow_enabled = false
	parent_node.add_child(flash)
	flash.global_position = pos

	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.17
	sphere.height = 0.34
	core.mesh = sphere
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.4)
	core.material_override = mat
	parent_node.add_child(core)
	core.global_position = pos

	flash.get_tree().create_timer(muzzle_flash_duration).timeout.connect(func():
		if is_instance_valid(flash):
			flash.queue_free()
		if is_instance_valid(core):
			core.queue_free()
	)

func tick(delta: float, owner_body: CharacterBody3D, _max_range: float) -> void:
	super.tick(delta, owner_body, max_pellet_distance)
	if _active_pellets.is_empty():
		return

	var space_state := owner_body.get_world_3d().direct_space_state
	var exclude := [owner_body.get_rid()]

	for i in range(_active_pellets.size() - 1, -1, -1):
		var pellet := _active_pellets[i]
		var mesh_inst: MeshInstance3D = pellet["node"]
		if not is_instance_valid(mesh_inst):
			_active_pellets.remove_at(i)
			continue

		var pos: Vector3 = pellet["pos"]
		var dir: Vector3 = pellet["dir"]
		var step_dist := projectile_speed * delta
		var next_pos := pos + dir * step_dist

		var query := PhysicsRayQueryParameters3D.create(pos, next_pos)
		query.exclude = exclude
		query.hit_back_faces = true
		var hit := space_state.intersect_ray(query)

		if hit:
			var collider: Object = hit.get("collider")
			var target := MechTargeting.get_drone_root(collider)
			if target != null:
				_apply_damage(target, hit.get("position", next_pos))
			elif collider and collider.has_method("take_damage"):
				collider.call("take_damage", damage_per_pellet)
			mesh_inst.queue_free()
			_active_pellets.remove_at(i)
			continue

		pellet["pos"] = next_pos
		pellet["traveled"] += step_dist
		if pellet["traveled"] >= max_pellet_distance:
			mesh_inst.queue_free()
			_active_pellets.remove_at(i)
		else:
			mesh_inst.global_position = next_pos

func _apply_damage(target: Node3D, hit_pos: Vector3) -> void:
	if not is_instance_valid(target):
		return
	if target.has_method("take_damage"):
		target.call("take_damage", damage_per_pellet)
	elif target.has_method("apply_damage"):
		target.call("apply_damage", damage_per_pellet)
	elif target.has_method("hit"):
		target.call("hit", damage_per_pellet, hit_pos)
	elif "health" in target:
		target.set("health", float(target.get("health")) - damage_per_pellet)
	elif "hp" in target:
		target.set("hp", float(target.get("hp")) - damage_per_pellet)

func draw_icon(ctrl: Control, col: Color) -> void:
	var c := ctrl.size * 0.5
	for p in [Vector2(-7, -9), Vector2(0, -11), Vector2(7, -9), Vector2(-4, -2), Vector2(4, -2)]:
		ctrl.draw_circle(c + p, 2.3, col)
	ctrl.draw_rect(Rect2(c.x - 4, c.y + 4, 8, 8), col)
