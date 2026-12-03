extends RefCounted
# Procedural Minecraft-style blocky car. No external model file needed.
# Front of the car = -Z. Wheels are Node3D named "Wheel_*" so car.gd
# automatically makes them spin (and the front ones steer).
# Optimised for mobile: packs all solid boxes into vertex-colored surfaces
# using a tiny 8x8 nearest-filtered texture (4 draw calls per car body vs ~40).

static var _shared_tex: ImageTexture
static var _shared_mats := {}

var body_col := Color(0.10, 0.44, 0.94)
var hood_col := Color(0.16, 0.56, 1.00)
var stripe_col := Color(0.96, 0.96, 0.98)

var colors := {}
var batches := {}
var batch_parents: Array = []

static func _noise_tex() -> ImageTexture:
	if _shared_tex == null:
		var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 1337
		for y in range(8):
			for x in range(8):
				var v: float = rng.randf_range(0.94, 1.0)
				img.set_pixel(x, y, Color(v, v, v, 1.0))
		_shared_tex = ImageTexture.create_from_image(img)
	return _shared_tex

static func _get_shared_mats() -> Dictionary:
	if not _shared_mats.is_empty():
		return _shared_mats

	var m_paint := StandardMaterial3D.new()
	m_paint.vertex_color_use_as_albedo = true
	m_paint.albedo_texture = _noise_tex()
	m_paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m_paint.metallic = 0.22
	m_paint.roughness = 0.45

	var m_matte := StandardMaterial3D.new()
	m_matte.vertex_color_use_as_albedo = true
	m_matte.albedo_texture = _noise_tex()
	m_matte.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m_matte.metallic = 0.05
	m_matte.roughness = 0.88
	m_matte.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	var m_metal := StandardMaterial3D.new()
	m_metal.vertex_color_use_as_albedo = true
	m_metal.metallic = 0.55
	m_metal.roughness = 0.28

	var m_glass := StandardMaterial3D.new()
	m_glass.vertex_color_use_as_albedo = true
	m_glass.metallic = 0.2
	m_glass.roughness = 0.1
	m_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var m_glass_opaque := StandardMaterial3D.new()
	m_glass_opaque.vertex_color_use_as_albedo = true
	m_glass_opaque.metallic = 0.35
	m_glass_opaque.roughness = 0.08

	var m_emit := StandardMaterial3D.new()
	m_emit.vertex_color_use_as_albedo = true
	m_emit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_shared_mats = {
		"paint": m_paint,
		"matte": m_matte,
		"metal": m_metal,
		"glass": m_glass,
		"glass_opaque": m_glass_opaque,
		"emit": m_emit,
	}
	return _shared_mats

func _init_colors() -> void:
	colors = {
		"red":        {"bucket": "paint", "col": body_col},
		"red2":       {"bucket": "paint", "col": hood_col},
		"white":      {"bucket": "paint", "col": stripe_col},
		"dark":       {"bucket": "matte", "col": Color(0.08, 0.08, 0.09)},
		"tire":       {"bucket": "matte", "col": Color(0.05, 0.05, 0.06)},
		"tread":      {"bucket": "matte", "col": Color(0.17, 0.17, 0.19)},
		"rim":        {"bucket": "metal", "col": Color(0.80, 0.82, 0.87)},
		"spoke":      {"bucket": "metal", "col": Color(0.18, 0.18, 0.22)},
		"gold":       {"bucket": "metal", "col": Color(0.96, 0.76, 0.15)},
		"marker":     {"bucket": "matte", "col": Color(1.0, 0.45, 0.0)},
		"chrome":     {"bucket": "metal", "col": Color(0.86, 0.88, 0.92)},
		"glass":      {"bucket": "glass", "col": Color(0.06, 0.14, 0.24, 0.72)},
		"mirror":     {"bucket": "metal", "col": Color(0.55, 0.70, 0.85)},
		"head":       {"bucket": "emit",  "col": Color(1.0, 0.98, 0.84)},
		"drl":        {"bucket": "emit",  "col": Color(0.85, 0.96, 1.0)},
		"tail":       {"bucket": "emit",  "col": Color(1.0, 0.12, 0.10)},
		"orange":     {"bucket": "emit",  "col": Color(1.0, 0.58, 0.08)},
		"reverse":    {"bucket": "emit",  "col": Color(1.0, 1.0, 1.0)},
		"seat":       {"bucket": "matte", "col": Color(0.13, 0.13, 0.16)},
		"seat_red":   {"bucket": "matte", "col": Color(0.45, 0.08, 0.08)},
		"floor":      {"bucket": "matte", "col": Color(0.10, 0.10, 0.11)},
		"skin":       {"bucket": "matte", "col": Color(0.85, 0.65, 0.50)},
		"hair":       {"bucket": "matte", "col": Color(0.25, 0.15, 0.08)},
		"shirt":      {"bucket": "matte", "col": Color(0.10, 0.55, 0.65)},
		"eye":        {"bucket": "matte", "col": Color(0.25, 0.30, 0.85)},
		"plate":      {"bucket": "matte", "col": Color(0.95, 0.95, 0.88)},
		"plate_text": {"bucket": "matte", "col": Color(0.10, 0.10, 0.40)},
	}

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat_key: String, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var info: Dictionary = colors[mat_key]
	var bucket: String = info["bucket"]
	var col: Color = info["col"]
	if not batches.has(parent):
		batches[parent] = {}
		batch_parents.append(parent)
	var per: Dictionary = batches[parent]
	if not per.has(bucket):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		per[bucket] = st
	var st_b: SurfaceTool = per[bucket]
	var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var xf := Transform3D(basis, pos)
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	_append_box(st_b, xf, hx, hy, hz, col)

