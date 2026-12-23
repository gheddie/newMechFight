class_name MechWeapons
extends Node

signal weapon_fired(weapon: MechWeapon, projectile: Node3D)

const VfxBoostScene: PackedScene = preload("res://scene/asset/booster/vfx_boost.tscn")

@export_group("Zielsuchende Raketen (LRM)")
@export var missile_salvo_count: int = 4
@export var missile_salvo_interval: float = 0.09
@export var missile_cooldown: float = 2.2
@export var missile_damage: float = 35.0
@export var missile_speed: float = 22.0
@export var missile_turn_rate: float = 6.5
@export var missile_salvo_heat: float = 18.0
@export var require_lock_to_fire: bool = true

@export_group("Schnellfeuerkanone (Unterarme)")
@export var forearm_aim_blend_speed: float = 12.0
@export_range(0.0, 85.0, 1.0) var forearm_max_up_angle_deg: float = 30.0
@export_range(0.0, 85.0, 1.0) var forearm_max_down_angle_deg: float = 30.0
@export var autocannon_fire_rate: float = 9.0
@export var autocannon_damage: float = 18.0
@export var autocannon_projectile_speed: float = 75.0
@export var autocannon_spread_deg: float = 1.2
@export var forearm_muzzle_offset: float = 0.34

@export_group("Schrotkanone (Unterarme)")
@export var shotgun_pellet_count: int = 8
@export var shotgun_damage_per_pellet: float = 12.0
@export var shotgun_cooldown: float = 2.8
@export var shotgun_spread_deg: float = 6.5
@export var shotgun_max_distance: float = 24.0
@export var shotgun_heat: float = 16.0

@export_group("Raketen-Antriebs-VFX")
@export var rocket_boost_offset: Vector3 = Vector3(0.0, 0.0, 0.22)
@export var rocket_boost_scale: float = 0.15

var loadout: Array[MechWeapon] = []
var active_index: int = 0
var forearm_aim_weight: float = 0.0
var weapon_ui_layer: CanvasLayer
var weapon_slot_panels: Array[PanelContainer] = []
var weapon_cooldown_bars: Array[ProgressBar] = []

func setup(owner_body: CharacterBody3D) -> void:
	for existing in loadout:
		if is_instance_valid(existing):
			existing.queue_free()
	loadout.clear()

	var missiles := MissileLauncherWeapon.new()
	missiles.name = "MissileLauncher"
	missiles.salvo_count = missile_salvo_count
	missiles.salvo_interval = missile_salvo_interval
	missiles.cooldown = missile_cooldown
	missiles.damage = missile_damage
	missiles.projectile_speed = missile_speed
	missiles.turn_rate = missile_turn_rate
	missiles.heat_per_shot = missile_salvo_heat
	missiles.requires_lock = require_lock_to_fire

	var autocannon := AutocannonWeapon.new()
	autocannon.name = "Autocannon"
	autocannon.fire_rate = autocannon_fire_rate
	autocannon.damage = autocannon_damage
	autocannon.projectile_speed = autocannon_projectile_speed
	autocannon.spread_deg = autocannon_spread_deg
	autocannon.forearm_muzzle_offset = forearm_muzzle_offset

	var shotgun := ShotgunWeapon.new()
	shotgun.name = "Shotgun"
	shotgun.pellet_count = shotgun_pellet_count
	shotgun.damage_per_pellet = shotgun_damage_per_pellet
	shotgun.cooldown = shotgun_cooldown
	shotgun.spread_deg = shotgun_spread_deg
	shotgun.max_pellet_distance = shotgun_max_distance
	shotgun.heat_per_shot = shotgun_heat
	shotgun.forearm_muzzle_offset = forearm_muzzle_offset

	for weapon in [missiles, autocannon, shotgun]:
		add_child(weapon)
		weapon.setup(owner_body)
		weapon.fired.connect(func(proj: Node3D):
			if weapon.is_rocket_propelled() and is_instance_valid(proj):
				_attach_rocket_boost(proj)
			weapon_fired.emit(weapon, proj)
		)
		loadout.append(weapon)

	active_index = 0
	_setup_weapon_mode_ui(owner_body)

func _attach_rocket_boost(projectile: Node3D) -> void:
	if VfxBoostScene == null:
		return
	var boost := VfxBoostScene.instantiate() as Node3D
	if not boost:
		return
	boost.name = "RocketBoostVFX"
	boost.position = rocket_boost_offset
	boost.scale = Vector3.ONE * rocket_boost_scale
	var boost_light := boost.get_node_or_null("boost_light") as OmniLight3D
	if boost_light:
		boost_light.shadow_enabled = false
	projectile.add_child(boost)

