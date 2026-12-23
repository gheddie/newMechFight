class_name AutocannonWeapon
extends MechWeapon

@export var fire_rate: float = 9.0
@export var damage: float = 18.0
@export var projectile_speed: float = 75.0
@export var spread_deg: float = 1.2
@export var forearm_muzzle_offset: float = 0.34
@export var min_aim_weight_to_fire: float = 0.75
@export var muzzle_flash_energy: float = 8.0
@export var muzzle_flash_range: float = 6.0
@export var muzzle_flash_duration: float = 0.07

var _next_left: bool = true
var _active_shells: Array[Dictionary] = []
var _shell_mesh: CylinderMesh
var _shell_material: StandardMaterial3D

func _init() -> void:
	weapon_name = "AC"
	cooldown = 1.0 / 9.0
	requires_lock = false
	uses_target_lock = false
	fire_on_hold = true
	shows_hit_diamond = true
	heat_per_shot = 1.4
	aim_blend_target = 1.0

func setup(_owner_body: CharacterBody3D) -> void:
	cooldown = 1.0 / maxf(fire_rate, 0.1)
	_shell_mesh = CylinderMesh.new()
	_shell_mesh.top_radius = 0.025
	_shell_mesh.bottom_radius = 0.025
	_shell_mesh.height = 0.75
	_shell_mesh.radial_segments = 8

	_shell_material = StandardMaterial3D.new()
	_shell_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shell_material.albedo_color = Color(1.0, 0.85, 0.3, 1.0)
	_shell_material.emission_enabled = true
	_shell_material.emission = Color(1.0, 0.65, 0.15)
	_shell_material.emission_energy_multiplier = 2.5

func can_fire(context: Dictionary) -> bool:
	if float(context.get("forearm_aim_weight", 1.0)) < min_aim_weight_to_fire:
		return false
	return super.can_fire(context)

func _execute_fire(context: Dictionary) -> bool:
	var owner_body := context.get("owner_body") as CharacterBody3D
	if not is_instance_valid(owner_body):
		return false

	cooldown = 1.0 / maxf(fire_rate, 0.1)
	cooldown_timer = cooldown

	var skeleton := context.get("skeleton") as Skeleton3D
	var forearm_l_idx: int = context.get("forearm_l_idx", -1)
	var forearm_r_idx: int = context.get("forearm_r_idx", -1)
	var torso_yaw: float = context.get("torso_yaw", 0.0)
	var head_height: float = context.get("head_height", 1.45)

	var bone_idx: int = forearm_l_idx if _next_left else forearm_r_idx
	_next_left = not _next_left

	var head_basis: Basis = owner_body.global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var torso_forward: Vector3 = -head_basis.z
	var torso_right: Vector3 = head_basis.x

	var side_offset: float = -0.38 if not _next_left else 0.38
	var spawn_pos: Vector3 = owner_body.global_position + Vector3.UP * (head_height - 0.35) + torso_right * side_offset + torso_forward * 0.45
	var shoot_dir: Vector3 = torso_forward

	if skeleton and bone_idx != -1:
		var bone_global: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
		var arm_dir: Vector3 = (-bone_global.basis.y).normalized()
		spawn_pos = bone_global.origin + arm_dir * forearm_muzzle_offset
		shoot_dir = arm_dir

	var target_world_pos: Variant = context.get("target_world_pos")
	if target_world_pos is Vector3:
		var aim_point: Vector3 = target_world_pos
		var to_aim: Vector3 = aim_point - spawn_pos
		if to_aim.length_squared() > 0.25 and to_aim.normalized().dot(torso_forward) > 0.2:
			shoot_dir = to_aim.normalized()

	if spread_deg > 0.0:
		var spread_rad: float = deg_to_rad(spread_deg)
		shoot_dir = (shoot_dir + torso_right * randf_range(-spread_rad, spread_rad) + Vector3.UP * randf_range(-spread_rad, spread_rad)).normalized()

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = _shell_mesh
	mesh_inst.material_override = _shell_material
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	owner_body.get_parent().add_child(mesh_inst)
	mesh_inst.global_position = spawn_pos

	var up_ref: Vector3 = Vector3.UP if absf(shoot_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	mesh_inst.look_at(spawn_pos + shoot_dir, up_ref)
	mesh_inst.rotate_object_local(Vector3.RIGHT, PI * 0.5)

	_spawn_muzzle_flash(owner_body.get_parent(), spawn_pos)

	_active_shells.append({
		"node": mesh_inst,
		"pos": spawn_pos,
		"dir": shoot_dir,
		"traveled": 0.0
	})
	fired.emit(mesh_inst)
	return true

func _spawn_muzzle_flash(parent_node: Node, pos: Vector3) -> void:
	if not is_instance_valid(parent_node) or muzzle_flash_duration <= 0.0:
		return

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.78, 0.35)
	flash.light_energy = muzzle_flash_energy
	flash.omni_range = muzzle_flash_range
	flash.shadow_enabled = false
	parent_node.add_child(flash)
	flash.global_position = pos

	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.11
	sphere.height = 0.22
	core.mesh = sphere
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.88, 0.45)
	core.material_override = mat
	parent_node.add_child(core)
	core.global_position = pos

	flash.get_tree().create_timer(muzzle_flash_duration).timeout.connect(func():
		if is_instance_valid(flash):
			flash.queue_free()
		if is_instance_valid(core):
			core.queue_free()
	)

func tick(delta: float, owner_body: CharacterBody3D, max_range: float) -> void:
	super.tick(delta, owner_body, max_range)
	if _active_shells.is_empty():
		return

	var space_state := owner_body.get_world_3d().direct_space_state
	var max_dist: float = max_range * 1.25
	var exclude: Array[RID] = [owner_body.get_rid()]

	for i in range(_active_shells.size() - 1, -1, -1):
		var shell: Dictionary = _active_shells[i]
		var mesh_inst: MeshInstance3D = shell["node"]
		if not is_instance_valid(mesh_inst):
			_active_shells.remove_at(i)
			continue

		var pos: Vector3 = shell["pos"]
		var dir: Vector3 = shell["dir"]
		var step_dist: float = projectile_speed * delta
		var next_pos: Vector3 = pos + dir * step_dist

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
				collider.call("take_damage", damage)
			mesh_inst.queue_free()
			_active_shells.remove_at(i)
			continue

		shell["pos"] = next_pos
		shell["traveled"] += step_dist
		if shell["traveled"] >= max_dist:
			mesh_inst.queue_free()
			_active_shells.remove_at(i)
		else:
			mesh_inst.global_position = next_pos

func _apply_damage(target: Node3D, hit_pos: Vector3) -> void:
	if not is_instance_valid(target):
		return
	if target.has_method("take_damage"):
		target.call("take_damage", damage)
	elif target.has_method("apply_damage"):
		target.call("apply_damage", damage)
	elif target.has_method("hit"):
		target.call("hit", damage, hit_pos)
	elif "health" in target:
		target.set("health", float(target.get("health")) - damage)
	elif "hp" in target:
		target.set("hp", float(target.get("hp")) - damage)

func draw_icon(ctrl: Control, col: Color) -> void:
	var c := ctrl.size * 0.5
	for offset_x in [-9.0, 0.0, 9.0]:
		ctrl.draw_rect(Rect2(c.x + offset_x - 2.5, c.y - 10, 5, 20), col)
