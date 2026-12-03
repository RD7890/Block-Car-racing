extends Node3D

const BlockyCar = preload("res://blocky_car.gd")
const SCORE_PATH := "user://score.cfg"
const LANE_X := [-3.7, 0.0, 3.7]
const POOL_SIZE := 7
const CORRIDOR_GAP := 28.0
const SAME_LANE_GAP := 28.0
const MIN_AI_SPEED := 12.0

const PALETTE := [
	[Color(0.84, 0.10, 0.10), Color(0.95, 0.18, 0.14), Color(0.96, 0.96, 0.96)], # Crimson Red
	[Color(0.95, 0.74, 0.10), Color(1.00, 0.84, 0.20), Color(0.12, 0.12, 0.14)], # Taxi Yellow
	[Color(0.12, 0.68, 0.30), Color(0.18, 0.80, 0.38), Color(0.96, 0.96, 0.96)], # Emerald Green
	[Color(0.94, 0.42, 0.08), Color(1.00, 0.54, 0.14), Color(0.96, 0.96, 0.96)], # Sunset Orange
	[Color(0.90, 0.91, 0.94), Color(0.98, 0.98, 1.00), Color(0.82, 0.12, 0.12)], # Pearl White
	[Color(0.56, 0.22, 0.82), Color(0.68, 0.32, 0.94), Color(0.96, 0.96, 0.96)], # Royal Purple
	[Color(0.10, 0.74, 0.76), Color(0.18, 0.86, 0.88), Color(0.96, 0.96, 0.96)], # Teal Cyan
]

var player_car: Node3D
var cars: Array[Dictionary] = []
var body_to_idx := {}
var rng := RandomNumberGenerator.new()

var score := 0
var best_score := 0
var combo := 1
var combo_timer := 0.0
var _dist_acc := 0.0

var popup_text := ""
var popup_color := Color.WHITE
var popup_timer := 0.0

var _blob_mesh: PlaneMesh
var _blob_mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("traffic_mgr")
	process_physics_priority = 5
	rng.seed = 20261203
	var cf := ConfigFile.new()
	if cf.load(SCORE_PATH) == OK:
		best_score = int(cf.get_value("score", "best", 0))

	_blob_mesh = PlaneMesh.new()
	_blob_mesh.size = Vector2(2.8, 5.4)
	_blob_mat = StandardMaterial3D.new()
	_blob_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_blob_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blob_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_blob_mat.albedo_texture = _make_blob_tex()
	_blob_mat.albedo_color = Color(0.0, 0.0, 0.0, 0.55)

	_spawn_pool()

func _make_blob_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t

func bind_player(p_car: Node3D) -> void:
	player_car = p_car
	if player_car != null and player_car.has_signal("crashed"):
		if not player_car.crashed.is_connected(_on_player_crashed):
			player_car.crashed.connect(_on_player_crashed)
	if player_car != null and player_car.has_signal("car_reset"):
		if not player_car.car_reset.is_connected(_on_car_reset):
			player_car.car_reset.connect(_on_car_reset)
	reset_traffic(false)

