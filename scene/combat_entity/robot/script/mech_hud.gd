extends CanvasLayer

@export_group("Farben (MechWarrior Tactical HUD)")
@export var primary_color: Color = Color(0.15, 0.88, 1.0, 0.85)
@export var secondary_color: Color = Color(0.95, 0.55, 0.12, 0.9)
@export var crosshair_color: Color = Color(0.25, 1.0, 0.45, 0.95) ## Kontrastreiches Taktik-Grün
@export var crosshair_locking_color: Color = Color(1.0, 0.72, 0.12, 0.95) ## Gelb-Orange während Zielerfassung läuft
@export var crosshair_locked_color: Color = Color(1.0, 0.18, 0.18, 0.98) ## Alarm-Rot bei abgeschlossenem Lock-On
@export var bg_tint: Color = Color(0.05, 0.12, 0.16, 0.45)

@export_group("Kompass & Torso-Anzeige")
@export var compass_width: float = 420.0
@export var compass_height: float = 44.0
@export var visible_fov_deg: float = 140.0

@export_group("Schnellfeuer-Trefferindikator")
@export var autocannon_indicator_spin_speed: float = 2.8 ## Rotationsgeschwindigkeit in rad/s

@export_group("Gegner-Radar (mittig rechts)")
@export var radar_enabled: bool = true
@export var radar_radius: float = 68.0
@export var radar_expanded_radius: float = 175.0
@export var radar_expand_speed: float = 10.0
@export var radar_margin_right: float = 28.0
@export var radar_range: float = 55.0

var draw_control: Control
var leg_heading_deg: float = 0.0
var torso_yaw_deg: float = 0.0
var max_torso_deg: float = 95.0
var current_speed: float = 0.0
var max_speed: float = 2.0
var is_reversing: bool = false
var crosshair_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var target_distance: float = -1.0
var target_locked: bool = false
var lock_progress: float = 0.0
var show_autocannon_hit_diamond: bool = false
var autocannon_indicator_angle: float = 0.0
var locked_target_screen_pos: Vector2 = Vector2(-1.0, -1.0)
var locked_target_screen_positions: PackedVector2Array = PackedVector2Array()

var radar_owner_pos: Vector3 = Vector3.ZERO
var radar_forward_yaw_rad: float = 0.0

var radar_enemies: Array[Dictionary] = []
var radar_expanded: bool = false
var _radar_expand_blend: float = 0.0

func _ready() -> void:
	draw_control = Control.new()
	draw_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	draw_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	draw_control.draw.connect(_on_draw_hud)
	add_child(draw_control)

func _process(delta: float) -> void:
	var target_blend: float = 1.0 if radar_expanded else 0.0
	if not is_equal_approx(_radar_expand_blend, target_blend):
		_radar_expand_blend = lerpf(_radar_expand_blend, target_blend, clampf(radar_expand_speed * delta, 0.0, 1.0))
		if absf(_radar_expand_blend - target_blend) < 0.002:
			_radar_expand_blend = target_blend
		if draw_control:
			draw_control.queue_redraw()

	if show_autocannon_hit_diamond:
		autocannon_indicator_angle = fmod(autocannon_indicator_angle + autocannon_indicator_spin_speed * delta, TAU)
		if draw_control:
			draw_control.queue_redraw()
	else:
		autocannon_indicator_angle = 0.0

func set_target_locked(locked: bool) -> void:
	if target_locked != locked:
		target_locked = locked
		if draw_control:
			draw_control.queue_redraw()

func set_lock_progress(progress: float) -> void:
	lock_progress = clampf(progress, 0.0, 1.0)

func set_autocannon_hit_diamond(active: bool) -> void:
	if show_autocannon_hit_diamond != active:
		show_autocannon_hit_diamond = active
		if not active:
			autocannon_indicator_angle = 0.0
		if draw_control:
			draw_control.queue_redraw()

func set_locked_target_screen_pos(pos: Vector2) -> void:
	locked_target_screen_pos = pos

func set_locked_target_screen_positions(positions: PackedVector2Array) -> void:
	locked_target_screen_positions = positions
	
func set_radar_data(owner_pos: Vector3, forward_yaw_rad: float, enemies: Array[Dictionary]) -> void:
	radar_owner_pos = owner_pos
	radar_forward_yaw_rad = forward_yaw_rad
	radar_enemies = enemies
	
