class_name MechTargeting
extends Node

const LOCK_TOLERANCE_ANGLE_DEG: float = 4.5

@export var aim_range: float = 100.0
@export var head_height: float = 1.45
@export_range(1.0, 85.0, 1.0) var cone_half_angle_deg: float = 30.0
@export_range(1.0, 80.0, 1.0) var pyramid_half_angle_x_deg: float = 24.0
@export_range(1.0, 80.0, 1.0) var pyramid_half_angle_y_deg: float = 16.0
@export var lock_on_time: float = 0.85
@export var lock_decay_rate: float = 1.5
@export var keep_lock_in_cone: bool = true
@export var show_aim_cone: bool = false

var hovered_drone: Node3D = null
var locked_target: Node3D = null
var locked_targets: Array[Node3D] = []
var lock_progress: float = 0.0
var is_aiming_at_drone: bool = false
var current_target_world_pos: Vector3 = Vector3.ZERO
var aim_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var locked_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var locked_screen_positions: PackedVector2Array = PackedVector2Array()
var aim_dist: float = -1.0

var cone_mesh_instance: MeshInstance3D
var cone_material: StandardMaterial3D

static func get_target_aim_position(target_node: Node3D) -> Vector3:
	if not is_instance_valid(target_node):
		return Vector3.ZERO
	if target_node.has_method("get_target_world_position"):
		return target_node.call("get_target_world_position")
	return target_node.global_position

func setup_cone_visual(parent: Node3D) -> void:
	cone_mesh_instance = MeshInstance3D.new()
	cone_mesh_instance.name = "HeadAimPyramid"
	cone_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	cone_material = StandardMaterial3D.new()
	cone_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_material.no_depth_test = false
	cone_material.albedo_color = Color(0.15, 0.95, 0.55, 0.14)

	cone_mesh_instance.material_override = cone_material
	parent.add_child(cone_mesh_instance)
	_rebuild_cone_mesh()

func _rebuild_cone_mesh() -> void:
	if not cone_mesh_instance:
		return
	var half_w := tan(deg_to_rad(pyramid_half_angle_x_deg)) * aim_range
	var half_h := tan(deg_to_rad(pyramid_half_angle_y_deg)) * aim_range
	var tl := Vector3(-half_w, half_h, -aim_range)
	var tr := Vector3(half_w, half_h, -aim_range)
	var br := Vector3(half_w, -half_h, -aim_range)
	var bl := Vector3(-half_w, -half_h, -aim_range)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in [[tl, tr], [tr, br], [br, bl], [bl, tl]]:
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(tri[0])
		st.add_vertex(tri[1])
	cone_mesh_instance.mesh = st.commit()

func clear_lock() -> void:
	locked_target = null
	locked_targets.clear()
	locked_screen_pos = Vector2(-1.0, -1.0)
	locked_screen_positions = PackedVector2Array()
	lock_progress = 0.0
	is_aiming_at_drone = false

static func get_drone_root(obj: Object) -> Node3D:
	if not obj is Node:
		return null
	var current: Node = obj
	while current:
		if current.is_in_group("target_drones") or current.get_class() == "TargetDrone" or "TargetDrone" in current.name or "Drone" in current.name:
			return current as Node3D
		current = current.get_parent()
	return null

func _is_point_in_pyramid(world_pos: Vector3, aim_origin: Vector3, head_basis: Basis) -> bool:
	return Math3D.is_point_in_pyramid(
		world_pos,
		aim_origin,
		head_basis,
		pyramid_half_angle_x_deg,
		pyramid_half_angle_y_deg,
		aim_range
	)

func _find_drones_in_pyramid(owner_body: CharacterBody3D, aim_origin: Vector3, head_basis: Basis) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var space_state := owner_body.get_world_3d().direct_space_state
	var exclude := [owner_body.get_rid()]

	for node in owner_body.get_tree().get_nodes_in_group("target_drones"):
		var drone := node as Node3D
		if not is_instance_valid(drone) or not drone.is_inside_tree() or not drone.visible:
			continue
		if "is_destroyed" in drone and drone.get("is_destroyed"):
			continue
		var aim_pos := get_target_aim_position(drone)
		if not _is_point_in_pyramid(aim_pos, aim_origin, head_basis):
			continue
		var los_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_pos)
		los_query.exclude = exclude
		var los_hit := space_state.intersect_ray(los_query)
		if not los_hit or get_drone_root(los_hit.get("collider")) == drone:
			result.append(drone)
	return result

