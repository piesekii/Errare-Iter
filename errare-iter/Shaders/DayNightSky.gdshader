shader_type sky;
// Céu procedural: gradiente + estrelas + lua (com fases) + sol + nuvens.
// Os uniforms são controlados pelo script day_night_cycle.gd.

// ---- Gradiente ----
uniform vec3 sky_top_color : source_color = vec3(0.24, 0.5, 0.84);
uniform vec3 sky_horizon_color : source_color = vec3(0.66, 0.8, 0.94);
uniform vec3 ground_horizon_color : source_color = vec3(0.66, 0.8, 0.94);
uniform vec3 ground_bottom_color : source_color = vec3(0.1, 0.15, 0.2);
uniform float sky_curve = 0.25;

// ---- Sol ----
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);        // direção PARA o sol
uniform vec3 sun_color : source_color = vec3(1.0);
uniform float sun_size = 0.03;                      // raio angular (radianos)
uniform float sun_intensity = 3.0;

// ---- Lua ----
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);      // direção PARA a lua
uniform float moon_size = 0.045;                    // raio angular (radianos)
uniform float moon_intensity = 1.5;

// ---- Estrelas ----
uniform float star_visibility = 0.0;                // 0 = dia, 1 = noite fechada
uniform float star_scale = 70.0;
uniform float star_density = 0.06;
uniform float star_size = 0.12;

// ---- Nuvens ----
uniform float cloud_coverage = 0.45;
uniform float cloud_scale = 2.0;
uniform vec2 cloud_offset = vec2(0.0);
uniform vec3 cloud_light_color : source_color = vec3(1.0);
uniform vec3 cloud_shadow_color : source_color = vec3(0.56, 0.62, 0.72);

// ---------------------------------------------------------------- ruído

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

// ---------------------------------------------------------------- estrelas

vec3 stars(vec3 dir) {
	vec3 p = dir * star_scale;
	vec3 cell = floor(p);
	vec3 f = fract(p);
	vec3 r = hash33(cell);

	float present = step(1.0 - star_density, hash13(cell + 19.19));
	vec3 pos = 0.3 + 0.4 * r;                               // posição da estrela dentro da célula
	float rad = star_size * (0.5 + hash13(cell + 3.7));     // tamanho variado
	float d = length(f - pos);
	float s = (1.0 - smoothstep(0.0, rad, d)) * present;

	float twinkle = 0.75 + 0.25 * sin(TIME * (1.5 + 3.0 * r.x) + r.y * 6.2831);
	float bright = 0.5 + 1.5 * hash13(cell + 7.3);
	vec3 tint = mix(vec3(0.7, 0.8, 1.0), vec3(1.0, 0.88, 0.7), r.z);
	return tint * s * twinkle * bright;
}

// ---------------------------------------------------------------- nuvens

vec4 clouds(vec3 dir) {
	float fade = smoothstep(0.02, 0.28, dir.y);
	if (fade <= 0.0) {
		return vec4(0.0);
	}

	vec2 uv = dir.xz / (dir.y + 0.15) * cloud_scale + cloud_offset;
	float thr = mix(0.85, 0.35, cloud_coverage);
	float n = fbm(uv);
	float dens = smoothstep(thr, thr + 0.2, n);
	if (dens <= 0.0) {
		return vec4(0.0);
	}

	// Iluminação: compara a densidade com um ponto deslocado na direção do sol
	vec2 to_sun = vec2(0.0, 1.0);
	float len = length(sun_dir.xz);
	if (len > 0.001) {
		to_sun = sun_dir.xz / len;
	}
	float n2 = fbm(uv + to_sun * 0.12);
	float lit = clamp(0.55 + (n - n2) * 4.0, 0.0, 1.0);
	float thick = smoothstep(thr + 0.1, thr + 0.35, n);
	lit *= mix(1.0, 0.7, thick);

	vec3 col = mix(cloud_shadow_color, cloud_light_color, lit);

	// Borda prateada nas partes finas perto do sol e da lua
	float thin = 1.0 - thick;
	col += sun_color * pow(max(dot(dir, sun_dir), 0.0), 10.0) * 0.4 * thin;
	col += vec3(0.55, 0.65, 1.0) * pow(max(dot(dir, moon_dir), 0.0), 20.0) * 0.4 * thin;

	return vec4(col, dens * fade * 0.95);
}

// ---------------------------------------------------------------- céu

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = dir.y;

	// Gradiente base (é só isso que vai para a luz ambiente / reflexos)
	vec3 col;
	if (h >= 0.0) {
		col = mix(sky_horizon_color, sky_top_color, pow(h, sky_curve));
	} else {
		col = mix(ground_horizon_color, ground_bottom_color, pow(-h, 0.5));
	}

	if (!AT_CUBEMAP_PASS) {
		// --- Estrelas ---
		if (star_visibility > 0.001) {
			col += stars(dir) * star_visibility * smoothstep(0.0, 0.2, h) * 1.5;
		}

		// --- Lua ---
		float md = dot(dir, moon_dir);
		if (md > 0.0) {
			float mmask = smoothstep(-0.03, 0.02, h);
			col += vec3(0.55, 0.65, 1.0) * pow(md, 300.0) * 0.35 * mmask;

			vec3 mup = vec3(0.0, 1.0, 0.0);
			if (abs(moon_dir.y) > 0.99) {
				mup = vec3(1.0, 0.0, 0.0);
			}
			vec3 mright = normalize(cross(moon_dir, mup));
			vec3 mtop = cross(mright, moon_dir);
			vec2 muv = vec2(dot(dir, mright), dot(dir, mtop)) / moon_size;
			float r = length(muv);
			if (r < 1.0) {
				// Esfera iluminada pelo sol: a fase sai da posição do sol em relação à lua
				vec3 n = vec3(muv, sqrt(1.0 - r * r));
				vec3 l = vec3(dot(sun_dir, mright), dot(sun_dir, mtop), -dot(sun_dir, moon_dir));
				float lit = smoothstep(-0.03, 0.12, dot(n, l));
				float maria = 0.72 + 0.28 * fbm(muv * 3.0 + 5.0);
				vec3 mcol = vec3(0.96, 0.95, 0.88) * lit * maria * moon_intensity;
				float edge = (1.0 - smoothstep(0.93, 1.0, r)) * mmask;
				col = mix(col, mcol, edge * (0.12 + 0.88 * lit));
			}
		}

		// --- Sol ---
		float sd = dot(dir, sun_dir);
		float sun_mask = smoothstep(-0.03, 0.02, h);
		float disc = smoothstep(cos(sun_size * 1.2), cos(sun_size), sd);
		float glow = pow(max(sd, 0.0), 24.0) * 0.5 + pow(max(sd, 0.0), 4.0) * 0.12;
		col += sun_color * (disc * sun_intensity * sun_mask + glow * smoothstep(-0.25, 0.1, h));

		// --- Nuvens (por cima de tudo) ---
		vec4 c = clouds(dir);
		col = mix(col, c.rgb, c.a);
	}

	COLOR = col;
}
