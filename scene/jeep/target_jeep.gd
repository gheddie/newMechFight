extends CharacterBody3D
class_name TargetJeep

signal hit_received(damage: float, current_hp: float, max_hp: float)
signal destroyed(jeep: Node3D)

enum MovementMode {
	IDLE,
	PATROL_LINE,
	ORBIT
}

@export_group("Lebenspunkte & Treffer")
@export var max_hp: float = 200.0
@export var hit_flash_duration: float = 0.12
@export var health_bar_height_offset: float = 1.75
@export var show_health_bar_when_full: bool = true

@export_group("Fahrverhalten (Patrouille)")
@export var movement_mode: MovementMode = MovementMode.PATROL_LINE
@export var move_speed: float = 4.5
@export var patrol_distance: float = 12.0
@export var patrol_axis: Vector3 = Vector3.FORWARD
@export var turn_smoothness: float = 4.5
@export var reference_drive_speed: float = 4.5

var current_hp: float = 200.0
var spawn_position: Vector3
var spawn_basis: Basis
var time_passed: float = 0.0
var is_destroyed: bool = false
var flash_timer: float = 0.0

@onready var jeep_model: Node3D = $JeepModel
var anim_player: AnimationPlayer
var body_meshes: Array[MeshInstance3D] = []
var original_materials: Array[Dictionary] = []

var hp_viewport: SubViewport
var hp_progress_bar: ProgressBar
var hp_fill_style: StyleBoxFlat
var hp_sprite: Sprite3D

func _ready() -> void:
	add_to_group("target_drones")
	spawn_position = global_position
	spawn_basis = global_transform.basis
	current_hp = max_hp

	_setup_animations()
	_cache_meshes()
	_setup_health_bar()
	_update_health_bar()

func _setup_animations() -> void:
	if not jeep_model:
		return
	var players := jeep_model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	anim_player = players[0] as AnimationPlayer
	for clip_name in ["Vehicle_Idle", "Vehicle_Drive", "Wheels_Rotate"]:
		if anim_player.has_animation(clip_name):
			var anim := anim_player.get_animation(clip_name)
			if anim:
				anim.loop_mode = Animation.LOOP_LINEAR
	if anim_player.has_animation("Vehicle_Idle"):
		anim_player.play("Vehicle_Idle")

func _cache_meshes() -> void:
	if not jeep_model:
		return
	for child in jeep_model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		body_meshes.append(mi)
		original_materials.append({
			"mesh": mi,
			"override": mi.material_override
		})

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

func _physics_process(delta: float) -> void:
	if is_destroyed:
		return

	time_passed += delta
	_update_hit_flash(delta)

	if not is_on_floor():
		velocity += get_gravity() * delta
	else:
		velocity.y = 0.0

	var target_pos := spawn_position
	match movement_mode:
		MovementMode.IDLE:
			pass
		MovementMode.PATROL_LINE:
			var world_axis := (spawn_basis * patrol_axis).normalized()
			var phase := sin(time_passed * (move_speed / maxf(patrol_distance, 0.1)))
			target_pos += world_axis * (phase * patrol_distance)
		MovementMode.ORBIT:
			var angle := time_passed * (move_speed / maxf(patrol_distance, 0.1))
			var orbit_offset := Vector3(cos(angle) * patrol_distance, 0.0, sin(angle) * patrol_distance)
			target_pos += spawn_basis * orbit_offset

	if movement_mode == MovementMode.IDLE:
		velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
	else:
		var horiz_delta := Vector3(target_pos.x - global_position.x, 0.0, target_pos.z - global_position.z)
		var desired_horiz := horiz_delta / maxf(delta, 0.0001)
		if desired_horiz.length() > move_speed:
			desired_horiz = desired_horiz.normalized() * move_speed
		velocity.x = lerpf(velocity.x, desired_horiz.x, 3.0 * delta)
		velocity.z = lerpf(velocity.z, desired_horiz.z, 3.0 * delta)

	move_and_slide()

	var flat_vel := Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed := flat_vel.length()
	if horiz_speed > 0.15:
		var target_basis := global_transform.looking_at(global_position + flat_vel, Vector3.UP).basis
		global_transform.basis = global_transform.basis.slerp(target_basis, turn_smoothness * delta).orthonormalized()

	_update_animation_state(horiz_speed)

func _update_animation_state(horiz_speed: float) -> void:
	if not anim_player:
		return
	if horiz_speed > 0.15 and anim_player.has_animation("Vehicle_Drive"):
		if anim_player.current_animation != "Vehicle_Drive":
			anim_player.play("Vehicle_Drive")
		anim_player.speed_scale = clampf(horiz_speed / maxf(reference_drive_speed, 0.1), 0.25, 2.5)
	elif anim_player.has_animation("Vehicle_Idle"):
		if anim_player.current_animation != "Vehicle_Idle":
			anim_player.play("Vehicle_Idle")
		anim_player.speed_scale = 1.0

func take_damage(amount: float) -> void:
	if is_destroyed:
		return

	current_hp = maxf(current_hp - amount, 0.0)
	_update_health_bar()

	flash_timer = hit_flash_duration
	var flash_mat := StandardMaterial3D.new()
	flash_mat.albedo_color = Color(1.0, 0.25, 0.2)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.15, 0.1)
	for mi in body_meshes:
		if is_instance_valid(mi):
			mi.material_override = flash_mat

	hit_received.emit(amount, current_hp, max_hp)

	if current_hp <= 0.0:
		_destroy_jeep()

func _update_hit_flash(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0:
			for entry in original_materials:
				var mi: MeshInstance3D = entry["mesh"]
				if is_instance_valid(mi):
					mi.material_override = entry["override"]

func _spawn_explosion() -> void:
	var root := get_parent()
	if not root:
		return

	var pos := global_position + Vector3.UP * 0.7

	var fireball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.65
	sphere.height = 1.3
	fireball.mesh = sphere
	fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var fb_mat := StandardMaterial3D.new()
	fb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb_mat.albedo_color = Color(1.0, 0.65, 0.15, 0.95)
	fireball.material_override = fb_mat

	root.add_child(fireball)
	fireball.global_position = pos

	var tween := fireball.create_tween()
	tween.set_parallel(true)
	tween.tween_property(fireball, "scale", Vector3.ONE * 3.8, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(fb_mat, "albedo_color", Color(1.0, 0.2, 0.05, 0.0), 0.36)
	tween.chain().tween_callback(fireball.queue_free)

	var particles := CPUParticles3D.new()
	particles.emitting = true
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.amount = 32
	particles.lifetime = 0.65
	particles.direction = Vector3.UP
	particles.spread = 180.0
	particles.initial_velocity_min = 4.0
	particles.initial_velocity_max = 9.5
	particles.gravity = Vector3(0.0, -9.8, 0.0)
	particles.scale_amount_min = 0.7
	particles.scale_amount_max = 1.5

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.11, 0.11, 0.11)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.78, 0.2)
	spark_mesh.material = spark_mat
	particles.mesh = spark_mesh

	root.add_child(particles)
	particles.global_position = pos

	particles.get_tree().create_timer(0.9).timeout.connect(func():
		if is_instance_valid(particles):
			particles.queue_free()
	)

func _destroy_jeep() -> void:
	is_destroyed = true
	_spawn_explosion()
	destroyed.emit(self)
	queue_free()
