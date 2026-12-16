extends CharacterBody3D

@export_group("Bewegung")
@export var max_speed: float = 2.0 ## Maximale Laufgeschwindigkeit (m/s)
@export var acceleration: float = 8.0 ## Beschleunigung beim Anlaufen
@export var turn_speed: float = 2.2 ## Drehgeschwindigkeit der Beine (rad/s)

@export_group("Gyro-Torso (Q / E / Space)")
@export var torso_turn_speed: float = 1.8 ## Drehgeschwindigkeit des Oberkörpers (rad/s)
@export var torso_center_speed: float = 6.0 ## Schnelle Schwenkgeschwindigkeit beim Zentrieren mit Space (rad/s)
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0 ## Maximaler Drehwinkel nach links/rechts
@export var aim_range: float = 60.0 ## Zielreichweite des Torso-Fadenkreuzes in Metern

@export_group("Animations-Kalibrierung")
@export_range(0.2, 5.0, 0.05) var stride_length: float = 1.6
@export var turn_anim_speed: float = 1.2 ## Basis-Geschwindigkeit der Turn-Animation beim Drehen auf der Stelle
@export var blend_smoothness: float = 10.0 ## Weichheit des Übergangs zwischen Stehen, Drehen & Laufen

@export_group("Kamera & Zoom")
@export var mouse_sensitivity: float = 0.003
@export var camera_default_pitch_deg: float = -12.0 ## Standard-Neigung der Kamera hinter dem Torso
@export var camera_return_delay: float = 0.25 ## Wartezeit (s) nach Mausstopp, bis die Kamera zurückschwenkt
@export var camera_return_speed: float = 5.0 ## Geschwindigkeit des Zurückschwenkens
@export var min_zoom: float = 1.2
@export var max_zoom: float = 8.0
@export var zoom_step: float = 0.4
@export var zoom_smoothness: float = 12.0

const RUN_LOOP_DURATION: float = 1.6
const MechHudScript = preload("res://scene/robot/mech_hud.gd")

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var skeleton: Skeleton3D
var spine_bone_idx: int = -1
var hud: CanvasLayer

var idle_anim_name: String = ""
var run_anim_name: String = ""
var turn_anim_name: String = ""

var current_move_blend: float = 0.0
var current_turn_blend: float = 0.0
var torso_yaw: float = 0.0
var is_centering_torso: bool = false
var target_zoom: float = 2.5

var cam_offset_yaw: float = 0.0
var cam_offset_pitch: float = 0.0
var time_since_mouse_move: float = 0.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	target_zoom = clamp(spring_arm.spring_length, min_zoom, max_zoom)
	
	# 0. MechWarrior-HUD instanziieren
	hud = MechHudScript.new()
	hud.name = "MechHUD"
	add_child(hud)
	
	# 1. Skeleton und Spine-Bone für den Gyro-Torso finden
	var skeletons := mech_model.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() > 0:
		skeleton = skeletons[0]
		spine_bone_idx = skeleton.find_bone("Spine")
		if spine_bone_idx == -1:
			push_warning("Knochen 'Spine' nicht im Skeleton3D gefunden!")
	
	# 2. AnimationPlayer finden und AnimationTree aufbauen
	var players := mech_model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		anim_player = players[0]
		_detect_animations()
		_setup_animation_tree()
	else:
		push_error("Kein AnimationPlayer in Mech_v5 gefunden!")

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
			var anim_res := anim_player.get_animation(anim_name)
			if anim_res:
				anim_res.loop_mode = Animation.LOOP_LINEAR

func _setup_animation_tree() -> void:
	anim_tree = AnimationTree.new()
	anim_tree.name = "MechAnimationTree"
	add_child(anim_tree)
	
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
	var back_timescale := AnimationNodeTimeScale.new()
	run_back_tree.add_node("RunAnim", run_back_anim, Vector2(-200, 0))
	run_back_tree.add_node("ReverseScale", back_timescale, Vector2(0, 0))
	run_back_tree.connect_node("ReverseScale", 0, "RunAnim")
	run_back_tree.connect_node("output", 0, "ReverseScale")
	move_space.add_blend_point(run_back_tree, -1.0)
	
	blend_tree.add_node("Locomotion", move_space, Vector2(-450, -80))
	
	var has_turn := turn_anim_name != ""
	if has_turn:
		var turn_node := AnimationNodeAnimation.new()
		turn_node.animation = turn_anim_name
		var turn_blend := AnimationNodeBlend2.new()
		
		blend_tree.add_node("TurnAnim", turn_node, Vector2(-450, 120))
		blend_tree.add_node("TurnBlend", turn_blend, Vector2(-200, 0))
		
		blend_tree.connect_node("TurnBlend", 0, "Locomotion")
		blend_tree.connect_node("TurnBlend", 1, "TurnAnim")
	
	var global_timescale := AnimationNodeTimeScale.new()
	blend_tree.add_node("SpeedScale", global_timescale, Vector2(50, 0))
	blend_tree.connect_node("SpeedScale", 0, "TurnBlend" if has_turn else "Locomotion")
	blend_tree.connect_node("output", 0, "SpeedScale")
	
	anim_tree.tree_root = blend_tree
	anim_tree.set("parameters/Locomotion/blend_position", 0.0)
	anim_tree.set("parameters/Locomotion/2/ReverseScale/scale", -1.0)
	if has_turn:
		anim_tree.set("parameters/TurnBlend/blend_amount", 0.0)
	anim_tree.set("parameters/SpeedScale/scale", 1.0)
	
	anim_tree.mixer_applied.connect(_apply_torso_rotation)
	anim_tree.active = true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_offset_yaw -= event.relative.x * mouse_sensitivity
		cam_offset_pitch = clamp(
			cam_offset_pitch - event.relative.y * mouse_sensitivity,
			deg_to_rad(-45),
			deg_to_rad(60)
		)
		time_since_mouse_move = 0.0

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_zoom = clamp(target_zoom - zoom_step, min_zoom, max_zoom)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_zoom = clamp(target_zoom + zoom_step, min_zoom, max_zoom)
		elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if abs(torso_yaw) > 0.001:
			is_centering_torso = true

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	spring_arm.spring_length = lerpf(spring_arm.spring_length, target_zoom, zoom_smoothness * delta)

	if not is_on_floor():
		velocity += get_gravity() * delta

	var forward_input := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		forward_input += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		forward_input -= 1.0

	var turn_input := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		turn_input += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		turn_input -= 1.0

	var torso_input := 0.0
	if Input.is_key_pressed(KEY_Q):
		torso_input += 1.0
	if Input.is_key_pressed(KEY_E):
		torso_input -= 1.0

	if abs(torso_input) > 0.01:
		is_centering_torso = false
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clamp(torso_yaw + torso_input * torso_turn_speed * delta, -max_rad, max_rad)
	elif is_centering_torso:
		torso_yaw = move_toward(torso_yaw, 0.0, torso_center_speed * delta)
		if is_zero_approx(torso_yaw):
			torso_yaw = 0.0
			is_centering_torso = false

	if abs(turn_input) > 0.01:
		rotate_y(turn_input * turn_speed * delta)

	var target_velocity := -transform.basis.z * (forward_input * max_speed)
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()
	_update_camera(delta)
	_update_animation_tree(delta, turn_input)
	_update_hud_telemetry()

