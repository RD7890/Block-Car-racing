extends Node3D

const TrafficScript = preload("res://traffic.gd")

const ROAD_HALF := 5.55
const CURB_OUTER := 6.00
const WALL_INNER := 6.00
const WALL_OUTER := 6.86
const AHEAD := 460.0
const BEHIND := 60.0
const L_WRAP := 520.0
const L_EYE := 540.0

const BARRIER_PITCH := 4.0
const BARRIER_SNAP := 8.0    # preserves both 4m barrier joints and 8m reflectors
const BARRIER_SLOTS := 130   # 130 * 4.0 = 520.0m per side
const REFLECTOR_SLOTS := 65  # 65 * 8.0 = 520.0m per side
const EYE_PITCH := 9.0
const EYE_SLOTS := 60        # 60 * 9.0 = 540.0m
const PINE_SLOTS := 60
const OAK_SLOTS := 60
const LAMP_PITCH := 52.0
const LAMP_PAIR_SLOTS := 10  # 10 * 52.0 = 520.0m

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
var mm_bref_r: MultiMeshInstance3D
var mm_bref_l: MultiMeshInstance3D
var mm_eye_lane: MultiMeshInstance3D
var mm_eye_edge: MultiMeshInstance3D

var mm_pine_trunk: MultiMeshInstance3D
var mm_pine_leaf: MultiMeshInstance3D
var mm_pine_shadow: MultiMeshInstance3D
var mm_oak_trunk: MultiMeshInstance3D
var mm_oak_leaf: MultiMeshInstance3D
var mm_oak_shadow: MultiMeshInstance3D

var mm_pole: MultiMeshInstance3D
var mm_arm: MultiMeshInstance3D
var mm_head: MultiMeshInstance3D

var road_body: StaticBody3D
var wall_l_body: StaticBody3D
var wall_r_body: StaticBody3D

var pine_s := PackedFloat32Array()
var pine_x := PackedFloat32Array()
var pine_sc := PackedFloat32Array()
var pine_yaw := PackedFloat32Array()
var pine_viz_wz := PackedFloat32Array()

var oak_s := PackedFloat32Array()
var oak_x := PackedFloat32Array()
var oak_sc := PackedFloat32Array()
var oak_yaw := PackedFloat32Array()
var oak_viz_wz := PackedFloat32Array()


var target_car: Node3D
var traffic: Node3D
var built := false
var trunk_mat: StandardMaterial3D
var leaf_mat: StandardMaterial3D
var _tree_aabb_z := 1e12

static func make_noise_image(kind: int) -> Image:
	# kind 0 = macro (soft large blobs), 1 = fine grain. Safe to call from a worker thread.
	# The result is cached on disk, so every launch after the first one skips generation.
	var path := "user://noise_v1_%d.png" % kind
	if FileAccess.file_exists(path):
		var cached := Image.load_from_file(path)
		if cached != null and not cached.is_empty() and cached.get_width() == 256 and cached.get_height() == 256:
			return cached
	var fnl := FastNoiseLite.new()
	if kind == 0:
		fnl.seed = 4107
		fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fnl.fractal_type = FastNoiseLite.FRACTAL_FBM
		fnl.fractal_octaves = 3
		fnl.frequency = 0.035
	else:
		fnl.seed = 9012
		fnl.noise_type = FastNoiseLite.TYPE_VALUE
		fnl.fractal_type = FastNoiseLite.FRACTAL_FBM
		fnl.fractal_octaves = 2
		fnl.frequency = 0.16
	var img := fnl.get_seamless_image(256, 256)
	img.save_png(path)
	return img

static func install_noise(macro: Image, fine: Image) -> void:
	macro.generate_mipmaps()
	fine.generate_mipmaps()
	Engine.set_meta("_bcr_noise_macro", ImageTexture.create_from_image(macro))
	Engine.set_meta("_bcr_noise_fine", ImageTexture.create_from_image(fine))

static func ensure_noise_textures() -> Array:
	if not (Engine.has_meta("_bcr_noise_macro") and Engine.has_meta("_bcr_noise_fine")):
		install_noise(make_noise_image(0), make_noise_image(1))
	return [Engine.get_meta("_bcr_noise_macro"), Engine.get_meta("_bcr_noise_fine")]

func _ready() -> void:
	process_physics_priority = 0
	visual_root = Node3D.new()
	visual_root.name = "VisualRoot"
	visual_root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(visual_root)

	physics_root = Node3D.new()
	physics_root.name = "PhysicsRoot"
	add_child(physics_root)

