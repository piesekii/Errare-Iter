class_name DayNightCycle
extends Node3D
## Ciclo dia/noite: hora do PC, céu com estrelas/lua/nuvens, Volumetric Fog e neblina baixa (FogVolume).
## Requer renderer Forward+ ou Mobile (volumetric fog não funciona no Compatibility).

const CLOUD_WIND := Vector2(0.010, 0.004)   # deslocamento das nuvens por segundo (velocidade 1.0)

@export var sun: DirectionalLight3D
@export var world_env: WorldEnvironment

@export_group("Tempo")
@export var freeze_time := false                     # congela o tempo (útil para ajustar a neblina)
@export var use_system_time := true                  # true = usa a hora local do PC
@export var day_length := 120.0                      # segundos por dia (se use_system_time = false)
@export_range(0.0, 1.0) var time_of_day := 0.3       # 0 = meia-noite, 0.25 = 6h, 0.5 = meio-dia, 0.75 = 18h

@export_group("Sky colors")
@export var day_top := Color("3d7fd6")
@export var day_horizon := Color("a9cdf0")
@export var night_top := Color("03050f")
@export var night_horizon := Color("0f1830")
@export var sunset_tint := Color("ff7b3a")
@export var cloud_day_light := Color("ffffff")
@export var cloud_day_shadow := Color("8f9db5")
@export var cloud_night_light := Color("2b3757")
@export var cloud_night_shadow := Color("070b18")

@export_group("Estrelas, lua e nuvens")
@export var sky_shader: Shader                       # day_night_sky.gdshader (se vazio, tenta res://day_night_sky.gdshader)
@export_range(0.0, 0.3) var star_density := 0.06     # quantidade de estrelas
@export_range(0.03, 0.3) var star_size := 0.12
@export_range(0.0, 1.0) var moon_phase := 0.5        # 0 = nova, 0.25 = crescente, 0.5 = cheia, 0.75 = minguante
@export var use_real_moon_phase := false             # true = calcula a fase pela data do PC
@export_range(0.01, 0.15) var moon_size := 0.045     # raio angular em radianos (a lua real é ~0.0045)
@export var moon_light_energy := 0.25                # força da luz da lua à noite
@export var moon_shadows := true
@export_range(0.0, 1.0) var cloud_coverage := 0.45   # 0 = céu limpo, 1 = encoberto
@export_range(0.5, 6.0) var cloud_scale := 2.0       # maior = nuvens menores e mais numerosas
@export var cloud_speed := 1.0

@export_group("Clima")
@export_range(0.0, 1.0) var overcast := 0.0          # 0 = tempo aberto, 1 = céu fechado e escuro (o script de chuva controla)
var lightning_flash := 0.0                           # 0..1, usado pelos relâmpagos

@export_group("Volumetric Fog")
@export var ground_fog: FogVolume
@export var day_fog := Color("c5d8ee")
@export var night_fog := Color("0a1020")
@export var base_density_day := 0.001                # névoa global com o ar limpo (tarde)
@export var base_density_peak := 0.008               # névoa global no pico da neblina (amanhecer)
@export var ground_max_density := 0.15               # densidade máxima da neblina baixa
@export var ground_min_height := 1.0                 # altura mínima da neblina baixa
@export var ground_max_height := 5.0                 # altura máxima (no pico)
@export var ground_base_y := 0.0                     # Y do chão no seu mundo
@export var sun_volumetric_energy := 1.0             # quanto o sol ilumina a neblina volumétrica

@export_group("Neblina realista (horas)")
@export_range(0.0, 1.0) var fog_strength := 1.0      # 0 = dia seco/limpo, 1 = dia úmido e nebuloso
@export var fog_form_hour := 18.0                    # começa a se formar (ar esfriando)
@export var fog_peak_hour := 6.0                     # chega ao máximo (perto do nascer do sol)
@export var fog_burn_start_hour := 6.5               # sol começa a esquentar e a dissipar
@export var fog_burn_end_hour := 10.0                # neblina some por completo

var env: Environment
var sky_mat: ProceduralSkyMaterial          # só usado se o shader do céu não for encontrado
var sky_shader_mat: ShaderMaterial
var custom_sky := false
var moon_light: DirectionalLight3D
var cloud_offset := Vector2.ZERO
var wind_vector := Vector2.ZERO                       # se diferente de zero, substitui o vento padrão das nuvens (o WindSystem preenche)
var daylight := 1.0                                  # 0 = noite, 1 = dia (lido por outros scripts, ex.: NightLights)


