extends CharacterBody3D

# --- WAFFEN-MODI ---
enum WeaponMode { MISSILES, AUTOCANNON }
var current_weapon_mode: WeaponMode = WeaponMode.MISSILES
var weapon_ui_layer: CanvasLayer
var weapon_slot_panels: Array[PanelContainer] = []
# -------------------

@export_group("Aussehen & Details")
@export var use_mech_details: bool = true ## Aktiviert prozedurale Anbauteile, Flecktarn & Warnstreifen

@export_group("Bewegung")
@export var max_speed: float = 2.0 ## Maximale Vorwärtsgeschwindigkeit (m/s)
@export var max_reverse_ratio: float = 0.6 ## Maximale Rückwärtsgeschwindigkeit als Anteil von max_speed (0.6 = 60 %)
@export var throttle_rate: float = 0.85 ## Wie schnell sich der Schubregler mit W/S verstellt (pro Sekunde)
@export var throttle_zero_snap: float = 0.04 ## Einrast-Schwelle um 0.0 für sauberes Anhalten
@export var acceleration: float = 4.0 ## Trägheit, mit der der Mech der Soll-Geschwindigkeit folgt
@export var turn_speed: float = 2.2 ## Drehgeschwindigkeit der Beine (rad/s)
@export var invert_turn_in_reverse: bool = true ## Kehrt im Rückwärtsgang (Schub < 0) die Lenkung (A/D) um

@export_group("HOTAS Steuerung")
@export var use_hotas_absolute_throttle: bool = true ## True = Physischer Schubhebel bestimmt direkt die Geschwindigkeit (Mitte = Stopp, Vorne = Vorwärts, Hinten = Rückwärts)
@export var hotas_throttle_center_deadzone: float = 0.08 ## Nullpunkt-Totzone in der Mitte des Schubhebels für sicheres Stehenbleiben
@export var hotas_deadzone: float = 0.14 ## Totzone für Stick und Ruderwippe
@export var hotas_aim_speed: float = 0.65 ## Gleichmäßige Gleitgeschwindigkeit des Fadenkreuzes bei Stick-Bewegung
@export var hotas_aim_smoothing: float = 8.0 ## Sanftes Anlaufen und Abbremsen der Fadenkreuz-Bewegung
@export var hotas_aim_auto_center: bool = false ## True = Fadenkreuz gleitet beim Loslassen zurück zur Mitte, False = bleibt an Zielposition stehen

@export_group("Gyro-Torso & Ziel-Kreisscheibe")
@export var torso_turn_speed: float = 1.8 ## Drehgeschwindigkeit des Oberkörpers mit Q/E (rad/s)
@export var torso_center_speed: float = 6.0 ## Schnelle Schwenkgeschwindigkeit beim Zentrieren mit Space (rad/s)
@export_range(10.0, 170.0, 5.0) var max_torso_angle_deg: float = 95.0 ## Maximaler Drehwinkel nach links/rechts
@export var aim_range: float = 60.0 ## Zielreichweite / Standard-Abstand der vertikalen Ebene in Metern
@export var head_height: float = 1.45 ## Höhe des Kopf-Ursprungs (in Metern)
@export_range(1.0, 85.0, 1.0) var cone_half_angle_deg: float = 30.0 ## Öffnungswinkel des Kegels um die Mittellinie (in Grad)
@export var mouse_aim_sensitivity: float = 0.0025 ## Maus-Empfindlichkeit auf der Kreisscheibe
@export var aim_return_delay: float = 0.35 ## Wartezeit (s) nach Mausstopp bis zur Rückkehr (0 = deaktiviert / bleibt stehen)
@export var aim_return_speed: float = 4.0 ## Rückkehr-Geschwindigkeit zur Kreismitte (0 = bleibt an Position)
@export var lock_on_time: float = 0.85 ## Dauer (in Sekunden), die das Fadenkreuz auf der Drohne bleiben muss, bis Lock-On (Rot) aktiv wird
@export var lock_decay_rate: float = 1.5 ## Wie schnell ein unvollständiger Lock-Fortschritt beim Verlassen wieder abfällt
@export var keep_lock_in_cone: bool = true ## Behält den aktiven Lock (rotes Dreieck) bei, solange die Drohne im 30°-Kegel und in Reichweite bleibt
@export var show_aim_cone: bool = false ## Zeigt den 30°-Kegel halbtransparent in der 3D-Welt an

@export_group("Zielsuchende Raketen (LRM)")
@export var missile_salvo_count: int = 4 ## Anzahl Raketen pro Salve
@export var missile_salvo_interval: float = 0.09 ## Zeitabstand zwischen den Raketen einer Salve (s)
@export var missile_cooldown: float = 2.2 ## Nachladezeit nach einer Salve (s)
@export var missile_damage: float = 35.0 ## Schaden pro Rakete (3x35 = 105 -> Drohne zerstört)
@export var missile_speed: float = 22.0 ## Fluggeschwindigkeit (m/s)
@export var missile_turn_rate: float = 6.5 ## Wendigkeit der Raketen
@export var require_lock_to_fire: bool = true ## Feuert nur bei abgeschlossenem roten Lock-On

