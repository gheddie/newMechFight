extends CharacterBody3D
class_name CombatEntity

signal hit_received(damage: float, current_hp: float, max_hp: float)
signal destroyed(entity: Node3D)

@export_group("Lebenspunkte & Treffer")
@export var max_hp: float = 1000.0

var current_hp: float = 100.0
var is_destroyed: bool = false

func _ready() -> void:
	current_hp = max_hp
	is_destroyed = false

func take_damage(amount: float) -> void:
	if is_destroyed or amount <= 0.0:
		return

	current_hp = maxf(current_hp - amount, 0.0)
	_on_damage_taken(amount)
	hit_received.emit(amount, current_hp, max_hp)

	if current_hp <= 0.0:
		is_destroyed = true
		_on_destroyed()
		destroyed.emit(self)

## Überschreibbarer Hook für Treffer-Reaktionen (z. B. Hit-Flash, UI, KI-Alarm)
func _on_damage_taken(_amount: float) -> void:
	pass

## Überschreibbarer Hook bei 0 HP (z. B. Explosion/queue_free oder Spieler-Shutdown)
func _on_destroyed() -> void:
	pass