func _append_box(st: SurfaceTool, xf: Transform3D, hx: float, hy: float, hz: float, col: Color) -> void:
	var c000 := xf * Vector3(-hx, -hy, -hz)
	var c100 := xf * Vector3(hx, -hy, -hz)
	var c110 := xf * Vector3(hx, hy, -hz)
	var c010 := xf * Vector3(-hx, hy, -hz)
	var c001 := xf * Vector3(-hx, -hy, hz)
	var c101 := xf * Vector3(hx, -hy, hz)
	var c111 := xf * Vector3(hx, hy, hz)
	var c011 := xf * Vector3(-hx, hy, hz)

	var b := xf.basis
	_quad(st, c010, c110, c111, c011, b * Vector3.UP, col, hx * 2.0, hz * 2.0)
	_quad(st, c001, c101, c100, c000, b * Vector3.DOWN, col, hx * 2.0, hz * 2.0)
	_quad(st, c100, c101, c111, c110, b * Vector3.RIGHT, col, hz * 2.0, hy * 2.0)
	_quad(st, c001, c000, c010, c011, b * Vector3.LEFT, col, hz * 2.0, hy * 2.0)
	_quad(st, c101, c001, c011, c111, b * Vector3.BACK, col, hx * 2.0, hy * 2.0)
	_quad(st, c000, c100, c110, c010, b * Vector3.FORWARD, col, hx * 2.0, hy * 2.0)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, uw: float, vh: float) -> void:
	if (c - a).cross(b - a).dot(n) < 0.0:
		var tmp := b
		b = d
		d = tmp
	var nu := Vector2(uw * 1.25, vh * 1.25)
	st.set_color(col)
	st.set_normal(n.normalized())
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(a)
	st.set_uv(Vector2(nu.x, 0.0)); st.add_vertex(b)
	st.set_uv(nu); st.add_vertex(c)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(a)
	st.set_uv(nu); st.add_vertex(c)
	st.set_uv(Vector2(0.0, nu.y)); st.add_vertex(d)

func _flush() -> void:
	var mats := _get_shared_mats()
	for parent in batch_parents:
		var p: Node3D = parent
		var per: Dictionary = batches[p]
		var mesh := ArrayMesh.new()
		for bucket in per.keys():
			var st: SurfaceTool = per[bucket]
			st.set_material(mats[bucket])
			st.commit(mesh)
		var mi := MeshInstance3D.new()
		mi.name = "MergedMesh"
		mi.mesh = mesh
		p.add_child(mi)
	batches.clear()
	batch_parents.clear()

# ---------- build ----------

