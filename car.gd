extends CharacterBody3D

signal crashed
signal car_reset
signal gear_changed(new_gear: int)

const BlockyCar = preload("res://blocky_car.gd")
const SAVE_PATH := "user://car_cfg.cfg"
const ROAD_HALF := 5.55
const WALL_INNER := 6.00
const IDLE_RPM := 900.0
const SHIFT_RPM := 6500.0
const REDLINE_RPM := 7500.0
const GEAR_MAX_SPEED := [16.5, 0.0, 13.0, 23.0, 34.0, 45.0, 56.0, 66.0]
const GEAR_ACCEL_MULT := [0.75, 0.0, 1.45, 1.15, 0.95, 0.80, 0.65, 0.52]

@export var target_length := 4.5
@export var max_speed := 66.0
@export var accel := 26.0
@export var brake_force := 45.0
@export var wheelbase := 2.7
@export var grip := 4.5

var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0

var gear := 1
var auto_gear := false
var rpm := IDLE_RPM
var at_limiter := false
var _crash_cd := 0.0
var _auto_shift_cd := 0.0
var _auto_rev_hold := 0.0
var _traffic_mgr: Node = null

var vel := Vector3.ZERO
var yaw := 0.0
var steer := 0.0
var speed := 0.0
var model_found := false
var flipped := false

var visual: Node3D
var flip_node: Node3D
var model_root: Node3D
var car_col: CollisionShape3D
var half_w := 1.05
var half_l := 2.25

var wheels: Array = []
var smoke: Array = []
var pitch := 0.0
var roll := 0.0
var impact := 0.0
var scraping := false
var sparks: CPUParticles3D
var soft_tex: GradientTexture2D
var head_lights: Array = []
var blob: MeshInstance3D
var warmup := false

func _ready() -> void:
	Engine.max_physics_steps_per_frame = 4
	process_physics_priority = 10
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	up_direction = Vector3.UP
	floor_stop_on_slope = false
	safe_margin = 0.01

	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		flipped = bool(cf.get_value("car", "flipped", false))
		auto_gear = bool(cf.get_value("car", "auto_gear", false))

	car_col = CollisionShape3D.new()
	car_col.name = "CarCollision"
	add_child(car_col)

	visual = Node3D.new()
	add_child(visual)
	flip_node = Node3D.new()
	visual.add_child(flip_node)
	model_root = Node3D.new()
	flip_node.add_child(model_root)
	_load_model()
	_make_lights()
	blob = _make_blob()
	add_child(blob)
	for x in [-0.75, 0.75]:
		var p := _make_smoke(Vector3(x, 0.18, target_length * 0.34))
		add_child(p)
		smoke.append(p)
	sparks = _make_sparks()
	add_child(sparks)

# ---------- model loading ----------

func _find_model() -> String:
	var dir := "res://assets/car/"
	var d := DirAccess.open(dir)
	if d == null:
		return ""
	for f in d.get_files():
		var fname := f.trim_suffix(".remap").trim_suffix(".import")
		if fname.get_extension().to_lower() in ["glb", "gltf", "fbx", "obj", "tscn", "scn"]:
			return dir + fname
	return ""

func _load_model() -> void:
	var path := _find_model()
	if path == "":
		var blocky: Node3D = BlockyCar.new().build()
		model_root.add_child(blocky)
		model_found = true
		_fit_model(blocky)
		return
	var res = load(path)
	var inst: Node3D = null
	if res is PackedScene:
		inst = res.instantiate() as Node3D
	elif res is Mesh:
		inst = MeshInstance3D.new()
		inst.mesh = res
	if inst == null:
		return
	model_root.add_child(inst)
	model_found = true
	_fit_model(inst)

func _is_wheel_name(n: String) -> bool:
	var s := n.to_lower()
	for bad in ["steer", "arch", "well", "cover", "cap"]:
		if bad in s:
			return false
	for k in ["wheel", "tire", "tyre", "whl"]:
		if k in s:
			return true
	var tokens := s.replace("_", " ").replace(".", " ").replace("-", " ").split(" ", false)
	return "rim" in tokens or "rims" in tokens