# The world is built in small steps by main.gd so the loading screen can show REAL progress.
func build_steps() -> Array:
	return [
		["Shaping the road", 1.0, _build_ground_and_road],
		["Placing barriers", 1.0, _build_barriers],
		["Growing trees", 2.0, _build_trees_meshes],
		["Planting the forest", 0.5, _build_trees_instances],
		["Lighting the lamps", 0.4, _build_lamps],
		["Laying collision", 0.3, _build_static_road_and_walls],
		["Spawning highway traffic", 0.8, _build_traffic],
		["Finishing the track", 0.1, _finish_build],
	]

func _build_traffic() -> void:
	traffic = TrafficScript.new()
	traffic.name = "Traffic"
	add_child(traffic)
	if target_car != null:
		traffic.bind_player(target_car)

func _finish_build() -> void:
	built = true
	if traffic != null and target_car != null and traffic.player_car == null:
		traffic.bind_player(target_car)
	update_physics(Vector3.ZERO)
	update(Vector3.ZERO)

func set_quality(level: int) -> void:
	# LOW & MEDIUM use fast per-vertex lighting and contact shadows for voxel trees
	# (eliminates ~240 shadow-pass tree draws and diagonal asphalt shadow artifacts).
	var per_vert := level <= 1
	var mode := BaseMaterial3D.SHADING_MODE_PER_VERTEX if per_vert else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if leaf_mat != null:
		leaf_mat.shading_mode = mode
	if trunk_mat != null:
		trunk_mat.shading_mode = mode
	var tree_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if mm_pine_leaf != null:
		mm_pine_leaf.cast_shadow = tree_shadow
	if mm_oak_leaf != null:
		mm_oak_leaf.cast_shadow = tree_shadow
	var show_refs := level >= 1
	for mm in [mm_eye_lane, mm_eye_edge, mm_bref_r, mm_bref_l]:
		if mm != null:
			(mm as MultiMeshInstance3D).visible = show_refs

func _physics_process(_dt: float) -> void:
	if built and target_car != null:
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

func _add_tri_smooth(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out_hint: Vector3, col_a: Color, col_b: Color, col_c: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	if n.dot(out_hint) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var tcol := col_b
		col_b = col_c
		col_c = tcol
	st.set_color(col_a)
	st.add_vertex(a)
	st.set_color(col_b)
	st.add_vertex(b)
	st.set_color(col_c)
	st.add_vertex(c)

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_hint: Vector3, col: Color = Color.WHITE) -> void:
	_add_tri(st, a, b, c, out_hint, col, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1))
	_add_tri(st, a, c, d, out_hint, col, Vector2(0, 0), Vector2(1, 1), Vector2(0, 1))

func _inline_shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var sm := ShaderMaterial.new()
	sm.shader = sh
	var noises := ensure_noise_textures()
	sm.set_shader_parameter("noise_macro", noises[0])
	sm.set_shader_parameter("noise_fine", noises[1])
	return sm

func _multi(mesh: Mesh, count: int, mat: Material, shadow: bool, colors: bool, span: float = L_WRAP, vis_end: float = 0.0) -> MultiMeshInstance3D:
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
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	visual_root.add_child(mi)
	return mi

# ---------- road, low-profile curbs, verges, and cat's-eye reflectors ----------