func build(p_body: Color = Color(0.10, 0.44, 0.94), p_hood: Color = Color(0.16, 0.56, 1.00), p_stripe: Color = Color(0.96, 0.96, 0.98), include_interior: bool = true) -> Node3D:
	body_col = p_body
	hood_col = p_hood
	stripe_col = p_stripe
	_init_colors()
	if not include_interior:
		colors["glass"] = {"bucket": "glass_opaque", "col": Color(0.06, 0.12, 0.18)}
	var r := Node3D.new()
	r.name = "BlockyCar"
	_body(r)
	_cabin(r)
	if include_interior:
		_interior(r)
	_lights(r)
	_details(r)
	for sx in [-1.0, 1.0]:
		var x: float = sx * 0.83
		var tag: String = "L" if sx < 0.0 else "R"
		_wheel(r, "Wheel_F" + tag, Vector3(x, 0.38, -1.35))
		_wheel(r, "Wheel_R" + tag, Vector3(x, 0.38, 1.35))
	_flush()
	return r

func _body(r: Node3D) -> void:
	# underbody
	_box(r, Vector3(0, 0.27, 0), Vector3(1.4, 0.1, 4.1), "dark")
	# lower blocks (nose, tail, centre)
	_box(r, Vector3(0, 0.55, -1.975), Vector3(1.9, 0.5, 0.45), "red")
	_box(r, Vector3(0, 0.55, 1.975), Vector3(1.9, 0.5, 0.45), "red")
	_box(r, Vector3(0, 0.55, 0), Vector3(1.9, 0.5, 1.9), "red")
	# wheel wells: narrow inner block + dark arch liners
	for sz in [-1.0, 1.0]:
		var z: float = sz * 1.35
		_box(r, Vector3(0, 0.5, z), Vector3(1.3, 0.4, 0.8), "red")
		for sx in [-1.0, 1.0]:
			var ax: float = sx * 0.77
			_box(r, Vector3(ax, 0.785, z), Vector3(0.36, 0.03, 0.9), "dark")
	# upper layer (fenders / beltline)
	_box(r, Vector3(0, 0.89, 0), Vector3(1.9, 0.18, 4.4), "red")
	# raised hood and deck panels
	_box(r, Vector3(0, 1.005, -1.55), Vector3(1.5, 0.05, 1.1), "red2")
	_box(r, Vector3(0, 1.005, 1.75), Vector3(1.5, 0.05, 0.6), "red2")
	# racing stripes
	for sx in [-1.0, 1.0]:
		var sxx: float = sx * 0.15
		_box(r, Vector3(sxx, 1.036, -1.55), Vector3(0.16, 0.012, 1.1), "white")
		_box(r, Vector3(sxx, 1.036, 1.75), Vector3(0.16, 0.012, 0.6), "white")
		_box(r, Vector3(sxx, 1.586, 0.2), Vector3(0.16, 0.012, 1.5), "white")
	# hood vents
	for sx in [-1.0, 1.0]:
		var vx: float = sx * 0.5
		_box(r, Vector3(vx, 1.035, -1.5), Vector3(0.3, 0.02, 0.45), "dark")
		for k in [-1.0, 0.0, 1.0]:
			var vz: float = -1.5 + k * 0.12
			_box(r, Vector3(vx, 1.05, vz), Vector3(0.3, 0.012, 0.03), "chrome")
	# front splitter and rear diffuser
	_box(r, Vector3(0, 0.28, -2.25), Vector3(1.9, 0.05, 0.25), "dark")
	_box(r, Vector3(0, 0.28, 2.3), Vector3(1.5, 0.05, 0.25), "dark")
	# side skirts + gold accent stripe
	for sx in [-1.0, 1.0]:
		var kx: float = sx * 0.965
		_box(r, Vector3(kx, 0.36, 0), Vector3(0.06, 0.1, 1.9), "dark")
		var gx: float = sx * 0.955
		_box(r, Vector3(gx, 0.66, 0), Vector3(0.02, 0.05, 1.9), "gold")

