extends Node3D

const CarScript = preload("res://car.gd")
const HudScript = preload("res://hud.gd")
const SceneryScript = preload("res://scenery.gd")
const LoaderScript = preload("res://splash.gd")

const CFG_PATH := "user://graphics.cfg"
const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const PHYS_TICKS := [40, 50, 60, 60]
const RES_START := [0.65, 0.85, 1.0, 1.0]
const RES_MIN := [0.45, 0.60, 0.75, 0.75]
const RES_CAP := [0.85, 1.0, 1.0, 1.0]
const SHADOW_DIST := [38.0, 38.0, 65.0, 110.0]
const WARMUP_FRAMES := 24

const MODES := [
	{"name": "CHASE", "d": 6.5, "e": 17.0, "look": 1.2, "fov": 68.0, "follow": true},
	{"name": "FAR", "d": 11.0, "e": 22.0, "look": 1.0, "fov": 65.0, "follow": true},
	{"name": "TOP", "d": 20.0, "e": 72.0, "look": 0.0, "fov": 60.0, "follow": true},
	{"name": "SIDE", "d": 7.5, "e": 9.0, "look": 0.9, "fov": 60.0, "follow": true, "yaw_off": 75.0},
	{"name": "BUMPER", "bumper": true, "fov": 78.0, "follow": true},
	{"name": "FREE", "d": 8.0, "e": 15.0, "look": 1.0, "fov": 65.0, "follow": false},
]

var car
var cam: Camera3D
var scenery
var hud
var loader
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var cloud_mat: ShaderMaterial
var dome: MeshInstance3D

var ready_to_run := false
var mode := 0
var cam_yaw := 0.0
var free_base := 0.0
var orbit_yaw := 0.0
var orbit_pitch := 0.0
var idle := 10.0
var cam_spd := 0.0

# ---- graphics quality / adaptive resolution ----
var quality := 1
var user_quality := -1          # -1 = AUTO
var res_scale := 1.0
var res_min := 0.5
var res_cap := 1.0
var _saved_q := -1
var _saved_scale := -1.0
var _fa_frames := 0
var _fa_time := 0.0
var _low_windows := 0
var _high_windows := 0
var _grace := 5.0

var _noise_tasks: Array[int] = []
var _noise_imgs: Array = [null, null]

func _ready() -> void:
	process_priority = 100  # run after car & physics so camera never lags
	get_tree().physics_interpolation = true
	Engine.max_fps = 60
	if not OS.has_feature("mobile"):
		Input.emulate_touch_from_mouse = true
	_load_cfg()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	loader = LoaderScript.new()
	layer.add_child(loader)
	_boot()

# ---------- staged loading with REAL progress ----------

func _boot() -> void:
	await get_tree().process_frame

	# texture noise is generated on worker threads while the main thread builds the car
	for kind in [0, 1]:
		_noise_tasks.append(WorkerThreadPool.add_task(_noise_job.bind(kind)))

	cam = Camera3D.new()
	cam.far = 2500.0
	cam.near = 0.1
	cam.fov = 68.0
	# Camera is driven from _process using the car's already-interpolated transform.
	# Letting the engine interpolate it again would smooth it twice (camera swings back and forth).
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.current = true

	scenery = SceneryScript.new()
	add_child(scenery)

	var steps: Array = [
		["Building your car", 1.6, _step_car],
		["Generating textures", 1.0, _step_noise],
		["Painting sky and light", 0.8, _setup_environment],
	]
	steps.append_array(scenery.build_steps())
	steps.append(["Setting up controls", 0.3, _step_hud])
	steps.append(["Tuning graphics", 0.6, _step_tune])

	var total_w := 0.0
	for s in steps:
		total_w += float(s[1])
	var done_w := 0.0
	for s in steps:
		loader.set_stage(String(s[0]))
		await get_tree().process_frame
		var fn: Callable = s[2]
		fn.call()
		done_w += float(s[1])
		loader.set_progress(done_w / total_w * 0.9)

	# shader warm-up: draw the real scene (incl. smoke and sparks) behind the loading screen
	loader.set_stage("Compiling shaders")
	car.warmup = true
	for i in range(WARMUP_FRAMES):
		var cp := _update_camera(1.0 / 60.0)
		scenery.update(cp)
		await get_tree().process_frame
		loader.set_progress(0.9 + 0.1 * float(i + 1) / float(WARMUP_FRAMES))
	car.warmup = false

	_grace = 5.0
	ready_to_run = true
	hud.set_process_input(true)
	loader.finish()

func _noise_job(kind: int) -> void:
	_noise_imgs[kind] = SceneryScript.make_noise_image(kind)

func _step_car() -> void:
	car = CarScript.new()
	add_child(car)
	scenery.target_car = car

func _step_noise() -> void:
	for id in _noise_tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_noise_tasks.clear()
	if _noise_imgs[0] != null and _noise_imgs[1] != null:
		SceneryScript.install_noise(_noise_imgs[0], _noise_imgs[1])
	else:
		SceneryScript.ensure_noise_textures()