func _ready() -> void:
	env = world_env.environment
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY


	# Céu customizado (estrelas, lua, nuvens). Se o shader não existir, cai no céu procedural simples.
	if sky_shader == null and ResourceLoader.exists("res://day_night_sky.gdshader"):
		sky_shader = load("res://day_night_sky.gdshader") as Shader
	if sky_shader != null:
		sky_shader_mat = ShaderMaterial.new()
		sky_shader_mat.shader = sky_shader
		env.sky.sky_material = sky_shader_mat
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.sky.radiance_size = Sky.RADIANCE_SIZE_128
		custom_sky = true
	else:
		push_warning("DayNight: day_night_sky.gdshader não encontrado. Usando céu simples (sem estrelas, lua e nuvens).")
		if not (env.sky.sky_material is ProceduralSkyMaterial):
			env.sky.sky_material = ProceduralSkyMaterial.new()
		sky_mat = env.sky.sky_material

	# Luz da lua (criada automaticamente)
	moon_light = DirectionalLight3D.new()
	moon_light.name = "MoonLight"
	moon_light.light_color = Color("9db7ff")
	moon_light.light_energy = 0.0
	moon_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY   # não desenha disco extra no céu
	add_child(moon_light)

	# Volumetric fog
	env.volumetric_fog_enabled = true
	sun.light_volumetric_fog_energy = sun_volumetric_energy

	if use_system_time:
		time_of_day = _get_system_time_of_day()
	_update()

func _process(delta: float) -> void:
	var cloud_wind := wind_vector if wind_vector != Vector2.ZERO else CLOUD_WIND
	cloud_offset += cloud_wind * cloud_speed * (1.0 + overcast) * delta

	if use_system_time:
		time_of_day = _get_system_time_of_day()
	elif not freeze_time:
		time_of_day = fposmod(time_of_day + delta / day_length, 1.0)
	_update()

func _get_system_time_of_day() -> float:
	var t := Time.get_time_dict_from_system()   # hora local do PC
	var seconds: float = t.hour * 3600.0 + t.minute * 60.0 + t.second
	return seconds / 86400.0

# Fase da lua: 0 = nova, 0.5 = cheia. Pode vir da data real do PC.
func _get_moon_phase() -> float:
	if not use_real_moon_phase:
		return moon_phase
	# Referência: lua nova em 06/01/2000 18:14 UTC; ciclo sinódico de 29.53 dias
	var days := (Time.get_unix_time_from_system() - 947182440.0) / 86400.0
	return fposmod(days / 29.530588853, 1.0)