func _cabin(r: Node3D) -> void:
	_box(r, Vector3(0, 1.24, 0.2), Vector3(1.5, 0.52, 1.4), "glass")
	_box(r, Vector3(0, 1.54, 0.2), Vector3(1.64, 0.08, 1.5), "red")
	_box(r, Vector3(0, 1.24, -0.725), Vector3(1.46, 0.69, 0.05), "glass", Vector3(41, 0, 0))
	_box(r, Vector3(0, 1.24, 1.1), Vector3(1.46, 0.66, 0.05), "glass", Vector3(-38, 0, 0))
	for sx in [-1.0, 1.0]:
		var px: float = sx * 0.73
		_box(r, Vector3(px, 1.24, -0.725), Vector3(0.1, 0.69, 0.09), "red", Vector3(41, 0, 0))
		_box(r, Vector3(px, 1.24, 1.1), Vector3(0.1, 0.66, 0.09), "red", Vector3(-38, 0, 0))
		var bx: float = sx * 0.76
		_box(r, Vector3(bx, 1.24, 0.2), Vector3(0.1, 0.52, 0.12), "dark")
	_box(r, Vector3(0, 1.63, 0.8), Vector3(0.04, 0.1, 0.16), "dark")
	for sx in [-1.0, 1.0]:
		var sxp: float = sx * 0.6
		_box(r, Vector3(sxp, 1.17, 1.95), Vector3(0.08, 0.32, 0.12), "dark")
		var ex: float = sx * 0.95
		_box(r, Vector3(ex, 1.3, 1.95), Vector3(0.05, 0.2, 0.42), "dark")
	_box(r, Vector3(0, 1.34, 1.95), Vector3(1.9, 0.06, 0.42), "red")
	_box(r, Vector3(0, 1.375, 1.95), Vector3(1.2, 0.012, 0.1), "white")

func _interior(r: Node3D) -> void:
	_box(r, Vector3(0, 0.985, 0.2), Vector3(1.46, 0.02, 1.4), "floor")
	_box(r, Vector3(0, 1.05, -0.33), Vector3(1.3, 0.14, 0.3), "seat")
	for sx in [-1.0, 1.0]:
		var x: float = sx * 0.35
		_box(r, Vector3(x, 1.03, 0.35), Vector3(0.42, 0.1, 0.45), "seat")
		_box(r, Vector3(x, 1.25, 0.55), Vector3(0.42, 0.4, 0.1), "seat_red")
		_box(r, Vector3(x, 1.42, 0.55), Vector3(0.2, 0.12, 0.08), "seat")
	_box(r, Vector3(0, 1.03, 0.75), Vector3(1.3, 0.1, 0.35), "seat")
	_box(r, Vector3(0, 1.22, 0.85), Vector3(1.3, 0.38, 0.1), "seat_red")
	_box(r, Vector3(-0.35, 1.2, -0.05), Vector3(0.26, 0.26, 0.03), "dark", Vector3(35, 0, 0))
	_box(r, Vector3(-0.35, 1.16, 0.38), Vector3(0.38, 0.26, 0.22), "shirt")
	_box(r, Vector3(-0.35, 1.39, 0.38), Vector3(0.2, 0.2, 0.2), "skin")
	_box(r, Vector3(-0.35, 1.465, 0.38), Vector3(0.21, 0.06, 0.21), "hair")
	for ex in [-0.05, 0.05]:
		_box(r, Vector3(-0.35 + ex, 1.40, 0.278), Vector3(0.05, 0.04, 0.012), "eye")
	for ax in [-0.17, 0.17]:
		_box(r, Vector3(-0.35 + ax, 1.2, 0.17), Vector3(0.07, 0.07, 0.34), "skin")