@export_group("Schnellfeuerkanone (Unterarme)")
@export var forearm_aim_blend_speed: float = 12.0 ## Wie weich die Unterarme auf das Ziel einschwenken und zurückkehren
@export_range(0.0, 85.0, 1.0) var forearm_max_up_angle_deg: float = 30.0 ## Maximaler Aufwärts-Winkel der Unterarme über die Horizontale (in Grad)
@export_range(0.0, 85.0, 1.0) var forearm_max_down_angle_deg: float = 30.0 ## Maximaler Abwärts-Winkel der Unterarme unter die Horizontale (in Grad)
@export var autocannon_fire_rate: float = 9.0 ## Schüsse pro Sekunde im Dauerfeuer
@export var autocannon_damage: float = 18.0 ## Schaden pro Geschoss
@export var autocannon_projectile_speed: float = 75.0 ## Fluggeschwindigkeit der Leuchtspur-Projektile (m/s)
@export var autocannon_spread_deg: float = 1.2 ## Leichte Streuung pro Schuss (in Grad)
@export var forearm_muzzle_offset: float = 0.34 ## Abstand vom Unterarm-Gelenk bis zur Mündung (in Metern)

@export_group("Animations-Kalibrierung")
@export_range(0.2, 5.0, 0.05) var stride_length: float = 1.6
@export_range(0.05, 0.5, 0.05) var min_walk_blend: float = 0.15 ## Ab diesem Geschwindigkeitsanteil volle Schrittlänge nutzen, darunter ins Idle blenden
@export var turn_anim_speed: float = 1.2 ## Basis-Geschwindigkeit der Turn-Animation beim Drehen auf der Stelle
@export var blend_smoothness: float = 10.0 ## Weichheit des Übergangs zwischen Stehen, Drehen & Laufen

@export_group("Kamera")
@export var camera_default_pitch_deg: float = -12.0 ## Standard-Neigung der Kamera hinter dem Torso

const RUN_LOOP_DURATION: float = 1.6
const LOCK_TOLERANCE_ANGLE_DEG: float = 4.5 ## Einstellbarer Toleranz-Winkel (in Grad) um den Zielstrahl für den Lock-On
const MechHudScript = preload("res://scene/robot/mech_hud.gd")
const HomingMissileScript = preload("res://scene/robot/homing_missile.gd")

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var skeleton: Skeleton3D
var spine_bone_idx: int = -1
var forearm_l_bone_idx: int = -1
var forearm_r_bone_idx: int = -1
var forearm_aim_weight: float = 0.0
var current_target_world_pos: Vector3 = Vector3.ZERO
var hud: CanvasLayer

var idle_anim_name: String = ""
var run_anim_name: String = ""
var turn_anim_name: String = ""

var throttle: float = 0.0 # Aktuelle Schubregler-Stellung (-max_reverse_ratio bis +1.0)
var current_move_blend: float = 0.0
var current_turn_blend: float = 0.0
var torso_yaw: float = 0.0
var is_centering_torso: bool = false

# HOTAS Status-Flags für nahtlosen Parallel-Betrieb mit Maus & Tastatur
var is_using_hotas_aim: bool = false
var is_using_hotas_throttle: bool = false
var hotas_aim_velocity: Vector2 = Vector2.ZERO

# Normierte 2D-Koordinate innerhalb der Einheits-Kreisscheibe (Länge <= 1.0):
var aim_disc_pos: Vector2 = Vector2.ZERO
var time_since_mouse_move: float = 0.0

# Zielerfassung & Lock-On-Fortschritt (0.0 bis 1.0)
var hovered_drone: Node3D = null
var locked_target: Node3D = null
var lock_progress: float = 0.0
var is_aiming_at_drone: bool = false

# Raketenwerfer-Status
var missile_cooldown_timer: float = 0.0
var is_firing_salvo: bool = false

# Schnellfeuerkanonen-Status
var autocannon_fire_timer: float = 0.0
var autocannon_next_left: bool = true
var active_autocannon_shells: Array[Dictionary] = []
var shell_mesh: CylinderMesh
var shell_material: StandardMaterial3D

# Optionale 3D-Visualisierung für den 30°-Kegel vom Kopf
var cone_mesh_instance: MeshInstance3D
var cone_material: StandardMaterial3D

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	
	# 0. MechWarrior-HUD instanziieren
	hud = MechHudScript.new()
	hud.name = "MechHUD"
	add_child(hud)
	
	# 1. Skeleton sowie Spine- und Unterarm-Bones finden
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
	
	# 2. AnimationPlayer finden und AnimationTree aufbauen
	var players := mech_model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		anim_player = players[0]
		_detect_animations()
		_setup_animation_tree()
	else:
		push_error("Kein AnimationPlayer in Mech_v5 gefunden!")

	# 3. Optionalen 3D-Kegel aufbauen
	_setup_aim_cone_visual()

	# 4. Leuchtspur-Projektil-Ressourcen vorbereiten
	_setup_autocannon_resources()

	# 5. Waffen-Modus-Leiste in der rechten oberen Bildschirmecke erstellen
	_setup_weapon_mode_ui()

# --- WAFFEN-MODI UI & LOGIK ---
func _setup_weapon_mode_ui() -> void:
	weapon_ui_layer = CanvasLayer.new()
	weapon_ui_layer.name = "WeaponModeUI"
	weapon_ui_layer.layer = 5
	add_child(weapon_ui_layer)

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
	var col := Color(0.95, 0.98, 1.0) if current_weapon_mode == mode_idx else Color(0.65, 0.72, 0.78)

	match mode_idx:
		0: # Icon 1: Rakete (LRM)
			var tip := PackedVector2Array([c + Vector2(0, -14), c + Vector2(6, -5), c + Vector2(-6, -5)])
			ctrl.draw_colored_polygon(tip, col)
			ctrl.draw_rect(Rect2(c.x - 4, c.y - 5, 8, 15), col)
			ctrl.draw_line(c + Vector2(-4, 6), c + Vector2(-9, 12), col, 2.5)
			ctrl.draw_line(c + Vector2(4, 6), c + Vector2(9, 12), col, 2.5)
		1: # Icon 2: Schnellfeuerkanone (3 Projektile)
			for offset_x in [-9.0, 0.0, 9.0]:
				ctrl.draw_rect(Rect2(c.x + offset_x - 2.5, c.y - 10, 5, 20), col)

