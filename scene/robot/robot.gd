extends CharacterBody3D

@export_group("Bewegung")
@export var max_speed: float = 2.0 ## Maximale Laufgeschwindigkeit (m/s)
@export var acceleration: float = 8.0 ## Beschleunigung beim Anlaufen
@export var turn_speed: float = 2.2 ## Drehgeschwindigkeit der Beine (rad/s)

@export_group("Gyro-Torso (Q / E)")
@export var torso_turn_speed: float = 1.8 ## Drehgeschwindigkeit des Oberkörpers (rad/s)
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0 ## Maximaler Drehwinkel nach links/rechts

@export_group("Animations-Kalibrierung")
@export_range(0.2, 5.0, 0.05) var stride_length: float = 1.6
@export var blend_smoothness: float = 10.0 ## Weichheit des Übergangs zwischen Stehen & Laufen

@export_group("Kamera & Zoom")
@export var mouse_sensitivity: float = 0.003
@export var min_zoom: float = 1.2
@export var max_zoom: float = 8.0
@export var zoom_step: float = 0.4
@export var zoom_smoothness: float = 12.0

const RUN_LOOP_DURATION: float = 1.6

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var skeleton: Skeleton3D
var spine_bone_idx: int = -1

var idle_anim_name: String = ""
var run_anim_name: String = ""
var current_blend: float = 0.0
var torso_yaw: float = 0.0
var target_zoom: float = 2.5

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	target_zoom = clamp(spring_arm.spring_length, min_zoom, max_zoom)
	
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
			
	if idle_anim_name == "" and anims.size() > 0:
		idle_anim_name = anims[0]
	if run_anim_name == "" and anims.size() > 1:
		run_anim_name = anims[1]
		
	for anim_name in [idle_anim_name, run_anim_name]:
		if anim_name != "":
			var anim_res := anim_player.get_animation(anim_name)
			if anim_res:
				anim_res.loop_mode = Animation.LOOP_LINEAR