func _build_ground_and_road() -> void:
	var noises := ensure_noise_textures()

	var grass_mesh := PlaneMesh.new()
	grass_mesh.size = Vector2(3200.0, 3200.0)
	var grass_mat := ShaderMaterial.new()
	grass_mat.shader = load("res://grass.gdshader")
	grass_mat.set_shader_parameter("noise_macro", noises[0])
	grass_mat.set_shader_parameter("noise_fine", noises[1])
	grass = _mesh_node(grass_mesh, grass_mat, false)

	var road_mesh := PlaneMesh.new()
	road_mesh.size = Vector2(ROAD_HALF * 2.0 + 0.04, 1000.0)
	var road_mat := ShaderMaterial.new()
	road_mat.shader = load("res://road.gdshader")
	road_mat.set_shader_parameter("noise_macro", noises[0])
	road_mat.set_shader_parameter("noise_fine", noises[1])
	road = _mesh_node(road_mesh, road_mat, false)

	var curb_mat := _inline_shader_mat("""
shader_type spatial;
uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
void vertex() {
    wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
    float n = texture(noise_macro, wpos.xz * 0.25).r * 0.6 + texture(noise_fine, wpos.xz * 1.2).r * 0.4;
    float stripe = smoothstep(0.47, 0.53, fract(wpos.z / 3.0));
    vec3 paint = mix(vec3(0.84, 0.12, 0.11), vec3(0.94, 0.93, 0.90), stripe) * (0.86 + n * 0.20);
    float is_gutter = 1.0 - smoothstep(5.60, 5.66, abs(wpos.x));
    vec3 concrete = mix(vec3(0.38, 0.37, 0.36), vec3(0.54, 0.52, 0.50), n);
    vec3 col = mix(paint, concrete, is_gutter);
    float jnt = 1.0 - smoothstep(0.0, 0.03, abs(fract(wpos.z / 1.5) - 0.5) * 1.5);
    col *= mix(1.0, 0.74, jnt * 0.6);
    ALBEDO = col;
    ROUGHNESS = 0.76;
    SPECULAR = 0.28;
}
""")
	curb_r = _mesh_node(_make_curb_mesh(false), curb_mat, false)
	curb_l = _mesh_node(_make_curb_mesh(true), curb_mat, false)

	var verge_mat := _inline_shader_mat("""
shader_type spatial;
render_mode specular_disabled;
uniform sampler2D noise_macro : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_fine : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
    float n = texture(noise_macro, wpos.xz * 0.18).r * 0.6 + texture(noise_fine, wpos.xz * 1.1).r * 0.4;
    float edge_fade = smoothstep(8.4, 7.15, abs(wpos.x));
    vec3 gravel = mix(vec3(0.32, 0.28, 0.23), vec3(0.46, 0.41, 0.34), n);
    vec3 grass_tint = vec3(0.25, 0.34, 0.11);
    ALBEDO = mix(grass_tint, gravel, edge_fade);
    ROUGHNESS = 0.96;
}
""")
	var verge_mesh := PlaneMesh.new()
	verge_mesh.size = Vector2(2.0, 1000.0)
	verge_r = _mesh_node(verge_mesh, verge_mat, false)
	verge_l = _mesh_node(verge_mesh, verge_mat, false)

	# 3D Cat's-Eye reflectors populated ONCE and snapped in 9.0m intervals
	var eye_mesh := _make_catseye_mesh()
	var mat_lane_eye := StandardMaterial3D.new()
	mat_lane_eye.albedo_color = Color(1.0, 0.96, 0.85)
	mat_lane_eye.emission_enabled = true
	mat_lane_eye.emission = Color(1.0, 0.92, 0.72)
	mat_lane_eye.emission_energy_multiplier = 1.5
	mat_lane_eye.roughness = 0.25

	var mat_edge_eye := StandardMaterial3D.new()
	mat_edge_eye.albedo_color = Color(1.0, 0.38, 0.14)
	mat_edge_eye.emission_enabled = true
	mat_edge_eye.emission = Color(1.0, 0.30, 0.08)
	mat_edge_eye.emission_energy_multiplier = 1.4
	mat_edge_eye.roughness = 0.25

	mm_eye_lane = _multi(eye_mesh, EYE_SLOTS * 2, mat_lane_eye, false, false, L_EYE, 175.0)
	mm_eye_edge = _multi(eye_mesh, EYE_SLOTS * 2, mat_edge_eye, false, false, L_EYE, 175.0)

	var basis_id := Basis.IDENTITY
	for j in range(EYE_SLOTS):
		var z_loc: float = BEHIND - float(j) * EYE_PITCH - 3.0  # dead center in 6m dash gaps (z = 9k + 6)
		mm_eye_lane.multimesh.set_instance_transform(j * 2, Transform3D(basis_id, Vector3(-1.85, 0.0, z_loc)))
		mm_eye_lane.multimesh.set_instance_transform(j * 2 + 1, Transform3D(basis_id, Vector3(1.85, 0.0, z_loc)))
		mm_eye_edge.multimesh.set_instance_transform(j * 2, Transform3D(basis_id, Vector3(-(ROAD_HALF - 0.42), 0.0, z_loc)))
		mm_eye_edge.multimesh.set_instance_transform(j * 2 + 1, Transform3D(basis_id, Vector3(ROAD_HALF - 0.42, 0.0, z_loc)))