func update_targeting(
	delta: float,
	owner_body: CharacterBody3D,
	camera: Camera3D,
	torso_yaw: float,
	aim_disc_pos: Vector2,
	lock_enabled: bool,
	torso_pitch: float = 0.0
) -> void:
	hovered_drone = null
	aim_screen_pos = Vector2(-1.0, -1.0)
	locked_screen_pos = Vector2(-1.0, -1.0)
	locked_screen_positions = PackedVector2Array()
	aim_dist = -1.0

	var head_basis := Math3D.build_torso_basis(owner_body.global_transform.basis, torso_yaw, torso_pitch)
	var forward := -head_basis.z
	var aim_origin := owner_body.global_position + Vector3.UP * head_height + forward * 0.35

	if cone_mesh_instance:
		cone_mesh_instance.visible = show_aim_cone
		cone_mesh_instance.global_position = aim_origin
		cone_mesh_instance.global_transform.basis = head_basis

	if camera:
		var space_state := owner_body.get_world_3d().direct_space_state
		var exclude := [owner_body.get_rid()]
		var center_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_origin + forward * aim_range)
		center_query.exclude = exclude
		var center_hit := space_state.intersect_ray(center_query)
		var plane_dist := aim_origin.distance_to(center_hit["position"]) if center_hit else aim_range
		var disc_radius := plane_dist * tan(deg_to_rad(cone_half_angle_deg))
		var plane_center := aim_origin + forward * plane_dist
		var disc_point := plane_center + (head_basis.x * aim_disc_pos.x + head_basis.y * aim_disc_pos.y) * disc_radius
		var aim_dir := (disc_point - aim_origin).normalized()

		var aim_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_origin + aim_dir * aim_range)
		aim_query.exclude = exclude
		var hit := space_state.intersect_ray(aim_query)
		if hit:
			var candidate := get_drone_root(hit.get("collider"))
			if candidate and not ("is_destroyed" in candidate and candidate.get("is_destroyed")):
				hovered_drone = candidate
		var target_world_pos: Vector3 = hit["position"] if hit else disc_point
		aim_dist = aim_origin.distance_to(target_world_pos)
		current_target_world_pos = target_world_pos
		if not camera.is_position_behind(target_world_pos):
			aim_screen_pos = camera.unproject_position(target_world_pos)

	if not lock_enabled:
		clear_lock()
	else:
		var prev_target := locked_target
		locked_targets = _find_drones_in_pyramid(owner_body, aim_origin, head_basis)
		if locked_targets.is_empty():
			locked_target = null
		elif not is_instance_valid(locked_target) or not locked_targets.has(locked_target):
			locked_target = _pick_closest_to_forward(locked_targets, aim_origin, forward)

		if locked_target != prev_target:
			lock_progress = 0.0

		if is_instance_valid(locked_target):
			lock_progress = minf(lock_progress + delta / maxf(lock_on_time, 0.01), 1.0)
		else:
			lock_progress = maxf(lock_progress - lock_decay_rate * delta, 0.0)

		is_aiming_at_drone = is_instance_valid(locked_target) and lock_progress >= 1.0

		for drone in locked_targets:
			var aim_pos := get_target_aim_position(drone)
			if camera and not camera.is_position_behind(aim_pos):
				var screen_pos := camera.unproject_position(aim_pos)
				if drone == locked_target:
					locked_screen_pos = screen_pos
				else:
					locked_screen_positions.append(screen_pos)

	if cone_material:
		cone_material.albedo_color = Color(1.0, 0.2, 0.2, 0.22) if is_aiming_at_drone else Color(0.15, 0.95, 0.55, 0.14)

func _pick_closest_to_forward(candidates: Array[Node3D], aim_origin: Vector3, forward: Vector3) -> Node3D:
	var best_drone: Node3D = null
	var best_dot := -INF
	for drone in candidates:
		if not is_instance_valid(drone):
			continue
		var to_drone := (get_target_aim_position(drone) - aim_origin).normalized()
		var alignment := forward.dot(to_drone)
		if alignment > best_dot:
			best_dot = alignment
			best_drone = drone
	return best_drone

func cycle_target(direction: int, owner_body: CharacterBody3D, torso_yaw: float, torso_pitch: float = 0.0) -> bool:
	if direction == 0 or locked_targets.size() < 2 or not is_instance_valid(locked_target):
		return false

	var head_basis := Math3D.build_torso_basis(owner_body.global_transform.basis, torso_yaw, torso_pitch)
	var right_vec := head_basis.x
	var current_side := (get_target_aim_position(locked_target) - owner_body.global_position).dot(right_vec)

	var best_drone: Node3D = null
	var best_delta := INF
	for drone in locked_targets:
		if drone == locked_target or not is_instance_valid(drone):
			continue
		var side_val := (get_target_aim_position(drone) - owner_body.global_position).dot(right_vec)
		var diff := side_val - current_side
		if direction > 0 and diff > 0.001 and diff < best_delta:
			best_delta = diff
			best_drone = drone
		elif direction < 0 and diff < -0.001 and absf(diff) < best_delta:
			best_delta = absf(diff)
			best_drone = drone

	if best_drone != null:
		locked_target = best_drone
		lock_progress = 0.0
		is_aiming_at_drone = false
		return true
	return false
