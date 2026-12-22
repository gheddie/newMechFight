class_name MechDetailBuilder
extends RefCounted

static func build_details(skeleton: Skeleton3D) -> void:
	if not skeleton:
		return

	# 1. Flecktarn-Materialien (Dunkelgrün, Braun, Ocker + schwarze Füße bei y < 0.14)
	var mat_camo_main := _create_flecktarn_material(1.0)
	var mat_camo_accent := _create_flecktarn_material(0.88)

	# 2. Bestehende Panzer-Materialien des glTF-Mechs umstellen
	_apply_camo_to_existing_meshes(skeleton, mat_camo_main, mat_camo_accent)

	# 3. Weitere Materialien (Schwarzer Fuß-Stahl, Gunmetal, Cyan, Sprengköpfe)
	var mat_black_foot := StandardMaterial3D.new()
	mat_black_foot.albedo_color = Color(0.05, 0.055, 0.06)
	mat_black_foot.metallic = 0.82
	mat_black_foot.roughness = 0.35

	var mat_gunmetal := StandardMaterial3D.new()
	mat_gunmetal.albedo_color = Color(0.11, 0.12, 0.14)
	mat_gunmetal.metallic = 0.90
	mat_gunmetal.roughness = 0.28

	var mat_cyan := StandardMaterial3D.new()
	mat_cyan.albedo_color = Color(0.15, 0.85, 0.98)
	mat_cyan.emission_enabled = true
	mat_cyan.emission = Color(0.08, 0.65, 0.85)
	mat_cyan.emission_energy_multiplier = 2.2

	var mat_warhead := StandardMaterial3D.new()
	mat_warhead.albedo_color = Color(0.75, 0.18, 0.15)
	mat_warhead.metallic = 0.4
	mat_warhead.roughness = 0.35

	# 4. TORSO (Spine): Raketenwerfer, Rückenreaktor & Brustpanzer
	var spine_att := _attach_to_bone(skeleton, "Spine")
	if spine_att:
		for side in [-1.0, 1.0]:
			var pod_pos := Vector3(side * 0.36, 0.48, 0.02)
			_add_box(spine_att, Vector3(0.22, 0.22, 0.34), pod_pos, mat_camo_accent)
			_add_box(spine_att, Vector3(0.24, 0.04, 0.36), pod_pos + Vector3(0, 0.11, 0), mat_gunmetal)
			for rx in [-0.05, 0.05]:
				for ry in [-0.05, 0.05]:
					var tube_pos := pod_pos + Vector3(rx, ry, -0.17)
					_add_cyl(spine_att, 0.032, 0.04, tube_pos, Vector3(PI * 0.5, 0, 0), mat_gunmetal)
					_add_cyl(spine_att, 0.024, 0.03, tube_pos + Vector3(0, 0, -0.01), Vector3(PI * 0.5, 0, 0), mat_warhead)

		_add_box(spine_att, Vector3(0.36, 0.34, 0.16), Vector3(0, 0.24, 0.22), mat_camo_main)
		_add_box(spine_att, Vector3(0.26, 0.22, 0.18), Vector3(0, 0.24, 0.24), mat_gunmetal)
		for side in [-1.0, 1.0]:
			_add_box(spine_att, Vector3(0.06, 0.16, 0.04), Vector3(side * 0.07, 0.24, 0.32), mat_cyan)
			_add_cyl(spine_att, 0.055, 0.12, Vector3(side * 0.11, 0.07, 0.24), Vector3(0.35, 0, 0), mat_gunmetal)

		_add_box(spine_att, Vector3(0.32, 0.14, 0.06), Vector3(0, 0.22, -0.25), mat_camo_accent, Vector3(0.2, 0, 0))

	# 5. KOPF (Head): Sensor-Antenne & Seitenkameras
	var head_att := _attach_to_bone(skeleton, "Head")
	if head_att:
		_add_box(head_att, Vector3(0.04, 0.08, 0.08), Vector3(0.11, 0.06, 0.02), mat_gunmetal)
		_add_cyl(head_att, 0.008, 0.28, Vector3(0.11, 0.22, 0.03), Vector3(-0.15, 0, 0), mat_gunmetal)
		_add_box(head_att, Vector3(0.022, 0.022, 0.022), Vector3(0.11, 0.35, 0.05), mat_cyan)
		_add_cyl(head_att, 0.03, 0.10, Vector3(-0.11, 0.04, -0.04), Vector3(PI * 0.5, 0, 0), mat_gunmetal)
		_add_cyl(head_att, 0.02, 0.02, Vector3(-0.11, 0.04, -0.09), Vector3(PI * 0.5, 0, 0), mat_cyan)

	# 6. ARME (UpperArm & Forearm)
	for side_str in ["L", "R"]:
		var s := 1.0 if side_str == "L" else -1.0
		var upper_att := _attach_to_bone(skeleton, "UpperArm." + side_str)
		if upper_att:
			_add_box(upper_att, Vector3(0.18, 0.16, 0.22), Vector3(s * 0.05, -0.04, 0), mat_camo_accent, Vector3(0, 0, -s * 0.25))
			_add_box(upper_att, Vector3(0.14, 0.04, 0.18), Vector3(s * 0.08, 0.04, 0), mat_camo_main, Vector3(0, 0, -s * 0.25))

		var fore_att := _attach_to_bone(skeleton, "Forearm." + side_str)
		if fore_att:
			_add_box(fore_att, Vector3(0.13, 0.24, 0.15), Vector3(0, -0.15, -0.02), mat_camo_main)
			_add_box(fore_att, Vector3(0.09, 0.16, 0.06), Vector3(s * 0.06, -0.14, 0.02), mat_gunmetal)
			for barrel_x in [-0.032, 0.032]:
				_add_cyl(fore_att, 0.018, 0.22, Vector3(barrel_x, -0.32, -0.03), Vector3.ZERO, mat_gunmetal)
				_add_cyl(fore_att, 0.024, 0.05, Vector3(barrel_x, -0.42, -0.03), Vector3.ZERO, mat_camo_accent)

	# 7. HÜFTE, BEINE & SCHWARZE FÜSSE
	var pelvis_att := _attach_to_bone(skeleton, "Pelvis")
	if pelvis_att:
		for side in [-1.0, 1.0]:
			_add_box(pelvis_att, Vector3(0.05, 0.18, 0.24), Vector3(side * 0.24, -0.04, 0), mat_camo_accent, Vector3(0, 0, side * 0.18))
		_add_box(pelvis_att, Vector3(0.16, 0.16, 0.08), Vector3(0, -0.05, -0.16), mat_gunmetal)

	for side_str in ["L", "R"]:
		var s := 1.0 if side_str == "L" else -1.0
		var thigh_att := _attach_to_bone(skeleton, "Thigh." + side_str)
		if thigh_att:
			_add_box(thigh_att, Vector3(0.05, 0.24, 0.18), Vector3(s * 0.11, -0.18, 0), mat_camo_main)

		var shin_att := _attach_to_bone(skeleton, "Shin." + side_str)
		if shin_att:
			_add_box(shin_att, Vector3(0.15, 0.14, 0.10), Vector3(0, -0.04, -0.12), mat_camo_accent, Vector3(-0.2, 0, 0))
			_add_box(shin_att, Vector3(0.13, 0.24, 0.06), Vector3(0, -0.22, -0.11), mat_camo_main)
			_add_cyl(shin_att, 0.018, 0.28, Vector3(s * 0.09, -0.18, 0.05), Vector3(0.12, 0, 0), mat_gunmetal)

		# Schwarze Fuß-Panzerplatten & Zehen-Klauen an Foot.L / Foot.R
		var foot_att := _attach_to_bone(skeleton, "Foot." + side_str)
		if foot_att:
			_add_box(foot_att, Vector3(0.17, 0.05, 0.24), Vector3(0, -0.01, -0.04), mat_black_foot)
			for toe_x in [-0.05, 0.05]:
				_add_box(foot_att, Vector3(0.055, 0.045, 0.10), Vector3(toe_x, -0.02, -0.17), mat_black_foot, Vector3(0.15, 0, 0))

