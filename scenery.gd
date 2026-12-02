extends Node3D

const ROAD_HALF := 5.55
const CURB_OUTER := 6.00
const WALL_INNER := 6.00
const WALL_OUTER := 6.86
const AHEAD := 460.0
const BEHIND := 60.0
const L_WRAP := 520.0
const L_EYE := 540.0

const BARRIER_PITCH := 4.0
const BARRIER_SLOTS := 130   # 130 * 4.0 = 520.0m per side
const REFLECTOR_SLOTS := 65  # every 8.0m per side
const EYE_SLOTS := 60        # 60 * 9.0 = 540.0m
const PINE_SLOTS := 60
const OAK_SLOTS := 60
const LAMP_SLOTS := 20

var visual_root: Node3D
var physics_root: Node3D

var grass: MeshInstance3D
var road: MeshInstance3D
var curb_l: MeshInstance3D
var curb_r: MeshInstance3D
var verge_l: MeshInstance3D
var verge_r: MeshInstance3D

var mm_barrier_r: MultiMeshInstance3D
var mm_barrier_l: MultiMeshInstance3D
var mm_post_r: MultiMeshInstance3D
var mm_post_l: MultiMeshInstance3D
var mm_rail_r: MultiMeshInstance3D
var mm_rail_l: MultiMeshInstance3D
var mm_bref_r: MultiMeshInstance3D
var mm_bref_l: MultiMeshInstance3D
var mm_eye_lane: MultiMeshInstance3D
var mm_eye_edge: MultiMeshInstance3D

var mm_pine_trunk: MultiMeshInstance3D
var mm_pine_leaf: MultiMeshInstance3D
var mm_oak_trunk: MultiMeshInstance3D
var mm_oak_leaf: MultiMeshInstance3D
var mm_pole: MultiMeshInstance3D
var mm_arm: MultiMeshInstance3D
var mm_head: MultiMeshInstance3D

var road_body: StaticBody3D
var wall_l_body: StaticBody3D
var wall_r_body: StaticBody3D
var tree_bodies: Array[StaticBody3D] = []
var lamp_bodies: Array[StaticBody3D] = []

var pine_s := PackedFloat32Array()
var pine_x := PackedFloat32Array()
var pine_sc := PackedFloat32Array()
var pine_yaw := PackedFloat32Array()
var pine_wz := PackedFloat32Array()

var oak_s := PackedFloat32Array()
var oak_x := PackedFloat32Array()
var oak_sc := PackedFloat32Array()
var oak_yaw := PackedFloat32Array()
var oak_wz := PackedFloat32Array()

var lamp_s := PackedFloat32Array()
var lamp_side := PackedFloat32Array()
var lamp_wz := PackedFloat32Array()

var target_car: Node3D

func _ready() -> void:
	process_physics_priority = 0
	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	visual_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(visual_root)

	physics_root = Node3D.new()
	physics_root.name = "PhysicsRoot"
	add_child(physics_root)

	_build_ground_and_road()
	_build_barriers()
	_build_trees()
	_build_lamps()
	_build_static_road_and_walls()
	update_physics(Vector3.ZERO)

func _physics_process(_dt: float) -> void:
	if target_car != null:
		update_physics(target_car.global_position)

# ---------- geometry helpers ----------

