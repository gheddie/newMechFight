class_name MechAnimator
extends Node

const RUN_LOOP_DURATION: float = 1.6

@export_range(0.2, 5.0, 0.05) var stride_length: float = 1.6
@export_range(0.05, 0.5, 0.05) var min_walk_blend: float = 0.15
@export var turn_anim_speed: float = 1.2
@export var blend_smoothness: float = 10.0

var skeleton: Skeleton3D
var spine_bone_idx: int = -1
var forearm_l_bone_idx: int = -1
var forearm_r_bone_idx: int = -1

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var idle_anim_name: String = ""
var run_anim_name: String = ""
var turn_anim_name: String = ""

var current_move_blend: float = 0.0
var current_turn_blend: float = 0.0
var _bone_override_cb: Callable

func setup(owner_node: Node, mech_model: Node3D, use_mech_details: bool, bone_override_cb: Callable) -> void:
	_bone_override_cb = bone_override_cb
	var skeletons := mech_model.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() > 0:
		skeleton = skeletons[0]
		if use_mech_details:
			MechDetailBuilder.build_details(skeleton)
		spine_bone_idx = skeleton.find_bone("Spine")
		if spine_bone_idx == -1:
			push_warning("Knochen 'Spine' nicht im Skeleton3D gefunden!")
		forearm_l_bone_idx = skeleton.find_bone("Forearm.L")
		forearm_r_bone_idx = skeleton.find_bone("Forearm.R")
		if forearm_l_bone_idx == -1 or forearm_r_bone_idx == -1:
			push_warning("Unterarm-Knochen 'Forearm.L' oder 'Forearm.R' nicht im Skeleton3D gefunden!")

	var players := mech_model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		anim_player = players[0]
		_detect_animations()
		_setup_animation_tree(owner_node)
	else:
		push_error("Kein AnimationPlayer in Mech_v5 gefunden!")

func update_locomotion(delta: float, signed_speed: float, max_speed: float, turn_input: float) -> void:
	if not anim_tree:
		return

	var horizontal_speed := absf(signed_speed)
	var speed_fraction := clampf(horizontal_speed / maxf(max_speed, 0.01), 0.0, 1.0)
	var raw_blend := signf(signed_speed) * clampf(speed_fraction / min_walk_blend, 0.0, 1.0) if speed_fraction > 0.005 else 0.0

	current_move_blend = lerpf(current_move_blend, raw_blend, blend_smoothness * delta)
	if absf(current_move_blend) < 0.005 and raw_blend == 0.0:
		current_move_blend = 0.0
	anim_tree.set("parameters/Locomotion/blend_position", current_move_blend)

	var is_turning_in_place := absf(turn_input) > 0.01 and horizontal_speed < 0.15
	var target_turn_blend := 1.0 if is_turning_in_place else 0.0
	current_turn_blend = lerpf(current_turn_blend, target_turn_blend, blend_smoothness * delta)
	if absf(current_turn_blend) < 0.005 and target_turn_blend == 0.0:
		current_turn_blend = 0.0
	if turn_anim_name != "":
		anim_tree.set("parameters/TurnBlend/blend_amount", current_turn_blend)

	if horizontal_speed > 0.02:
		var base_anim_speed := stride_length / RUN_LOOP_DURATION
		var effective_blend := maxf(absf(current_move_blend), min_walk_blend)
		anim_tree.set("parameters/SpeedScale/scale", clampf((horizontal_speed / base_anim_speed) / effective_blend, 0.1, 3.0))
	elif current_turn_blend > 0.1:
		anim_tree.set("parameters/SpeedScale/scale", turn_anim_speed)
	else:
		anim_tree.set("parameters/SpeedScale/scale", 1.0)

func apply_bone_overrides(
	owner_body: CharacterBody3D,
	torso_yaw: float,
	torso_pitch: float,
	forearm_aim_weight: float,
	target_world_pos: Vector3,
	aim_disc_y: float,
	cone_half_angle_deg: float,
	max_up_deg: float,
	max_down_deg: float
) -> void:
	if not skeleton:
		return
	if spine_bone_idx != -1:
		var anim_rot := skeleton.get_bone_pose_rotation(spine_bone_idx)
		var yaw_rot := Quaternion(Vector3.UP, torso_yaw)
		var pitch_rot := Quaternion(Vector3.RIGHT, -torso_pitch)
		skeleton.set_bone_pose_rotation(spine_bone_idx, yaw_rot * pitch_rot * anim_rot)

	if forearm_aim_weight > 0.001 and target_world_pos != Vector3.ZERO:
		_aim_forearm(forearm_l_bone_idx, owner_body, torso_yaw, torso_pitch, target_world_pos, forearm_aim_weight, aim_disc_y, cone_half_angle_deg, max_up_deg, max_down_deg)
		_aim_forearm(forearm_r_bone_idx, owner_body, torso_yaw, torso_pitch, target_world_pos, forearm_aim_weight, aim_disc_y, cone_half_angle_deg, max_up_deg, max_down_deg)