func _make_curb_mesh(mirror_left: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_len := 500.0
	var s := -1.0 if mirror_left else 1.0
	# Low-profile 2.8cm bevelled rumble kerb so wheels never sink into tall curbs
	var p0 := Vector2(s * ROAD_HALF, 0.002)
	var p1 := Vector2(s * (ROAD_HALF + 0.08), 0.002)
	var p2 := Vector2(s * (ROAD_HALF + 0.16), 0.028)
	var p3 := Vector2(s * (CURB_OUTER + 0.02), 0.028)
	var pts: Array[Vector2] = [p0, p1, p2, p3]
	var out_dirs: Array[Vector3] = [
		Vector3(0, 1, 0),
		Vector3(-s * 0.31, 0.95, 0),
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
	var hw := 0.075
	var hl := 0.085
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

# ---------- 3D concrete Jersey barriers + reflectors (static instance buffers, snapped by 8m) ----------

func _build_barriers() -> void:
	var noises := ensure_noise_textures()
	var barrier_mesh := _make_jersey_barrier_segment()
	var wall_mat := ShaderMaterial.new()
	wall_mat.shader = load("res://wall.gdshader")
	wall_mat.set_shader_parameter("noise_macro", noises[0])
	wall_mat.set_shader_parameter("noise_fine", noises[1])

	mm_barrier_r = _multi(barrier_mesh, BARRIER_SLOTS, wall_mat, false, false)
	mm_barrier_l = _multi(barrier_mesh, BARRIER_SLOTS, wall_mat, false, false)

	var bref_mesh := BoxMesh.new()
	bref_mesh.size = Vector3(0.025, 0.08, 0.24)
	var bref_mat := StandardMaterial3D.new()
	bref_mat.albedo_color = Color(1.0, 0.68, 0.16)
	bref_mat.emission_enabled = true
	bref_mat.emission = Color(1.0, 0.58, 0.10)
	bref_mat.emission_energy_multiplier = 1.8
	bref_mat.roughness = 0.25

	mm_bref_r = _multi(bref_mesh, REFLECTOR_SLOTS, bref_mat, false, false, L_WRAP, 210.0)
	mm_bref_l = _multi(bref_mesh, REFLECTOR_SLOTS, bref_mat, false, false, L_WRAP, 210.0)

	var basis_id := Basis.IDENTITY
	var basis_flip := Basis(Vector3.UP, PI)
	for j in range(BARRIER_SLOTS):
		var z_loc: float = BEHIND - float(j) * BARRIER_PITCH - BARRIER_PITCH * 0.5
		mm_barrier_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER, 0.0, z_loc)))
		mm_barrier_l.multimesh.set_instance_transform(j, Transform3D(basis_flip, Vector3(-WALL_INNER, 0.0, z_loc)))

	for j in range(REFLECTOR_SLOTS):
		var z_loc: float = BEHIND - float(j) * 8.0 - 2.0
		mm_bref_r.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(WALL_INNER + 0.26, 0.98, z_loc)))
		mm_bref_l.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(-(WALL_INNER + 0.26), 0.98, z_loc)))

func _make_jersey_barrier_segment() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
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
	var hz := 1.985  # clean tight 3cm joint every 4m (eliminates dark vertical gaps)
	var hz_cap := 1.998
	var n_pts := profile.size()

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

	for end_sgn in [-1.0, 1.0]:
		var sgn: float = end_sgn
		var z_outer: float = sgn * hz
		var z_cap: float = sgn * hz_cap
		var cap_center := Vector3(center.x, center.y, z_cap)
		for i in range(n_pts - 1):
			var p0 := profile[i]
			var p1 := profile[i + 1]
			var ip0 := p0.lerp(center, 0.06)
			var ip1 := p1.lerp(center, 0.06)
			var a := Vector3(p0.x, p0.y, z_outer)
			var b := Vector3(p1.x, p1.y, z_outer)
			var c := Vector3(ip1.x, ip1.y, z_cap)
			var d := Vector3(ip0.x, ip0.y, z_cap)
			var bevel_hint := (((a + b) * 0.5 - Vector3(center.x, center.y, z_outer)).normalized() + Vector3(0, 0, sgn)).normalized()
			_add_quad(st, a, b, c, d, bevel_hint)
			_add_tri(st, d, c, cap_center, Vector3(0, 0, sgn))

	return st.commit()

# ---------- Minecraft-style blocky voxel trees (face-culled + batched MultiMesh) ----------