func toggle_radar_expanded() -> void:
	radar_expanded = not radar_expanded
	if draw_control:
		draw_control.queue_redraw()

func set_aim_cone_points(_points: PackedVector2Array) -> void:
	pass

func update_telemetry(leg_yaw_rad: float, torso_yaw_rad: float, max_torso_angle_deg: float, signed_speed: float, max_spd: float, aim_screen_pos: Vector2 = Vector2(-1.0, -1.0), aim_dist: float = -1.0) -> void:
	leg_heading_deg = fposmod(-rad_to_deg(leg_yaw_rad), 360.0)
	torso_yaw_deg = -rad_to_deg(torso_yaw_rad)
	max_torso_deg = max_torso_angle_deg
	current_speed = absf(signed_speed)
	max_speed = maxf(max_spd, 0.01)
	is_reversing = signed_speed < -0.05
	crosshair_screen_pos = aim_screen_pos
	target_distance = aim_dist
	if draw_control:
		draw_control.queue_redraw()

func _on_draw_hud() -> void:
	var vp_size := draw_control.get_viewport_rect().size
	var center := vp_size * 0.5
	var font := ThemeDB.fallback_font
	if radar_enabled:
		var side_center := Vector2(vp_size.x - radar_radius - radar_margin_right, center.y)
		var radar_center := side_center.lerp(center, _radar_expand_blend)
		var active_radius := lerpf(radar_radius, radar_expanded_radius, _radar_expand_blend)
		_draw_enemy_radar(radar_center, active_radius, font)

	if target_locked:
		for pos in locked_target_screen_positions:
			if pos.x >= 0.0:
				_draw_locked_target_triangle(pos, crosshair_color, 30.0, 2.2)
		if locked_target_screen_pos.x >= 0.0:
			_draw_locked_target_triangle(locked_target_screen_pos, crosshair_locked_color, 36.0, 3.2)

	# Fadenkreuz auf die projizierte Zielposition vor dem Mech setzen (Fallback: leicht über Mitte)
	var aim_pos := crosshair_screen_pos if crosshair_screen_pos.x >= 0.0 else (center + Vector2(0.0, -65.0))
	_draw_crosshair(aim_pos, font)
	_draw_top_compass(Vector2(center.x, 26.0), font)
	_draw_bottom_radar_arc(Vector2(center.x, vp_size.y - 42.0), font)
	_draw_speed_bar(Vector2(center.x - compass_width * 0.5 - 45.0, center.y), font)

func _draw_locked_target_triangle(target_pos: Vector2, tri_color: Color, radius: float = 30.0, line_width: float = 2.2) -> void:
	var p_top := target_pos + Vector2(0.0, -radius)
	var p_bl := target_pos + Vector2(-radius * 0.866, radius * 0.5)
	var p_br := target_pos + Vector2(radius * 0.866, radius * 0.5)

	# Dezente halbtransparente Füllung
	draw_control.draw_colored_polygon(
		PackedVector2Array([p_top, p_br, p_bl]),
		Color(tri_color.r, tri_color.g, tri_color.b, 0.14)
	)

	# Kontrastreicher Dreiecks-Rahmen
	_draw_outlined_line(p_top, p_br, tri_color, line_width)
	_draw_outlined_line(p_br, p_bl, tri_color, line_width)
	_draw_outlined_line(p_bl, p_top, tri_color, line_width)

func _draw_outlined_line(p1: Vector2, p2: Vector2, col: Color, width: float) -> void:
	draw_control.draw_line(p1, p2, Color(0.02, 0.05, 0.07, 0.85), width + 2.0)
	draw_control.draw_line(p1, p2, col, width)

