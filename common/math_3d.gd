class_name Math3D
extends RefCounted

## Zustandslose 3D-Geometrie- und Basis-Helfer für wiederkehrende Vektor-
## und Ausrichtungsberechnungen (Steuerung, Radar, Zielerfassung, Hangneigung).


## Liefert den Differenzvektor von `from_pos` nach `to_pos` in der XZ-Ebene (Y = 0).
static func flat_delta(from_pos: Vector3, to_pos: Vector3) -> Vector3:
	return Vector3(to_pos.x - from_pos.x, 0.0, to_pos.z - from_pos.z)


## Liefert die normierte horizontale Vorwärtsrichtung (`-basis.z`) in der XZ-Ebene.
## Gibt `fallback` normiert zurück, falls die Basis nahezu senkrecht steht.
static func flat_forward(basis: Basis, fallback: Vector3 = Vector3.FORWARD) -> Vector3:
	var fwd := Vector3(-basis.z.x, 0.0, -basis.z.z)
	if fwd.length_squared() < 0.0001:
		return fallback.normalized()
	return fwd.normalized()


## Projiziert die XZ-Position von `target_pos` relativ zu `origin` in das lokale
## 2D-Koordinatensystem einer Blickrichtung (`x` = rechts, `y` = vorwärts).
static func project_to_local_xz(origin: Vector3, target_pos: Vector3, forward_yaw_rad: float) -> Vector2:
	var basis := Basis(Vector3.UP, forward_yaw_rad)
	var delta := flat_delta(origin, target_pos)
	return Vector2(delta.dot(basis.x), delta.dot(-basis.z))


## Dreht `base_basis` zunächst um die Welt-Hochachse (`yaw_rad`) und optional
## anschließend um die daraus entstandene lokale Rechtsachse (`pitch_rad`).
static func build_torso_basis(base_basis: Basis, yaw_rad: float, pitch_rad: float = 0.0) -> Basis:
	var rotated := base_basis.rotated(Vector3.UP, yaw_rad)
	if not is_zero_approx(pitch_rad):
		rotated = rotated.rotated(rotated.x, pitch_rad)
	return rotated


## Richtet eine orthonormierte `Basis` unter Beibehaltung ihrer Vorwärtsrichtung
## an `target_normal` aus und interpoliert per `slerp` mit `weight` (0.0 bis 1.0).
## Bei ungültiger Normale oder parallelen Achsen bleibt `current_basis` unverändert.
static func align_basis_to_normal(current_basis: Basis, target_normal: Vector3, weight: float = 1.0) -> Basis:
	if target_normal.length_squared() < 0.0001:
		return current_basis
	var normal := target_normal.normalized()
	var ortho := current_basis.orthonormalized()
	var right := (-ortho.z).cross(normal)
	if right.length_squared() < 0.0001:
		return current_basis
	right = right.normalized()
	var aligned_forward := normal.cross(right).normalized()
	var target_basis := Basis(right, normal, -aligned_forward).orthonormalized()
	if weight >= 1.0:
		return target_basis
	return ortho.slerp(target_basis, clampf(weight, 0.0, 1.0))


## Prüft, ob `world_pos` innerhalb einer Pyramide ab `origin` entlang `aim_basis`
## (`-aim_basis.z` = vorne) zwischen `min_dist` und `max_dist` liegt.
static func is_point_in_pyramid(
	world_pos: Vector3,
	origin: Vector3,
	aim_basis: Basis,
	half_angle_x_deg: float,
	half_angle_y_deg: float,
	max_dist: float,
	min_dist: float = 0.2
) -> bool:
	var to_target := world_pos - origin
	var forward_dist := to_target.dot(-aim_basis.z)
	if forward_dist < min_dist or forward_dist > max_dist:
		return false
	var local_x := to_target.dot(aim_basis.x)
	var local_y := to_target.dot(aim_basis.y)
	var max_x := forward_dist * tan(deg_to_rad(half_angle_x_deg))
	var max_y := forward_dist * tan(deg_to_rad(half_angle_y_deg))
	return absf(local_x) <= max_x and absf(local_y) <= max_y