func _make_voxel_tex(is_bark: bool) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4421 if is_bark else 7793
	for y in range(16):
		for x in range(16):
			var v := 0.88
			if is_bark:
				# Vertical Minecraft log bark grain
				var col_var := rng.randf_range(0.76, 1.0) if (x % 3 == 0 or rng.randf() < 0.35) else rng.randf_range(0.86, 1.0)
				if y % 4 == 0 and x % 2 == 1:
					col_var *= 0.90
				v = col_var
			else:
				# Crisp Minecraft pixel-art mottled leaf texture
				var checker := ((x + y * 2) % 3 == 0)
				v = rng.randf_range(0.72, 0.90) if checker else rng.randf_range(0.84, 1.0)
				if rng.randf() < 0.14:
					v *= 0.72
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	return ImageTexture.create_from_image(img)

func _build_trees_meshes() -> void:
	trunk_mat = StandardMaterial3D.new()
	trunk_mat.vertex_color_use_as_albedo = true
	trunk_mat.albedo_texture = _make_voxel_tex(true)
	trunk_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	trunk_mat.roughness = 0.96
	trunk_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	leaf_mat = StandardMaterial3D.new()
	leaf_mat.vertex_color_use_as_albedo = true
	leaf_mat.albedo_texture = _make_voxel_tex(false)
	leaf_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	leaf_mat.roughness = 0.92
	leaf_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.albedo_texture = _make_soft_shadow_tex()
	shadow_mat.albedo_color = Color(0.06, 0.08, 0.04, 0.50)

	var shadow_quad := PlaneMesh.new()
	shadow_quad.size = Vector2(4.2, 4.2)

	var pine_trunk_mesh := _make_minecraft_spruce_trunk()
	var pine_leaf_mesh := _make_minecraft_spruce_canopy()
	var oak_trunk_mesh := _make_minecraft_oak_trunk()
	var oak_leaf_mesh := _make_minecraft_oak_canopy()

	# Trunks skip shadow pass (canopy already casts shadow, cutting tree shadow draw calls in half)
	mm_pine_trunk = _multi(pine_trunk_mesh, PINE_SLOTS, trunk_mat, false, true)
	mm_pine_leaf = _multi(pine_leaf_mesh, PINE_SLOTS, leaf_mat, true, true)
	mm_pine_shadow = _multi(shadow_quad, PINE_SLOTS, shadow_mat, false, false, L_WRAP, 240.0)

	mm_oak_trunk = _multi(oak_trunk_mesh, OAK_SLOTS, trunk_mat, false, true)
	mm_oak_leaf = _multi(oak_leaf_mesh, OAK_SLOTS, leaf_mat, true, true)
	mm_oak_shadow = _multi(shadow_quad, OAK_SLOTS, shadow_mat, false, false, L_WRAP, 240.0)


func _build_trees_instances() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202

	var pine_palette: Array[Color] = [
		Color(0.20, 0.44, 0.22),
		Color(0.16, 0.36, 0.20),
		Color(0.24, 0.48, 0.21),
		Color(0.19, 0.39, 0.26),
	]
	var oak_palette: Array[Color] = [
		Color(0.26, 0.50, 0.18),
		Color(0.35, 0.52, 0.16),
		Color(0.76, 0.42, 0.14),
		Color(0.84, 0.58, 0.16),
		Color(0.65, 0.28, 0.14),
		Color(0.29, 0.46, 0.22),
	]

	var pine_per := PINE_SLOTS / 2
	for j in range(PINE_SLOTS):
		var side := 1.0 if j % 2 == 0 else -1.0
		var k := floori(j / 2.0)
		var base_s := float(k) * (L_WRAP / float(pine_per)) + (0.0 if side > 0.0 else L_WRAP / float(pine_per) * 0.5)
		pine_s.append(base_s + rng.randf_range(-2.5, 2.5))
		var dist := 9.4 + pow(rng.randf(), 1.55) * 32.0
		pine_x.append(side * dist)
		var sc := rng.randf_range(0.9, 1.50)
		pine_sc.append(sc)
		# Grid-aligned 90-deg rotations look sharpest for Minecraft blocky trees
		pine_yaw.append(float(rng.randi() % 4) * (PI * 0.5))
		pine_viz_wz.append(1e9)
		mm_pine_trunk.multimesh.set_instance_color(j, Color(0.95, 0.90, 0.86))
		mm_pine_leaf.multimesh.set_instance_color(j, pine_palette[rng.randi() % pine_palette.size()])

	var oak_per := OAK_SLOTS / 2
	for j in range(OAK_SLOTS):
		var side := -1.0 if j % 2 == 0 else 1.0
		var k := floori(j / 2.0)
		var base_s := (float(k) + 0.5) * (L_WRAP / float(oak_per)) + (0.0 if side > 0.0 else L_WRAP / float(oak_per) * 0.5)
		oak_s.append(base_s + rng.randf_range(-2.5, 2.5))
		var dist := 9.6 + pow(rng.randf(), 1.45) * 28.0
		oak_x.append(side * dist)
		var sc := rng.randf_range(0.85, 1.40)
		oak_sc.append(sc)
		oak_yaw.append(float(rng.randi() % 4) * (PI * 0.5))
		oak_viz_wz.append(1e9)
		mm_oak_trunk.multimesh.set_instance_color(j, Color(0.95, 0.90, 0.86))
		mm_oak_leaf.multimesh.set_instance_color(j, oak_palette[rng.randi() % oak_palette.size()])