func _lights(r: Node3D) -> void:
	for sx in [-1.0, 1.0]:
		var hx: float = sx * 0.65
		_box(r, Vector3(hx, 0.72, -2.21), Vector3(0.4, 0.12, 0.05), "head")
		_box(r, Vector3(hx, 0.635, -2.21), Vector3(0.4, 0.03, 0.055), "drl")
		var tx: float = sx * 0.86
		_box(r, Vector3(tx, 0.55, -2.21), Vector3(0.12, 0.07, 0.055), "orange")
		var ix: float = sx * 0.6
		_box(r, Vector3(ix, 0.4, -2.215), Vector3(0.55, 0.12, 0.05), "dark")
	_box(r, Vector3(0, 0.58, -2.215), Vector3(0.7, 0.2, 0.05), "dark")
	for gy in [0.52, 0.58, 0.64]:
		_box(r, Vector3(0, gy, -2.225), Vector3(0.7, 0.018, 0.04), "chrome")
	_box(r, Vector3(0, 0.58, -2.235), Vector3(0.12, 0.09, 0.04), "gold")
	_box(r, Vector3(0, 0.40, -2.215), Vector3(0.42, 0.12, 0.03), "plate")
	_box(r, Vector3(0, 0.40, -2.23), Vector3(0.3, 0.04, 0.012), "plate_text")
	for sx in [-1.0, 1.0]:
		var rx: float = sx * 0.62
		_box(r, Vector3(rx, 0.7, 2.215), Vector3(0.5, 0.13, 0.05), "tail")
		var vx: float = sx * 0.3
		_box(r, Vector3(vx, 0.5, 2.215), Vector3(0.1, 0.06, 0.055), "reverse")
		var ex: float = sx * 0.4
		_box(r, Vector3(ex, 0.4, 2.3), Vector3(0.14, 0.14, 0.2), "chrome")
		_box(r, Vector3(ex, 0.4, 2.405), Vector3(0.1, 0.1, 0.02), "dark")
	_box(r, Vector3(0, 0.74, 2.215), Vector3(0.5, 0.03, 0.05), "tail")
	_box(r, Vector3(0, 0.58, 2.215), Vector3(0.42, 0.12, 0.03), "plate")
	_box(r, Vector3(0, 0.58, 2.23), Vector3(0.3, 0.04, 0.012), "plate_text")

func _details(r: Node3D) -> void:
	for sx in [-1.0, 1.0]:
		var lx: float = sx * 0.955
		for lz in [-0.55, 0.15, 0.85]:
			_box(r, Vector3(lx, 0.64, lz), Vector3(0.02, 0.68, 0.03), "dark")
		var hx: float = sx * 0.96
		for hz in [0.0, 0.7]:
			_box(r, Vector3(hx, 0.82, hz), Vector3(0.04, 0.05, 0.2), "chrome")
		var fx: float = sx * 0.955
		if sx < 0.0:
			_box(r, Vector3(fx, 0.9, 1.3), Vector3(0.02, 0.12, 0.12), "chrome")
		var sx1: float = sx * 0.98
		_box(r, Vector3(sx1, 1.06, -0.55), Vector3(0.1, 0.04, 0.05), "dark")
		var mx: float = sx * 1.05
		_box(r, Vector3(mx, 1.1, -0.55), Vector3(0.1, 0.1, 0.18), "red")
		var gx: float = sx * 1.05
		_box(r, Vector3(gx, 1.1, -0.459), Vector3(0.08, 0.08, 0.01), "mirror")

# ---------- wheels ----------

func _wheel(parent: Node3D, nm: String, pos: Vector3) -> void:
	var w := Node3D.new()
	w.name = nm
	w.position = pos
	parent.add_child(w)
	var R: float = 0.38
	var t: float = R * 0.83
	for i in range(4):
		var ang: float = i * 45.0
		var width: float = 0.3 - i * 0.003
		_box(w, Vector3.ZERO, Vector3(width, R * 2.0, t), "tire", Vector3(ang, 0, 0))
	for k in range(0, 8, 2):
		var a: float = k * 45.0
		var rad: float = deg_to_rad(a)
		_box(w, Vector3(0, R * cos(rad), R * sin(rad)), Vector3(0.26, 0.03, 0.22), "tread", Vector3(a, 0, 0))
	var R2: float = 0.25
	for i in range(4):
		var ang2: float = i * 45.0
		var width2: float = 0.32 - i * 0.003
		_box(w, Vector3.ZERO, Vector3(width2, R2 * 2.0, 0.21), "rim", Vector3(ang2, 0, 0))
	for i in range(4):
		_box(w, Vector3.ZERO, Vector3(0.335, 0.46, 0.06), "spoke", Vector3(i * 45.0, 0, 0))
	_box(w, Vector3.ZERO, Vector3(0.36, 0.16, 0.16), "gold")
	for ys in [-1.0, 1.0]:
		for zs in [-1.0, 1.0]:
			_box(w, Vector3(0, ys * 0.055, zs * 0.055), Vector3(0.375, 0.035, 0.035), "dark")
	var mr: float = deg_to_rad(22.5)
	_box(w, Vector3(0, 0.2 * cos(mr), 0.2 * sin(mr)), Vector3(0.345, 0.08, 0.05), "marker", Vector3(22.5, 0, 0))
