extends Node3D
class_name MechFootstepAudio

@export_group("Schritt-Timing")
@export var min_move_speed: float = 0.25 ## Ab dieser Horizontalgeschwindigkeit laufen Schritte
@export var walk_step_distance: float = 1.65 ## Zurückgelegte Distanz (m) pro Schritt
@export var sprint_speed_threshold: float = 4.2 ## Ab dieser Geschwindigkeit gilt ein Schritt als Sprint
@export var land_min_fall_speed: float = 2.2 ## Mindest-Fallgeschwindigkeit für einen Landesound

@export_group("Klang & Lautstärke")
@export var volume_db: float = -3.0 ## Grundlautstärke in dB
@export var pitch_jitter: float = 0.08 ## Leichte Tonhöhenvariation pro Schritt
@export var scree_grit_amount: float = 0.45 ## Anteil des knirschenden Geröll-/Kies-Anteils (0.0 bis 1.0)
@export var sample_rate: int = 22050
@export var stream_variants: int = 4 ## Anzahl vorberechneter Schritt-Variationen

var _body: CharacterBody3D
var _player: AudioStreamPlayer3D
var _variants: Array[AudioStreamWAV] = []
var _distance_accum: float = 0.0
var _was_on_floor: bool = true
var _last_vertical_speed: float = 0.0
var _last_variant_idx: int = -1

func _ready() -> void:
	_body = get_parent() as CharacterBody3D
	_player = AudioStreamPlayer3D.new()
	_player.name = "FootstepPlayer3D"
	_player.unit_size = 6.0
	_player.max_distance = 38.0
	_player.volume_db = volume_db
	add_child(_player)
	_build_variants()
	if _body:
		_was_on_floor = _body.is_on_floor()

func _physics_process(delta: float) -> void:
	if not _body:
		return

	var on_floor := _body.is_on_floor()
	if on_floor and not _was_on_floor and _last_vertical_speed <= -land_min_fall_speed:
		var impact := clampf(absf(_last_vertical_speed) / 8.0, 0.75, 1.35)
		play_step(impact, false)
		_distance_accum = 0.0
	elif on_floor:
		var horiz_speed := Vector2(_body.velocity.x, _body.velocity.z).length()
		if horiz_speed >= min_move_speed:
			_distance_accum += horiz_speed * delta
			if _distance_accum >= walk_step_distance:
				_distance_accum -= walk_step_distance
				var is_sprint := horiz_speed >= sprint_speed_threshold
				play_step(1.15 if is_sprint else 0.9, is_sprint)
		else:
			_distance_accum = minf(_distance_accum, walk_step_distance * 0.5)

	_was_on_floor = on_floor
	_last_vertical_speed = _body.velocity.y

func play_step(intensity: float = 1.0, heavy_sprint: bool = false) -> void:
	if _variants.is_empty():
		return
	var idx := randi_range(0, _variants.size() - 1)
	if _variants.size() > 1 and idx == _last_variant_idx:
		idx = (idx + 1) % _variants.size()
	_last_variant_idx = idx

	_player.stream = _variants[idx]
	var base_pitch := 0.92 if heavy_sprint else 1.0
	_player.pitch_scale = clampf(base_pitch + randf_range(-pitch_jitter, pitch_jitter), 0.7, 1.35)
	_player.volume_db = volume_db + linear_to_db(clampf(intensity, 0.35, 1.5))
	_player.play()

func _build_variants() -> void:
	_variants.clear()
	var count := maxi(stream_variants, 1)
	for v in range(count):
		_variants.append(_generate_step_wav(1001 + v * 97))

func _generate_step_wav(seed_val: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	var duration := 0.28
	var sample_count := int(sample_rate * duration)
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)

	var phase := 0.0
	var mech_phase := 0.0
	var low_noise := 0.0
	var grit_prev := 0.0
	var base_freq := rng.randf_range(86.0, 104.0)
	var end_freq := rng.randf_range(34.0, 44.0)
	var grit_mix := clampf(scree_grit_amount, 0.0, 1.0)

	for i in range(sample_count):
		var t := float(i) / float(sample_rate)

		# Tiefer Metall-Aufschlag (Pitch-Drop)
		var freq := lerpf(end_freq, base_freq, exp(-t * 24.0))
		phase += TAU * freq / float(sample_rate)
		var thump := sin(phase) * exp(-t * 14.5)

		# Kurzer Servo-/Gelenk-Klick beim Aufsetzen
		mech_phase += TAU * 310.0 / float(sample_rate)
		var clank := sin(mech_phase) * exp(-t * 46.0) * 0.22

		# Dumpfer Boden-Stoß + knirschendes Geröll (leicht verzögert)
		var white := rng.randf_range(-1.0, 1.0)
		low_noise = lerpf(low_noise, white, 0.14)
		var body_noise := low_noise * exp(-t * 19.0) * 0.55

		var grit_t := maxf(t - 0.02, 0.0)
		var high_pass := white - grit_prev
		grit_prev = white
		var grit_env := exp(-grit_t * 16.0) * (1.0 if t >= 0.02 else 0.0)
		var scree := high_pass * grit_env * grit_mix * 0.38

		var sample := clampf((thump * 0.85 + clank + body_noise + scree), -1.0, 1.0)
		var s16 := int(roundf(sample * 32767.0))
		pcm.encode_s16(i * 2, s16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = pcm
	return wav
