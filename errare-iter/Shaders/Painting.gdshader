shader_type spatial;
// O passo 12 substitui a luz ambiente do Environment. Remova "ambient_light_disabled"
// se quiser somar o ambiente/GI do Godot também (aí baixe ambient_strength).
render_mode ambient_light_disabled;

group_uniforms Base;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
// Extra: textura pixelizada (efeito "nearest"). Liga/desliga sem trocar o filtro da textura.
uniform bool albedo_nearest = false;

group_uniforms Brush; // passos 4, 5 e 6
uniform sampler2D brush_texture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool brush_triplanar = false;       // extra: ignora a UV (bom p/ modelos com UV ruim)
uniform float brush_scale = 1.0;
uniform vec2 brush_speed = vec2(0.02, 0.01);
uniform float brush_fps : hint_range(0.0, 30.0) = 0.0; // extra: 0 = contínuo; >0 = "boil" em saltos
uniform bool brush_nearest = false;          // extra: pincel pixelizado (sombras em "blocos")

group_uniforms Lighting; // passos 2, 3 e 5
uniform bool half_lambert = false;           // extra: sombra mais aberta
uniform float brush_light_strength : hint_range(0.0, 1.0) = 0.25;
uniform int band_count : hint_range(1, 3) = 2;
uniform vec3 band_thresholds = vec3(0.15, 0.5, 0.8);
uniform float band_softness : hint_range(0.0, 0.2) = 0.02;
uniform bool shadows_affect_bands = true;    // sombras projetadas entram nas faixas

group_uniforms Color; // passo 7
uniform bool use_gradient = false;
uniform sampler2D shade_gradient : source_color, repeat_disable;
uniform vec4 shadow_color : source_color = vec4(0.35, 0.3, 0.45, 1.0);
uniform vec4 lit_color : source_color = vec4(1.0, 0.97, 0.9, 1.0);

group_uniforms Wiggle; // passos 9 e 10
uniform float wiggle_strength : hint_range(0.0, 0.1) = 0.01;
uniform float wiggle_scale = 1.0;
uniform vec2 wiggle_speed = vec2(0.03, -0.02);

group_uniforms Rim; // passo 11
uniform bool rim_enabled = false;
uniform vec4 rim_color : source_color = vec4(0.6, 0.75, 1.0, 1.0);
uniform float rim_strength : hint_range(0.0, 2.0) = 0.6;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;
uniform float rim_threshold : hint_range(0.0, 1.0) = 0.5;
uniform bool rim_only_in_shadow = true;

group_uniforms Specular; // extra
uniform bool specular_enabled = false;
uniform vec4 specular_color : source_color = vec4(1.0);
uniform float specular_size : hint_range(0.0, 1.0) = 0.2;
uniform float specular_strength : hint_range(0.0, 2.0) = 0.5;

group_uniforms Ambient; // passo 12
uniform bool custom_ambient = true;
uniform vec4 sky_color : source_color = vec4(0.55, 0.65, 0.85, 1.0);
uniform vec4 ground_color : source_color = vec4(0.35, 0.28, 0.22, 1.0);
uniform float ambient_strength : hint_range(0.0, 1.0) = 0.25;
uniform float ambient_softness : hint_range(0.01, 1.0) = 1.0; // 1 = degradê; perto de 0 = corte duro

varying vec3 v_world_pos;
varying vec3 v_world_normal;

// "Nearest" feito à mão: o filtro do sampler só pode ser escolhido na compilação, então
// prendemos a UV no CENTRO do texel. Ler o centro com filtro linear devolve a cor exata daquele
// texel = pixelizado. textureLod(0) evita que o mipmap borre os pixels de longe.
vec4 sample_tex(sampler2D tex, vec2 uv, bool nearest) {
	if (nearest) {
		vec2 size = vec2(textureSize(tex, 0));
		return textureLod(tex, (floor(uv * size) + 0.5) / size, 0.0);
	}
	return texture(tex, uv);
}

float anim_time() {
	return brush_fps > 0.0 ? floor(TIME * brush_fps) / brush_fps : TIME;
}

