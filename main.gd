extends Node3D

const CarScript = preload("res://car.gd")
const HudScript = preload("res://hud.gd")
const SceneryScript = preload("res://scenery.gd")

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
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial

var mode := 0
var cam_yaw := 0.0
var free_base := 0.0
var orbit_yaw := 0.0
var orbit_pitch := 0.0
var idle := 10.0
var cam_spd := 0.0

func _ready() -> void:
	process_priority = 100  # run after car & physics so camera never lags
	get_tree().physics_interpolation = true
	if not OS.has_feature("mobile"):
		Input.emulate_touch_from_mouse = true
	_setup_environment()
	scenery = SceneryScript.new()
	add_child(scenery)
	car = CarScript.new()
	add_child(car)
	scenery.target_car = car
	scenery.update(Vector3.ZERO)
	cam = Camera3D.new()
	# Camera is driven from _process using the car's already-interpolated transform.
	# If the engine interpolated it again (physics_interpolation on), it would be smoothed
	# twice and visibly swing back and forth, worst at high speed.
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.far = 2500.0
	cam.near = 0.1
	cam.fov = 68.0
	add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HudScript.new()
	hud.car = car
	layer.add_child(hud)
	hud.camera_drag.connect(_on_drag)
	hud.cycle_camera.connect(_next_mode)

func _setup_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24.0, 100.0, 0.0)
	sun.light_color = Color(1.0, 0.78, 0.55)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 65.0
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30.0, 0.0, 0.0)
	fill.light_color = Color(0.62, 0.68, 1.0)
	fill.light_energy = 0.35
	add_child(fill)

	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://sky.gdshader")
	sky_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.70, 0.62, 0.72)
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.glow_enabled = false
	env.fog_enabled = true
	env.fog_light_color = Color(0.98, 0.66, 0.46)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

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
	var car_xf: Transform3D = car.get_global_transform_interpolated()
	var cp: Vector3 = car_xf.origin
	var cyaw: float = atan2(car_xf.basis.z.x, car_xf.basis.z.z)
	scenery.update(cp)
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