func _draw_crosshair(aim_pos: Vector2, font: Font) -> void:
	var gap := 10.0
	var line_len := 18.0
	var bracket_w := 34.0
	var bracket_h := 24.0
	var tick := 8.0

	var is_locking := (lock_progress > 0.01 and not target_locked)
	var active_col := crosshair_locked_color if target_locked else (crosshair_locking_color if is_locking else crosshair_color)

	# Während des Lock-On-Vorgangs ziehen sich die äußeren Klammern zusammen
	var squeeze := lerpf(1.25, 1.0, lock_progress) if (is_locking or target_locked) else 1.0
	var cur_bw := bracket_w * squeeze
	var cur_bh := bracket_h * squeeze

	# Inneres Fadenkreuz mit dunkler Kontur
	_draw_outlined_line(aim_pos + Vector2(-gap - line_len, 0), aim_pos + Vector2(-gap, 0), active_col, 1.8)
	_draw_outlined_line(aim_pos + Vector2(gap, 0), aim_pos + Vector2(gap + line_len, 0), active_col, 1.8)
	_draw_outlined_line(aim_pos + Vector2(0, -gap - line_len * 0.7), aim_pos + Vector2(0, -gap), active_col, 1.8)
	_draw_outlined_line(aim_pos + Vector2(0, gap), aim_pos + Vector2(0, gap + line_len * 0.7), active_col, 1.8)
	draw_control.draw_circle(aim_pos, 3.2, Color(0.02, 0.05, 0.07, 0.9))
	draw_control.draw_circle(aim_pos, 2.0, active_col if (target_locked or is_locking) else secondary_color)

	if show_autocannon_hit_diamond:
		# 75 % des inneren Fadenkreuz-Radius (gap + line_len = 28.0 -> 21.0)
		var r := (gap + line_len) * 0.75
		var base_angle := -PI * 0.5 + autocannon_indicator_angle
		var pts: Array[Vector2] = []
		for i in range(4):
			pts.append(aim_pos + Vector2.from_angle(base_angle + i * PI * 0.5) * r)
		for i in range(4):
			_draw_outlined_line(pts[i], pts[(i + 1) % 4], crosshair_locked_color, 1.8)

	# Äußere Ziel-Klammern (Brackets)
	var tl := aim_pos + Vector2(-cur_bw, -cur_bh)
	var tr := aim_pos + Vector2(cur_bw, -cur_bh)
	var bl := aim_pos + Vector2(-cur_bw, cur_bh)
	var br := aim_pos + Vector2(cur_bw, cur_bh)

	_draw_outlined_line(tl, tl + Vector2(tick, 0), active_col, 2.0)
	_draw_outlined_line(tl, tl + Vector2(0, tick), active_col, 2.0)

	_draw_outlined_line(tr, tr + Vector2(-tick, 0), active_col, 2.0)
	_draw_outlined_line(tr, tr + Vector2(0, tick), active_col, 2.0)

	_draw_outlined_line(bl, bl + Vector2(tick, 0), active_col, 2.0)
	_draw_outlined_line(bl, bl + Vector2(0, -tick), active_col, 2.0)

	_draw_outlined_line(br, br + Vector2(-tick, 0), active_col, 2.0)
	_draw_outlined_line(br, br + Vector2(0, -tick), active_col, 2.0)

	# Kleiner Fortschrittsbalken unter dem Fadenkreuz während der Zielerfassung
	if is_locking:
		var bar_w := 44.0
		var bar_h := 4.0
		var bar_pos := aim_pos + Vector2(-bar_w * 0.5, cur_bh + 8.0)
		draw_control.draw_rect(Rect2(bar_pos - Vector2(1, 1), Vector2(bar_w + 2.0, bar_h + 2.0)), Color(0.02, 0.05, 0.07, 0.85), true)
		draw_control.draw_rect(Rect2(bar_pos, Vector2(bar_w * lock_progress, bar_h)), crosshair_locking_color, true)

	# Entfernungsanzeige & Lock-Status rechts neben dem Fadenkreuz
	var dist_text := "%dm" % int(round(target_distance)) if target_distance > 0.0 else "---m"
	if target_locked:
		dist_text += " [LOCK]"
	elif is_locking:
		dist_text += " [%d%%]" % int(round(lock_progress * 100.0))
	draw_control.draw_string(font, aim_pos + Vector2(cur_bw + 8.0, 4.0), dist_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, active_col)