func _update_hud_telemetry() -> void:
	if not hud:
		return

	var signed_speed := velocity.dot(-transform.basis.z)
	var aim_screen_pos := Vector2(-1.0, -1.0)
	var aim_dist := -1.0

	if camera:
		# Zielstrahl direkt aus der Blickrichtung des gedrehten Torsos berechnen
		var torso_basis := global_transform.basis.rotated(Vector3.UP, torso_yaw)
		var torso_forward := -torso_basis.z
		var aim_origin := global_position + Vector3.UP * 1.25 + torso_forward * 0.6
		var aim_end := aim_origin + torso_forward * aim_range

		var space_state := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(aim_origin, aim_end)
		query.exclude = [get_rid()]
		var hit := space_state.intersect_ray(query)

		var target_world_pos := aim_end
		if hit:
			target_world_pos = hit["position"]
			aim_dist = aim_origin.distance_to(target_world_pos)

		if not camera.is_position_behind(target_world_pos):
			aim_screen_pos = camera.unproject_position(target_world_pos)

	hud.update_telemetry(rotation.y, torso_yaw, max_torso_angle_deg, signed_speed, max_speed, aim_screen_pos, aim_dist)

func _update_camera(delta: float) -> void:
	time_since_mouse_move += delta
	
	if time_since_mouse_move >= camera_return_delay:
		cam_offset_yaw = lerpf(cam_offset_yaw, 0.0, camera_return_speed * delta)
		cam_offset_pitch = lerpf(cam_offset_pitch, 0.0, camera_return_speed * delta)
		
		if abs(cam_offset_yaw) < 0.001:
			cam_offset_yaw = 0.0
		if abs(cam_offset_pitch) < 0.001:
			cam_offset_pitch = 0.0
	
	camera_pivot.rotation.y = torso_yaw + cam_offset_yaw
	camera_pivot.rotation.x = clamp(
		deg_to_rad(camera_default_pitch_deg) + cam_offset_pitch,
		deg_to_rad(-55),
		deg_to_rad(55)
	)

func _update_animation_tree(delta: float, turn_input: float) -> void:
	if not anim_tree:
		return

	var forward_dir := -transform.basis.z
	var signed_speed := velocity.dot(forward_dir)
	var horizontal_speed := absf(signed_speed)
	
	var target_move_blend := clampf(signed_speed / max_speed, -1.0, 1.0)
	current_move_blend = lerpf(current_move_blend, target_move_blend, blend_smoothness * delta)
	if abs(current_move_blend) < 0.005 and abs(target_move_blend) == 0.0:
		current_move_blend = 0.0

	anim_tree.set("parameters/Locomotion/blend_position", current_move_blend)

	var is_turning_in_place := absf(turn_input) > 0.01 and horizontal_speed < 0.25
	var target_turn_blend := 1.0 if is_turning_in_place else 0.0
	current_turn_blend = lerpf(current_turn_blend, target_turn_blend, blend_smoothness * delta)
	if abs(current_turn_blend) < 0.005 and target_turn_blend == 0.0:
		current_turn_blend = 0.0

	if turn_anim_name != "":
		anim_tree.set("parameters/TurnBlend/blend_amount", current_turn_blend)

	if horizontal_speed > 0.05:
		var base_anim_speed := stride_length / RUN_LOOP_DURATION
		var speed_ratio := horizontal_speed / base_anim_speed
		anim_tree.set("parameters/SpeedScale/scale", maxf(speed_ratio, 0.35))
	elif current_turn_blend > 0.1:
		anim_tree.set("parameters/SpeedScale/scale", turn_anim_speed)
	else:
		anim_tree.set("parameters/SpeedScale/scale", 1.0)

func _apply_torso_rotation() -> void:
	if skeleton and spine_bone_idx != -1:
		var anim_rot := skeleton.get_bone_pose_rotation(spine_bone_idx)
		var twist_rot := Quaternion(Vector3.UP, torso_yaw)
		skeleton.set_bone_pose_rotation(spine_bone_idx, twist_rot * anim_rot)