func _cycle_weapon_mode(step: int) -> void:
	var next_idx := posmod(int(current_weapon_mode) + step, 2)
	current_weapon_mode = next_idx as WeaponMode

	# Lock-On beim Verlassen des Raketen-Modus sofort zurücksetzen
	if current_weapon_mode != WeaponMode.MISSILES:
		locked_target = null
		hovered_drone = null
		lock_progress = 0.0
		is_aiming_at_drone = false
		# Horizontale Abweichung auf der Kreisscheibe zurücksetzen, da hier nur vertikal gezielt wird
		aim_disc_pos.x = 0.0
		_clamp_autocannon_aim()

	_update_weapon_mode_ui()

func _clamp_autocannon_aim() -> void:
	var tan_cone := tan(deg_to_rad(cone_half_angle_deg))
	if tan_cone <= 0.0001:
		aim_disc_pos.y = 0.0
		return
	var max_y := clampf(tan(deg_to_rad(forearm_max_up_angle_deg)) / tan_cone, 0.0, 1.0)
	var min_y := -clampf(tan(deg_to_rad(forearm_max_down_angle_deg)) / tan_cone, 0.0, 1.0)
	aim_disc_pos.x = 0.0
	aim_disc_pos.y = clampf(aim_disc_pos.y, min_y, max_y)

func _update_weapon_mode_ui() -> void:
	for i in range(weapon_slot_panels.size()):
		var panel := weapon_slot_panels[i]
		var is_selected := (i == int(current_weapon_mode))

		var style := StyleBoxFlat.new()
		style.corner_radius_top_left = 6
		style.corner_radius_top_right = 6
		style.corner_radius_bottom_left = 6
		style.corner_radius_bottom_right = 6
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 2

		if is_selected:
			style.bg_color = Color(0.12, 0.48, 0.65, 0.85)
			style.border_color = Color(0.35, 0.9, 1.0, 1.0)
		else:
			style.bg_color = Color(0.08, 0.1, 0.14, 0.55)
			style.border_color = Color(0.3, 0.35, 0.42, 0.7)

		panel.add_theme_stylebox_override("panel", style)
		if panel.get_child_count() > 0:
			(panel.get_child(0) as Control).queue_redraw()
# ------------------------------

func _setup_autocannon_resources() -> void:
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

func _setup_aim_cone_visual() -> void:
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
	add_child(cone_mesh_instance)
	_rebuild_cone_mesh()

func _rebuild_cone_mesh() -> void:
	if not cone_mesh_instance:
		return

	var height := aim_range
	var radius := tan(deg_to_rad(cone_half_angle_deg)) * height
	var segments := 48

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var tip := Vector3.ZERO
	for i in range(segments):
		var a0 := (float(i) / segments) * TAU
		var a1 := (float(i + 1) / segments) * TAU
		var p0 := Vector3(cos(a0) * radius, sin(a0) * radius, -height)
		var p1 := Vector3(cos(a1) * radius, sin(a1) * radius, -height)

		st.add_vertex(tip)
		st.add_vertex(p0)
		st.add_vertex(p1)

	cone_mesh_instance.mesh = st.commit()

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
	
	anim_tree.mixer_applied.connect(_apply_bone_overrides)
	anim_tree.active = true

