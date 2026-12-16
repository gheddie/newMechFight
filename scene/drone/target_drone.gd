extends CharacterBody3D
class_name TargetDrone

signal hit_received(damage: float, current_hp: float, max_hp: float)
signal destroyed(drone: Node3D)

enum MovementMode {
	HOVER_IDLE,   ## Schwebt auf der Stelle und pendelt leicht
	PATROL_LINE,  ## Fliegt zwischen Startpunkt und patrullierender Achse hin und her
	ORBIT         ## Kreist um den Startpunkt
}

@export_group("Lebenspunkte & Treffer")
@export var max_hp: float = 100.0
@export var respawn_time: float = 3.0 ## Zeit bis zum Wiedererscheinen (0 = kein Respawn)
@export var hit_flash_duration: float = 0.12

@export_group("Flugverhalten")
@export var movement_mode: MovementMode = MovementMode.PATROL_LINE
@export var move_speed: float = 3.0
@export var patrol_distance: float = 6.0 ## Halbe Strecke links/rechts (PATROL_LINE) oder Radius (ORBIT)
@export var patrol_axis: Vector3 = Vector3.RIGHT ## Bewegungsrichtung relativ zur Startausrichtung
@export var hover_amplitude: float = 0.25 ## Höhen-Pendeln in Metern
@export var hover_frequency: float = 2.2 ## Geschwindigkeit des Schwebe-Pendelns
@export var face_movement_dir: bool = true

var current_hp: float = 100.0
var spawn_position: Vector3
var spawn_basis: Basis
var time_passed: float = 0.0
var is_destroyed: bool = false
var flash_timer: float = 0.0

@onready var mesh_instance: MeshInstance3D = $BodyMesh
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
var base_material: StandardMaterial3D

func _ready() -> void:
	add_to_group("target_drones")
	spawn_position = global_position
	spawn_basis = global_transform.basis
	current_hp = max_hp
	
	if mesh_instance and mesh_instance.get_active_material(0) is StandardMaterial3D:
		base_material = mesh_instance.get_active_material(0).duplicate()
		mesh_instance.set_surface_override_material(0, base_material)

func _physics_process(delta: float) -> void:
	if is_destroyed:
		return

	time_passed += delta
	_update_hit_flash(delta)

	var hover_offset := Vector3.UP * sin(time_passed * hover_frequency) * hover_amplitude
	var target_pos := spawn_position + hover_offset

	match movement_mode:
		MovementMode.HOVER_IDLE:
			pass

		MovementMode.PATROL_LINE:
			var world_axis := (spawn_basis * patrol_axis).normalized()
			var phase := sin(time_passed * (move_speed / maxf(patrol_distance, 0.1)))
			target_pos += world_axis * (phase * patrol_distance)

		MovementMode.ORBIT:
			var angle := time_passed * (move_speed / maxf(patrol_distance, 0.1))
			var orbit_offset := Vector3(cos(angle) * patrol_distance, 0.0, sin(angle) * patrol_distance)
			target_pos += spawn_basis * orbit_offset

	var move_delta := target_pos - global_position
	velocity = move_delta / maxf(delta, 0.0001)
	move_and_slide()

	if face_movement_dir:
		var flat_vel := Vector3(velocity.x, 0.0, velocity.z)
		if flat_vel.length_squared() > 0.05:
			var look_target := global_position + flat_vel
			var target_basis := global_transform.looking_at(look_target, Vector3.UP).basis
			global_transform.basis = global_transform.basis.slerp(target_basis, 8.0 * delta)

func take_damage(amount: float) -> void:
	if is_destroyed:
		return

	current_hp = maxf(current_hp - amount, 0.0)
	flash_timer = hit_flash_duration
	if base_material:
		base_material.albedo_color = Color(1.0, 0.25, 0.2)
		base_material.emission_enabled = true
		base_material.emission = Color(1.0, 0.15, 0.1)

	hit_received.emit(amount, current_hp, max_hp)

	if current_hp <= 0.0:
		_destroy_drone()

func _update_hit_flash(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0 and base_material:
			base_material.albedo_color = Color(0.18, 0.55, 0.95)
			base_material.emission_enabled = true
			base_material.emission = Color(0.05, 0.25, 0.6)

func _destroy_drone() -> void:
	is_destroyed = true
	visible = false
	collision_shape.set_deferred("disabled", true)
	destroyed.emit(self)

	if respawn_time > 0.0:
		await get_tree().create_timer(respawn_time).timeout
		_respawn()
	else:
		queue_free()

func _respawn() -> void:
	global_position = spawn_position
	global_transform.basis = spawn_basis
	current_hp = max_hp
	time_passed = 0.0
	is_destroyed = false
	visible = true
	collision_shape.set_deferred("disabled", false)
	if base_material:
		base_material.albedo_color = Color(0.18, 0.55, 0.95)
		base_material.emission = Color(0.05, 0.25, 0.6)
