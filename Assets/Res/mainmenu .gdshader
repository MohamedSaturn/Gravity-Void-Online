shader_type canvas_item;

uniform float scroll_speed = 0.018;

void fragment() {
	vec2 uv = UV;
	float time = TIME;

	// Broad, slow color bands form a seamless scrolling far layer.
	float far_x = fract(uv.x + time * scroll_speed);
	float far_wave = 0.5 + 0.5 * sin(far_x * 6.28318 + sin(uv.y * 4.0) * 1.2);
	float far_band = exp(-pow((uv.y - (0.48 + (far_wave - 0.5) * 0.22)) * 3.0, 2.0));

	// A second, dimmer layer moves faster to give the background gentle parallax.
	float near_x = fract(uv.x + time * scroll_speed * 2.4 + uv.y * 0.08);
	float near_wave = 0.5 + 0.5 * sin(near_x * 12.56637 + sin(uv.y * 6.0) * 0.7);
	float near_band = exp(-pow((uv.y - (0.54 + (near_wave - 0.5) * 0.16)) * 7.0, 2.0));

	vec3 color = vec3(0.035, 0.045, 0.105);
	color = mix(color, vec3(0.095, 0.075, 0.22), far_band * 0.58);
	color = mix(color, vec3(0.12, 0.09, 0.26), near_band * 0.24);
	float edge_glow = 1.0 - smoothstep(0.0, 0.72, uv.y);
	color += vec3(0.035, 0.025, 0.085) * edge_glow;

	COLOR = vec4(color, 1.0) * COLOR;
}