func _walk(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Node3D and _is_wheel_name(String(c.name)):
			out.append(c)
		else:
			_walk(c, out)

func _aabb_in(node: Node, rel: Node3D) -> AABB:
	var inv := rel.global_transform.affine_inverse()
	var result := AABB()
	var first := true
	var stack: Array = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and n.mesh != null:
			var a: AABB = (inv * n.global_transform) * n.mesh.get_aabb()
			if first:
				result = a
				first = false
			else:
				result = result.merge(a)
	return result

func _fit_model(inst: Node3D) -> void:
	var found: Array = []
	_walk(inst, found)

	# make car length run along Z
	var rotate_it := false
	if found.size() >= 2:
		var mn := Vector3(INF, INF, INF)
		var mx := Vector3(-INF, -INF, -INF)
		for w in found:
			var c := _aabb_in(w, model_root).get_center()
			mn = mn.min(c)
			mx = mx.max(c)
		rotate_it = (mx.x - mn.x) > (mx.z - mn.z)
	else:
		var b := _aabb_in(inst, model_root)
		rotate_it = b.size.x > b.size.z
	if rotate_it:
		model_root.rotation.y = PI * 0.5

	# scale to target length, centre, sit on ground
	var whole := _aabb_in(inst, visual)
	if whole.size.z > 0.01:
		model_root.scale = Vector3.ONE * (target_length / whole.size.z)
	whole = _aabb_in(inst, visual)
	model_root.position = Vector3(-whole.get_center().x, -whole.position.y, -whole.get_center().z)

	# exact car physics collision box matching scaled bounds
	whole = _aabb_in(inst, visual)
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(whole.size.x, 0.5), maxf(whole.size.y - 0.02, 0.4), maxf(whole.size.z, 0.5))
	car_col.shape = box
	car_col.position = Vector3(whole.get_center().x, whole.position.y + 0.02 + box.size.y * 0.5, whole.get_center().z)
	half_w = box.size.x * 0.5
	half_l = box.size.z * 0.5

	# wheel pivots: steer (Y) -> spin (X) at the wheel centre
	for w in found:
		var box_w := _aabb_in(w, model_root)
		var steer_n := Node3D.new()
		var spin_n := Node3D.new()
		model_root.add_child(steer_n)
		steer_n.position = box_w.get_center()
		steer_n.add_child(spin_n)
		w.reparent(spin_n, true)
		wheels.append({
			"steer": steer_n,
			"spin": spin_n,
			"radius": maxf(box_w.size.y * 0.5 * model_root.scale.y, 0.05),
			"angle": 0.0,
			"front": false,
			"sign": 1.0,
		})
	flip_node.rotation.y = PI if flipped else 0.0
	_update_roles()

func _update_roles() -> void:
	for d in wheels:
		var st: Node3D = d["steer"]
		d["front"] = visual.to_local(st.global_position).z < 0.0
		d["sign"] = 1.0 if visual.global_transform.basis.x.dot(st.global_transform.basis.x) > 0.0 else -1.0

func _save_cfg() -> void:
	var cf := ConfigFile.new()
	cf.set_value("car", "flipped", flipped)
	cf.set_value("car", "auto_gear", auto_gear)
	cf.save(SAVE_PATH)

func flip() -> void:
	flipped = not flipped
	flip_node.rotation.y = PI if flipped else 0.0
	_update_roles()
	_save_cfg()

func toggle_auto_gear() -> void:
	auto_gear = not auto_gear
	_auto_shift_cd = 0.0
	_auto_rev_hold = 0.0
	if auto_gear and gear == 0:
		gear = 1
		gear_changed.emit(gear)
	_save_cfg()