func _step_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HudScript.new()
	hud.car = car
	layer.add_child(hud)
	hud.set_process_input(false)
	hud.camera_drag.connect(_on_drag)
	hud.cycle_camera.connect(_next_mode)
	hud.cycle_quality.connect(_cycle_quality)

func _step_tune() -> void:
	var q := _initial_quality()
	var restore := -1.0
	if user_quality < 0 and _saved_q == q and _saved_scale > 0.0:
		restore = _saved_scale
	_apply_quality(q, restore)

# ---------- graphics quality ----------

func _load_cfg() -> void:
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) == OK:
		user_quality = int(cf.get_value("gfx", "user", -1))
		_saved_q = int(cf.get_value("gfx", "auto_q", -1))
		_saved_scale = float(cf.get_value("gfx", "auto_scale", -1.0))

func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("gfx", "user", user_quality)
	cf.set_value("gfx", "auto_q", quality)
	cf.set_value("gfx", "auto_scale", res_scale)
	cf.save(CFG_PATH)

func _detect_quality() -> int:
	if not OS.has_feature("mobile"):
		return 3
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	for k in ["mali-g31", "mali-g51", "mali-g52", "mali-g71", "mali-g72", "mali-t", "powervr", "adreno (tm) 5", "adreno (tm) 60", "adreno (tm) 61", "adreno 5", "adreno 60", "adreno 61"]:
		if k in gpu:
			return 0
	return 1

func _initial_quality() -> int:
	if user_quality >= 0:
		return clampi(user_quality, 0, 3)
	if _saved_q >= 0:
		return clampi(_saved_q, 0, 3)
	return _detect_quality()

func _apply_quality(q: int, restore_scale: float = -1.0) -> void:
	quality = clampi(q, 0, 3)
	var ultra := quality >= 3
	sun.shadow_enabled = quality >= 1
	sun.directional_shadow_max_distance = float(SHADOW_DIST[quality])
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if ultra else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_blend_splits = ultra
	# ULTRA = soft realistic shadows: sharp near the caster, blurrier far from it (like a real sun)
	sun.light_angular_distance = 1.5 if ultra else 0.0
	sun.shadow_blur = 1.5 if ultra else 1.0
	sun.shadow_bias = 0.05 if ultra else 0.1
	sun.shadow_normal_bias = 1.2 if ultra else 2.0
	RenderingServer.directional_shadow_atlas_set_size(2048 if ultra else 1024, true)
	var sq := RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW
	if quality == 2:
		sq = RenderingServer.SHADOW_QUALITY_SOFT_LOW
	elif ultra:
		sq = RenderingServer.SHADOW_QUALITY_SOFT_HIGH
	RenderingServer.directional_soft_shadow_filter_set_quality(sq)
	fill.visible = quality >= 1
	env.adjustment_enabled = quality >= 1
	env.glow_enabled = quality >= 2
	env.glow_intensity = 0.6 if ultra else 0.35
	# HIGH and ULTRA light the world from the sky itself (blue from above, warm from the horizon,
	# warm bounce from the ground) instead of one flat ambient colour
	if quality >= 2:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_sky_contribution = 1.0
		env.ambient_light_energy = 1.0
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_energy = 1.15 if quality == 0 else 0.9
	Engine.physics_ticks_per_second = int(PHYS_TICKS[quality])
	res_min = float(RES_MIN[quality])
	res_cap = float(RES_CAP[quality])
	var start := float(RES_START[quality])
	if restore_scale > 0.0:
		start = restore_scale
	res_scale = clampf(start, res_min, res_cap)
	_set_res(res_scale)
	car.set_quality(quality)
	cloud_mat.set_shader_parameter("quality", 0.0 if quality == 0 else 1.0)
	scenery.set_quality(quality)
	if hud != null:
		hud.quality_label = ("AUTO " if user_quality < 0 else "") + String(QUALITY_NAMES[quality])
		hud.low_fx = quality == 0
	_low_windows = 0
	_high_windows = 0
	_grace = 4.0
	_save_cfg()

func _set_res(s: float) -> void:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0 if s > 0.995 else s

func _cycle_quality() -> void:
	# AUTO -> LOW -> MEDIUM -> HIGH -> ULTRA -> AUTO
	user_quality += 1
	if user_quality > 3:
		user_quality = -1
	if user_quality >= 0:
		_apply_quality(user_quality)
	else:
		_saved_q = -1
		_apply_quality(_detect_quality())

func _degrade() -> void:
	if res_scale > res_min + 0.001:
		res_cap = maxf(res_min, res_scale - 0.03)  # never climb back to the level that failed
		res_scale = maxf(res_min, res_scale - 0.10)
		_set_res(res_scale)
		_save_cfg()
	elif user_quality < 0 and quality > 0:
		_apply_quality(quality - 1)