float brush_value(vec2 uv, vec3 wpos, vec3 wnrm, vec2 offset) {
	if (brush_triplanar) {
		vec3 w = pow(abs(wnrm), vec3(4.0));
		w /= (w.x + w.y + w.z);
		vec3 p = wpos * brush_scale;
		return sample_tex(brush_texture, p.zy + offset, brush_nearest).r * w.x
			+ sample_tex(brush_texture, p.xz + offset, brush_nearest).r * w.y
			+ sample_tex(brush_texture, p.xy + offset, brush_nearest).r * w.z;
	}
	return sample_tex(brush_texture, uv * brush_scale + offset, brush_nearest).r;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float t = anim_time();
	// 9-10: a textura do objeto "mexe" com o pincel.
	vec2 wig_uv = UV * wiggle_scale + wiggle_speed * t;
	vec2 wig = vec2(sample_tex(brush_texture, wig_uv, brush_nearest).r,
			sample_tex(brush_texture, wig_uv + vec2(0.37, 0.61), brush_nearest).r) - 0.5;
	// 8: cor do objeto (o Godot multiplica a luz por ALBEDO depois).
	vec3 base = sample_tex(albedo_texture, UV + wig * wiggle_strength, albedo_nearest).rgb * albedo_color.rgb;
	ALBEDO = base;

	// 12: ambiente céu/chão pela normal em espaço de mundo.
	if (custom_ambient) {
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float h = smoothstep(0.5 - ambient_softness * 0.5, 0.5 + ambient_softness * 0.5, n.y * 0.5 + 0.5);
		EMISSION = base * mix(ground_color.rgb, sky_color.rgb, h) * ambient_strength;
	}
}

void light() {
	// 1: light() próprio = o Godot não calcula a iluminação padrão; tudo é nosso.
	float t = anim_time();
	vec3 light_col = LIGHT_COLOR / PI;

	// 2: N·L.
	float ndl = dot(NORMAL, LIGHT);
	float l = half_lambert ? ndl * 0.5 + 0.5 : max(ndl, 0.0);
	// Luzes locais sempre usam ATTENUATION (é o alcance delas).
	if (shadows_affect_bands || !LIGHT_IS_DIRECTIONAL) {
		l *= ATTENUATION;
	}

	// 4-6: pincel desloca a luz ANTES do corte -> bordas pintadas.
	l += (brush_value(UV, v_world_pos, v_world_normal, brush_speed * t) - 0.5) * brush_light_strength;

	// 3: faixas duras.
	float band = smoothstep(band_thresholds.x - band_softness, band_thresholds.x + band_softness, l);
	if (band_count >= 2) {
		band += smoothstep(band_thresholds.y - band_softness, band_thresholds.y + band_softness, l);
	}
	if (band_count >= 3) {
		band += smoothstep(band_thresholds.z - band_softness, band_thresholds.z + band_softness, l);
	}
	band /= float(band_count);

	// 7: colorir.
	vec3 shade = use_gradient ? texture(shade_gradient, vec2(band, 0.5)).rgb
			: mix(shadow_color.rgb, lit_color.rgb, band);
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += shade * light_col;
	} else {
		// Omni/spot só somam a parte iluminada (senão a borda do alcance vira um "disco").
		DIFFUSE_LIGHT += shade * band * light_col;
	}

	// 11: rim light só na sombra.
	if (rim_enabled && LIGHT_IS_DIRECTIONAL) {
		float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
		float rim = smoothstep(rim_threshold - band_softness, rim_threshold + band_softness, fres);
		if (rim_only_in_shadow) {
			rim *= 1.0 - band;
		}
		SPECULAR_LIGHT += rim_color.rgb * rim * rim_strength * light_col;
	}

	// Extra: brilho toon (só na parte iluminada).
	if (specular_enabled) {
		float s = dot(NORMAL, normalize(LIGHT + VIEW));
		float edge = 1.0 - specular_size * 0.2;
		s = smoothstep(edge - band_softness, edge + band_softness, s) * band;
		SPECULAR_LIGHT += specular_color.rgb * s * specular_strength * light_col;
	}
}