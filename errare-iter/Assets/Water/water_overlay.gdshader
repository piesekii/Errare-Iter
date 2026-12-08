shader_type canvas_item;
// Tela debaixo d'água: ondulação + leve desfoque + tinta. Base do SimpleFPSController (CC0).

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.05, 0.2, 0.35, 0.35);
uniform float ripple_strength = 0.02;
uniform float ripple_speed = 1.5;
uniform float ripple_density = 10.0;
uniform float blur_radius = 0.001;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 delta = uv - vec2(0.5);
	float dist = length(delta);
	float angle = atan(delta.y, delta.x);
	uv.x += cos(angle * ripple_density + TIME * ripple_speed) * ripple_strength * dist;
	uv.y += sin(angle * ripple_density + TIME * ripple_speed) * ripple_strength * dist;

	vec4 color = vec4(0.0);
	float total = 0.0;
	for (float x = -2.0; x <= 2.0; x++) {
		for (float y = -2.0; y <= 2.0; y++) {
			color += texture(screen_texture, uv + vec2(x, y) * blur_radius);
			total += 1.0;
		}
	}
	color /= total;
	COLOR = vec4(mix(color.rgb, tint.rgb, tint.a), 1.0);
}
