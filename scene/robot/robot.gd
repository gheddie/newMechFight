extends CharacterBody3D

@export_group("Bewegung")
@export var max_speed: float = 2.0 ## Maximale Laufgeschwindigkeit (m/s)
@export var acceleration: float = 8.0 ## Beschleunigung beim Anlaufen
@export var turn_speed: float = 2.2 ## Drehgeschwindigkeit der Beine (rad/s)

@export_group("Animations-Kalibrierung")
## Strecke in Metern, die der Mech bei EINEM vollen Run-loop (1,6s) zurücklegt.
## Passe diesen Wert im Playground an, bis die Füße nicht mehr rutschen!
@export_range(0.2, 5.0, 0.05) var stride_length: float = 1.6

@export_group("Kamera")
@export var mouse_sensitivity: float = 0.003

# Konstante Dauer deines Run-loops aus der glTF-Datei (1,6 Sekunden)
const RUN_LOOP_DURATION: float = 1.6

@onready var mech_model: Node3D = $Mech_v5
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D

var anim_player: AnimationPlayer
var idle_anim_name: String = ""
var run_anim_name: String = ""

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())
	
	# Sucht nach jedem Node der Klasse AnimationPlayer (unabhängig vom Node-Namen)
	var players := mech_model.find_children("*", "AnimationPlayer", true, false)
	if players.size() > 0:
		anim_player = players[0]
		_detect_animations()
	else:
		push_error("Kein AnimationPlayer in Mech_v5 gefunden!")

func _detect_animations() -> void:
	var anims := anim_player.get_animation_list()
	print("Verfügbare Animationen im Mech: ", anims)
	
	# Godot 4 entfernt beim Import oft das '-loop' aus dem Namen und setzt den Loop-Modus intern.
	# Diese Schleife findet sowohl "Idle" als auch "Idle-loop" (und "Run" / "Run-loop").
	for anim_name in anims:
		var lower := anim_name.to_lower()
		if "idle" in lower:
			idle_anim_name = anim_name
		elif "run" in lower or "walk" in lower:
			run_anim_name = anim_name
	
	# Fallback, falls die Namen ganz anders lauten
	if idle_anim_name == "" and anims.size() > 0:
		idle_anim_name = anims[0]
	if run_anim_name == "" and anims.size() > 1:
		run_anim_name = anims[1]
		
	if idle_anim_name != "":
		var anim_res := anim_player.get_animation(idle_anim_name)
		if anim_res:
			anim_res.loop_mode = Animation.LOOP_LINEAR
		anim_player.play(idle_anim_name)
		
	if run_anim_name != "":
		var anim_res := anim_player.get_animation(run_anim_name)
		if anim_res:
			anim_res.loop_mode = Animation.LOOP_LINEAR

func _unhandled_input(event: InputEvent) -> void:
	# Kamera-Steuerung per Maus
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_pivot.rotate_y(-event.relative.x * mouse_sensitivity)
		camera_pivot.rotation.x = clamp(
			camera_pivot.rotation.x - event.relative.y * mouse_sensitivity,
			deg_to_rad(-45),
			deg_to_rad(60)
		)

	# Mauszeiger mit ESC freigeben / per Klick wieder fangen
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	# 1. Schwerkraft
	if not is_on_floor():
		velocity += get_gravity() * delta

	# 2. Eingaben (Pfeiltasten / Standard-Actions ui_up, ui_down, ui_left, ui_right)
	var forward_input := Input.get_axis("ui_down", "ui_up")
	var turn_input := Input.get_axis("ui_right", "ui_left")

	# 3. Beine / Chassis drehen (Panzer-Steuerung)
	if abs(turn_input) > 0.01:
		rotate_y(turn_input * turn_speed * delta)

	# 4. Vorwärts- / Rückwärtsbewegung berechnen
	var target_velocity := -transform.basis.z * (forward_input * max_speed)
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()

	# 5. Animation an tatsächliche Bodengeschwindigkeit anpassen
	_update_animation(forward_input)

func _update_animation(forward_input: float) -> void:
	if not anim_player or run_anim_name == "" or idle_anim_name == "":
		return

	var horizontal_speed := Vector2(velocity.x, velocity.z).length()

	if horizontal_speed > 0.1:
		if anim_player.current_animation != run_anim_name:
			anim_player.play(run_anim_name, 0.2)

		# Berechnet die exakte Abspielgeschwindigkeit, damit die Füße am Boden haften:
		# Normale Geschwindigkeit der Animation = stride_length / 1.6s
		var base_anim_speed := stride_length / RUN_LOOP_DURATION
		var speed_ratio := horizontal_speed / base_anim_speed

		# Rückwärtslaufen spielt die Animation rückwärts ab
		var direction_sign := -1.0 if forward_input < 0.0 else 1.0
		anim_player.speed_scale = speed_ratio * direction_sign
	else:
		if anim_player.current_animation != idle_anim_name:
			anim_player.play(idle_anim_name, 0.25)
		anim_player.speed_scale = 1.0