func _make_soft_shadow_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t

func _build_voxel_mesh(cells: Dictionary, block_sz: float, is_trunk: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := block_sz * 0.5
	var uv0 := Vector2(0.0, 0.0)
	var uv1 := Vector2(1.0, 0.0)
	var uv2 := Vector2(1.0, 1.0)
	var uv3 := Vector2(0.0, 1.0)

	var faces: Array[Dictionary] = [
		{"dir": Vector3i(0, 1, 0),  "n": Vector3.UP,      "shade": 1.00, "v": [Vector3(-half, half, -half), Vector3(half, half, -half), Vector3(half, half, half), Vector3(-half, half, half)]},
		{"dir": Vector3i(0, -1, 0), "n": Vector3.DOWN,    "shade": 0.54, "v": [Vector3(-half, -half, half), Vector3(half, -half, half), Vector3(half, -half, -half), Vector3(-half, -half, -half)]},
		{"dir": Vector3i(1, 0, 0),  "n": Vector3.RIGHT,   "shade": 0.86, "v": [Vector3(half, -half, -half), Vector3(half, -half, half), Vector3(half, half, half), Vector3(half, half, -half)]},
		{"dir": Vector3i(-1, 0, 0), "n": Vector3.LEFT,    "shade": 0.78, "v": [Vector3(-half, -half, half), Vector3(-half, -half, -half), Vector3(-half, half, -half), Vector3(-half, half, half)]},
		{"dir": Vector3i(0, 0, 1),  "n": Vector3.BACK,    "shade": 0.90, "v": [Vector3(half, -half, half), Vector3(-half, -half, half), Vector3(-half, half, half), Vector3(half, half, half)]},
		{"dir": Vector3i(0, 0, -1), "n": Vector3.FORWARD, "shade": 0.82, "v": [Vector3(-half, -half, -half), Vector3(half, -half, -half), Vector3(half, half, -half), Vector3(-half, half, -half)]},
	]

	for key in cells.keys():
		var c: Vector3i = key
		var center := Vector3(float(c.x) * block_sz, (float(c.y) + 0.5) * block_sz, float(c.z) * block_sz)
		var base_col := Color(0.36, 0.24, 0.14) if is_trunk else Color.WHITE
		var h_ao := clampf(0.76 + float(c.y) * 0.04, 0.72, 1.0)
		for f in faces:
			var d: Vector3i = f["dir"]
			# Hidden-face culling: skip interior faces shared with an adjacent voxel block
			if cells.has(c + d):
				continue
			if d.y == -1 and c.y == 0:
				continue
			var n: Vector3 = f["n"]
			var sh: float = float(f["shade"]) * h_ao
			if is_trunk and c.y == 0:
				sh *= 0.82
			var col := Color(base_col.r * sh, base_col.g * sh, base_col.b * sh, 1.0)
			var pts: Array = f["v"]
			var p0: Vector3 = center + (pts[0] as Vector3)
			var p1: Vector3 = center + (pts[1] as Vector3)
			var p2: Vector3 = center + (pts[2] as Vector3)
			var p3: Vector3 = center + (pts[3] as Vector3)
			_add_tri(st, p0, p1, p2, n, col, uv0, uv1, uv2)
			_add_tri(st, p0, p2, p3, n, col, uv0, uv2, uv3)

	st.index()
	return st.commit()

func _make_minecraft_oak_trunk() -> ArrayMesh:
	var cells := {}
	for iy in range(5):
		cells[Vector3i(0, iy, 0)] = true
	return _build_voxel_mesh(cells, 0.65, true)

func _make_minecraft_oak_canopy() -> ArrayMesh:
	var cells := {}
	# Classic Minecraft Oak Tree blocky canopy: 5x5 -> 5x5 -> 3x3 -> + crown
	for iy in [3, 4]:
		for ix in range(-2, 3):
			for iz in range(-2, 3):
				if abs(ix) == 2 and abs(iz) == 2:
					if iy == 3 and (ix * iz > 0):
						continue
					if iy == 4:
						continue
				if ix == 0 and iz == 0 and iy <= 4:
					continue  # skip trunk core
				cells[Vector3i(ix, iy, iz)] = true
	for ix in range(-1, 2):
		for iz in range(-1, 2):
			if ix == 1 and iz == 1:
				continue
			cells[Vector3i(ix, 5, iz)] = true
	for pos in [Vector3i(0, 6, 0), Vector3i(1, 6, 0), Vector3i(-1, 6, 0), Vector3i(0, 6, 1), Vector3i(0, 6, -1)]:
		cells[pos] = true
	return _build_voxel_mesh(cells, 0.65, false)

func _make_minecraft_spruce_trunk() -> ArrayMesh:
	var cells := {}
	for iy in range(8):
		cells[Vector3i(0, iy, 0)] = true
	return _build_voxel_mesh(cells, 0.62, true)

func _make_minecraft_spruce_canopy() -> ArrayMesh:
	var cells := {}
	# Classic Minecraft Spruce/Pine stepped voxel tiers from skirt up to tip
	for ix in range(-2, 3):
		for iz in range(-2, 3):
			if abs(ix) == 2 and abs(iz) == 2:
				continue
			if ix == 0 and iz == 0:
				continue
			cells[Vector3i(ix, 3, iz)] = true
	for ix in range(-1, 2):
		for iz in range(-1, 2):
			if ix == 0 and iz == 0:
				continue
			cells[Vector3i(ix, 4, iz)] = true
	for ix in range(-2, 3):
		for iz in range(-2, 3):
			if abs(ix) + abs(iz) <= 2 and not (ix == 0 and iz == 0):
				cells[Vector3i(ix, 5, iz)] = true
	for pos in [Vector3i(1, 6, 0), Vector3i(-1, 6, 0), Vector3i(0, 6, 1), Vector3i(0, 6, -1)]:
		cells[pos] = true
	for ix in range(-1, 2):
		for iz in range(-1, 2):
			if ix == 0 and iz == 0:
				continue
			cells[Vector3i(ix, 7, iz)] = true
	for pos in [Vector3i(0, 8, 0), Vector3i(1, 8, 0), Vector3i(-1, 8, 0), Vector3i(0, 8, 1), Vector3i(0, 8, -1), Vector3i(0, 9, 0)]:
		cells[pos] = true
	return _build_voxel_mesh(cells, 0.62, false)

# ---------- streetlamps (populated ONCE, snapped every 52m) ----------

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
	mh.emission_energy_multiplier = 3.5

	mm_pole = _multi(pole, LAMP_PAIR_SLOTS * 2, mp, false, false, L_WRAP, 340.0)
	mm_arm = _multi(arm, LAMP_PAIR_SLOTS * 2, mp, false, false, L_WRAP, 340.0)
	mm_head = _multi(head, LAMP_PAIR_SLOTS * 2, mh, false, false, L_WRAP, 340.0)

	var basis_id := Basis.IDENTITY
	for k in range(LAMP_PAIR_SLOTS):
		for s_idx in range(2):
			var j := k * 2 + s_idx
			var side := 1.0 if s_idx == 0 else -1.0
			var offset := 0.0 if side > 0.0 else LAMP_PITCH * 0.5
			var z_loc: float = BEHIND - float(k) * LAMP_PITCH - offset
			var px := side * (WALL_OUTER + 0.25)
			mm_pole.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px, 3.9, z_loc)))
			mm_arm.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px - side * 0.85, 7.75, z_loc)))
			mm_head.multimesh.set_instance_transform(j, Transform3D(basis_id, Vector3(px - side * 1.55, 7.66, z_loc)))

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

