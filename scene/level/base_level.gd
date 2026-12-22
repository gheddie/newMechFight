extends Node3D
class_name BaseLevel

var _level_ended: bool = false
var _end_ui_layer: CanvasLayer = null
var _registered_enemies: Array[Node] = []
var _had_enemies: bool = false

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	register_existing_enemies()

func register_existing_enemies(root: Node = self) -> void:
	for child in root.get_children():
		if _is_enemy_node(child):
			register_enemy(child)
		register_existing_enemies(child)

func register_enemy(enemy: Node) -> void:
	if not is_instance_valid(enemy) or _registered_enemies.has(enemy):
		return
	_registered_enemies.append(enemy)
	_had_enemies = true
	var exit_callable := unregister_enemy.bind(enemy)
	if not enemy.tree_exiting.is_connected(exit_callable):
		enemy.tree_exiting.connect(exit_callable, CONNECT_ONE_SHOT)

func unregister_enemy(enemy: Node) -> void:
	if not _registered_enemies.has(enemy):
		return
	_registered_enemies.erase(enemy)
	if _had_enemies and _registered_enemies.is_empty() and not _level_ended and is_inside_tree():
		suceed_level()

func _is_enemy_node(node: Node) -> bool:
	if node == self or node.is_in_group("player"):
		return false
	return node is CombatEntity or node.is_in_group("target_drones") or node.is_in_group("enemies")

func _fail_level() -> void:
	_show_end_overlay("MECH ZERSTÖRT", Color(1.0, 0.25, 0.22, 1.0))

func suceed_level() -> void:
	_suceed_level()

func _suceed_level() -> void:
	_show_end_overlay("Erfolg", Color(0.25, 1.0, 0.45, 1.0))

func _show_end_overlay(title_text: String, title_color: Color) -> void:
	if _level_ended:
		return
	_level_ended = true

	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_end_ui_layer = CanvasLayer.new()
	_end_ui_layer.name = "EndOverlay"
	_end_ui_layer.layer = 20
	_end_ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_end_ui_layer)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.02, 0.02, 0.68)
	_end_ui_layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", title_color)
	box.add_child(title)

	var restart_button := Button.new()
	restart_button.text = "Neu starten"
	restart_button.custom_minimum_size = Vector2(200.0, 44.0)
	restart_button.pressed.connect(_on_restart_pressed)
	box.add_child(restart_button)
	restart_button.grab_focus()

	get_tree().paused = true

func _on_restart_pressed() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().reload_current_scene()