func _aim_forearm(
	bone_idx: int,
	owner_body: CharacterBody3D,
	torso_yaw: float,
	torso_pitch: float,
	world_target: Vector3,
	weight: float,
	aim_disc_y: float,
	cone_half_angle_deg: float,
	max_up_deg: float,
	max_down_deg: float
) -> void:
	if bone_idx == -1:
		return

	var bone_global := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
	var torso_basis := owner_body.global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var torso_forward := -torso_basis.z

	var raw_pitch := torso_pitch + atan(aim_disc_y * tan(deg_to_rad(cone_half_angle_deg)))
	var clamped_pitch := clampf(raw_pitch, -deg_to_rad(max_down_deg), deg_to_rad(max_up_deg))

	var to_target := world_target - bone_global.origin
	var horiz_to_target := Vector3(to_target.x, 0.0, to_target.z)
	var horiz_dir := torso_forward
	if horiz_to_target.length_squared() > 0.0001 and horiz_to_target.dot(torso_forward) > 0.0:
		horiz_dir = horiz_to_target.normalized()

	var desired_dir := (horiz_dir * cos(clamped_pitch) + Vector3.UP * sin(clamped_pitch)).normalized()
	var current_arm_dir := (-bone_global.basis.y).normalized()
	var desired_basis := (Basis(Quaternion(current_arm_dir, desired_dir)) * bone_global.basis).orthonormalized()

	var parent_idx := skeleton.get_bone_parent(bone_idx)
	var parent_global_basis := (
		(skeleton.global_transform * skeleton.get_bone_global_pose(parent_idx)).basis
		if parent_idx != -1
		else skeleton.global_transform.basis
	)
	var desired_local_rot := (parent_global_basis.inverse() * desired_basis).get_rotation_quaternion()
	var anim_local_rot := skeleton.get_bone_pose_rotation(bone_idx)
	skeleton.set_bone_pose_rotation(bone_idx, anim_local_rot.slerp(desired_local_rot, weight))

func _detect_animations() -> void:
	var anims := anim_player.get_animation_list()
	for anim_name in anims:
		var lower := anim_name.to_lower()
		if "idle" in lower:
			idle_anim_name = anim_name
		elif "run" in lower or "walk" in lower:
			run_anim_name = anim_name
		elif "turn" in lower:
			turn_anim_name = anim_name

	if idle_anim_name == "" and anims.size() > 0:
		idle_anim_name = anims[0]
	if run_anim_name == "" and anims.size() > 1:
		run_anim_name = anims[1]

	for anim_name in [idle_anim_name, run_anim_name, turn_anim_name]:
		if anim_name != "":
			var res := anim_player.get_animation(anim_name)
			if res:
				res.loop_mode = Animation.LOOP_LINEAR

func _setup_animation_tree(owner_node: Node) -> void:
	anim_tree = AnimationTree.new()
	anim_tree.name = "MechAnimationTree"
	owner_node.add_child(anim_tree)

	anim_tree.root_node = anim_tree.get_path_to(anim_player.get_parent())
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)

	var blend_tree := AnimationNodeBlendTree.new()
	var move_space := AnimationNodeBlendSpace1D.new()
	move_space.min_space = -1.0
	move_space.max_space = 1.0
	move_space.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED

	var idle_node := AnimationNodeAnimation.new()
	idle_node.animation = idle_anim_name
	move_space.add_blend_point(idle_node, 0.0)

	var run_fwd_node := AnimationNodeAnimation.new()
	run_fwd_node.animation = run_anim_name
	move_space.add_blend_point(run_fwd_node, 1.0)

	var run_back_tree := AnimationNodeBlendTree.new()
	var run_back_anim := AnimationNodeAnimation.new()
	run_back_anim.animation = run_anim_name
	run_back_tree.add_node("RunAnim", run_back_anim, Vector2(-200, 0))
	run_back_tree.add_node("ReverseScale", AnimationNodeTimeScale.new(), Vector2(0, 0))
	run_back_tree.connect_node("ReverseScale", 0, "RunAnim")
	run_back_tree.connect_node("output", 0, "ReverseScale")
	move_space.add_blend_point(run_back_tree, -1.0)

	blend_tree.add_node("Locomotion", move_space, Vector2(-450, -80))

	var has_turn := turn_anim_name != ""
	if has_turn:
		var turn_node := AnimationNodeAnimation.new()
		turn_node.animation = turn_anim_name
		blend_tree.add_node("TurnAnim", turn_node, Vector2(-450, 120))
		blend_tree.add_node("TurnBlend", AnimationNodeBlend2.new(), Vector2(-200, 0))
		blend_tree.connect_node("TurnBlend", 0, "Locomotion")
		blend_tree.connect_node("TurnBlend", 1, "TurnAnim")

	blend_tree.add_node("SpeedScale", AnimationNodeTimeScale.new(), Vector2(50, 0))
	blend_tree.connect_node("SpeedScale", 0, "TurnBlend" if has_turn else "Locomotion")
	blend_tree.connect_node("output", 0, "SpeedScale")

	anim_tree.tree_root = blend_tree
	anim_tree.set("parameters/Locomotion/blend_position", 0.0)
	anim_tree.set("parameters/Locomotion/2/ReverseScale/scale", -1.0)
	if has_turn:
		anim_tree.set("parameters/TurnBlend/blend_amount", 0.0)
	anim_tree.set("parameters/SpeedScale/scale", 1.0)

	anim_tree.mixer_applied.connect(_bone_override_cb)
	anim_tree.active = true