func _unhandled_input(event: InputEvent) -> void:
	# 1. Mausbewegung (übernimmt sofort die Ziel-Kreisscheibe vom HOTAS-Stick)
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		is_using_hotas_aim = false
		hotas_aim_velocity = Vector2.ZERO
		if current_weapon_mode == WeaponMode.AUTOCANNON:
			aim_disc_pos.y -= event.relative.y * mouse_aim_sensitivity
			_clamp_autocannon_aim()
		else:
			aim_disc_pos.x += event.relative.x * mouse_aim_sensitivity
			aim_disc_pos.y -= event.relative.y * mouse_aim_sensitivity
			if aim_disc_pos.length() > 1.0:
				aim_disc_pos = aim_disc_pos.normalized()
		time_since_mouse_move = 0.0

	# 2. Maustasten & Mausrad
	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if current_weapon_mode == WeaponMode.MISSILES:
					_try_fire_missiles()
			elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_weapon_mode(1)
			elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_cycle_weapon_mode(-1)
		elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# 3. Tastatur-Shortcuts
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			if abs(torso_yaw) > 0.001 or aim_disc_pos.length_squared() > 0.0001:
				is_centering_torso = true
		elif event.keycode == KEY_X:
			is_using_hotas_throttle = false
			throttle = 0.0

	# 4. HOTAS / Joypad Input-Map Actions (parallel zu Maus & Tastatur)
	if event.is_action_pressed("fire_weapon"):
		if current_weapon_mode == WeaponMode.MISSILES:
			_try_fire_missiles()
	elif event.is_action_pressed("cycle_weapon"):
		_cycle_weapon_mode(1)
	elif event.is_action_pressed("center_torso"):
		if abs(torso_yaw) > 0.001 or aim_disc_pos.length_squared() > 0.0001:
			is_centering_torso = true
	elif event.is_action_pressed("stop_mech"):
		is_using_hotas_throttle = false
		throttle = 0.0

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _physics_process(delta: float) -> void:
	if missile_cooldown_timer > 0.0:
		missile_cooldown_timer = maxf(missile_cooldown_timer - delta, 0.0)
	if autocannon_fire_timer > 0.0:
		autocannon_fire_timer = maxf(autocannon_fire_timer - delta, 0.0)

	if not is_on_floor():
		velocity += get_gravity() * delta

	# --- 1. SCHUBREGLER (Tastatur W/S und HOTAS-Hebel Vorwärts/Rückwärts parallel) ---
	var key_throttle := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		key_throttle += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		key_throttle -= 1.0

	var has_hotas_throttle := InputMap.has_action("throttle_forward") and InputMap.has_action("throttle_backward")
	var hotas_axis := Input.get_axis("throttle_backward", "throttle_forward") if has_hotas_throttle else 0.0

	if absf(key_throttle) > 0.01:
		# Tastatur W/S hat sofort Vorrang, wenn eine Taste gedrückt wird
		is_using_hotas_throttle = false
		var prev_throttle := throttle
		throttle = clampf(throttle + key_throttle * throttle_rate * delta, -max_reverse_ratio, 1.0)
		# Beim Durchqueren von 0.0 kurz einrasten, falls man nur anhalten wollte
		if (prev_throttle > 0.0 and throttle < 0.0) or (prev_throttle < 0.0 and throttle > 0.0):
			if absf(throttle) < throttle_zero_snap:
				throttle = 0.0
	elif use_hotas_absolute_throttle and has_hotas_throttle:
		# Schubhebel-Mitte (um 0.0) = Stopp | Nach vorne (> 0) = Vorwärts | Nach hinten (< 0) = Rückwärts
		var target_hotas_throttle := 0.0
		if absf(hotas_axis) > hotas_throttle_center_deadzone:
			var active_range := maxf(1.0 - hotas_throttle_center_deadzone, 0.001)
			var norm_val := (absf(hotas_axis) - hotas_throttle_center_deadzone) / active_range
			if hotas_axis > 0.0:
				target_hotas_throttle = norm_val
			else:
				target_hotas_throttle = -norm_val * max_reverse_ratio

		if absf(target_hotas_throttle - throttle) > 0.02 or is_using_hotas_throttle:
			is_using_hotas_throttle = true
			throttle = target_hotas_throttle
	elif has_hotas_throttle and absf(hotas_axis) > hotas_deadzone:
		# Falls use_hotas_absolute_throttle = false: Schubhebel wirkt wie W/S (inkrementell)
		is_using_hotas_throttle = true
		var prev_throttle := throttle
		throttle = clampf(throttle + hotas_axis * throttle_rate * delta, -max_reverse_ratio, 1.0)
		if (prev_throttle > 0.0 and throttle < 0.0) or (prev_throttle < 0.0 and throttle > 0.0):
			if absf(throttle) < throttle_zero_snap:
				throttle = 0.0

	# --- 2. BEIN-LENKUNG (A/D und HOTAS Ruderwippe/Pedale parallel) ---
	var turn_input := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		turn_input += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		turn_input -= 1.0

	if InputMap.has_action("turn_left") and InputMap.has_action("turn_right"):
		var hotas_turn := Input.get_axis("turn_right", "turn_left")
		if absf(hotas_turn) > hotas_deadzone:
			turn_input = hotas_turn

	if invert_turn_in_reverse and throttle < -0.01:
		turn_input = -turn_input

	# --- 3. TORSO-DREHUNG (Q/E und HOTAS Stick X/Twist parallel) ---
	var torso_input := 0.0
	if Input.is_key_pressed(KEY_Q):
		torso_input += 1.0
	if Input.is_key_pressed(KEY_E):
		torso_input -= 1.0

	if InputMap.has_action("torso_left") and InputMap.has_action("torso_right"):
		var hotas_torso := Input.get_axis("torso_right", "torso_left")
		if absf(hotas_torso) > hotas_deadzone:
			torso_input = hotas_torso

	if abs(torso_input) > 0.01:
		is_centering_torso = false
		var max_rad := deg_to_rad(max_torso_angle_deg)
		torso_yaw = clamp(torso_yaw + torso_input * torso_turn_speed * delta, -max_rad, max_rad)
	elif is_centering_torso:
		torso_yaw = move_toward(torso_yaw, 0.0, torso_center_speed * delta)
		aim_disc_pos = aim_disc_pos.move_toward(Vector2.ZERO, torso_center_speed * delta)
		if is_zero_approx(torso_yaw) and aim_disc_pos.is_zero_approx():
			torso_yaw = 0.0
			aim_disc_pos = Vector2.ZERO
			is_centering_torso = false

	# --- 4. ZIEL-KREISSCHEIBE (HOTAS-Stick binär/sanft & Maus parallel) ---
	if InputMap.has_action("aim_up") and InputMap.has_action("aim_down"):
		var raw_y := Input.get_axis("aim_down", "aim_up")
		var raw_x := Input.get_axis("aim_left", "aim_right") if (InputMap.has_action("aim_left") and InputMap.has_action("aim_right")) else 0.0

		# Nur den Zustand auswerten (Bewegung in Richtung ja/nein), unabhängig vom Auslenkungsbetrag
		var dir_x := 0.0
		if absf(raw_x) > hotas_deadzone:
			dir_x = signf(raw_x)

		var dir_y := 0.0
		if absf(raw_y) > hotas_deadzone:
			dir_y = signf(raw_y)

		var target_dir := Vector2(dir_x, dir_y)
		if target_dir.length_squared() > 1.0:
			target_dir = target_dir.normalized()

		if target_dir != Vector2.ZERO:
			is_using_hotas_aim = true
			is_centering_torso = false
			time_since_mouse_move = 0.0

		# Sanftes Beschleunigen und Abbremsen auf konstante Gleitgeschwindigkeit
		var desired_vel := target_dir * hotas_aim_speed
		hotas_aim_velocity = hotas_aim_velocity.lerp(desired_vel, clampf(hotas_aim_smoothing * delta, 0.0, 1.0))

		if hotas_aim_velocity.length_squared() > 0.00001:
			if current_weapon_mode == WeaponMode.AUTOCANNON:
				aim_disc_pos.y += hotas_aim_velocity.y * delta
				_clamp_autocannon_aim()
			else:
				aim_disc_pos = (aim_disc_pos + hotas_aim_velocity * delta).limit_length(1.0)
		elif target_dir == Vector2.ZERO:
			hotas_aim_velocity = Vector2.ZERO

	time_since_mouse_move += delta
	var allow_auto_return := (not is_using_hotas_aim) or hotas_aim_auto_center
	if allow_auto_return and current_weapon_mode == WeaponMode.MISSILES and aim_return_speed > 0.0 and time_since_mouse_move >= aim_return_delay and aim_disc_pos.length_squared() > 0.0:
		aim_disc_pos = aim_disc_pos.lerp(Vector2.ZERO, aim_return_speed * delta)
		if aim_disc_pos.length() < 0.002:
			aim_disc_pos = Vector2.ZERO

	# Blend-Gewicht (0..1) für die direkte Ziel-Ausrichtung der Unterarme im Schnellfeuer-Modus
	var target_aim_weight := 1.0 if current_weapon_mode == WeaponMode.AUTOCANNON else 0.0
	forearm_aim_weight = move_toward(forearm_aim_weight, target_aim_weight, forearm_aim_blend_speed * delta)

	if abs(turn_input) > 0.01:
		rotate_y(turn_input * turn_speed * delta)

	var desired_speed := throttle * max_speed
	var target_velocity := -transform.basis.z * desired_speed
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()
	_update_camera()
	_update_animation_tree(delta, turn_input)
	_update_hud_telemetry(delta)

	# Dauerfeuer der Schnellfeuerkanone bei gedrückter linker Maustaste ODER HOTAS-Trigger
	var trigger_held := (
		(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		or Input.is_action_pressed("fire_weapon")
	)

	if (
		current_weapon_mode == WeaponMode.AUTOCANNON
		and trigger_held
		and autocannon_fire_timer <= 0.0
		and forearm_aim_weight >= 0.75
	):
		_fire_autocannon_round()

	_update_autocannon_shells(delta)

func _get_drone_root(obj: Object) -> Node3D:
	if not obj is Node:
		return null
	var current: Node = obj
	while current:
		if current.is_in_group("target_drones") or current.get_class() == "TargetDrone" or "TargetDrone" in current.name or "Drone" in current.name:
			return current as Node3D
		current = current.get_parent()
	return null

func _find_drone_along_aim_ray(aim_origin: Vector3, aim_dir: Vector3, cone_forward: Vector3, max_dist: float) -> Node3D:
	var space_state := get_world_3d().direct_space_state

	# 1. Direkter Treffer auf dem Zielstrahl hat immer höchste Priorität
	var aim_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_origin + aim_dir * max_dist)
	aim_query.exclude = [get_rid()]
	aim_query.hit_back_faces = true
	var hit := space_state.intersect_ray(aim_query)
	if hit:
		var direct_drone := _get_drone_root(hit.get("collider"))
		if direct_drone != null:
			return direct_drone

	# 2. Winkel-Toleranzbereich (LOCK_TOLERANCE_ANGLE_DEG) um den Zielstrahl prüfen
	var best_drone: Node3D = null
	var best_cos := cos(deg_to_rad(LOCK_TOLERANCE_ANGLE_DEG))
	var cos_cone := cos(deg_to_rad(cone_half_angle_deg))

	for node in get_tree().get_nodes_in_group("target_drones"):
		var drone := node as Node3D
		if not is_instance_valid(drone) or not drone.is_inside_tree() or not drone.visible:
			continue
		if "is_destroyed" in drone and drone.get("is_destroyed"):
			continue

		var to_drone := drone.global_position - aim_origin
		var dist := to_drone.length()
		if dist < 0.2 or dist > max_dist:
			continue

		var dir_to_drone := to_drone / dist

		# Drohne muss innerhalb des allgemeinen 30°-Kegels liegen
		if cone_forward.dot(dir_to_drone) < cos_cone:
			continue

		# Winkelabweichung zwischen Zielstrahl (aim_dir) und Drohne prüfen
		var aim_cos := aim_dir.dot(dir_to_drone)
		if aim_cos >= best_cos:
			# Sichtlinie prüfen, damit nicht durch Hindernisse hindurch gelockt wird
			var los_query := PhysicsRayQueryParameters3D.create(aim_origin, drone.global_position)
			los_query.exclude = [get_rid()]
			var los_hit := space_state.intersect_ray(los_query)
			if not los_hit or _get_drone_root(los_hit.get("collider")) == drone:
				best_cos = aim_cos
				best_drone = drone

	return best_drone