func _disable_shadows(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in n.get_children():
		_disable_shadows(ch)

func _spawn_pool() -> void:
	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(1.88, 1.45, 4.34)

	for i in range(POOL_SIZE):
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		body.add_to_group("traffic")

		var cs := CollisionShape3D.new()
		cs.shape = col_shape
		cs.position = Vector3(0.0, 0.74, 0.0)
		body.add_child(cs)

		var pal: Array = PALETTE[i % PALETTE.size()]
		var model := BlockyCar.new().build(pal[0] as Color, pal[1] as Color, pal[2] as Color, false)
		model.scale = Vector3.ONE * 0.94
		_disable_shadows(model)
		body.add_child(model)

		var blob := MeshInstance3D.new()
		blob.mesh = _blob_mesh
		blob.material_override = _blob_mat
		blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		blob.position = Vector3(0.0, 0.025, 0.0)
		body.add_child(blob)

		var front_wheels: Array[Node3D] = []
		var all_wheels: Array[Node3D] = []
		for w_name in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
			var wn := model.get_node_or_null(w_name) as Node3D
			if wn != null:
				var wmi := wn.get_node_or_null("MergedMesh") as MeshInstance3D
				if wmi != null:
					wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				all_wheels.append(wn)
				if "F" in w_name:
					front_wheels.append(wn)

		add_child(body)
		body_to_idx[body.get_instance_id()] = i
		cars.append({
			"body": body,
			"wheels": all_wheels,
			"front_wheels": front_wheels,
			"lane": 0,
			"target_lane": 0,
			"x": 0.0,
			"z": -60.0 - float(i) * 34.0,
			"base_speed": 18.0,
			"cur_speed": 18.0,
			"wheel_angle": 0.0,
			"scored": false,
			"bump_cd": 0.0,
		})

func _on_car_reset() -> void:
	reset_traffic(popup_timer > 0.2 and "CRASH" in popup_text)

func reset_traffic(keep_popup: bool = false) -> void:
	var pz := player_car.global_position.z if player_car != null else 0.0
	score = 0
	combo = 1
	combo_timer = 0.0
	_dist_acc = 0.0
	if not keep_popup:
		popup_timer = 0.0
	for i in range(cars.size()):
		var c := cars[i]
		c["z"] = pz - 65.0 - float(i) * 34.0
		c["base_speed"] = rng.randf_range(13.0, 26.0)
		c["cur_speed"] = c["base_speed"]
		c["scored"] = false
		c["bump_cd"] = 0.0
		var chosen := _pick_safe_lane(i, c["z"])
		c["lane"] = chosen
		c["target_lane"] = chosen
		c["x"] = LANE_X[chosen]
		var body: AnimatableBody3D = c["body"]
		body.global_position = Vector3(c["x"], 0.0, c["z"])
		body.rotation = Vector3.ZERO
		body.reset_physics_interpolation()

func get_car_velocity(obj: Object) -> Vector3:
	if obj == null:
		return Vector3(0.0, 0.0, -16.0)
	var id := obj.get_instance_id()
	if body_to_idx.has(id):
		var c: Dictionary = cars[int(body_to_idx[id])]
		return Vector3(0.0, 0.0, -float(c["cur_speed"]))
	return Vector3(0.0, 0.0, -16.0)

func on_bump(obj: Object, push_dir: Vector3, is_high_speed: bool) -> void:
	if obj == null:
		return
	var id := obj.get_instance_id()
	if not body_to_idx.has(id):
		return
	var c: Dictionary = cars[int(body_to_idx[id])]
	c["bump_cd"] = 0.8
	if not is_high_speed:
		# Slow bump: nudge AI car cleanly ahead so it never hovers on player bumper
		c["cur_speed"] = clampf(float(c["cur_speed"]) + 3.5, 18.0, 28.0)
		c["z"] -= 0.45
		var body: AnimatableBody3D = c["body"]
		body.global_position.z = float(c["z"])

func _is_lane_safe(idx: int, cand_lane: int, z_pos: float, check_player: bool = false) -> bool:
	if check_player and player_car != null:
		var pdz := player_car.global_position.z - z_pos
		if pdz > -22.0 and pdz < 26.0:
			var lane_x: float = LANE_X[cand_lane]
			if absf(player_car.global_position.x - lane_x) < 2.6:
				return false
	var occ0 := cand_lane == 0
	var occ1 := cand_lane == 1
	var occ2 := cand_lane == 2
	for j in range(cars.size()):
		if j == idx:
			continue
		var o := cars[j]
		var dz := absf(float(o["z"]) - z_pos)
		var o_lane: int = o["lane"]
		var o_tgt: int = o["target_lane"]
		if (o_lane == cand_lane or o_tgt == cand_lane) and dz < SAME_LANE_GAP:
			return false
		if dz < CORRIDOR_GAP:
			if o_lane == 0 or o_tgt == 0: occ0 = true
			if o_lane == 1 or o_tgt == 1: occ1 = true
			if o_lane == 2 or o_tgt == 2: occ2 = true
	return not (occ0 and occ1 and occ2)

func _pick_safe_lane(idx: int, z_pos: float) -> int:
	var order := [0, 1, 2]
	order.shuffle()
	for l in order:
		if _is_lane_safe(idx, l, z_pos):
			return l
	return order[0]

func _place_ahead(idx: int, pz: float, near_mode: bool) -> void:
	var min_z := pz - (110.0 if near_mode else 195.0)
	if not near_mode:
		for j in range(cars.size()):
			if j != idx:
				min_z = minf(min_z, float(cars[j]["z"]))
	var spawn_z := min_z - rng.randf_range(22.0, 44.0)
	if near_mode:
		spawn_z = pz - rng.randf_range(95.0, 210.0)
	else:
		spawn_z = minf(spawn_z, pz - 185.0)

	var chosen := -1
	for _try in range(6):
		var order := [0, 1, 2]
		order.shuffle()
		for l in order:
			if _is_lane_safe(idx, l, spawn_z):
				chosen = l
				break
		if chosen != -1:
			break
		spawn_z -= 28.0
	if chosen == -1:
		chosen = rng.randi() % 3

	var c := cars[idx]
	c["z"] = spawn_z
	c["lane"] = chosen
	c["target_lane"] = chosen
	c["x"] = LANE_X[chosen]
	c["base_speed"] = rng.randf_range(13.0, 26.0)
	c["cur_speed"] = c["base_speed"]
	c["scored"] = false
	c["bump_cd"] = 0.0
	var body: AnimatableBody3D = c["body"]
	body.global_position = Vector3(float(c["x"]), 0.0, float(c["z"]))
	body.rotation = Vector3.ZERO
	body.reset_physics_interpolation()

func _on_player_crashed() -> void:
	if score > best_score:
		best_score = score
		_save_best()
	score = 0
	combo = 1
	combo_timer = 0.0
	_dist_acc = 0.0
	_trigger_popup("CRASH! HIGH-SPEED HIT", Color(1.0, 0.30, 0.24))

func _save_best() -> void:
	var cf := ConfigFile.new()
	cf.set_value("score", "best", best_score)
	cf.save(SCORE_PATH)

func _trigger_popup(msg: String, col: Color) -> void:
	popup_text = msg
	popup_color = col
	popup_timer = 1.5

func _physics_process(dt: float) -> void:
	if player_car == null:
		return
	dt = minf(dt, 0.05)
	var pz := player_car.global_position.z
	var px := player_car.global_position.x

	if popup_timer > 0.0:
		popup_timer = maxf(popup_timer - dt, 0.0)
	if combo > 1:
		combo_timer -= dt
		if combo_timer <= 0.0:
			combo = 1

	var spd: float = player_car.speed
	if spd > 12.0 and int(player_car.gear) >= 1:
		_dist_acc += spd * dt * 0.45 * float(combo)
		if _dist_acc >= 1.0:
			var add := int(_dist_acc)
			_dist_acc -= float(add)
			score += add
			if score > best_score:
				best_score = score

	for i in range(cars.size()):
		var c := cars[i]
		var my_z: float = c["z"]
		# Recycle when overtaken behind player OR if pulled too far ahead while player stopped
		if my_z > pz + 24.0:
			_place_ahead(i, pz, false)
			my_z = c["z"]
		elif my_z < pz - 320.0:
			_place_ahead(i, pz, true)
			my_z = c["z"]

		c["bump_cd"] = maxf(float(c["bump_cd"]) - dt, 0.0)
		var my_lane: int = c["lane"]
		var my_tgt: int = c["target_lane"]
		var base_spd: float = c["base_speed"]
		var cur_spd: float = c["cur_speed"]

		# Look ahead in -Z (same travel direction as player: smaller Z = ahead!)
		var ahead_idx := -1
		var best_gap := 40.0
		for j in range(cars.size()):
			if j == i:
				continue
			var o := cars[j]
			if o["lane"] != my_lane and o["target_lane"] != my_lane and o["lane"] != my_tgt and o["target_lane"] != my_tgt:
				continue
			var gap: float = my_z - float(o["z"])
			if gap > 0.0 and gap < best_gap:
				best_gap = gap
				ahead_idx = j

		if ahead_idx != -1:
			var ahead_spd: float = cars[ahead_idx]["cur_speed"]
			if my_lane == my_tgt and best_gap < 36.0 and base_spd > ahead_spd + 1.2:
				var cands: Array[int] = [1] if (my_lane == 0 or my_lane == 2) else ([0, 2] if (i % 2 == 0) else [2, 0])
				for cand in cands:
					if _is_lane_safe(i, cand, my_z, true):
						c["target_lane"] = cand
						my_tgt = cand
						break
			if best_gap < 6.5:
				cur_spd = minf(cur_spd, maxf(ahead_spd - 1.5, MIN_AI_SPEED))
			elif best_gap < 12.0:
				cur_spd = move_toward(cur_spd, maxf(ahead_spd * 0.90, MIN_AI_SPEED), 16.0 * dt)
			elif best_gap < 28.0:
				cur_spd = move_toward(cur_spd, maxf(minf(base_spd, ahead_spd), MIN_AI_SPEED), 10.0 * dt)
			else:
				cur_spd = move_toward(cur_spd, base_spd, 8.0 * dt)
		else:
			cur_spd = move_toward(cur_spd, base_spd, 8.0 * dt)

		cur_spd = maxf(cur_spd, MIN_AI_SPEED)
		c["cur_speed"] = cur_spd
		var next_z := my_z - cur_spd * dt
		if ahead_idx != -1 and cars[ahead_idx]["lane"] == my_lane and my_lane == my_tgt:
			next_z = maxf(next_z, float(cars[ahead_idx]["z"]) + 6.0)
		c["z"] = next_z  # drives forward in -Z same direction as player!

		var target_x: float = LANE_X[my_tgt]
		var dx_lane := target_x - float(c["x"])
		c["x"] = move_toward(float(c["x"]), target_x, 4.2 * dt)
		if absf(target_x - float(c["x"])) < 0.06:
			c["lane"] = my_tgt

		var steer_vis := clampf(dx_lane * 0.16, -0.22, 0.22)
		var body: AnimatableBody3D = c["body"]
		body.global_position = Vector3(float(c["x"]), 0.0, float(c["z"]))
		body.rotation = Vector3(0.0, -steer_vis, 0.0)  # faces -Z!

		c["wheel_angle"] = fposmod(float(c["wheel_angle"]) + cur_spd * dt / 0.36, TAU)
		var wa: float = c["wheel_angle"]
		for w in c["wheels"]:
			(w as Node3D).rotation.x = -wa
		for fw in c["front_wheels"]:
			(fw as Node3D).rotation.y = -steer_vis * 1.4

		# Anti-stick safety: cleanly keep player box separated without locking to traffic
		var adx := player_car.global_position.x - float(c["x"])
		var adz := player_car.global_position.z - float(c["z"])
		if absf(adx) < 1.92 and absf(adz) < 4.32:
			var pen_x := 1.92 - absf(adx)
			var pen_z := 4.32 - absf(adz)
			if pen_x < pen_z * 1.4:
				var sx := 1.0 if adx >= 0.0 else -1.0
				player_car.global_position.x = clampf(float(c["x"]) + sx * 1.96, -4.95, 4.95)
			else:
				var sz := 1.0 if adz >= 0.0 else -1.0
				player_car.global_position.z = float(c["z"]) + sz * 4.36

		# Score overtake when player passes in front of this AI car (pz < ai_z - 3.8)
		if not bool(c["scored"]) and pz < float(c["z"]) - 3.8:
			c["scored"] = true
			if float(c["bump_cd"]) <= 0.0 and spd > 10.0:
				var lat_dx := absf(float(c["x"]) - px)
				if lat_dx < 3.1 and spd > 20.0:
					combo = mini(combo + 1, 5)
					combo_timer = 5.0
					var pts := 250 * combo
					score += pts
					if score > best_score:
						best_score = score
					_trigger_popup("NEAR MISS! +" + str(pts), Color(1.0, 0.85, 0.25))
				else:
					var pts := 100 * combo
					score += pts
					if score > best_score:
						best_score = score
					_trigger_popup("OVERTAKE +" + str(pts), Color(0.45, 0.96, 0.65))