func reset() -> void:
	vel = Vector3.ZERO
	velocity = Vector3.ZERO
	speed = 0.0
	yaw = 0.0
	steer = 0.0
	gear = 1
	rpm = IDLE_RPM
	at_limiter = false
	_crash_cd = 0.0
	_auto_shift_cd = 0.0
	_auto_rev_hold = 0.0
	pitch = 0.0
	roll = 0.0
	impact = 0.0
	scraping = false
	sparks.emitting = false
	visual.rotation = Vector3.ZERO
	global_position = Vector3.ZERO
	rotation = Vector3.ZERO
	reset_physics_interpolation()
	car_reset.emit()

func shift_up() -> void:
	if gear < 6:
		gear += 1
		gear_changed.emit(gear)

func shift_down() -> void:
	if gear > 0:
		gear -= 1
		gear_changed.emit(gear)
	elif gear == 0 and speed < 4.0:
		gear = -1
		gear_changed.emit(gear)

func set_gear(target_g: int) -> void:
	var g: int = clampi(target_g, -1, 6)
	if g == -1 and speed >= 4.0:
		g = 0
	if g != gear:
		gear = g
		gear_changed.emit(gear)

func gear_label() -> String:
	if gear == -1:
		return "R"
	if gear == 0:
		return "N"
	return str(gear)

# ---------- effects ----------

func _make_lights() -> void:
	for x in [-0.7, 0.7]:
		var l := SpotLight3D.new()
		l.position = Vector3(x, 0.75, -target_length * 0.45)
		l.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
		l.spot_range = 45.0
		l.spot_angle = 32.0
		l.light_energy = 6.0
		l.light_color = Color(1.0, 0.95, 0.82)
		add_child(l)
		head_lights.append(l)

# cheap fake shadow under the car, used when real sun shadows are off (LOW quality)
func _make_blob() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(half_w * 2.0 + 1.0, half_l * 2.0 + 1.2)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _soft()
	mat.albedo_color = Color(0.0, 0.0, 0.0, 0.85)
	m.mesh = q
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = Vector3(0.0, 0.03, 0.0)
	return m

func set_quality(level: int) -> void:
	for l in head_lights:
		(l as SpotLight3D).visible = level >= 2
	# contact shadow under the car: strong on LOW (replaces real shadows), a soft extra
	# "ambient occlusion" on higher tiers so the car sits on the road instead of floating
	if blob != null:
		var bm := blob.material_override as StandardMaterial3D
		bm.albedo_color = Color(0.0, 0.0, 0.0, 0.85 if level == 0 else 0.45)
	for p in smoke:
		(p as CPUParticles3D).amount = 10 if level == 0 else 18

func _soft() -> GradientTexture2D:
	if soft_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0.0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		soft_tex = t
	return soft_tex

func _make_smoke(pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.emitting = false
	p.amount = 18
	p.lifetime = 0.85
	p.local_coords = false
	p.direction = Vector3(0.0, 0.7, 0.7).normalized()
	p.spread = 22.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.0
	p.gravity = Vector3(0, 0.25, 0)
	p.scale_amount_min = 0.32
	p.scale_amount_max = 0.62
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(1.0, 1.15))
	p.scale_amount_curve = curve
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_texture = _soft()
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(0.84, 0.80, 0.76, 0.30))
	g.set_color(1, Color(0.84, 0.80, 0.76, 0.0))
	p.color_ramp = g
	return p

func _make_sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	p.emitting = false
	p.amount = 16
	p.lifetime = 0.32
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 65.0
	p.initial_velocity_min = 3.5
	p.initial_velocity_max = 8.5
	p.gravity = Vector3(0, -11.0, 0)
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.12
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.albedo_texture = _soft()
	m.albedo_color = Color(1.0, 0.62, 0.18)
	q.material = m
	p.mesh = q
	return p

# ---------- driving + 3D physics collision ----------