func _adapt(dt: float) -> void:
	if _grace > 0.0:
		_grace -= dt
		return
	_fa_frames += 1
	_fa_time += dt
	if _fa_time < 1.0:
		return
	var f := float(_fa_frames) / _fa_time
	_fa_frames = 0
	_fa_time = 0.0
	if f < 48.0:
		_high_windows = 0
		_low_windows += 1
		if _low_windows >= 2:
			_low_windows = 0
			_degrade()
	elif f >= 57.0:
		_low_windows = 0
		_high_windows += 1
		if _high_windows >= 8 and res_scale < res_cap - 0.001:
			_high_windows = 0
			res_scale = minf(res_scale + 0.05, res_cap)
			_set_res(res_scale)
			_save_cfg()
	else:
		_low_windows = 0
		_high_windows = 0

# ---------- world setup ----------

func _setup_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-16.0, 100.0, 0.0)   # low golden-hour sun
	sun.light_color = Color(1.0, 0.76, 0.44)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 65.0
	add_child(sun)

	fill = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30.0, 0.0, 0.0)
	fill.light_color = Color(0.62, 0.68, 1.0)
	fill.light_energy = 0.35
	add_child(fill)

	var noises := SceneryScript.ensure_noise_textures()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://sky.gdshader")
	sky_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	# The sky is static, so its reflection map is built once at a small size
	# (the old setup re-rendered a 256px reflection cube every single frame).
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_64

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.65, 0.76)
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.glow_enabled = false
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.95, 0.77, 0.52)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.35
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# cloud dome: follows the camera, clouds drift with TIME (kept out of the sky shader on purpose)
	var sm := SphereMesh.new()
	sm.radius = 1800.0
	sm.height = 1800.0
	sm.is_hemisphere = true
	sm.radial_segments = 48
	sm.rings = 24
	cloud_mat = ShaderMaterial.new()
	cloud_mat.shader = load("res://clouds.gdshader")
	cloud_mat.set_shader_parameter("cloud_tex", noises[0])
	cloud_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	cloud_mat.render_priority = -127  # draw behind every other transparent thing
	dome = MeshInstance3D.new()
	dome.mesh = sm
	dome.material_override = cloud_mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(dome)

# ---------- camera ----------

func _on_drag(rel: Vector2) -> void:
	orbit_yaw -= rel.x * 0.008
	orbit_pitch = clampf(orbit_pitch + rel.y * 0.25, -40.0, 60.0)
	idle = 0.0

func _next_mode() -> void:
	mode = (mode + 1) % MODES.size()
	orbit_yaw = 0.0
	orbit_pitch = 0.0
	if MODES[mode]["name"] == "FREE":
		free_base = cam_yaw

func _process(dt: float) -> void:
	if not ready_to_run:
		return
	var cp := _update_camera(dt)
	scenery.update(cp)
	_adapt(dt)

func _update_camera(dt: float) -> Vector3:
	var car_xf: Transform3D = car.get_global_transform_interpolated()
	var cp: Vector3 = car_xf.origin
	var cyaw: float = atan2(car_xf.basis.z.x, car_xf.basis.z.z)
	if hud != null:
		hud.cam_name = MODES[mode]["name"]

	idle += dt
	if MODES[mode]["name"] != "FREE" and idle > 1.5:
		orbit_yaw = lerp_angle(orbit_yaw, 0.0, 1.0 - exp(-3.0 * dt))
		orbit_pitch = lerpf(orbit_pitch, 0.0, 1.0 - exp(-3.0 * dt))
	cam_yaw = lerp_angle(cam_yaw, cyaw, 1.0 - exp(-4.0 * dt))

	var m: Dictionary = MODES[mode]
	cam_spd = lerpf(cam_spd, clampf(absf(car.speed) / car.max_speed, 0.0, 1.0), 1.0 - exp(-5.0 * dt))
	var spd: float = cam_spd
	var fov_t: float = float(m["fov"]) + 14.0 * spd
	var shake := Vector3.ZERO
	if car.impact > 0.01:
		shake = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * car.impact * 0.5

	if m.get("bumper", false):
		var pos: Vector3 = cp + Basis(Vector3.UP, cyaw) * Vector3(0.0, 0.75, -2.3)
		var ang := Vector3(deg_to_rad(clampf(-orbit_pitch, -30.0, 40.0)), cyaw + orbit_yaw, 0.0)
		cam.global_transform = Transform3D(Basis.from_euler(ang), pos + shake)
	else:
		var base_yaw: float = cam_yaw if m["follow"] else free_base
		var yaw_t: float = base_yaw + deg_to_rad(float(m.get("yaw_off", 0.0))) + orbit_yaw
		var el: float = deg_to_rad(clampf(float(m["e"]) + orbit_pitch, 3.0, 85.0))
		var d: float = float(m["d"]) + 1.5 * spd
		var pos: Vector3 = cp + Vector3(sin(yaw_t) * cos(el), sin(el), cos(yaw_t) * cos(el)) * d
		pos.x = clampf(pos.x, -5.65, 5.65)
		pos.y = maxf(pos.y, 0.4)
		cam.global_position = pos + shake
		cam.look_at(cp + Vector3.UP * float(m["look"]), Vector3.UP)
	cam.fov = lerpf(cam.fov, fov_t, 1.0 - exp(-3.0 * dt))
	dome.global_position = cam.global_position
	return cp