func get_active_weapon() -> MechWeapon:
	if loadout.is_empty():
		return null
	return loadout[clampi(active_index, 0, loadout.size() - 1)]

func get_weapon_by_class(weapon_script: Script) -> MechWeapon:
	for weapon in loadout:
		if weapon.get_script() == weapon_script:
			return weapon
	return null

func tick(delta: float, owner_body: CharacterBody3D, max_range: float) -> void:
	for i in range(loadout.size()):
		var weapon := loadout[i]
		weapon.tick(delta, owner_body, max_range)
		if i < weapon_cooldown_bars.size() and is_instance_valid(weapon_cooldown_bars[i]):
			weapon_cooldown_bars[i].value = 0.0 if weapon.is_firing_sequence else weapon.get_cooldown_ratio()
	var active := get_active_weapon()
	var target_weight := active.aim_blend_target if active else 0.0
	forearm_aim_weight = move_toward(forearm_aim_weight, target_weight, forearm_aim_blend_speed * delta)

func cycle_weapon(step: int) -> MechWeapon:
	if loadout.is_empty():
		return null
	active_index = posmod(active_index + step, loadout.size())
	_update_weapon_mode_ui()
	return get_active_weapon()

func select_weapon(weapon: MechWeapon) -> void:
	var idx := loadout.find(weapon)
	if idx != -1 and idx != active_index:
		active_index = idx
		_update_weapon_mode_ui()

func try_fire_active(context: Dictionary) -> bool:
	var active := get_active_weapon()
	if not active:
		return false
	var enriched := context.duplicate()
	enriched["forearm_aim_weight"] = forearm_aim_weight
	return active.try_fire(enriched)

func _setup_weapon_mode_ui(owner_node: Node) -> void:
	weapon_ui_layer = CanvasLayer.new()
	weapon_ui_layer.name = "WeaponModeUI"
	weapon_ui_layer.layer = 5
	owner_node.add_child(weapon_ui_layer)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_END
	hbox.add_theme_constant_override("separation", 10)
	hbox.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hbox.offset_top = 18.0
	hbox.offset_right = -18.0
	hbox.offset_left = -200.0
	hbox.offset_bottom = 82.0
	hbox.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_ui_layer.add_child(hbox)

	weapon_slot_panels.clear()
	weapon_cooldown_bars.clear()
	for i in range(loadout.size()):
		var slot_box := VBoxContainer.new()
		slot_box.add_theme_constant_override("separation", 4)
		slot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(52, 52)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var icon := Control.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.draw.connect(_draw_weapon_icon.bind(icon, i))
		panel.add_child(icon)
		slot_box.add_child(panel)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = 1.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(52, 6)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var bg_style := StyleBoxFlat.new()
		bg_style.bg_color = Color(0.05, 0.08, 0.12, 0.75)
		bg_style.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("background", bg_style)

		var fill_style := StyleBoxFlat.new()
		fill_style.bg_color = Color(0.35, 0.9, 1.0, 0.95)
		fill_style.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("fill", fill_style)

		slot_box.add_child(bar)
		hbox.add_child(slot_box)
		weapon_slot_panels.append(panel)
		weapon_cooldown_bars.append(bar)

	_update_weapon_mode_ui()

func _draw_weapon_icon(ctrl: Control, idx: int) -> void:
	if idx < 0 or idx >= loadout.size():
		return
	var col := Color(0.95, 0.98, 1.0) if active_index == idx else Color(0.65, 0.72, 0.78)
	loadout[idx].draw_icon(ctrl, col)

func _update_weapon_mode_ui() -> void:
	for i in range(weapon_slot_panels.size()):
		var panel := weapon_slot_panels[i]
		var is_selected := (i == active_index)
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(6)
		style.set_border_width_all(2)
		style.bg_color = Color(0.12, 0.48, 0.65, 0.85) if is_selected else Color(0.08, 0.1, 0.14, 0.55)
		style.border_color = Color(0.35, 0.9, 1.0, 1.0) if is_selected else Color(0.3, 0.35, 0.42, 0.7)
		panel.add_theme_stylebox_override("panel", style)
		if panel.get_child_count() > 0:
			(panel.get_child(0) as Control).queue_redraw()
