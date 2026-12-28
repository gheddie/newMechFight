shader_type spatial;

uniform vec4 color_a : source_color = vec4(0.19, 0.21, 0.25, 1.0);
uniform vec4 color_b : source_color = vec4(0.24, 0.27, 0.32, 1.0);
uniform vec4 minor_line_color : source_color = vec4(0.34, 0.39, 0.46, 1.0);
uniform vec4 major_line_color : source_color = vec4(0.55, 0.66, 0.80, 1.0);
uniform float cell_size = 1.0;
uniform float major_step = 5.0;
uniform float line_width = 0.03;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 coord, float step_size, float width) {
	vec2 p = coord / step_size;
	vec2 g = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	float line = min(g.x, g.y);
	return 1.0 - clamp(line - (width / max(fwidth(p.x), 0.0001)) * 0.25, 0.0, 1.0);
}

void fragment() {
	vec2 xz = world_pos.xz;
	vec2 tile = floor(xz / cell_size);
	float checker = mod(tile.x + tile.y, 2.0);
	vec3 base = mix(color_a.rgb, color_b.rgb, checker);

	float minor = grid_line(xz, cell_size, line_width);
	float major = grid_line(xz, major_step, line_width * 1.6);

	vec3 col = mix(base, minor_line_color.rgb, minor * 0.65);
	col = mix(col, major_line_color.rgb, major * 0.85);

	ALBEDO = col;
	ROUGHNESS = 0.85;
}