# ---------- frame updates ----------

func update_physics(cp: Vector3) -> void:
	# Trees and lamps stand behind the side barriers (car can never reach them), so they have
	# no colliders any more: moving ~140 static bodies every time they wrapped caused hitches
	# at high speed. Only the very long road + wall bodies are re-centred (rarely).
	var cz := cp.z
	if absf(cz - road_body.global_position.z) > 1000.0:
		road_body.global_position.z = cz
		wall_r_body.global_position.z = cz
		wall_l_body.global_position.z = cz

func update(cp: Vector3) -> void:
	if not built:
		return
	var cz := cp.z
	grass.global_position = Vector3(cp.x, -0.03, cz)
	road.global_position = Vector3(0.0, 0.0, cz)
	curb_r.global_position = Vector3(0.0, 0.0, cz)
	curb_l.global_position = Vector3(0.0, 0.0, cz)
	verge_r.global_position = Vector3(WALL_OUTER + 0.9, -0.015, cz)
	verge_l.global_position = Vector3(-(WALL_OUTER + 0.9), -0.015, cz)

	# Snap repeating MultiMeshes by their exact pitch -> 0 per-frame instance buffer writes!
	var snap_barrier := floorf(cz / BARRIER_SNAP) * BARRIER_SNAP
	mm_barrier_r.global_position.z = snap_barrier
	mm_barrier_l.global_position.z = snap_barrier
	mm_bref_r.global_position.z = snap_barrier
	mm_bref_l.global_position.z = snap_barrier

	var snap_eye := floorf(cz / EYE_PITCH) * EYE_PITCH
	mm_eye_lane.global_position.z = snap_eye
	mm_eye_edge.global_position.z = snap_eye

	var snap_lamp := floorf(cz / LAMP_PITCH) * LAMP_PITCH
	mm_pole.global_position.z = snap_lamp
	mm_arm.global_position.z = snap_lamp
	mm_head.global_position.z = snap_lamp

	# Update tree MultiMesh instances ONLY for the 0-2 trees that wrapped this frame!
	# Culling box only needs to follow the car in coarse steps (not every frame).
	var aabb_z := floorf(cz / 32.0) * 32.0
	if aabb_z != _tree_aabb_z:
		_tree_aabb_z = aabb_z
		var tree_aabb := AABB(Vector3(-70.0, -2.0, aabb_z - AHEAD - 70.0), Vector3(140.0, 35.0, AHEAD + BEHIND + 170.0))
		mm_pine_trunk.multimesh.custom_aabb = tree_aabb
		mm_pine_leaf.multimesh.custom_aabb = tree_aabb
		mm_pine_shadow.multimesh.custom_aabb = tree_aabb
		mm_oak_trunk.multimesh.custom_aabb = tree_aabb
		mm_oak_leaf.multimesh.custom_aabb = tree_aabb
		mm_oak_shadow.multimesh.custom_aabb = tree_aabb

	for j in range(PINE_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - pine_s[j], L_WRAP)
		var wz := cz + lz
		if absf(pine_viz_wz[j] - wz) > 0.05:
			pine_viz_wz[j] = wz
			var sc: float = pine_sc[j]
			var b := Basis(Vector3.UP, pine_yaw[j]).scaled(Vector3.ONE * sc)
			var xf := Transform3D(b, Vector3(pine_x[j], 0.0, wz))
			mm_pine_trunk.multimesh.set_instance_transform(j, xf)
			mm_pine_leaf.multimesh.set_instance_transform(j, xf)
			var sb := Basis.IDENTITY.scaled(Vector3(sc, 1.0, sc))
			mm_pine_shadow.multimesh.set_instance_transform(j, Transform3D(sb, Vector3(pine_x[j], 0.012, wz)))

	for j in range(OAK_SLOTS):
		var lz := BEHIND - fposmod(cz + BEHIND - oak_s[j], L_WRAP)
		var wz := cz + lz
		if absf(oak_viz_wz[j] - wz) > 0.05:
			oak_viz_wz[j] = wz
			var sc: float = oak_sc[j]
			var b := Basis(Vector3.UP, oak_yaw[j]).scaled(Vector3.ONE * sc)
			var xf := Transform3D(b, Vector3(oak_x[j], 0.0, wz))
			mm_oak_trunk.multimesh.set_instance_transform(j, xf)
			mm_oak_leaf.multimesh.set_instance_transform(j, xf)
			var sb := Basis.IDENTITY.scaled(Vector3(sc * 1.15, 1.0, sc * 1.15))
			mm_oak_shadow.multimesh.set_instance_transform(j, Transform3D(sb, Vector3(oak_x[j], 0.012, wz)))