func _update() -> void:
	# Rotação do sol: meio-dia = apontando para baixo, meia-noite = para cima
	sun.rotation.x = (time_of_day - 0.5) * TAU - PI / 2.0

	# Altura do sol: 1 ao meio-dia, 0 no horizonte, -1 à meia-noite
	var height := sin((time_of_day - 0.25) * TAU)
	var day_factor := smoothstep(-0.1, 0.3, height)                    # 0 noite -> 1 dia
	daylight = day_factor
	var night_factor := 1.0 - day_factor
	var sunset_factor := 1.0 - smoothstep(0.0, 0.35, absf(height))     # pico no horizonte
	sunset_factor *= 1.0 - overcast * 0.8                              # tempo fechado apaga o laranja

	# --- Sol ---
	sun.light_energy = day_factor * (1.0 - 0.8 * overcast)
	sun.shadow_opacity = 1.0 - 0.7 * overcast
	sun.light_color = Color.WHITE.lerp(sunset_tint, sunset_factor * 0.7)
	sun.shadow_enabled = height > 0.02
	sun.light_volumetric_fog_energy = sun_volumetric_energy

	# --- Lua ---
	# A posição da lua depende da fase: nova = junto do sol, cheia = do lado oposto.
	var phase := _get_moon_phase()
	var moon_basis := sun.global_basis.rotated(sun.global_basis.x.normalized(), -phase * TAU)
	var moon_dir := moon_basis.z
	var fullness := 0.5 - 0.5 * cos(phase * TAU)
	var moon_up := smoothstep(0.0, 0.25, moon_dir.y)
	moon_light.global_basis = moon_basis
	moon_light.light_energy = moon_light_energy * moon_up * night_factor * (0.2 + 0.8 * fullness) * (1.0 - 0.7 * overcast)
	moon_light.shadow_enabled = moon_shadows and moon_light.light_energy > 0.02

	# --- Céu ---
	var top := night_top.lerp(day_top, day_factor)
	var horizon := night_horizon.lerp(day_horizon, day_factor).lerp(sunset_tint, sunset_factor * 0.6)

	# Tempo fechado / chuva: céu cinza. Relâmpagos clareiam tudo por um instante.
	var ov_top := Color("07090f").lerp(Color("6b7480"), day_factor)
	var ov_horizon := Color("10131c").lerp(Color("a3a9b3"), day_factor)
	top = top.lerp(ov_top, overcast * 0.85)
	horizon = horizon.lerp(ov_horizon, overcast * 0.85)
	top = top.lerp(Color("d9e6ff"), lightning_flash * 0.7)
	horizon = horizon.lerp(Color("d9e6ff"), lightning_flash * 0.7)

	if custom_sky:
		var cloud_light := cloud_night_light.lerp(cloud_day_light, day_factor).lerp(sunset_tint.lightened(0.35), sunset_factor * 0.6)
		var cloud_shadow := cloud_night_shadow.lerp(cloud_day_shadow, day_factor).lerp(sunset_tint.darkened(0.3), sunset_factor * 0.4)
		cloud_light = cloud_light.lerp(cloud_light.darkened(0.45), overcast)
		cloud_shadow = cloud_shadow.darkened(0.5 * overcast)
		cloud_light = cloud_light.lerp(Color("eaf0ff"), lightning_flash)
		cloud_shadow = cloud_shadow.lerp(Color("aebbd6"), lightning_flash * 0.8)
		var m := sky_shader_mat
		m.set_shader_parameter("sky_top_color", top)
		m.set_shader_parameter("sky_horizon_color", horizon)
		m.set_shader_parameter("ground_horizon_color", horizon)
		m.set_shader_parameter("ground_bottom_color", top.darkened(0.5))
		m.set_shader_parameter("sun_dir", sun.global_basis.z)
		m.set_shader_parameter("sun_color", sun.light_color)
		m.set_shader_parameter("moon_dir", moon_dir)
		m.set_shader_parameter("moon_size", moon_size)
		m.set_shader_parameter("moon_intensity", lerpf(0.6, 1.6, night_factor))
		m.set_shader_parameter("star_visibility", (1.0 - smoothstep(-0.3, -0.05, height)) * (1.0 - overcast))
		m.set_shader_parameter("star_density", star_density)
		m.set_shader_parameter("star_size", star_size)
		m.set_shader_parameter("cloud_coverage", lerpf(cloud_coverage, 1.0, overcast))
		m.set_shader_parameter("cloud_scale", cloud_scale)
		m.set_shader_parameter("cloud_offset", cloud_offset)
		m.set_shader_parameter("cloud_light_color", cloud_light)
		m.set_shader_parameter("cloud_shadow_color", cloud_shadow)
	else:
		sky_mat.sky_top_color = top
		sky_mat.sky_horizon_color = horizon
		sky_mat.ground_horizon_color = horizon
		sky_mat.ground_bottom_color = top.darkened(0.5)

	# --- Luz ambiente ---
	env.ambient_light_energy = lerpf(0.15, 1.0, day_factor) * (1.0 - 0.25 * overcast) + lightning_flash * 2.5

	# --- Volumetric Fog (global) ---
	var mist := clampf(_fog_amount() * fog_strength + overcast * 0.35, 0.0, 1.0)     # 0..1 (hora do dia + chuva)
	var fog_color := night_fog.lerp(day_fog, day_factor).lerp(sunset_tint, sunset_factor * 0.3)
	env.volumetric_fog_albedo = fog_color
	env.volumetric_fog_density = lerpf(base_density_day, base_density_peak, mist)
	env.volumetric_fog_emission = night_fog
	env.volumetric_fog_emission_energy = lerpf(0.0, 0.3, day_factor)

# Curva da neblina ao longo do dia (0..1), imitando neblina de radiação:
# forma à noite conforme o ar esfria, pico perto do amanhecer e dissipa com o sol.
func _fog_amount() -> float:
	var hour := time_of_day * 24.0
	var s := fposmod(hour - fog_form_hour, 24.0)                        # horas desde que começou a se formar
	var build_len := fposmod(fog_peak_hour - fog_form_hour, 24.0)       # duração da formação
	var burn_start := fposmod(fog_burn_start_hour - fog_form_hour, 24.0)
	var burn_end := fposmod(fog_burn_end_hour - fog_form_hour, 24.0)
	return smoothstep(0.0, build_len, s) * (1.0 - smoothstep(burn_start, burn_end, s))