func _draw_top_compass(top_pos: Vector2, font: Font) -> void:
	var half_w := compass_width * 0.5
	var rect := Rect2(top_pos.x - half_w, top_pos.y, compass_width, compass_height)
	draw_control.draw_rect(rect, bg_tint, true)
	draw_control.draw_rect(rect, Color(primary_color.r, primary_color.g, primary_color.b, 0.35), false, 1.0)

	var torso_world_deg := fposmod(leg_heading_deg + torso_yaw_deg, 360.0)
	var px_per_deg := compass_width / visible_fov_deg

	var start_deg := int(floor((torso_world_deg - visible_fov_deg * 0.5) / 15.0)) * 15
	var end_deg := int(ceil((torso_world_deg + visible_fov_deg * 0.5) / 15.0)) * 15

	for d in range(start_deg, end_deg + 1, 15):
		var rel := float(d) - torso_world_deg
		var x := top_pos.x + rel * px_per_deg
		if x < rect.position.x + 6.0 or x > rect.end.x - 6.0:
			continue

		var norm_d := int(fposmod(d, 360.0))
		var is_cardinal := norm_d % 90 == 0
		var is_major := norm_d % 45 == 0
		var tick_h := 11.0 if is_cardinal else (7.0 if is_major else 4.0)
		draw_control.draw_line(Vector2(x, top_pos.y + 2.0), Vector2(x, top_pos.y + 2.0 + tick_h), primary_color, 1.5 if is_cardinal else 1.0)

		if is_cardinal:
			var label := "N" if norm_d == 0 else ("E" if norm_d == 90 else ("S" if norm_d == 180 else "W"))
			draw_control.draw_string(font, Vector2(x - 5.0, top_pos.y + 26.0), label, HORIZONTAL_ALIGNMENT_CENTER, -1, 12, primary_color)
		elif is_major:
			draw_control.draw_string(font, Vector2(x - 10.0, top_pos.y + 25.0), str(norm_d), HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(primary_color.r, primary_color.g, primary_color.b, 0.7))

	var tc := Vector2(top_pos.x, top_pos.y)
	draw_control.draw_colored_polygon(PackedVector2Array([
		tc + Vector2(0, 6),
		tc + Vector2(-6, -3),
		tc + Vector2(6, -3)
	]), primary_color)

	var leg_offset_deg := clampf(-torso_yaw_deg, -visible_fov_deg * 0.48, visible_fov_deg * 0.48)
	var leg_x := top_pos.x + leg_offset_deg * px_per_deg
	var lc := Vector2(leg_x, rect.end.y)
	draw_control.draw_colored_polygon(PackedVector2Array([
		lc + Vector2(0, -7),
		lc + Vector2(-7, 3),
		lc + Vector2(7, 3)
	]), secondary_color)

	var twist_int := int(round(torso_yaw_deg))
	var twist_str := "TORSO: %+d°" % twist_int if twist_int != 0 else "TORSO: ALIGNED"
	var status_col := primary_color if abs(twist_int) <= 3 else secondary_color
	draw_control.draw_string(font, Vector2(top_pos.x - 48.0, rect.end.y + 15.0), twist_str, HORIZONTAL_ALIGNMENT_CENTER, -1, 11, status_col)

func _draw_bottom_radar_arc(base_pos: Vector2, font: Font) -> void:
	var radius := 44.0
	var max_rad := deg_to_rad(max_torso_deg)
	var start_a := -PI * 0.5 - max_rad
	var end_a := -PI * 0.5 + max_rad

	draw_control.draw_arc(base_pos, radius, start_a, end_a, 32, Color(primary_color.r, primary_color.g, primary_color.b, 0.35), 2.0)
	draw_control.draw_line(base_pos, base_pos + Vector2.from_angle(start_a) * radius, Color(primary_color.r, primary_color.g, primary_color.b, 0.35), 1.0)
	draw_control.draw_line(base_pos, base_pos + Vector2.from_angle(end_a) * radius, Color(primary_color.r, primary_color.g, primary_color.b, 0.35), 1.0)

	draw_control.draw_line(base_pos, base_pos + Vector2(0, -radius - 6.0), secondary_color, 2.5)

	var torso_a := -PI * 0.5 + deg_to_rad(torso_yaw_deg)
	var fov_half := deg_to_rad(24.0)
	var cone_pts := PackedVector2Array([
		base_pos,
		base_pos + Vector2.from_angle(torso_a - fov_half) * (radius - 2.0),
		base_pos + Vector2.from_angle(torso_a) * (radius + 4.0),
		base_pos + Vector2.from_angle(torso_a + fov_half) * (radius - 2.0)
	])
	draw_control.draw_colored_polygon(cone_pts, Color(primary_color.r, primary_color.g, primary_color.b, 0.25))
	draw_control.draw_line(base_pos, base_pos + Vector2.from_angle(torso_a) * (radius + 4.0), primary_color, 2.0)

	draw_control.draw_string(font, base_pos + Vector2(-36.0, 16.0), "LEGS / TORSO", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(primary_color.r, primary_color.g, primary_color.b, 0.75))

