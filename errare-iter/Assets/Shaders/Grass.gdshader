shader_type spatial;
// GRAMA no estilo do Painting.gdshader (mesmas faixas, pincel, wiggle, rim e ambiente) +
// vento, balanço, translucidez (SSS) e pisoteio do player/inimigos.
//
// Base e topo vêm da ALTURA DO MODELO: Y = 0 é o pé (prenda a origem no pé da grama no Blender)
// e `blade_height` é o topo (o import preenche com a altura da mesh).
// `tramplers` é preenchido em tempo de jogo pelo GrassField (grupo "grass_trampler").
render_mode ambient_light_disabled, cull_disabled;

group_uniforms Base;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
// Extra: textura pixelizada (efeito "nearest"). Liga/desliga sem trocar o filtro da textura.
uniform bool albedo_nearest = false;
// Transparência por corte (barato, sem ordenar): abaixo deste alfa o pixel some.
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.1;
// Degradê da base ao topo (multiplica a cor): base mais escura dá volume ao tufo.
uniform vec4 root_color : source_color = vec4(0.55, 0.6, 0.45, 1.0);
// Variação aleatória do root_color por tufo (0 = todos iguais): cada tufo sorteia um brilho e
// um leve desvio de cor, fixos (não piscam), a partir da posição dele no mundo.
uniform float root_color_variation : hint_range(0.0, 1.0) = 0.15;
uniform vec4 tip_color : source_color = vec4(1.0);
uniform float color_gradient_power : hint_range(0.25, 4.0) = 4.0;

group_uniforms Shape;
// Altura do topo no espaço do modelo (m). O import preenche com a altura da mesh.
uniform float blade_height = 1.5;
// Como a curva dobra: 1 = reta; 2 = mais natural (a base quase não mexe).
uniform float bend_curve : hint_range(1.0, 4.0) = 0.385;
// Puxa as normais para cima: o tufo inteiro recebe luz por igual (sem "planos" visíveis).
uniform float normal_up : hint_range(0.0, 1.0) = 0.0;

group_uniforms Wind;
uniform vec2 wind_direction = vec2(1.0, 0.3);
// Quanto o topo anda com a rajada mais forte (m).
uniform float wind_strength : hint_range(0.0, 1.0) = 0.25;
uniform float wind_speed = 1.2;
// Tamanho das rajadas no mundo: menor = rajadas maiores.
uniform float wind_scale = 0.15;
// Contraste das rajadas: alto = ondas bem marcadas, baixo = vento constante.
uniform float gust_contrast : hint_range(0.5, 4.0) = 1.5;

group_uniforms Sway;
// Balanço leve de cada tufo, mesmo sem vento (cada um com sua fase).
uniform float sway_strength : hint_range(0.0, 0.3) = 0.04;
uniform float sway_speed = 2.0;

group_uniforms Trample;
// xyz = pés de quem pisa, w = raio (0 = vazio). Preenchido pelo GrassField.
uniform vec4 tramplers[16];
// Empurra para o lado (fração da altura).
uniform float trample_strength : hint_range(0.0, 1.5) = 0.8;
// Amassa para baixo (fração da altura).
uniform float trample_flatten : hint_range(0.0, 1.0) = 0.7;
// Só amassa se os pés estiverem até esta altura acima da base (pulando por cima não amassa).
uniform float trample_height = 1.0;

group_uniforms Translucency; // subsurface scattering
// Luz atravessando as folhas quando você olha contra a luz.
uniform bool sss_enabled = true;
uniform vec4 sss_color : source_color = vec4(0.75, 0.95, 0.35, 1.0);
uniform float sss_strength : hint_range(0.0, 3.0) = 0.8;
uniform float sss_power : hint_range(1.0, 16.0) = 4.0;
// Entorta a direção da luz pela normal (0 = só contraluz exata; maior = mais espalhado).
uniform float sss_distortion : hint_range(0.0, 1.0) = 0.3;

group_uniforms Distance;
// A grama "dissolve" entre estas distâncias da câmera (m).
uniform float fade_start = 25.0;
uniform float fade_end = 35.0;

group_uniforms Brush; // passos 4, 5 e 6
uniform sampler2D brush_texture : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool brush_triplanar = false;       // extra: ignora a UV (bom p/ modelos com UV ruim)
uniform float brush_scale = 1.0;
uniform vec2 brush_speed = vec2(0.02, 0.01);
uniform float brush_fps : hint_range(0.0, 30.0) = 0.0; // extra: 0 = contínuo; >0 = "boil" em saltos
uniform bool brush_nearest = true;          // extra: pincel pixelizado (sombras em "blocos")

