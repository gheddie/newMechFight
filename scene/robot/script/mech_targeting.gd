class_name MechTargeting
extends Node

const LOCK_TOLERANCE_ANGLE_DEG: float = 4.5

@export var aim_range: float = 60.0
@export var head_height: float = 1.45
@export_range(1.0, 85.0, 1.0) var cone_half_angle_deg: float = 30.0
@export var lock_on_time: float = 0.85
@export var lock_decay_rate: float = 1.5
@export var keep_lock_in_cone: bool = true
@export var show_aim_cone: bool = false

var hovered_drone: Node3D = null
var locked_target: Node3D = null
var lock_progress: float = 0.0
var is_aiming_at_drone: bool = false
var current_target_world_pos: Vector3 = Vector3.ZERO
var aim_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var locked_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var aim_dist: float = -1.0

var cone_mesh_instance: MeshInstance3D
var cone_material: StandardMaterial3D

func setup_cone_visual(parent: Node3D) -> void:
	cone_mesh_instance = MeshInstance3D.new()
	cone_mesh_instance.name = "HeadAimCone"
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
	var radius := tan(deg_to_rad(cone_half_angle_deg)) * aim_range
	var segments := 48
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segments):
		var a0 := (float(i) / segments) * TAU
		var a1 := (float(i + 1) / segments) * TAU
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a0) * radius, sin(a0) * radius, -aim_range))
		st.add_vertex(Vector3(cos(a1) * radius, sin(a1) * radius, -aim_range))
	cone_mesh_instance.mesh = st.commit()

func clear_lock() -> void:
	locked_target = null
	hovered_drone = null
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

func update_targeting(
	delta: float,
	owner_body: CharacterBody3D,
	camera: Camera3D,
	torso_yaw: float,
	aim_disc_pos: Vector2,
	lock_enabled: bool,
	torso_pitch: float = 0.0
) -> void:
	aim_screen_pos = Vector2(-1.0, -1.0)
	locked_screen_pos = Vector2(-1.0, -1.0)
	aim_dist = -1.0
	var detected_drone: Node3D = null

	var head_basis := owner_body.global_transform.basis.rotated(Vector3.UP, torso_yaw)
	head_basis = head_basis * Basis(Vector3.RIGHT, torso_pitch)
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

		var target_world_pos := disc_point
		if hit:
			target_world_pos = hit["position"]
			aim_dist = aim_origin.distance_to(target_world_pos)
		else:
			aim_dist = plane_dist

		if lock_enabled:
			detected_drone = _find_drone_along_aim_ray(owner_body, aim_origin, aim_dir, forward)
			if detected_drone != null and not hit:
				target_world_pos = detected_drone.global_position
				aim_dist = aim_origin.distance_to(target_world_pos)

		current_target_world_pos = target_world_pos
		if not camera.is_position_behind(target_world_pos):
			aim_screen_pos = camera.unproject_position(target_world_pos)

	if not lock_enabled:
		clear_lock()
	else:
		if is_instance_valid(locked_target) and not _is_target_valid(locked_target, aim_origin, forward):
			locked_target = null
			lock_progress = 0.0

		if detected_drone != null:
			if detected_drone != locked_target:
				if detected_drone != hovered_drone:
					hovered_drone = detected_drone
					lock_progress = 0.0
				lock_progress = minf(lock_progress + delta / maxf(lock_on_time, 0.01), 1.0)
				if lock_progress >= 1.0:
					locked_target = hovered_drone
					hovered_drone = null
		else:
			hovered_drone = null
			if not is_instance_valid(locked_target):
				lock_progress = maxf(lock_progress - lock_decay_rate * delta, 0.0)

		is_aiming_at_drone = is_instance_valid(locked_target)
		if is_aiming_at_drone:
			lock_progress = 1.0
			if camera and not camera.is_position_behind(locked_target.global_position):
				locked_screen_pos = camera.unproject_position(locked_target.global_position)

	if cone_material:
		cone_material.albedo_color = Color(1.0, 0.2, 0.2, 0.22) if is_aiming_at_drone else Color(0.15, 0.95, 0.55, 0.14)

func _find_drone_along_aim_ray(owner_body: CharacterBody3D, aim_origin: Vector3, aim_dir: Vector3, cone_forward: Vector3) -> Node3D:
	var space_state := owner_body.get_world_3d().direct_space_state
	var exclude := [owner_body.get_rid()]

	var aim_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_origin + aim_dir * aim_range)
	aim_query.exclude = exclude
	aim_query.hit_back_faces = true
	var hit := space_state.intersect_ray(aim_query)
	if hit:
		var direct_drone := get_drone_root(hit.get("collider"))
		if direct_drone != null:
			return direct_drone

	var best_drone: Node3D = null
	var best_cos := cos(deg_to_rad(LOCK_TOLERANCE_ANGLE_DEG))
	var cos_cone := cos(deg_to_rad(cone_half_angle_deg))

	for node in owner_body.get_tree().get_nodes_in_group("target_drones"):
		var drone := node as Node3D
		if not is_instance_valid(drone) or not drone.is_inside_tree() or not drone.visible:
			continue
		if "is_destroyed" in drone and drone.get("is_destroyed"):
			continue
		var to_drone := drone.global_position - aim_origin
		var dist := to_drone.length()
		if dist < 0.2 or dist > aim_range:
			continue
		var dir := to_drone / dist
		if cone_forward.dot(dir) < cos_cone:
			continue
		var aim_cos := aim_dir.dot(dir)
		if aim_cos >= best_cos:
			var los_query := PhysicsRayQueryParameters3D.create(aim_origin, drone.global_position)
			los_query.exclude = exclude
			var los_hit := space_state.intersect_ray(los_query)
			if not los_hit or get_drone_root(los_hit.get("collider")) == drone:
				best_cos = aim_cos
				best_drone = drone
	return best_drone

func _is_target_valid(target: Node3D, aim_origin: Vector3, cone_forward: Vector3) -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree() or not target.visible:
		return false
	if "is_destroyed" in target and target.get("is_destroyed"):
		return false
	var to_target := target.global_position - aim_origin
	var dist := to_target.length()
	if dist < 0.05 or dist > aim_range:
		return false
	if not keep_lock_in_cone:
		return true
	return cone_forward.dot(to_target / dist) >= cos(deg_to_rad(cone_half_angle_deg))