func _is_target_still_valid_in_cone(target: Node3D, aim_origin: Vector3, cone_forward: Vector3) -> bool:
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
	var cos_limit := cos(deg_to_rad(cone_half_angle_deg))
	return cone_forward.dot(to_target / dist) >= cos_limit

func _update_hud_telemetry(delta: float) -> void:
	if not hud:
		return

	var signed_speed := velocity.dot(-transform.basis.z)
	var aim_screen_pos := Vector2(-1.0, -1.0)
	var aim_dist := -1.0
	var detected_drone: Node3D = null
	var lock_enabled := (current_weapon_mode == WeaponMode.MISSILES)

	var head_basis := global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var plane_normal_forward := -head_basis.z
	var plane_right := head_basis.x
	var plane_up := Vector3.UP

	var aim_origin := global_position + Vector3.UP * head_height + plane_normal_forward * 0.35

	if cone_mesh_instance:
		cone_mesh_instance.visible = show_aim_cone
		cone_mesh_instance.global_position = aim_origin
		cone_mesh_instance.global_transform.basis = head_basis

	if camera:
		var space_state := get_world_3d().direct_space_state

		# 1. Entfernung der vertikalen Ebene über den Mittelstrahl bestimmen
		var center_end := aim_origin + plane_normal_forward * aim_range
		var center_query := PhysicsRayQueryParameters3D.create(aim_origin, center_end)
		center_query.exclude = [get_rid()]
		var center_hit := space_state.intersect_ray(center_query)
		var plane_dist := aim_origin.distance_to(center_hit["position"]) if center_hit else aim_range

		# 2. Schnittkreis-Radius r = d * tan(30°) auf dieser vertikalen Ebene berechnen
		var disc_radius := plane_dist * tan(deg_to_rad(cone_half_angle_deg))
		var plane_center := aim_origin + plane_normal_forward * plane_dist

		# 3. Gewünschter Punkt auf der vertikalen Kreisscheibe (innerhalb r)
		var disc_point := plane_center + (plane_right * aim_disc_pos.x + plane_up * aim_disc_pos.y) * disc_radius
		var aim_dir := (disc_point - aim_origin).normalized()
		var aim_end := aim_origin + aim_dir * aim_range

		# 4. Zielstrahl durch diesen Kreisscheiben-Punkt schießen
		var aim_query := PhysicsRayQueryParameters3D.create(aim_origin, aim_end)
		aim_query.exclude = [get_rid()]
		var hit := space_state.intersect_ray(aim_query)

		var target_world_pos := disc_point
		if hit:
			target_world_pos = hit["position"]
			aim_dist = aim_origin.distance_to(target_world_pos)
		else:
			aim_dist = plane_dist

		if lock_enabled:
			detected_drone = _find_drone_along_aim_ray(aim_origin, aim_dir, plane_normal_forward, aim_range)
			if detected_drone != null and not hit:
				target_world_pos = detected_drone.global_position
				aim_dist = aim_origin.distance_to(target_world_pos)

		current_target_world_pos = target_world_pos

		if not camera.is_position_behind(target_world_pos):
			aim_screen_pos = camera.unproject_position(target_world_pos)

	if not lock_enabled:
		locked_target = null
		hovered_drone = null
		lock_progress = 0.0
	else:
		# 5. Bestehenden Lock prüfen: bleibt erhalten, solange die Drohne gültig und im 30°-Bereich ist
		if is_instance_valid(locked_target):
			if not _is_target_still_valid_in_cone(locked_target, aim_origin, plane_normal_forward):
				locked_target = null
				lock_progress = 0.0

		# 6. Neuen Lock aufbauen (falls noch keine Drohne gelockt ist oder eine andere anvisiert wird)
		if detected_drone != null:
			if detected_drone != locked_target:
				if detected_drone != hovered_drone:
					hovered_drone = detected_drone
					lock_progress = 0.0
				var step := delta / maxf(lock_on_time, 0.01)
				lock_progress = minf(lock_progress + step, 1.0)
				if lock_progress >= 1.0:
					locked_target = hovered_drone
					hovered_drone = null
		else:
			hovered_drone = null
			# Nur unvollständigen Fortschritt abbauen; ein bereits abgeschlossener Lock (locked_target) bleibt bestehen!
			if not is_instance_valid(locked_target):
				lock_progress = maxf(lock_progress - lock_decay_rate * delta, 0.0)

	is_aiming_at_drone = lock_enabled and is_instance_valid(locked_target)
	if is_aiming_at_drone:
		lock_progress = 1.0

	# Bildschirmposition der gelockten Drohne für das rote Ziel-Dreieck berechnen
	var locked_screen_pos := Vector2(-1.0, -1.0)
	if camera and is_aiming_at_drone:
		if not camera.is_position_behind(locked_target.global_position):
			locked_screen_pos = camera.unproject_position(locked_target.global_position)

	if cone_material:
		cone_material.albedo_color = Color(1.0, 0.2, 0.2, 0.22) if is_aiming_at_drone else Color(0.15, 0.95, 0.55, 0.14)

	if hud.has_method("set_lock_progress"):
		hud.set_lock_progress(lock_progress)
	if hud.has_method("set_locked_target_screen_pos"):
		hud.set_locked_target_screen_pos(locked_screen_pos)
	if hud.has_method("set_target_locked"):
		hud.set_target_locked(is_aiming_at_drone)
	elif "target_locked" in hud:
		hud.set("target_locked", is_aiming_at_drone)

	if hud.has_method("set_missile_status"):
		var cd_ratio := 1.0 - (missile_cooldown_timer / maxf(missile_cooldown, 0.01))
		hud.set_missile_status(cd_ratio, is_aiming_at_drone, is_firing_salvo)

	hud.update_telemetry(rotation.y, torso_yaw, max_torso_angle_deg, signed_speed, max_speed, aim_screen_pos, aim_dist)

