class_name Fan
extends Node3D

@export var enabled: bool = true
@export var rpm: float = 20.0
@export var reverse: bool = false
@export var spin_axis: Vector3 = Vector3.BACK

@onready var _blades: Node3D = $Fan/Blades


func _ready() -> void:
	var anim := $Fan.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim:
		anim.stop()


func _process(delta: float) -> void:
	if not enabled or _blades == null:
		return
	var dir := -1.0 if reverse else 1.0
	_blades.rotate(spin_axis.normalized(), TAU * (rpm / 60.0) * dir * delta)