func _setup_animation_tree() -> void:
	anim_tree = AnimationTree.new()
	anim_tree.name = "MechAnimationTree"
	add_child(anim_tree)
	
	# Root-Node und AnimPlayer verknüpfen
	anim_tree.root_node = anim_tree.get_path_to(anim_player.get_parent())
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	
	# Haupt-BlendTree: [BlendSpace1D (Bewegung)] -> [TimeScale (Geschwindigkeit)] -> [Output]
	var blend_tree := AnimationNodeBlendTree.new()
	var move_space := AnimationNodeBlendSpace1D.new()
	move_space.min_space = -1.0
	move_space.max_space = 1.0
	move_space.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED
	
	# Punkt 0.0: Idle
	var idle_node := AnimationNodeAnimation.new()
	idle_node.animation = idle_anim_name
	move_space.add_blend_point(idle_node, 0.0)
	
	# Punkt +1.0: Vorwärts laufen
	var run_fwd_node := AnimationNodeAnimation.new()
	run_fwd_node.animation = run_anim_name
	move_space.add_blend_point(run_fwd_node, 1.0)
	
	# Punkt -1.0: Rückwärts laufen (via Sub-BlendTree mit TimeScale -1.0)
	var run_back_tree := AnimationNodeBlendTree.new()
	var run_back_anim := AnimationNodeAnimation.new()
	run_back_anim.animation = run_anim_name
	var back_timescale := AnimationNodeTimeScale.new()
	run_back_tree.add_node("RunAnim", run_back_anim, Vector2(-200, 0))
	run_back_tree.add_node("ReverseScale", back_timescale, Vector2(0, 0))
	run_back_tree.connect_node("ReverseScale", 0, "RunAnim")
	run_back_tree.connect_node("output", 0, "ReverseScale")
	move_space.add_blend_point(run_back_tree, -1.0)
	
	# Globaler TimeScale-Node zur Fußrutsch-Kalibrierung
	var global_timescale := AnimationNodeTimeScale.new()
	
	blend_tree.add_node("Locomotion", move_space, Vector2(-250, 0))
	blend_tree.add_node("SpeedScale", global_timescale, Vector2(0, 0))
	blend_tree.connect_node("SpeedScale", 0, "Locomotion")
	blend_tree.connect_node("output", 0, "SpeedScale")
	
	anim_tree.tree_root = blend_tree
	anim_tree.set("parameters/Locomotion/blend_position", 0.0)
	anim_tree.set("parameters/Locomotion/2/ReverseScale/scale", -1.0)
	anim_tree.set("parameters/SpeedScale/scale", 1.0)
	
	# Nach jedem AnimationTree-Update die Torso-Drehung auf den Spine-Bone addieren
	anim_tree.mixer_applied.connect(_apply_torso_rotation)
	anim_tree.active = true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_pivot.rotate_y(-event.relative.x * mouse_sensitivity)
		camera_pivot.rotation.x = clamp(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(-45),
			deg_to_rad(60)
		)

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_zoom = clamp(target_zoom - zoom_step, min_zoom, max_zoom)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_zoom = clamp(target_zoom + zoom_step, min_zoom, max_zoom)
		elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	spring_arm.spring_length = lerpf(spring_arm.spring_length, target_zoom, zoom_smoothness * delta)

	if not is_on_floor():
		velocity += get_gravity() * delta

	# WASD / Pfeiltasten für Beine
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

	# Q / E für Oberkörper (Gyro Torso)
	var torso_input := 0.0
	if Input.is_key_pressed(KEY_Q):
		torso_input += 1.0 # Links drehen
	if Input.is_key_pressed(KEY_E):
		torso_input -= 1.0 # Rechts drehen

	if abs(torso_input) > 0.01:
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clamp(torso_yaw + torso_input * torso_turn_speed * delta, -max_rad, max_rad)

	# Beine drehen und bewegen
	if abs(turn_input) > 0.01:
		rotate_y(turn_input * turn_speed * delta)

	var target_velocity := -transform.basis.z * (forward_input * max_speed)
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()
	_update_animation_tree(delta)

func _update_animation_tree(delta: float) -> void:
	if not anim_tree:
		return

	# Vorwärts-/Rückwärtsgeschwindigkeit entlang der Blickrichtung der Beine berechnen
	var forward_dir := -transform.basis.z
	var signed_speed := velocity.dot(forward_dir)
	var target_blend := clampf(signed_speed / max_speed, -1.0, 1.0)

	# Sanftes Interpolieren zwischen Stehen (0) und Laufen (-1 bis +1)
	current_blend = lerpf(current_blend, target_blend, blend_smoothness * delta)
	if abs(current_blend) < 0.005 and abs(target_blend) == 0.0:
		current_blend = 0.0

	anim_tree.set("parameters/Locomotion/blend_position", current_blend)

	# Schrittgeschwindigkeit exakt an die reale Bodengeschwindigkeit anpassen
	var horizontal_speed := absf(signed_speed)
	if horizontal_speed > 0.05:
		var base_anim_speed := stride_length / RUN_LOOP_DURATION
		var speed_ratio := horizontal_speed / base_anim_speed
		# Verhindert extrem langsames Zeitlupen-Zittern kurz vor dem Stillstand
		anim_tree.set("parameters/SpeedScale/scale", maxf(speed_ratio, 0.35))
	else:
		anim_tree.set("parameters/SpeedScale/scale", 1.0)

func _apply_torso_rotation() -> void:
	if skeleton and spine_bone_idx != -1:
		var anim_rot := skeleton.get_bone_pose_rotation(spine_bone_idx)
		var twist_rot := Quaternion(Vector3.UP, torso_yaw)
		skeleton.set_bone_pose_rotation(spine_bone_idx, twist_rot * anim_rot)