# --- SCHNELLFEUERKANONE ---
func _fire_autocannon_round() -> void:
	autocannon_fire_timer = 1.0 / maxf(autocannon_fire_rate, 0.1)

	var bone_idx := forearm_l_bone_idx if autocannon_next_left else forearm_r_bone_idx
	autocannon_next_left = not autocannon_next_left

	var head_basis := global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var torso_forward := -head_basis.z
	var torso_right := head_basis.x

	var spawn_pos := global_position + Vector3.UP * (head_height - 0.35) + torso_right * (-0.38 if not autocannon_next_left else 0.38) + torso_forward * 0.45
	var shoot_dir := torso_forward

	if skeleton and bone_idx != -1:
		var bone_global := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
		var arm_dir := (-bone_global.basis.y).normalized()
		spawn_pos = bone_global.origin + arm_dir * forearm_muzzle_offset
		shoot_dir = arm_dir

	if autocannon_spread_deg > 0.0:
		var spread_rad := deg_to_rad(autocannon_spread_deg)
		var rand_yaw := randf_range(-spread_rad, spread_rad)
		var rand_pitch := randf_range(-spread_rad, spread_rad)
		shoot_dir = (shoot_dir + torso_right * rand_yaw + Vector3.UP * rand_pitch).normalized()

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = shell_mesh
	mesh_inst.material_override = shell_material
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(mesh_inst)
	mesh_inst.global_position = spawn_pos
	_orient_tracer_mesh(mesh_inst, spawn_pos, shoot_dir)

	active_autocannon_shells.append({
		"node": mesh_inst,
		"pos": spawn_pos,
		"dir": shoot_dir,
		"traveled": 0.0
	})