static func _apply_camo_to_existing_meshes(skeleton: Skeleton3D, mat_main: Material, mat_accent: Material) -> void:
	for child in skeleton.get_children():
		if child is MeshInstance3D and child.mesh:
			var mi := child as MeshInstance3D
			for surf_idx in range(mi.mesh.get_surface_count()):
				var orig_mat := mi.get_active_material(surf_idx)
				if orig_mat:
					var m_name := orig_mat.resource_name.to_lower()
					if "slate" in m_name or surf_idx == 0:
						mi.set_surface_override_material(surf_idx, mat_main)
					elif "blue" in m_name or "steiner" in m_name or surf_idx == 1:
						mi.set_surface_override_material(surf_idx, mat_accent)

static func _create_flecktarn_material(brightness: float = 1.0) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;

uniform vec3 col_dark_green : source_color = vec3(0.10, 0.20, 0.09);
uniform vec3 col_brown : source_color = vec3(0.28, 0.17, 0.09);
uniform vec3 col_ochre : source_color = vec3(0.55, 0.41, 0.17);
uniform vec3 col_foot_black : source_color = vec3(0.05, 0.055, 0.06);
uniform float foot_cutoff_y = 0.14;
uniform float scale = 8.5;
uniform float brightness = 1.0;
uniform float metallic_val = 0.35;
uniform float roughness_val = 0.58;

varying vec3 local_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3d(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i + vec3(0,0,0)), hash(i + vec3(1,0,0)), f.x),
			mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x),
			mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y),
		f.z
	);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	if (local_pos.y < foot_cutoff_y) {
		ALBEDO = col_foot_black;
		METALLIC = 0.82;
		ROUGHNESS = 0.35;
	} else {
		vec3 p = local_pos * scale;
		float n1 = noise3d(p);
		float n2 = noise3d(p * 2.3 + vec3(4.2, 1.7, 8.9));
		float pattern = n1 * 0.68 + n2 * 0.32;

		vec3 camo = col_dark_green;
		if (pattern > 0.56) {
			camo = col_ochre;
		} else if (pattern > 0.39) {
			camo = col_brown;
		}

		ALBEDO = camo * brightness;
		METALLIC = metallic_val;
		ROUGHNESS = roughness_val;
	}
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("brightness", brightness)
	return mat

static func _attach_to_bone(skeleton: Skeleton3D, bone_name: String) -> BoneAttachment3D:
	if skeleton.find_bone(bone_name) == -1:
		return null
	var attachment := BoneAttachment3D.new()
	attachment.name = bone_name + "_Details"
	attachment.bone_name = bone_name
	skeleton.add_child(attachment)
	return attachment

static func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)

static func _add_cyl(parent: Node3D, radius: float, height: float, pos: Vector3, rot: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 12
	mi.mesh = cyl
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