func _clamp_to_walls(v_f: float) -> Vector3:
	var ext_x := absf(cos(yaw)) * half_w + absf(sin(yaw)) * half_l
	var max_cx := maxf(WALL_INNER - ext_x, 0.5)
	if absf(global_position.x) > max_cx:
		var sgn := signf(global_position.x)
		global_position.x = sgn * max_cx
		if vel.x * sgn > 0.0:
			impact = maxf(impact, clampf(absf(vel.x) / 12.0, 0.10, 1.0))
			vel.x = -vel.x * 0.15
		if absf(v_f) > 4.0:
			scraping = true
			return Vector3(sgn * WALL_INNER, 0.45, global_position.z)
	return Vector3.ZERO

func _update_auto_gear(dt: float, v_f: float) -> void:
	_auto_shift_cd = maxf(_auto_shift_cd - dt, 0.0)
	if in_throttle > 0.05 and gear <= 0:
		gear = 1
		_auto_shift_cd = 0.28
		_auto_rev_hold = 0.0
		gear_changed.emit(gear)
		return
	if in_brake > 0.05 and absf(v_f) < 0.7 and gear >= 0:
		_auto_rev_hold += dt
		if _auto_rev_hold >= 0.32:
			gear = -1
			_auto_shift_cd = 0.25
			gear_changed.emit(gear)
			return
	elif in_brake <= 0.05:
		_auto_rev_hold = 0.0
	if gear < 1 or _auto_shift_cd > 0.0:
		return
	if gear < 6 and in_throttle > 0.1 and rpm >= 6250.0:
		gear += 1
		_auto_shift_cd = 0.26
		gear_changed.emit(gear)
	elif gear > 1:
		var down_top: float = float(GEAR_MAX_SPEED[gear])
		var want_kickdown := in_throttle > 0.45 and rpm <= 3500.0
		if (rpm <= 2350.0 or want_kickdown) and v_f < down_top * 0.86:
			gear -= 1
			_auto_shift_cd = 0.26
			gear_changed.emit(gear)