func _orient_tracer_mesh(mesh_inst: MeshInstance3D, origin: Vector3, dir: Vector3) -> void:
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	mesh_inst.look_at(origin + dir, up_ref)
	mesh_inst.rotate_object_local(Vector3.RIGHT, PI * 0.5)

func _update_autocannon_shells(delta: float) -> void:
	if active_autocannon_shells.is_empty():
		return

	var space_state := get_world_3d().direct_space_state
	var max_dist := aim_range * 1.25

	for i in range(active_autocannon_shells.size() - 1, -1, -1):
		var shell := active_autocannon_shells[i]
		var mesh_inst: MeshInstance3D = shell["node"]
		if not is_instance_valid(mesh_inst):
			active_autocannon_shells.remove_at(i)
			continue

		var pos: Vector3 = shell["pos"]
		var dir: Vector3 = shell["dir"]
		var step_dist := autocannon_projectile_speed * delta
		var next_pos := pos + dir * step_dist

		var query := PhysicsRayQueryParameters3D.create(pos, next_pos)
		query.exclude = [get_rid()]
		query.hit_back_faces = true
		var hit := space_state.intersect_ray(query)

		if hit:
			var collider: Object = hit.get("collider")
			var drone := _get_drone_root(collider)
			if drone != null:
				_apply_autocannon_damage(drone, hit.get("position", next_pos))
			elif collider and collider.has_method("take_damage"):
				collider.call("take_damage", autocannon_damage)
			mesh_inst.queue_free()
			active_autocannon_shells.remove_at(i)
			continue

		shell["pos"] = next_pos
		shell["traveled"] += step_dist
		if shell["traveled"] >= max_dist:
			mesh_inst.queue_free()
			active_autocannon_shells.remove_at(i)
		else:
			mesh_inst.global_position = next_pos

func _apply_autocannon_damage(drone: Node3D, hit_pos: Vector3) -> void:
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
# --------------------------

func _try_fire_missiles() -> void:
	if is_firing_salvo or missile_cooldown_timer > 0.0:
		return
	if require_lock_to_fire and not is_instance_valid(locked_target):
		return

	var target_to_fire_at := locked_target
	
	# Lock nach dem Abschuss sofort aufheben, sodass neu aufgeschaltet werden muss
	locked_target = null
	hovered_drone = null
	lock_progress = 0.0
	is_aiming_at_drone = false

	_fire_missile_salvo(target_to_fire_at)

func _fire_missile_salvo(target_node: Node3D) -> void:
	is_firing_salvo = true
	missile_cooldown_timer = missile_cooldown

	for i in range(missile_salvo_count):
		if not is_inside_tree():
			break

		var head_basis := global_transform.basis.rotated(Vector3.UP, torso_yaw)
		var forward := -head_basis.z
		var right := head_basis.x

		# Abwechselnd linker/rechter Schulter-Werfer am Oberkörper
		var side := -1.0 if (i % 2 == 0) else 1.0
		var spawn_pos := global_position + Vector3.UP * (head_height + 0.12) + right * (side * 0.42) + forward * 0.25

		# Leichter Fächer-Winkel nach oben/außen für den typischen Salven-Look
		var spread_yaw := side * randf_range(0.08, 0.22)
		var spread_pitch := randf_range(0.12, 0.26)
		var launch_dir := (forward + right * spread_yaw + Vector3.UP * spread_pitch).normalized()

		var missile := HomingMissileScript.new()
		get_parent().add_child(missile)
		missile.global_position = spawn_pos
		missile.look_at(spawn_pos + launch_dir, Vector3.UP)
		missile.setup(target_node, get_rid(), missile_damage, missile_speed, missile_turn_rate, launch_dir)

		if i < missile_salvo_count - 1:
			await get_tree().create_timer(missile_salvo_interval).timeout

	is_firing_salvo = false

