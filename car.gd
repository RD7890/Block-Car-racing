extends Node3D

const BlockyCar = preload("res://blocky_car.gd")
const SAVE_PATH := "user://car_cfg.cfg"
const ROAD_HALF := 5.55
const WALL_LIMIT := 4.6

@export var target_length := 4.5
@export var max_speed := 58.0
@export var accel := 26.0
@export var brake_force := 45.0
@export var wheelbase := 2.7
@export var grip := 4.5

var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0

var vel := Vector3.ZERO
var yaw := 0.0
var steer := 0.0
var speed := 0.0
var model_found := false
var flipped := false

var visual: Node3D
var flip_node: Node3D
var model_root: Node3D
var wheels: Array = []
var smoke: Array = []
var pitch := 0.0
var roll := 0.0
var impact := 0.0
var scraping := false
var spark_side := 1.0
var sparks: CPUParticles3D
var soft_tex: GradientTexture2D

func _ready() -> void:
    var cf := ConfigFile.new()
    if cf.load(SAVE_PATH) == OK:
        flipped = cf.get_value("car", "flipped", false)
    visual = Node3D.new()
    add_child(visual)
    flip_node = Node3D.new()
    visual.add_child(flip_node)
    model_root = Node3D.new()
    flip_node.add_child(model_root)
    _load_model()
    _make_lights()
    for x in [-0.85, 0.85]:
        var p := _make_smoke(Vector3(x, 0.25, target_length * 0.38))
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

    # wheel pivots: steer (Y) -> spin (X) at the wheel centre
    for w in found:
        var box := _aabb_in(w, model_root)
        var steer_n := Node3D.new()
        var spin_n := Node3D.new()
        model_root.add_child(steer_n)
        steer_n.position = box.get_center()
        steer_n.add_child(spin_n)
        w.reparent(spin_n, true)
        wheels.append({
            "steer": steer_n,
            "spin": spin_n,
            "radius": maxf(box.size.y * 0.5 * model_root.scale.y, 0.05),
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

func flip() -> void:
    flipped = not flipped
    flip_node.rotation.y = PI if flipped else 0.0
    _update_roles()
    var cf := ConfigFile.new()
    cf.set_value("car", "flipped", flipped)
    cf.save(SAVE_PATH)

func reset() -> void:
    vel = Vector3.ZERO
    speed = 0.0
    yaw = 0.0
    steer = 0.0
    impact = 0.0
    global_position = Vector3.ZERO
    rotation = Vector3.ZERO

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
    p.amount = 36
    p.lifetime = 1.6
    p.local_coords = false
    p.direction = Vector3.UP
    p.spread = 30.0
    p.initial_velocity_min = 0.4
    p.initial_velocity_max = 1.4
    p.gravity = Vector3(0, 0.35, 0)
    p.scale_amount_min = 0.9
    p.scale_amount_max = 1.5
    var curve := Curve.new()
    curve.add_point(Vector2(0.0, 0.35))
    curve.add_point(Vector2(1.0, 1.9))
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
    g.set_color(0, Color(0.86, 0.82, 0.78, 0.55))
    g.set_color(1, Color(0.86, 0.82, 0.78, 0.0))
    p.color_ramp = g
    return p

func _make_sparks() -> CPUParticles3D:
    var p := CPUParticles3D.new()
    p.top_level = true
    p.emitting = false
    p.amount = 24
    p.lifetime = 0.45
    p.local_coords = false
    p.direction = Vector3.UP
    p.spread = 70.0
    p.initial_velocity_min = 3.0
    p.initial_velocity_max = 8.0
    p.gravity = Vector3(0, -9.8, 0)
    p.scale_amount_min = 0.10
    p.scale_amount_max = 0.22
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
    m.albedo_color = Color(1.0, 0.65, 0.25)
    q.material = m
    p.mesh = q
    return p

# ---------- driving ----------

func _process(dt: float) -> void:
    dt = minf(dt, 0.05)
    var basis_y := Basis(Vector3.UP, yaw)
    var fwd := -basis_y.z
    var right := basis_y.x
    var v_f := vel.dot(fwd)
    var v_l := vel.dot(right)
    var prev_vf := v_f

    if in_throttle > 0.01:
        if v_f < -0.5:
            v_f += brake_force * dt
        else:
            v_f += accel * (1.0 - clampf(v_f / max_speed, 0.0, 1.0)) * dt
    if in_brake > 0.01:
        if v_f > 0.5:
            v_f -= brake_force * dt
        else:
            v_f = maxf(v_f - accel * 0.6 * dt, -max_speed * 0.3)
    if in_throttle < 0.01 and in_brake < 0.01:
        v_f = move_toward(v_f, 0.0, 6.0 * dt)

    var s_abs := clampf(absf(v_f) / 30.0, 0.0, 1.0)
    var g := grip - 2.0 * absf(steer) / 0.55 * s_abs
    v_l *= exp(-maxf(g, 1.5) * dt)

    var max_steer := 0.55 / (1.0 + absf(v_f) / 18.0)
    steer = move_toward(steer, in_steer * max_steer, 3.0 * dt)
    var yaw_rate := v_f / wheelbase * tan(steer)
    var lim := 24.0 / maxf(absf(v_f), 1.0)
    yaw_rate = clampf(yaw_rate, -lim, lim)

    vel = fwd * v_f + right * v_l
    global_position += vel * dt

    # walls on both sides of the 3-lane road
    scraping = false
    var px := global_position.x
    if absf(px) > WALL_LIMIT:
        var sgn := signf(px)
        global_position.x = sgn * WALL_LIMIT
        var outward := vel.x * sgn
        if outward > 0.0:
            impact = maxf(impact, clampf(outward / 12.0, 0.0, 1.0))
            vel.x = -vel.x * 0.15
        vel *= maxf(0.0, 1.0 - 1.5 * dt)
        var target_yaw := 0.0 if cos(yaw) > 0.0 else PI
        yaw = lerp_angle(yaw, target_yaw, 2.0 * dt)
        scraping = absf(v_f) > 4.0
        spark_side = sgn
    impact = move_toward(impact, 0.0, 2.5 * dt)

    yaw -= yaw_rate * dt
    rotation.y = yaw
    speed = v_f

    # body lean / squat
    var long_acc := (v_f - prev_vf) / maxf(dt, 0.0001)
    pitch = lerpf(pitch, clampf(long_acc * 0.0025, -0.06, 0.06), 1.0 - exp(-6.0 * dt))
    roll = lerpf(roll, clampf(-yaw_rate * v_f * 0.0035, -0.08, 0.08), 1.0 - exp(-6.0 * dt))
    visual.rotation = Vector3(pitch, 0.0, roll)

    # wheels
    for d in wheels:
        d["angle"] = fposmod(d["angle"] + v_f * dt / d["radius"], TAU)
        (d["spin"] as Node3D).rotation.x = -d["angle"] * d["sign"]
        (d["steer"] as Node3D).rotation.y = -steer if d["front"] else 0.0

    # smoke
    var smoking := (absf(v_l) > 3.5 and absf(v_f) > 6.0) or (in_brake > 0.1 and v_f > 20.0) or (in_throttle > 0.1 and v_f > 0.5 and v_f < 16.0)
    for p in smoke:
        p.emitting = smoking
    sparks.global_position = Vector3(spark_side * ROAD_HALF, 0.4, global_position.z)
    sparks.emitting = scraping