func _physics_process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_crash_cd = maxf(_crash_cd - dt, 0.0)
	if _traffic_mgr == null:
		_traffic_mgr = get_tree().get_first_node_in_group("traffic_mgr")
	var basis_y := Basis(Vector3.UP, yaw)
	var fwd := -basis_y.z
	var right := basis_y.x
	var v_f := vel.dot(fwd)
	var v_l := vel.dot(right)
	var prev_vf := v_f

	if auto_gear:
		_update_auto_gear(dt, v_f)

	# 6-speed + N + R transmission physics
	var g_idx := gear + 1
	var g_top: float = GEAR_MAX_SPEED[g_idx]
	var target_rpm := IDLE_RPM
	at_limiter = false

	if gear == 0:
		# Neutral: rev engine freely, coast smoothly
		if in_brake > 0.01:
			v_f = move_toward(v_f, 0.0, brake_force * dt)
		else:
			v_f = move_toward(v_f, 0.0, 3.2 * dt)
		target_rpm = 7100.0 if in_throttle > 0.01 else IDLE_RPM
	elif gear == -1:
		# Reverse (in AUTO mode, holding brake also accelerates cleanly in reverse)
		var rev_push := in_throttle > 0.01 or (auto_gear and in_brake > 0.01 and _auto_rev_hold >= 0.32)
		if (not auto_gear or in_throttle <= 0.01) and in_brake > 0.01 and (not auto_gear or _auto_rev_hold < 0.32):
			v_f = move_toward(v_f, 0.0, brake_force * dt)
		elif rev_push:
			if v_f > 0.5:
				v_f -= brake_force * dt
			else:
				v_f = maxf(v_f - accel * float(GEAR_ACCEL_MULT[0]) * dt, -g_top)
		else:
			v_f = move_toward(v_f, 0.0, 5.5 * dt)
		target_rpm = clampf(IDLE_RPM + (absf(v_f) / maxf(g_top, 1.0)) * (REDLINE_RPM - IDLE_RPM), IDLE_RPM, REDLINE_RPM)
	else:
		# Forward gears 1..6 with RPM torque curve, lugging, engine braking & rev limiter
		var wheel_rpm := IDLE_RPM + (maxf(v_f, 0.0) / g_top) * (REDLINE_RPM - IDLE_RPM)
		var torque_mult := 1.0
		if gear >= 2 and wheel_rpm < 2200.0:
			torque_mult = lerpf(0.42, 0.88, clampf((wheel_rpm - IDLE_RPM) / 1300.0, 0.0, 1.0))
		elif wheel_rpm <= 6400.0:
			torque_mult = lerpf(0.88, 1.12, clampf((wheel_rpm - 2200.0) / 3000.0, 0.0, 1.0))
		else:
			torque_mult = lerpf(1.12, 0.55, clampf((wheel_rpm - 6400.0) / 1100.0, 0.0, 1.0))

		if in_brake > 0.01:
			v_f = move_toward(v_f, 0.0, brake_force * dt)
		elif in_throttle > 0.01:
			if v_f < -0.5:
				v_f += brake_force * dt
			elif v_f < g_top:
				v_f = minf(v_f + accel * float(GEAR_ACCEL_MULT[g_idx]) * torque_mult * dt, g_top + 0.35)
			else:
				at_limiter = true
				v_f = move_toward(v_f, g_top, 14.0 * dt)
		else:
			var eng_brake := maxf(7.4 - float(gear) * 0.8, 2.6)
			v_f = move_toward(v_f, 0.0, eng_brake * dt)
			if v_f > g_top:
				v_f = move_toward(v_f, g_top, 16.0 * dt)

		var slip_rpm := 320.0 if (in_throttle > 0.01 and v_f < 2.5) else 0.0
		target_rpm = clampf(wheel_rpm + slip_rpm, IDLE_RPM, REDLINE_RPM + (220.0 if at_limiter else 0.0))

	if at_limiter:
		target_rpm += sin(float(Time.get_ticks_msec()) * 0.045) * 180.0
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-14.0 * dt))

	var s_abs := clampf(absf(v_f) / 30.0, 0.0, 1.0)
	var g := grip - 2.0 * absf(steer) / 0.55 * s_abs
	v_l *= exp(-maxf(g, 1.5) * dt)

	var max_steer := 0.55 / (1.0 + absf(v_f) / 18.0)
	steer = move_toward(steer, in_steer * max_steer, 3.0 * dt)
	var yaw_rate := v_f / wheelbase * tan(steer)
	var lim := 24.0 / maxf(absf(v_f), 1.0)
	yaw_rate = clampf(yaw_rate, -lim, lim)

	vel = fwd * v_f + right * v_l
	var pre_vel := vel

	yaw -= yaw_rate * dt
	rotation.y = yaw
	scraping = false
	var spark_pos := _clamp_to_walls(v_f)

	# Real 3D physics collision against road, side barriers, trees, and lamps
	velocity = Vector3(vel.x, -0.5, vel.z)
	move_and_slide()
	global_position.y = 0.0
	vel = Vector3(velocity.x, 0.0, velocity.z)

	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		var n := col.get_normal()
		if absf(n.y) > 0.5:
			continue
		var obj := col.get_collider()
		var n_xz := Vector3(n.x, 0.0, n.z)
		if n_xz.length_squared() > 1e-6:
			n_xz = n_xz.normalized()
		var into := -pre_vel.dot(n_xz)
		if into > 0.0:
			impact = maxf(impact, clampf(into / 16.0, 0.08, 0.75))
		if obj != null and obj.is_in_group("wall"):
			vel *= maxf(0.0, 1.0 - 1.5 * dt)
			var target_yaw := 0.0 if cos(yaw) > 0.0 else PI
			yaw = lerp_angle(yaw, target_yaw, 2.5 * dt)
			rotation.y = yaw
			if absf(v_f) > 4.0:
				scraping = true
				spark_pos = col.get_position()
				spark_pos.y = clampf(spark_pos.y, 0.25, 0.75)
		elif obj != null and obj.is_in_group("traffic"):
			var tm := _traffic_mgr
			var ai_vel: Vector3 = tm.get_car_velocity(obj) if tm != null else Vector3(0.0, 0.0, -16.0)
			var rel_into := -(pre_vel - ai_vel).dot(n_xz)
			if rel_into >= 15.0:
				# High-speed crash (~54+ km/h impact delta): reset score & respawn car cleanly
				if tm != null:
					tm.on_bump(obj, n_xz, true)
				impact = 1.0
				scraping = true
				spark_pos = col.get_position()
				spark_pos.y = clampf(spark_pos.y, 0.3, 0.9)
				if _crash_cd <= 0.0:
					_crash_cd = 1.0
					crashed.emit()
					reset()
					return
			else:
				# Slow bump / side brush: keep player rolling smoothly & free to steer around!
				if tm != null:
					tm.on_bump(obj, n_xz, false)
				global_position += n_xz * 0.14
				if absf(n_xz.x) >= 0.45:
					# Side rub: preserve forward travel velocity and bounce laterally clear
					vel.x += n_xz.x * maxf(rel_into * 0.55, 3.2)
					if pre_vel.z < -2.0:
						vel.z = minf(vel.z, pre_vel.z * 0.94)
				else:
					# Rear/front tap against moving AI car: match ~92% of AI speed instead of stopping to 0!
					if n_xz.z > 0.35:
						vel.z = minf(vel.z, ai_vel.z * 0.92)
					vel += n_xz * maxf(rel_into * 0.35, 1.8)
				impact = maxf(impact, clampf(rel_into / 18.0, 0.04, 0.25))
				scraping = rel_into > 5.0
				if scraping:
					spark_pos = col.get_position()
					spark_pos.y = clampf(spark_pos.y, 0.3, 0.8)
		elif obj != null and (obj.is_in_group("tree") or obj.is_in_group("lamp")):
			if into > 0.5:
				vel += n_xz * (into * 0.25)
				vel *= 0.65
				scraping = true
				spark_pos = col.get_position()
				spark_pos.y = clampf(spark_pos.y, 0.3, 0.9)

	var post_spark := _clamp_to_walls(v_f)
	if post_spark != Vector3.ZERO and not scraping:
		spark_pos = post_spark
	impact = move_toward(impact, 0.0, 2.5 * dt)

	speed = vel.dot(-Basis(Vector3.UP, yaw).z)

	# body lean / squat (visual only so collision box never tilts into ground)
	var long_acc := (speed - prev_vf) / maxf(dt, 0.0001)
	pitch = lerpf(pitch, clampf(long_acc * 0.0025, -0.06, 0.06), 1.0 - exp(-6.0 * dt))
	roll = lerpf(roll, clampf(-yaw_rate * speed * 0.0035, -0.08, 0.08), 1.0 - exp(-6.0 * dt))
	visual.rotation = Vector3(pitch, 0.0, roll)

	# wheels
	for d in wheels:
		d["angle"] = fposmod(d["angle"] + speed * dt / d["radius"], TAU)
		(d["spin"] as Node3D).rotation.x = -d["angle"] * d["sign"]
		(d["steer"] as Node3D).rotation.y = -steer if d["front"] else 0.0

	# smoke & sparks
	var new_basis := Basis(Vector3.UP, yaw)
	var v_lat := vel.dot(new_basis.x)
	var smoking := (absf(v_lat) > 5.0 and absf(speed) > 10.0) or (in_brake > 0.1 and speed > 22.0) or (in_throttle > 0.1 and speed > 1.0 and speed < 10.0)
	for p in smoke:
		p.emitting = smoking or warmup
	if scraping:
		sparks.global_position = spark_pos
	sparks.emitting = scraping or warmup
