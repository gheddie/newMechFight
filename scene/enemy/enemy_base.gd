extends CharacterBody3D
class_name EnemyBase

signal hit_received(damage: float, current_hp: float, max_hp: float)
signal destroyed(enemy: Node3D)

enum EnemyCategory {
	AIR,
	GROUND,
	TURRET
}

@export_group("Lebenspunkte & Treffer")
@export var max_hp: float = 100.0
@export var hit_flash_duration: float = 0.12
@export var health_bar_height_offset: float = 0.65 ## Höhe des Lebensbalkens über dem Gegner (in Metern)
@export var show_health_bar_when_full: bool = true ## Zeigt den Lebensbalken auch bei 100% HP an

@export_group("Gegner-Kategorie & Zielsuche")
@export var enemy_category: EnemyCategory = EnemyCategory.GROUND
@export var robot_node_path: NodePath = NodePath("../Robot")
@export var robot_aim_height_offset: float = 1.25

@export_group("Explosion")
@export var explosion_height_offset: float = 0.0
@export var explosion_radius: float = 0.35
@export var explosion_scale_multiplier: float = 3.4
@export var explosion_duration: float = 0.32
@export var explosion_start_color: Color = Color(1.0, 0.95, 0.72, 0.95)
@export var explosion_end_color: Color = Color(0.22, 0.22, 0.24, 0.0)
@export var explosion_particle_amount: int = 24
@export var explosion_particle_lifetime: float = 0.55
@export var explosion_particle_speed_min: float = 3.5
@export var explosion_particle_speed_max: float = 8.5
@export var explosion_spark_size: float = 0.09
@export var explosion_sound: AudioStream = preload("audio/explosion.mp3")
@export var explosion_volume_db: float = 0.0
@export var explosion_pitch_jitter: float = 0.06

var current_hp: float = 100.0
var spawn_position: Vector3
var spawn_basis: Basis
var time_passed: float = 0.0
var is_destroyed: bool = false
var flash_timer: float = 0.0

var _cached_robot: Node3D = null

var hp_viewport: SubViewport
var hp_progress_bar: ProgressBar
var hp_fill_style: StyleBoxFlat
var hp_sprite: Sprite3D

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("target_drones")
	_register_category_group()

	spawn_position = global_position
	spawn_basis = global_transform.basis
	current_hp = max_hp

	_on_enemy_ready()
	_setup_health_bar()
	_update_health_bar()

func _register_category_group() -> void:
	match enemy_category:
		EnemyCategory.AIR:
			add_to_group("enemy_air")
		EnemyCategory.GROUND:
			add_to_group("enemy_ground")
		EnemyCategory.TURRET:
			add_to_group("enemy_turret")

## Überschreibbarer Hook für Unterklassen (Materialien, Animationen, Timer)
func _on_enemy_ready() -> void:
	pass

## Überschreibbarer Hook für Treffer-Reaktionen (z. B. Alarm-Status)
func _on_damage_taken(_amount: float) -> void:
	pass

## Überschreibbarer Hook für die Optik des Hit-Flashs
func _apply_hit_flash(_active: bool) -> void:
	pass

func _setup_health_bar() -> void:
	hp_viewport = SubViewport.new()
	hp_viewport.name = "HealthBarViewport"
	hp_viewport.size = Vector2i(120, 16)
	hp_viewport.transparent_bg = true
	hp_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(hp_viewport)

	hp_progress_bar = ProgressBar.new()
	hp_progress_bar.name = "HealthProgressBar"
	hp_progress_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_progress_bar.show_percentage = false
	hp_progress_bar.min_value = 0.0
	hp_progress_bar.max_value = max_hp
	hp_progress_bar.value = current_hp

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.08, 0.11, 0.85)
	bg_style.set_border_width_all(2)
	bg_style.border_color = Color(0.15, 0.88, 1.0, 0.7)
	bg_style.set_corner_radius_all(3)

	hp_fill_style = StyleBoxFlat.new()
	hp_fill_style.bg_color = Color(0.25, 1.0, 0.45, 0.95)
	hp_fill_style.set_corner_radius_all(2)

	hp_progress_bar.add_theme_stylebox_override("background", bg_style)
	hp_progress_bar.add_theme_stylebox_override("fill", hp_fill_style)
	hp_viewport.add_child(hp_progress_bar)

	hp_sprite = Sprite3D.new()
	hp_sprite.name = "HealthBarSprite"
	hp_sprite.texture = hp_viewport.get_texture()
	hp_sprite.position = Vector3(0.0, health_bar_height_offset, 0.0)
	hp_sprite.pixel_size = 0.0085
	hp_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hp_sprite.no_depth_test = true
	hp_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hp_sprite)