func _draw_speed_bar(pos: Vector2, font: Font) -> void:
	var bar_w := 12.0
	var bar_h := 130.0
	var top_left := pos - Vector2(bar_w * 0.5, bar_h * 0.5)
	var rect := Rect2(top_left, Vector2(bar_w, bar_h))

	draw_control.draw_rect(rect, bg_tint, true)
	draw_control.draw_rect(rect, Color(primary_color.r, primary_color.g, primary_color.b, 0.45), false, 1.0)

	var ratio := clampf(current_speed / max_speed, 0.0, 1.0)
	var fill_h := bar_h * ratio
	var fill_col := secondary_color if is_reversing else primary_color
	if fill_h > 0.5:
		var fill_rect := Rect2(Vector2(top_left.x + 2.0, rect.end.y - fill_h), Vector2(bar_w - 4.0, fill_h))
		draw_control.draw_rect(fill_rect, fill_col, true)

	var kmh := int(round(current_speed * 36.0))
	var prefix := "-" if is_reversing else ""
	draw_control.draw_string(font, Vector2(top_left.x - 16.0, rect.end.y + 16.0), "%s%d KPH" % [prefix, kmh], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, fill_col)

func _draw_enemy_radar(radar_center: Vector2, current_radius: float, font: Font) -> void:
	var safe_range := maxf(radar_range, 1.0)
	var usable_r := current_radius - 6.0

	# Hintergrund & Ringe (bei vergrößertem Radar etwas deckender)
	var bg_col := Color(bg_tint.r, bg_tint.g, bg_tint.b, lerpf(bg_tint.a, 0.82, _radar_expand_blend))
	draw_control.draw_circle(radar_center, current_radius, bg_col)
	draw_control.draw_arc(radar_center, current_radius, 0.0, TAU, 64, Color(primary_color.r, primary_color.g, primary_color.b, 0.55), 1.5)
	draw_control.draw_arc(radar_center, current_radius * 0.5, 0.0, TAU, 48, Color(primary_color.r, primary_color.g, primary_color.b, 0.25), 1.0)

	# Fadenkreuz-Linien im Radar
	draw_control.draw_line(radar_center + Vector2(-current_radius, 0.0), radar_center + Vector2(current_radius, 0.0), Color(primary_color.r, primary_color.g, primary_color.b, 0.18), 1.0)
	draw_control.draw_line(radar_center + Vector2(0.0, -current_radius), radar_center + Vector2(0.0, current_radius), Color(primary_color.r, primary_color.g, primary_color.b, 0.18), 1.0)

	# Blickrichtung des Torsos (oben = vorne)
	var basis := Basis(Vector3.UP, radar_forward_yaw_rad)
	var forward_vec := -basis.z
	var right_vec := basis.x

	for entry in radar_enemies:
		var enemy_pos: Vector3 = entry["pos"]
		var is_locked: bool = entry.get("locked", false)
		var delta_world := Vector3(enemy_pos.x - radar_owner_pos.x, 0.0, enemy_pos.z - radar_owner_pos.z)
		var local_x := delta_world.dot(right_vec)
		var local_fwd := delta_world.dot(forward_vec)

		var rel := Vector2(local_x, -local_fwd) / safe_range
		var clamped := rel.length() > 1.0
		if clamped:
			rel = rel.normalized()

		var dot_pos := radar_center + rel * usable_r
		var dot_col := crosshair_locked_color if is_locked else secondary_color
		var dot_r := 4.8 if is_locked else (3.2 if clamped else 4.0)
		draw_control.draw_circle(dot_pos, dot_r + 1.2, Color(0.02, 0.05, 0.07, 0.9))
		draw_control.draw_circle(dot_pos, dot_r, dot_col)

	# Spieler-Punkt in der Mitte
	draw_control.draw_colored_polygon(PackedVector2Array([
		radar_center + Vector2(0.0, -5.0),
		radar_center + Vector2(-4.0, 4.0),
		radar_center + Vector2(4.0, 4.0)
	]), primary_color)

	draw_control.draw_string(
		font,
		radar_center + Vector2(-28.0, current_radius + 15.0),
		"RADAR %dm" % int(round(safe_range)),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		10,
		Color(primary_color.r, primary_color.g, primary_color.b, 0.85)
	)
