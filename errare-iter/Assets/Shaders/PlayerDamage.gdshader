shader_type canvas_item;

uniform vec4 vignette_color : source_color = vec4(0.6, 0.0, 0.0, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float radius : hint_range(0.0, 1.0) = 0.7;
uniform float softness : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	vec2 uv = UV - vec2(0.5);
	float dist = length(uv) * 1.4142; // normaliza a distância até o canto para ~1.0

	// edge = 0 no centro, 1 nas bordas
	float edge = smoothstep(radius - softness, radius, dist);

	COLOR = vec4(vignette_color.rgb, vignette_color.a * edge * intensity);
}