func _update_health_bar() -> void:
	if not hp_progress_bar or not hp_sprite:
		return

	hp_progress_bar.max_value = max_hp
	hp_progress_bar.value = current_hp

	var ratio := clampf(current_hp / maxf(max_hp, 0.01), 0.0, 1.0)
	hp_sprite.visible = show_health_bar_when_full or (ratio < 0.999)

	if hp_fill_style:
		if ratio > 0.5:
			hp_fill_style.bg_color = Color(0.25, 1.0, 0.45, 0.95)
		elif ratio > 0.25:
			hp_fill_style.bg_color = Color(1.0, 0.72, 0.12, 0.95)
		else:
			hp_fill_style.bg_color = Color(1.0, 0.18, 0.18, 0.98)

func _find_robot() -> Node3D:
	if is_instance_valid(_cached_robot) and _cached_robot.is_inside_tree():
		return _cached_robot

	for node in get_tree().get_nodes_in_group("player"):
		if node is Node3D:
			_cached_robot = node as Node3D
			return _cached_robot

	if not robot_node_path.is_empty():
		var from_path := get_node_or_null(robot_node_path) as Node3D
		if is_instance_valid(from_path):
			_cached_robot = from_path
			return _cached_robot

	if get_parent():
		var sibling := get_parent().get_node_or_null("Robot") as Node3D
		if is_instance_valid(sibling):
			_cached_robot = sibling
			return _cached_robot

	_cached_robot = get_tree().root.find_child("Robot", true, false) as Node3D
	return _cached_robot

func _has_line_of_sight(target: Node3D) -> bool:
	var space_state := get_world_3d().direct_space_state
	var target_point := target.global_position + Vector3.UP * robot_aim_height_offset
	var query := PhysicsRayQueryParameters3D.create(global_position, target_point)
	query.exclude = [get_rid()]
	var hit := space_state.intersect_ray(query)
	if not hit:
		return true
	var col: Object = hit.get("collider")
	return col == target or (col is Node and target.is_ancestor_of(col as Node))

func take_damage(amount: float) -> void:
	if is_destroyed:
		return

	current_hp = maxf(current_hp - amount, 0.0)
	_update_health_bar()
	_on_damage_taken(amount)

	flash_timer = hit_flash_duration
	_apply_hit_flash(true)

	hit_received.emit(amount, current_hp, max_hp)

	if current_hp <= 0.0:
		_destroy_enemy()

func _update_hit_flash(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0:
			_apply_hit_flash(false)

func _spawn_explosion() -> void:
	var root := get_parent()
	if not root:
		return

	var pos := global_position + Vector3.UP * explosion_height_offset

	if explosion_sound:
		var sfx := AudioStreamPlayer3D.new()
		sfx.name = "ExplosionSound3D"
		sfx.stream = explosion_sound
		sfx.volume_db = explosion_volume_db
		sfx.unit_size = 10.0
		sfx.max_distance = 80.0
		sfx.pitch_scale = clampf(1.0 + randf_range(-explosion_pitch_jitter, explosion_pitch_jitter), 0.75, 1.3)
		root.add_child(sfx)
		sfx.global_position = pos
		sfx.finished.connect(sfx.queue_free)
		sfx.play()

	var fireball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = explosion_radius
	sphere.height = explosion_radius * 2.0
	fireball.mesh = sphere
	fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var fb_mat := StandardMaterial3D.new()
	fb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb_mat.albedo_color = explosion_start_color
	fireball.material_override = fb_mat

	root.add_child(fireball)
	fireball.global_position = pos

	var tween := fireball.create_tween()
	tween.set_parallel(true)
	tween.tween_property(fireball, "scale", Vector3.ONE * explosion_scale_multiplier, explosion_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(fb_mat, "albedo_color", explosion_end_color, explosion_duration)
	tween.chain().tween_callback(fireball.queue_free)

	var particles := CPUParticles3D.new()
	particles.emitting = false
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.amount = explosion_particle_amount
	particles.lifetime = explosion_particle_lifetime
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = explosion_particle_speed_min
	particles.initial_velocity_max = explosion_particle_speed_max
	particles.gravity = Vector3(0.0, -9.8, 0.0)
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.3

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3.ONE * explosion_spark_size
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.78, 0.2)
	spark_mesh.material = spark_mat
	particles.mesh = spark_mesh

	root.add_child(particles)
	particles.global_position = pos
	particles.restart()
	particles.emitting = true

	particles.get_tree().create_timer(explosion_particle_lifetime + 0.25).timeout.connect(func():
		if is_instance_valid(particles):
			particles.queue_free()
	)

func _destroy_enemy() -> void:
	is_destroyed = true
	_spawn_explosion()
	destroyed.emit(self)
	queue_free()