func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out_hint: Vector3, col: Color = Color.WHITE, uv_a: Vector2 = Vector2.ZERO, uv_b: Vector2 = Vector2.ZERO, uv_c: Vector2 = Vector2.ZERO) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	if n.dot(out_hint) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var tuv := uv_b
		uv_b = uv_c
		uv_c = tuv
		n = -n
	n = n.normalized()
	st.set_color(col)
	st.set_normal(n)
	st.set_uv(uv_a)
	st.add_vertex(a)
	st.set_uv(uv_b)
	st.add_vertex(b)
	st.set_uv(uv_c)
	st.add_vertex(c)

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_hint: Vector3, col: Color = Color.WHITE) -> void:
	_add_tri(st, a, b, c, out_hint, col, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	_add_tri(st, a, c, d, out_hint, col, Vector2(0, 0), Vector2(1, 1), Vector2(0, 1))

func _inline_shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm

func _multi(mesh: Mesh, count: int, mat: Material, shadow: bool, colors: bool, span: float = L_WRAP) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.mesh = mesh
	mm.instance_count = count
	mm.custom_aabb = AABB(Vector3(-110.0, -5.0, -span), Vector3(220.0, 45.0, span + BEHIND + 60.0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visual_root.add_child(mi)
	return mi

# ---------- road, curbs, verges, and cat's-eye reflectors ----------

func _build_ground_and_road() -> void:
	var grass_mesh := PlaneMesh.new()
	grass_mesh.size = Vector2(3200.0, 3200.0)
	var grass_mat := ShaderMaterial.new()
	grass_mat.shader = load("res://grass.gdshader")
	grass = _mesh_node(grass_mesh, grass_mat, false)

	var road_mesh := PlaneMesh.new()
	road_mesh.size = Vector2(ROAD_HALF * 2.0 + 0.04, 1000.0)
	var road_mat := ShaderMaterial.new()
	road_mat.shader = load("res://road.gdshader")
	road = _mesh_node(road_mesh, road_mat, false)

	var curb_mat := _inline_shader_mat("""
shader_type spatial;
varying vec3 wpos;
varying vec3 wnrm;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
    float n = noise(wpos.xz * 4.5) * 0.6 + noise(wpos.xz * 14.0) * 0.4;
    float stripe = smoothstep(0.47, 0.53, fract(wpos.z / 3.0));
    vec3 red_p = vec3(0.84, 0.11, 0.10);
    vec3 wht_p = vec3(0.94, 0.93, 0.90);
    vec3 paint = mix(red_p, wht_p, stripe) * (0.85 + n * 0.22);
    // Concrete gutter edge closer to asphalt
    float is_gutter = 1.0 - smoothstep(5.60, 5.66, abs(wpos.x));
    vec3 concrete = mix(vec3(0.36, 0.35, 0.34), vec3(0.55, 0.53, 0.50), n);
    vec3 col = mix(paint, concrete, is_gutter);
    // Rumble notch shading every 0.3m along kerb
    float notch = sin(wpos.z * 20.94);
    col *= 0.92 + 0.08 * notch * (1.0 - is_gutter);
    // Expansion joints every 1.5m
    float jnt = 1.0 - smoothstep(0.0, 0.03, abs(fract(wpos.z / 1.5) - 0.5) * 1.5);
    col *= mix(1.0, 0.68, jnt * 0.7);
    ALBEDO = col;
    ROUGHNESS = 0.78;
    SPECULAR = 0.3;
}
""")
	var curb_mesh_r := _make_curb_mesh(false)
	var curb_mesh_l := _make_curb_mesh(true)
	curb_r = _mesh_node(curb_mesh_r, curb_mat, false)
	curb_l = _mesh_node(curb_mesh_l, curb_mat, false)

	var verge_mat := _inline_shader_mat("""
shader_type spatial;
varying vec3 wpos;
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
    float n = noise(wpos.xz * 2.5) * 0.65 + noise(wpos.xz * 12.0) * 0.35;
    float edge_fade = smoothstep(8.4, 7.2, abs(wpos.x));
    vec3 gravel = mix(vec3(0.32, 0.28, 0.23), vec3(0.46, 0.41, 0.34), n);
    vec3 grass_tint = vec3(0.26, 0.34, 0.12);
    ALBEDO = mix(grass_tint, gravel, edge_fade);
    ROUGHNESS = 0.96;
    SPECULAR = 0.1;
}
""")
	var verge_mesh := PlaneMesh.new()
	verge_mesh.size = Vector2(2.0, 1000.0)
	verge_r = _mesh_node(verge_mesh, verge_mat, false)
	verge_l = _mesh_node(verge_mesh, verge_mat, false)

	# 3D Cat's-Eye road reflectors along lane dividers and shoulders
	var eye_mesh := _make_catseye_mesh()
	var mat_lane_eye := StandardMaterial3D.new()
	mat_lane_eye.albedo_color = Color(1.0, 0.96, 0.85)
	mat_lane_eye.emission_enabled = true
	mat_lane_eye.emission = Color(1.0, 0.92, 0.72)
	mat_lane_eye.emission_energy_multiplier = 1.6
	mat_lane_eye.roughness = 0.25

	var mat_edge_eye := StandardMaterial3D.new()
	mat_edge_eye.albedo_color = Color(1.0, 0.35, 0.12)
	mat_edge_eye.emission_enabled = true
	mat_edge_eye.emission = Color(1.0, 0.28, 0.06)
	mat_edge_eye.emission_energy_multiplier = 1.5
	mat_edge_eye.roughness = 0.25

	mm_eye_lane = _multi(eye_mesh, EYE_SLOTS * 2, mat_lane_eye, false, false, L_EYE)
	mm_eye_edge = _multi(eye_mesh, EYE_SLOTS * 2, mat_edge_eye, false, false, L_EYE)

func _make_curb_mesh(mirror_left: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_len := 500.0
	var s := -1.0 if mirror_left else 1.0
	var p0 := Vector2(s * ROAD_HALF, 0.002)
	var p1 := Vector2(s * (ROAD_HALF + 0.08), 0.002)
	var p2 := Vector2(s * (ROAD_HALF + 0.18), 0.068)
	var p3 := Vector2(s * (CURB_OUTER + 0.02), 0.068)
	var pts: Array[Vector2] = [p0, p1, p2, p3]
	var out_dirs: Array[Vector3] = [
		Vector3(0, 1, 0),
		Vector3(-s * 0.45, 0.89, 0),
		Vector3(0, 1, 0),
	]
	for i in range(pts.size() - 1):
		var a := Vector3(pts[i].x, pts[i].y, -half_len)
		var b := Vector3(pts[i + 1].x, pts[i + 1].y, -half_len)
		var c := Vector3(pts[i + 1].x, pts[i + 1].y, half_len)
		var d := Vector3(pts[i].x, pts[i].y, half_len)
		_add_quad(st, a, b, c, d, out_dirs[i])
	return st.commit()

func _make_catseye_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := 0.07
	var hl := 0.08
	var h := 0.022
	var b0 := Vector3(-hw, 0.0, -hl)
	var b1 := Vector3(hw, 0.0, -hl)
	var b2 := Vector3(hw, 0.0, hl)
	var b3 := Vector3(-hw, 0.0, hl)
	var t0 := Vector3(-hw * 0.65, h, -hl * 0.55)
	var t1 := Vector3(hw * 0.65, h, -hl * 0.55)
	var t2 := Vector3(hw * 0.65, h, hl * 0.55)
	var t3 := Vector3(-hw * 0.65, h, hl * 0.55)
	_add_quad(st, t0, t1, t2, t3, Vector3.UP)
	_add_quad(st, b0, b1, t1, t0, Vector3(0, 0.5, -1))
	_add_quad(st, b2, b3, t3, t2, Vector3(0, 0.5, 1))
	_add_quad(st, b3, b0, t0, t3, Vector3(-1, 0.5, 0))
	_add_quad(st, b1, b2, t2, t1, Vector3(1, 0.5, 0))
	return st.commit()

func _mesh_node(mesh: Mesh, mat: Material, shadow: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visual_root.add_child(mi)
	return mi

# ---------- 3D segmented Jersey barriers + steel guardrail + reflectors ----------

func _build_barriers() -> void:
	var barrier_mesh := _make_jersey_barrier_segment()
	var wall_mat := ShaderMaterial.new()
	wall_mat.shader = load("res://wall.gdshader")
	mm_barrier_r = _multi(barrier_mesh, BARRIER_SLOTS, wall_mat, true, false)
	mm_barrier_l = _multi(barrier_mesh, BARRIER_SLOTS, wall_mat, true, false)

	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.08, 0.42, 0.10)
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.09, 0.08, 4.02)
	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.58, 0.61, 0.65)
	steel_mat.metallic = 0.78
	steel_mat.roughness = 0.34

	mm_post_r = _multi(post_mesh, BARRIER_SLOTS, steel_mat, true, false)
	mm_post_l = _multi(post_mesh, BARRIER_SLOTS, steel_mat, true, false)
	mm_rail_r = _multi(rail_mesh, BARRIER_SLOTS, steel_mat, true, false)
	mm_rail_l = _multi(rail_mesh, BARRIER_SLOTS, steel_mat, true, false)

	var bref_mesh := BoxMesh.new()
	bref_mesh.size = Vector3(0.025, 0.08, 0.22)
	var bref_mat := StandardMaterial3D.new()
	bref_mat.albedo_color = Color(1.0, 0.65, 0.15)
	bref_mat.emission_enabled = true
	bref_mat.emission = Color(1.0, 0.55, 0.10)
	bref_mat.emission_energy_multiplier = 2.0
	bref_mat.roughness = 0.25

	mm_bref_r = _multi(bref_mesh, REFLECTOR_SLOTS, bref_mat, false, false)
	mm_bref_l = _multi(bref_mesh, REFLECTOR_SLOTS, bref_mat, false, false)

func _make_jersey_barrier_segment() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Cross section in local X=[0 .. 0.86], Y=[0 .. 1.22]; inner face faces -X
	var profile: Array[Vector2] = [
		Vector2(0.00, 0.00),
		Vector2(0.12, 0.22),
		Vector2(0.24, 0.42),
		Vector2(0.28, 1.14),
		Vector2(0.35, 1.22),
		Vector2(0.65, 1.22),
		Vector2(0.72, 1.14),
		Vector2(0.76, 0.22),
		Vector2(0.86, 0.00),
	]
	var center := Vector2(0.43, 0.55)
	var hz := 1.965  # 3.93m segment leaving 7cm crisp expansion gap every 4.0m
	var hz_bevel := 1.985
	var n_pts := profile.size()

	# Main extruded barrel faces
	for i in range(n_pts - 1):
		var p0 := profile[i]
		var p1 := profile[i + 1]
		var seg := p1 - p0
		var normal2 := Vector2(-seg.y, seg.x).normalized()
		if normal2.dot((p0 + p1) * 0.5 - center) < 0.0:
			normal2 = -normal2
		var out_hint := Vector3(normal2.x, normal2.y, 0.0)
		_add_quad(
			st,
			Vector3(p0.x, p0.y, -hz),
			Vector3(p1.x, p1.y, -hz),
			Vector3(p1.x, p1.y, hz),
			Vector3(p0.x, p0.y, hz),
			out_hint
		)

	# Chamfered Z end-caps (stepped slightly inward along profile for light-catching joints)
	for end_sgn in [-1.0, 1.0]:
		var sgn: float = end_sgn
		var z_outer: float = sgn * hz
		var z_cap: float = sgn * hz_bevel
		var cap_center := Vector3(center.x, center.y, z_cap)
		for i in range(n_pts - 1):
			var p0 := profile[i]
			var p1 := profile[i + 1]
			var ip0 := p0.lerp(center, 0.08)
			var ip1 := p1.lerp(center, 0.08)
			var a := Vector3(p0.x, p0.y, z_outer)
			var b := Vector3(p1.x, p1.y, z_outer)
			var c := Vector3(ip1.x, ip1.y, z_cap)
			var d := Vector3(ip0.x, ip0.y, z_cap)
			var bevel_hint := (((a + b) * 0.5 - Vector3(center.x, center.y, z_outer)).normalized() + Vector3(0, 0, sgn)).normalized()
			_add_quad(st, a, b, c, d, bevel_hint)
			_add_tri(st, d, c, cap_center, Vector3(0, 0, sgn))

	return st.commit()

# ---------- sculpted procedural trees (Pine + Broadleaf/Autumn) ----------

func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.vertex_color_use_as_albedo = true
	trunk_mat.roughness = 0.94

	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.vertex_color_use_as_albedo = true
	leaf_mat.roughness = 0.86
	leaf_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX

	var pine_trunk_mesh := _make_trunk_mesh(false)
	var pine_leaf_mesh := _make_pine_canopy_mesh()
	var oak_trunk_mesh := _make_trunk_mesh(true)
	var oak_leaf_mesh := _make_oak_canopy_mesh()

	mm_pine_trunk = _multi(pine_trunk_mesh, PINE_SLOTS, trunk_mat, true, true)
	mm_pine_leaf = _multi(pine_leaf_mesh, PINE_SLOTS, leaf_mat, true, true)
	mm_oak_trunk = _multi(oak_trunk_mesh, OAK_SLOTS, trunk_mat, true, true)
	mm_oak_leaf = _multi(oak_leaf_mesh, OAK_SLOTS, leaf_mat, true, true)

	var pine_palette: Array[Color] = [
		Color(0.20, 0.44, 0.22),
		Color(0.16, 0.36, 0.20),
		Color(0.24, 0.48, 0.20),
		Color(0.18, 0.38, 0.26),
	]
	var oak_palette: Array[Color] = [
		Color(0.24, 0.46, 0.18),
		Color(0.36, 0.48, 0.16),
		Color(0.76, 0.38, 0.12),
		Color(0.86, 0.58, 0.14),
		Color(0.66, 0.24, 0.12),
		Color(0.28, 0.42, 0.22),
	]

	var pine_per := PINE_SLOTS / 2
	for j in range(PINE_SLOTS):
		var side := 1.0 if j % 2 == 0 else -1.0
		var k := floori(j / 2.0)
		var base_s := float(k) * (L_WRAP / float(pine_per)) + (0.0 if side > 0.0 else L_WRAP / float(pine_per) * 0.5)
		pine_s.append(base_s + rng.randf_range(-2.5, 2.5))
		var dist := 9.4 + pow(rng.randf(), 1.55) * 32.0
		pine_x.append(side * dist)
		var sc := rng.randf_range(0.9, 1.55)
		pine_sc.append(sc)
		pine_yaw.append(rng.randf() * TAU)
		pine_wz.append(1e9)
		mm_pine_trunk.multimesh.set_instance_color(j, Color(0.92, 0.88, 0.85))
		mm_pine_leaf.multimesh.set_instance_color(j, pine_palette[rng.randi() % pine_palette.size()])
		tree_bodies.append(_make_tree_collider(pine_x[j], sc))

	var oak_per := OAK_SLOTS / 2
	for j in range(OAK_SLOTS):
		var side := -1.0 if j % 2 == 0 else 1.0
		var k := floori(j / 2.0)
		var base_s := (float(k) + 0.5) * (L_WRAP / float(oak_per)) + (0.0 if side > 0.0 else L_WRAP / float(oak_per) * 0.5)
		oak_s.append(base_s + rng.randf_range(-2.5, 2.5))
		var dist := 9.6 + pow(rng.randf(), 1.45) * 28.0
		oak_x.append(side * dist)
		var sc := rng.randf_range(0.85, 1.45)
		oak_sc.append(sc)
		oak_yaw.append(rng.randf() * TAU)
		oak_wz.append(1e9)
		mm_oak_trunk.multimesh.set_instance_color(j, Color(0.95, 0.90, 0.86))
		mm_oak_leaf.multimesh.set_instance_color(j, oak_palette[rng.randi() % oak_palette.size()])
		tree_bodies.append(_make_tree_collider(oak_x[j], sc))

func _make_tree_collider(x_pos: float, sc: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.add_to_group("tree")
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.42 * sc
	cyl.height = 4.6 * sc
	cs.shape = cyl
	cs.position = Vector3(0.0, 2.3 * sc, 0.0)
	sb.add_child(cs)
	sb.position = Vector3(x_pos, 0.0, 1e6)
	physics_root.add_child(sb)
	return sb

func _make_trunk_mesh(with_branches: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 8
	var rings: Array[Dictionary] = [
		{"y": 0.0, "r": 0.52, "off": Vector2.ZERO, "flute": 0.14, "col": Color(0.20, 0.13, 0.08)},
		{"y": 0.45, "r": 0.33, "off": Vector2(0.02, 0.01), "flute": 0.05, "col": Color(0.32, 0.21, 0.13)},
		{"y": 1.35, "r": 0.26, "off": Vector2(0.06, -0.02), "flute": 0.02, "col": Color(0.38, 0.26, 0.16)},
		{"y": 2.30, "r": 0.20, "off": Vector2(0.01, 0.04), "flute": 0.0, "col": Color(0.35, 0.24, 0.15)},
		{"y": 3.10, "r": 0.12, "off": Vector2(-0.02, 0.02), "flute": 0.0, "col": Color(0.28, 0.19, 0.12)},
	]

	var ring_pts: Array = []
	for ring in rings:
		var pts: Array[Vector3] = []
		var y: float = ring["y"]
		var r: float = ring["r"]
		var off: Vector2 = ring["off"]
		var flute: float = ring["flute"]
		for i in range(segs):
			var a := float(i) / float(segs) * TAU
			var root_bump := flute * maxf(0.0, cos(a * 4.0))
			var rr := r + root_bump
			pts.append(Vector3(off.x + cos(a) * rr, y, off.y + sin(a) * rr))
		ring_pts.append(pts)

	for r_idx in range(rings.size() - 1):
		var col: Color = rings[r_idx]["col"].lerp(rings[r_idx + 1]["col"], 0.5)
		var lower: Array = ring_pts[r_idx]
		var upper: Array = ring_pts[r_idx + 1]
		for i in range(segs):
			var ni := (i + 1) % segs
			var a: Vector3 = lower[i]
			var b: Vector3 = lower[ni]
			var c: Vector3 = upper[ni]
			var d: Vector3 = upper[i]
			var mid := (a + b + c + d) * 0.25
			var out := Vector3(mid.x, 0.0, mid.z).normalized()
			_add_quad(st, a, b, c, d, out, col)

	if with_branches:
		var branches: Array[Dictionary] = [
			{"base": Vector3(0.04, 2.05, 0.0), "tip": Vector3(0.85, 2.95, 0.35), "r0": 0.13, "r1": 0.06},
			{"base": Vector3(-0.02, 2.25, 0.02), "tip": Vector3(-0.78, 3.05, 0.45), "r0": 0.12, "r1": 0.06},
			{"base": Vector3(0.0, 2.35, -0.02), "tip": Vector3(-0.15, 3.20, -0.82), "r0": 0.11, "r1": 0.05},
		]
		for br in branches:
			_add_tapered_limb(st, br["base"], br["tip"], br["r0"], br["r1"], 6, Color(0.32, 0.21, 0.13))

	return st.commit()

func _add_tapered_limb(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, segs: int, col: Color) -> void:
	var axis := (p1 - p0).normalized()
	var ref := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	var ring0: Array[Vector3] = []
	var ring1: Array[Vector3] = []
	for i in range(segs):
		var a := float(i) / float(segs) * TAU
		var dir := u * cos(a) + v * sin(a)
		ring0.append(p0 + dir * r0)
		ring1.append(p1 + dir * r1)
	for i in range(segs):
		var ni := (i + 1) % segs
		var out := ((ring0[i] + ring0[ni]) * 0.5 - p0).normalized()
		_add_quad(st, ring0[i], ring0[ni], ring1[ni], ring1[i], out, col)

func _make_pine_canopy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers: Array[Dictionary] = [
		{"y0": 1.65, "y1": 3.45, "r_bot": 1.78, "r_top": 0.45, "segs": 12, "rot": 0.0},
		{"y0": 2.75, "y1": 4.45, "r_bot": 1.44, "r_top": 0.34, "segs": 12, "rot": 0.26},
		{"y0": 3.75, "y1": 5.35, "r_bot": 1.08, "r_top": 0.22, "segs": 10, "rot": 0.52},
		{"y0": 4.70, "y1": 6.35, "r_bot": 0.68, "r_top": 0.0,  "segs": 10, "rot": 0.15},
	]
	var col_outer := Color(0.95, 0.98, 0.95)
	var col_mid := Color(0.70, 0.78, 0.72)
	var col_under := Color(0.42, 0.48, 0.45)

	for tier in tiers:
		var y0: float = tier["y0"]
		var y1: float = tier["y1"]
		var rb: float = tier["r_bot"]
		var rt: float = tier["r_top"]
		var segs: int = tier["segs"]
		var rot: float = tier["rot"]

		var bot_pts: Array[Vector3] = []
		var top_pts: Array[Vector3] = []
		for i in range(segs):
			var a := rot + float(i) / float(segs) * TAU
			var is_tip := (i % 2 == 0)
			var scall := 1.0 if is_tip else 0.76
			var droop := -0.14 if is_tip else 0.04
			bot_pts.append(Vector3(cos(a) * rb * scall, y0 + droop, sin(a) * rb * scall))
			top_pts.append(Vector3(cos(a) * rt, y1, sin(a) * rt))

		var bot_center := Vector3(0.0, y0 + 0.18, 0.0)
		var apex := Vector3(0.0, y1, 0.0)
		for i in range(segs):
			var ni := (i + 1) % segs
			var mid_out := Vector3((bot_pts[i].x + bot_pts[ni].x) * 0.5, 0.35, (bot_pts[i].z + bot_pts[ni].z) * 0.5).normalized()
			var c_face := col_outer if (i % 2 == 0) else col_mid
			if rt <= 0.01:
				_add_tri(st, bot_pts[i], bot_pts[ni], apex, mid_out, c_face)
			else:
				_add_quad(st, bot_pts[i], bot_pts[ni], top_pts[ni], top_pts[i], mid_out, c_face)
			_add_tri(st, bot_pts[ni], bot_pts[i], bot_center, Vector3.DOWN, col_under)

	return st.commit()

func _make_oak_canopy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lobes: Array[Dictionary] = [
		{"pos": Vector3(0.0, 4.15, 0.0),   "scale": Vector3(1.55, 1.35, 1.55), "seed": 1.0},
		{"pos": Vector3(0.95, 3.25, 0.38), "scale": Vector3(1.15, 0.98, 1.15), "seed": 2.3},
		{"pos": Vector3(-0.92, 3.35, 0.48),"scale": Vector3(1.12, 1.00, 1.12), "seed": 3.7},
		{"pos": Vector3(-0.18, 3.45, -0.92),"scale": Vector3(1.18, 1.02, 1.12), "seed": 5.1},
		{"pos": Vector3(0.28, 4.85, -0.15),"scale": Vector3(1.05, 0.92, 1.05), "seed": 6.4},
	]
	for lobe in lobes:
		_add_foliage_lobe(st, lobe["pos"], lobe["scale"], lobe["seed"])
	return st.commit()

func _add_foliage_lobe(st: SurfaceTool, center: Vector3, sc: Vector3, seed_val: float) -> void:
	# Subdivided octahedron perturbed organically for crisp stylized low-poly foliage
	var dirs: Array[Vector3] = [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 1, 0), Vector3(0, -1, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
	]
	var tris: Array[Vector3i] = [
		Vector3i(0, 2, 4), Vector3i(4, 2, 1), Vector3i(1, 2, 5), Vector3i(5, 2, 0),
		Vector3i(4, 3, 0), Vector3i(1, 3, 4), Vector3i(5, 3, 1), Vector3i(0, 3, 5),
	]
	for t in tris:
		var a := dirs[t.x]
		var b := dirs[t.y]
		var c := dirs[t.z]
		var ab := (a + b).normalized()
		var bc := (b + c).normalized()
		var ca := (c + a).normalized()
		var sub_tris := [
			[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]
		]
		for st_tri in sub_tris:
			var p0 := _perturb_lobe(st_tri[0] as Vector3, center, sc, seed_val)
			var p1 := _perturb_lobe(st_tri[1] as Vector3, center, sc, seed_val)
			var p2 := _perturb_lobe(st_tri[2] as Vector3, center, sc, seed_val)
			var out := ((p0 + p1 + p2) / 3.0 - center).normalized()
			var shade := clampf(0.55 + out.y * 0.42, 0.36, 1.0)
			var col := Color(shade, shade * 1.02, shade * 0.95)
			_add_tri(st, p0, p1, p2, out, col)

func _perturb_lobe(dir: Vector3, center: Vector3, sc: Vector3, s: float) -> Vector3:
	var bump := 1.0 + 0.14 * sin(dir.x * 4.3 + s) * cos(dir.z * 4.7 - s) + 0.09 * sin(dir.y * 5.1 + s * 2.0)
	return center + Vector3(dir.x * sc.x, dir.y * sc.y, dir.z * sc.z) * bump

# ---------- streetlamps ----------

func _build_lamps() -> void:
	var pole := CylinderMesh.new()
	pole.top_radius = 0.06
	pole.bottom_radius = 0.09
	pole.height = 7.8
	pole.radial_segments = 8
	pole.rings = 1

	var arm := BoxMesh.new()
	arm.size = Vector3(1.85, 0.09, 0.09)

	var head := BoxMesh.new()
	head.size = Vector3(0.55, 0.10, 0.24)

	var mp := StandardMaterial3D.new()
	mp.albedo_color = Color(0.16, 0.17, 0.20)
	mp.metallic = 0.6
	mp.roughness = 0.45

	var mh := StandardMaterial3D.new()
	mh.albedo_color = Color(1.0, 0.85, 0.58)
	mh.emission_enabled = true
	mh.emission = Color(1.0, 0.72, 0.32)
	mh.emission_energy_multiplier = 4.5

	mm_pole = _multi(pole, LAMP_SLOTS, mp, false, false)
	mm_arm = _multi(arm, LAMP_SLOTS, mp, false, false)
	mm_head = _multi(head, LAMP_SLOTS, mh, false, false)

	var per := LAMP_SLOTS / 2
	for j in range(LAMP_SLOTS):
		var side := 1.0 if j % 2 == 0 else -1.0
		var k := floori(j / 2.0)
		lamp_s.append(float(k) * (L_WRAP / float(per)) + (0.0 if side > 0.0 else L_WRAP / float(per) * 0.5))
		lamp_side.append(side)
		lamp_wz.append(1e9)
		var sb := StaticBody3D.new()
		sb.add_to_group("lamp")
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.12
		cyl.height = 7.8
		cs.shape = cyl
		cs.position = Vector3(0.0, 3.9, 0.0)
		sb.add_child(cs)
		sb.position = Vector3(side * (WALL_OUTER + 0.25), 0.0, 1e6)
		physics_root.add_child(sb)
		lamp_bodies.append(sb)

# ---------- static physics colliders for road & side walls ----------

func _build_static_road_and_walls() -> void:
	road_body = StaticBody3D.new()
	road_body.name = "RoadBody"
	road_body.add_to_group("road")
	var road_col := CollisionShape3D.new()
	var road_shape := BoxShape3D.new()
	road_shape.size = Vector3(60.0, 2.0, 4000.0)
	road_col.shape = road_shape
	road_col.position = Vector3(0.0, -1.0, 0.0)
	road_body.add_child(road_col)
	physics_root.add_child(road_body)

	wall_r_body = _make_wall_body("WallRightBody", WALL_INNER + 0.6)
	wall_l_body = _make_wall_body("WallLeftBody", -(WALL_INNER + 0.6))

func _make_wall_body(nm: String, x_center: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = nm
	sb.add_to_group("wall")
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2, 3.0, 4000.0)
	cs.shape = box
	cs.position = Vector3(0.0, 1.5, 0.0)
	sb.add_child(cs)
	sb.position = Vector3(x_center, 0.0, 0.0)
	physics_root.add_child(sb)
	return sb

# ---------- frame updates (physics + visuals cleanly separated) ----------

func update_physics(cp: Vector3) -> void:
	var cz := cp.z
	if absf(cz - road_body.global_position.z) > 1000.0:
		road_body.global_position.z = cz
		wall_r_body.global_position.z = cz
		wall_l_body.global_position.z = cz

	for j in range(PINE_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - pine_s[j], L_WRAP)
		var wz := cz + lz
		if absf(pine_wz[j] - wz) > 0.05:
			pine_wz[j] = wz
			tree_bodies[j].global_position.z = wz

	for j in range(OAK_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - oak_s[j], L_WRAP)
		var wz := cz + lz
		if absf(oak_wz[j] - wz) > 0.05:
			oak_wz[j] = wz
			tree_bodies[PINE_SLOTS + j].global_position.z = wz

	for j in range(LAMP_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - lamp_s[j], L_WRAP)
		var wz := cz + lz
		if absf(lamp_wz[j] - wz) > 0.05:
			lamp_wz[j] = wz
			lamp_bodies[j].global_position.z = wz

func update(cp: Vector3) -> void:
	var cz := cp.z
	grass.global_position = Vector3(cp.x, -0.03, cz)
	road.global_position = Vector3(0.0, 0.0, cz)
	curb_r.global_position = Vector3(0.0, 0.0, cz)
	curb_l.global_position = Vector3(0.0, 0.0, cz)
	verge_r.global_position = Vector3(WALL_OUTER + 0.9, -0.015, cz)
	verge_l.global_position = Vector3(-(WALL_OUTER + 0.9), -0.015, cz)

	for n in [mm_barrier_r, mm_barrier_l, mm_post_r, mm_post_l, mm_rail_r, mm_rail_l, mm_bref_r, mm_bref_l, mm_eye_lane, mm_eye_edge, mm_pine_trunk, mm_pine_leaf, mm_oak_trunk, mm_oak_leaf, mm_pole, mm_arm, mm_head]:
		n.global_position = Vector3(0.0, 0.0, cz)

	var basis_id := Basis.IDENTITY
	var basis_flip := Basis(Vector3.UP, PI)
	for j in range(BARRIER_SLOTS):
		var s_z := float(j) * BARRIER_PITCH + BARRIER_PITCH * 0.5
		var lz := BEHIND - fposmod(cz + BEHIND - s_z, L_WRAP)
		mm_barrier_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER, 0.0, lz)))
		mm_barrier_l.multimesh.set_instance_transform(j, Transform3D(basis_flip, Vector3(-WALL_INNER, 0.0, lz)))
		mm_post_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER + 0.50, 1.43, lz)))
		mm_post_l.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(-(WALL_INNER + 0.50), 1.43, lz)))
		mm_rail_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER + 0.45, 1.56, lz)))
		mm_rail_l.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(-(WALL_INNER + 0.45), 1.56, lz)))

	for j in range(REFLECTOR_SLOTS):
		var s_z := float(j) * 8.0 + 2.0
		var lz := BEHIND - fposmod(cz + BEHIND - s_z, L_WRAP)
		mm_bref_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER + 0.255, 0.95, lz)))
		mm_bref_l.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(-(WALL_INNER + 0.255), 0.95, lz)))

	for j in range(EYE_SLOTS):
		var s_z := float(j) * 9.0 + 6.0  # centered in gaps between 3m dashes
		var lz := BEHIND - fposmod(cz + BEHIND - s_z, L_EYE)
		mm_eye_lane.multimesh.set_instance_transform(j * 2, Transform3D(basis_id, Vector3(-1.85, 0.0, lz)))
		mm_eye_lane.multimesh.set_instance_transform(j * 2 + 1, Transform3D(basis_id, Vector3(1.85, 0.0, lz)))
		mm_eye_edge.multimesh.set_instance_transform(j * 2, Transform3D(basis_id, Vector3(-(ROAD_HALF - 0.42), 0.0, lz)))
		mm_eye_edge.multimesh.set_instance_transform(j * 2 + 1, Transform3D(basis_id, Vector3(ROAD_HALF - 0.42, 0.0, lz)))

	for j in range(PINE_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - pine_s[j], L_WRAP)
		var sc: float = pine_sc[j]
		var b := Basis(Vector3.UP, pine_yaw[j]).scaled(Vector3.ONE * sc)
		var xf := Transform3D(b, Vector3(pine_x[j], 0.0, lz))
		mm_pine_trunk.multimesh.set_instance_transform(j, xf)
		mm_pine_leaf.multimesh.set_instance_transform(j, xf)

	for j in range(OAK_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - oak_s[j], L_WRAP)
		var sc: float = oak_sc[j]
		var b := Basis(Vector3.UP, oak_yaw[j]).scaled(Vector3.ONE * sc)
		var xf := Transform3D(b, Vector3(oak_x[j], 0.0, lz))
		mm_oak_trunk.multimesh.set_instance_transform(j, xf)
		mm_oak_leaf.multimesh.set_instance_transform(j, xf)

	for j in range(LAMP_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - lamp_s[j], L_WRAP)
		var sd: float = lamp_side[j]
		var px := sd * (WALL_OUTER + 0.25)
		mm_pole.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px, 3.9, lz)))
		mm_arm.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px - sd * 0.85, 7.75, lz)))
		mm_head.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px - sd * 1.55, 7.66, lz)))