group_uniforms Lighting; // passos 2, 3 e 5
uniform bool half_lambert = true;           // extra: sombra mais aberta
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
uniform float wiggle_strength : hint_range(0.0, 0.1) = 0.1;
uniform float wiggle_scale = 4.5;
uniform vec2 wiggle_speed = vec2(0.71, 0.095);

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
varying float v_height;   // 0 = pé, 1 = topo
varying vec3 v_root_color; // root_color já com a variação deste tufo

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Ruído suave (value noise) para as rajadas: dispensa textura.
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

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
	float h = clamp(VERTEX.y / max(blade_height, 0.001), 0.0, 1.0);
	v_height = h;
	float bend = pow(h, bend_curve);
	mat3 to_world = mat3(MODEL_MATRIX);
	mat3 to_local = inverse(to_world);
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;   // pé deste tufo no mundo
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float world_height = blade_height * length(to_world[1]);    // altura real (com a escala)

	// Pisoteio: empurra para longe dos pés e amassa para baixo.
	vec2 push = vec2(0.0);
	float press = 0.0;
	for (int i = 0; i < 16; i++) {
		vec4 t = tramplers[i];
		if (t.w <= 0.0) {
			continue;
		}
		vec2 d = wpos.xz - t.xz;
		float dist = length(d);
		float k = 1.0 - smoothstep(t.w * 0.3, t.w, dist);
		float above = t.y - root.y;
		k *= step(-0.3, above) * (1.0 - smoothstep(trample_height * 0.7, trample_height, above));
		push += (dist > 0.0001 ? d / dist : vec2(0.0)) * k;
		press = max(press, k);
	}
	if (length(push) > 1.0) {
		push = normalize(push);
	}

	// Vento (rajadas que viajam pelo mundo) + balanço próprio de cada tufo.
	vec2 dir = normalize(wind_direction + vec2(0.00001));
	float gust = value_noise(root.xz * wind_scale - dir * TIME * wind_speed * wind_scale * 4.0);
	gust = pow(gust, gust_contrast);
	float phase = hash21(root.xz) * 6.2831;

	// Cor da base deste tufo: brilho e desvio de cor sorteados pela posição (sempre os mesmos).
	vec3 rnd = vec3(hash21(root.xz + 11.7), hash21(root.xz * 1.37 + 3.1), hash21(root.xz * 0.73 + 7.9)) - 0.5;
	float brightness = 1.0 + (hash21(root.xz + 41.3) - 0.5) * root_color_variation;
	v_root_color = max(root_color.rgb * brightness + rnd * root_color_variation * 0.35, vec3(0.0));
	vec2 sway = vec2(sin(TIME * sway_speed + phase), cos(TIME * sway_speed * 0.83 + phase * 1.7));
	vec3 offset = vec3(0.0);
	offset.xz = (dir * gust * wind_strength + sway * sway_strength) * (1.0 - press);   // pisada segura o vento
	offset.xz += push * trample_strength * world_height;
	offset.y -= press * trample_flatten * world_height;
	VERTEX += to_local * (offset * bend);

	// Normais puxadas para cima (luz uniforme no tufo).
	vec3 up_local = normalize(to_local * vec3(0.0, 1.0, 0.0));
	NORMAL = normalize(mix(NORMAL, up_local, normal_up));

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(to_world * NORMAL);
}

void fragment() {
	float t = anim_time();
	// 9-10: a textura do objeto "mexe" com o pincel.
	vec2 wig_uv = UV * wiggle_scale + wiggle_speed * t;
	vec2 wig = vec2(sample_tex(brush_texture, wig_uv, brush_nearest).r,
			sample_tex(brush_texture, wig_uv + vec2(0.37, 0.61), brush_nearest).r) - 0.5;
	// 8: cor do objeto (o Godot multiplica a luz por ALBEDO depois).
	vec4 tex = sample_tex(albedo_texture, UV + wig * wiggle_strength, albedo_nearest);
	vec3 base = tex.rgb * albedo_color.rgb * mix(v_root_color, tip_color.rgb, pow(v_height, color_gradient_power));
	ALBEDO = base;

	// Corte do alfa + "dissolver" com a distância (pontilhado, sem custo de transparência).
	float dist = length(v_world_pos - CAMERA_POSITION_WORLD);
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	ALPHA = tex.a * albedo_color.a * step(hash21(FRAGCOORD.xy), fade);
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;

	// 12: ambiente céu/chão pela normal em espaço de mundo.
	if (custom_ambient) {
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float h = smoothstep(0.5 - ambient_softness * 0.5, 0.5 + ambient_softness * 0.5, n.y * 0.5 + 0.5);
		EMISSION = base * mix(ground_color.rgb, sky_color.rgb, h) * ambient_strength;
	}
}

void light() {
	// Translucidez: luz que atravessa a folha vista contra a luz (mais forte perto do topo).
	if (sss_enabled) {
		vec3 lh = normalize(LIGHT + NORMAL * sss_distortion);
		float back = pow(clamp(dot(VIEW, -lh), 0.0, 1.0), sss_power) * sss_strength;
		DIFFUSE_LIGHT += sss_color.rgb * back * (LIGHT_COLOR / PI) * ATTENUATION * mix(0.3, 1.0, v_height);
	}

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