func _update_camera() -> void:
	camera_pivot.rotation.y = torso_yaw
	camera_pivot.rotation.x = clamp(
		deg_to_rad(camera_default_pitch_deg),
		deg_to_rad(-55),
		deg_to_rad(55)
	)

func _update_animation_tree(delta: float, turn_input: float) -> void:
	if not anim_tree:
		return

	var forward_dir := -transform.basis.z
	var signed_speed := velocity.dot(forward_dir)
	var horizontal_speed := absf(signed_speed)
	var speed_fraction := clampf(horizontal_speed / max_speed, 0.0, 1.0)
	var move_sign := signf(signed_speed)

	# 1. BlendSpace1D: Bereits ab min_walk_blend auf +/-1.0 gehen, damit die volle Schrittweite aktiv ist
	var raw_blend := 0.0
	if speed_fraction > 0.005:
		raw_blend = move_sign * clampf(speed_fraction / min_walk_blend, 0.0, 1.0)

	current_move_blend = lerpf(current_move_blend, raw_blend, blend_smoothness * delta)
	if absf(current_move_blend) < 0.005 and raw_blend == 0.0:
		current_move_blend = 0.0

	anim_tree.set("parameters/Locomotion/blend_position", current_move_blend)

	# 2. Drehen auf der Stelle
	var is_turning_in_place := absf(turn_input) > 0.01 and horizontal_speed < 0.15
	var target_turn_blend := 1.0 if is_turning_in_place else 0.0
	current_turn_blend = lerpf(current_turn_blend, target_turn_blend, blend_smoothness * delta)
	if absf(current_turn_blend) < 0.005 and target_turn_blend == 0.0:
		current_turn_blend = 0.0

	if turn_anim_name != "":
		anim_tree.set("parameters/TurnBlend/blend_amount", current_turn_blend)

	# 3. SpeedScale exakt an Bodengeschwindigkeit + aktiven Blend anpassen (verhindert Foot Sliding)
	if horizontal_speed > 0.02:
		var base_anim_speed := stride_length / RUN_LOOP_DURATION
		var effective_blend := maxf(absf(current_move_blend), min_walk_blend)
		var synced_scale := (horizontal_speed / base_anim_speed) / effective_blend
		anim_tree.set("parameters/SpeedScale/scale", clampf(synced_scale, 0.1, 3.0))
	elif current_turn_blend > 0.1:
		anim_tree.set("parameters/SpeedScale/scale", turn_anim_speed)
	else:
		anim_tree.set("parameters/SpeedScale/scale", 1.0)

func _apply_bone_overrides() -> void:
	if not skeleton:
		return

	if spine_bone_idx != -1:
		var anim_rot := skeleton.get_bone_pose_rotation(spine_bone_idx)
		var twist_rot := Quaternion(Vector3.UP, torso_yaw)
		skeleton.set_bone_pose_rotation(spine_bone_idx, twist_rot * anim_rot)

	if forearm_aim_weight > 0.001 and current_target_world_pos != Vector3.ZERO:
		_aim_forearm_bone_at_target(forearm_l_bone_idx, current_target_world_pos, forearm_aim_weight)
		_aim_forearm_bone_at_target(forearm_r_bone_idx, current_target_world_pos, forearm_aim_weight)

func _aim_forearm_bone_at_target(bone_idx: int, world_target: Vector3, weight: float) -> void:
	if bone_idx == -1:
		return

	var bone_global := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
	var head_basis := global_transform.basis.rotated(Vector3.UP, torso_yaw)
	var torso_forward := -head_basis.z

	# Neigungswinkel der Unterarme direkt vom Kegel-Fadenkreuz (aim_disc_pos.y) ableiten
	# und exakt auf [-forearm_max_down_angle_deg, +forearm_max_up_angle_deg] begrenzen
	var raw_pitch := atan(aim_disc_pos.y * tan(deg_to_rad(cone_half_angle_deg)))
	var clamped_pitch := clampf(
		raw_pitch,
		-deg_to_rad(forearm_max_down_angle_deg),
		deg_to_rad(forearm_max_up_angle_deg)
	)

	# Horizontale Konvergenz auf das Ziel beibehalten, vertikale Neigung strikt aus clamped_pitch
	var to_target := world_target - bone_global.origin
	var horiz_to_target := Vector3(to_target.x, 0.0, to_target.z)
	var horiz_dir := torso_forward
	if horiz_to_target.length_squared() > 0.0001 and horiz_to_target.dot(torso_forward) > 0.0:
		horiz_dir = horiz_to_target.normalized()

	var desired_dir := (horiz_dir * cos(clamped_pitch) + Vector3.UP * sin(clamped_pitch)).normalized()

	# Lokale -Y Achse des Unterarms im Blender-Rig zeigt entlang des Unterarms zur Mündung
	var current_arm_dir := (-bone_global.basis.y).normalized()
	var rot_delta := Quaternion(current_arm_dir, desired_dir)
	var desired_basis := (Basis(rot_delta) * bone_global.basis).orthonormalized()

	var parent_idx := skeleton.get_bone_parent(bone_idx)
	var parent_global_basis := skeleton.global_transform.basis
	if parent_idx != -1:
		parent_global_basis = (skeleton.global_transform * skeleton.get_bone_global_pose(parent_idx)).basis

	var desired_local_rot := (parent_global_basis.inverse() * desired_basis).get_rotation_quaternion()
	var anim_local_rot := skeleton.get_bone_pose_rotation(bone_idx)
	skeleton.set_bone_pose_rotation(bone_idx, anim_local_rot.slerp(desired_local_rot, weight))
