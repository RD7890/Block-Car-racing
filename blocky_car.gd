extends RefCounted
# Procedural Minecraft-style blocky car. No external model file needed.
# Front of the car = -Z. Wheels are Node3D named "Wheel_*" so car.gd
# automatically makes them spin (and the front ones steer).

var mats := {}
var count := 0
var tex: ImageTexture

# ---------- materials ----------

func _noise_tex() -> ImageTexture:
    if tex == null:
        var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
        var rng := RandomNumberGenerator.new()
        rng.seed = 1337
        for y in range(8):
            for x in range(8):
                var v: float = rng.randf_range(0.82, 1.0)
                img.set_pixel(x, y, Color(v, v, v, 1.0))
        tex = ImageTexture.create_from_image(img)
    return tex

func _add_mat(key: String, col: Color, metal: float = 0.0, rough: float = 0.7, emit: float = 0.0, alpha: float = 1.0, noisy: bool = true) -> void:
    var m := StandardMaterial3D.new()
    m.albedo_color = col
    m.metallic = metal
    m.roughness = rough
    if noisy:
        m.albedo_texture = _noise_tex()
        m.uv1_triplanar = true
        m.uv1_scale = Vector3(1.25, 1.25, 1.25)
        m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
    if emit > 0.0:
        m.emission_enabled = true
        m.emission = col
        m.emission_energy_multiplier = emit
    if alpha < 1.0:
        m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        m.albedo_color = Color(col.r, col.g, col.b, alpha)
    mats[key] = m

func _init_mats() -> void:
    _add_mat("red", Color(0.80, 0.06, 0.07), 0.25, 0.45)
    _add_mat("red2", Color(0.92, 0.12, 0.10), 0.25, 0.4)
    _add_mat("white", Color(0.96, 0.96, 0.96), 0.1, 0.5)
    _add_mat("dark", Color(0.07, 0.07, 0.08), 0.1, 0.8)
    _add_mat("tire", Color(0.05, 0.05, 0.06), 0.0, 0.95)
    _add_mat("tread", Color(0.17, 0.17, 0.19), 0.0, 0.9)
    _add_mat("rim", Color(0.80, 0.82, 0.87), 0.5, 0.3, 0.0, 1.0, false)
    _add_mat("spoke", Color(0.18, 0.18, 0.22), 0.5, 0.4, 0.0, 1.0, false)
    _add_mat("gold", Color(0.96, 0.76, 0.15), 0.5, 0.35, 0.0, 1.0, false)
    _add_mat("marker", Color(1.0, 0.45, 0.0), 0.0, 0.5, 0.0, 1.0, false)
    _add_mat("chrome", Color(0.86, 0.88, 0.92), 0.5, 0.25, 0.0, 1.0, false)
    _add_mat("glass", Color(0.10, 0.22, 0.32), 0.2, 0.1, 0.0, 0.45, false)
    _add_mat("mirror", Color(0.55, 0.7, 0.85), 0.6, 0.1, 0.0, 1.0, false)
    _add_mat("head", Color(1.0, 0.97, 0.80), 0.0, 0.3, 2.5, 1.0, false)
    _add_mat("drl", Color(0.85, 0.95, 1.0), 0.0, 0.3, 2.0, 1.0, false)
    _add_mat("tail", Color(1.0, 0.05, 0.05), 0.0, 0.3, 2.0, 1.0, false)
    _add_mat("orange", Color(1.0, 0.55, 0.05), 0.0, 0.3, 1.5, 1.0, false)
    _add_mat("reverse", Color(1.0, 1.0, 1.0), 0.0, 0.3, 1.2, 1.0, false)
    _add_mat("seat", Color(0.13, 0.13, 0.16), 0.0, 0.9)
    _add_mat("seat_red", Color(0.5, 0.05, 0.06), 0.0, 0.9)
    _add_mat("floor", Color(0.10, 0.10, 0.11), 0.0, 0.9)
    _add_mat("skin", Color(0.85, 0.65, 0.50), 0.0, 0.9)
    _add_mat("hair", Color(0.25, 0.15, 0.08), 0.0, 0.9)
    _add_mat("shirt", Color(0.10, 0.55, 0.65), 0.0, 0.9)
    _add_mat("eye", Color(0.25, 0.30, 0.85), 0.0, 0.9, 0.0, 1.0, false)
    _add_mat("plate", Color(0.95, 0.95, 0.88), 0.0, 0.6)
    _add_mat("plate_text", Color(0.10, 0.10, 0.40), 0.0, 0.6, 0.0, 1.0, false)

# Boxes are NOT separate nodes any more: they are collected per parent and merged into
# one mesh with one surface per material (about 160 draw calls -> about 40).
var batches := {}
var batch_parents: Array = []

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: String, rot_deg: Vector3 = Vector3.ZERO) -> void:
    var bm := BoxMesh.new()
    bm.size = size
    var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), pos)
    if not batches.has(parent):
        batches[parent] = {}
        batch_parents.append(parent)
    var per: Dictionary = batches[parent]
    if not per.has(mat):
        var st := SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)
        per[mat] = st
    (per[mat] as SurfaceTool).append_from(bm, 0, xf)
    count += 1

func _flush() -> void:
    for parent in batch_parents:
        var p: Node3D = parent
        var per: Dictionary = batches[p]
        var mesh := ArrayMesh.new()
        for key in per.keys():
            var st: SurfaceTool = per[key]
            st.set_material(mats[key])
            st.commit(mesh)
        var mi := MeshInstance3D.new()
        mi.name = "MergedMesh"
        mi.mesh = mesh
        p.add_child(mi)
    batches.clear()
    batch_parents.clear()

# ---------- build ----------

func build() -> Node3D:
    _init_mats()
    var r := Node3D.new()
    r.name = "BlockyCar"
    _body(r)
    _cabin(r)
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
    # glass core
    _box(r, Vector3(0, 1.24, 0.2), Vector3(1.5, 0.52, 1.4), "glass")
    # roof
    _box(r, Vector3(0, 1.54, 0.2), Vector3(1.64, 0.08, 1.5), "red")
    # windshield + A pillars
    _box(r, Vector3(0, 1.24, -0.725), Vector3(1.46, 0.69, 0.05), "glass", Vector3(41, 0, 0))
    # rear window + C pillars
    _box(r, Vector3(0, 1.24, 1.1), Vector3(1.46, 0.66, 0.05), "glass", Vector3(-38, 0, 0))
    for sx in [-1.0, 1.0]:
        var px: float = sx * 0.73
        _box(r, Vector3(px, 1.24, -0.725), Vector3(0.1, 0.69, 0.09), "red", Vector3(41, 0, 0))
        _box(r, Vector3(px, 1.24, 1.1), Vector3(0.1, 0.66, 0.09), "red", Vector3(-38, 0, 0))
        var bx: float = sx * 0.76
        _box(r, Vector3(bx, 1.24, 0.2), Vector3(0.1, 0.52, 0.12), "dark")
    # shark-fin antenna
    _box(r, Vector3(0, 1.63, 0.8), Vector3(0.04, 0.1, 0.16), "dark")
    # spoiler
    for sx in [-1.0, 1.0]:
        var sxp: float = sx * 0.6
        _box(r, Vector3(sxp, 1.17, 1.95), Vector3(0.08, 0.32, 0.12), "dark")
        var ex: float = sx * 0.95
        _box(r, Vector3(ex, 1.3, 1.95), Vector3(0.05, 0.2, 0.42), "dark")
    _box(r, Vector3(0, 1.34, 1.95), Vector3(1.9, 0.06, 0.42), "red")
    _box(r, Vector3(0, 1.375, 1.95), Vector3(1.2, 0.012, 0.1), "white")

func _interior(r: Node3D) -> void:
    _box(r, Vector3(0, 0.985, 0.2), Vector3(1.46, 0.02, 1.4), "floor")
    # dashboard
    _box(r, Vector3(0, 1.05, -0.33), Vector3(1.3, 0.14, 0.3), "seat")
    # front seats
    for sx in [-1.0, 1.0]:
        var x: float = sx * 0.35
        _box(r, Vector3(x, 1.03, 0.35), Vector3(0.42, 0.1, 0.45), "seat")
        _box(r, Vector3(x, 1.25, 0.55), Vector3(0.42, 0.4, 0.1), "seat_red")
        _box(r, Vector3(x, 1.42, 0.55), Vector3(0.2, 0.12, 0.08), "seat")
    # rear bench
    _box(r, Vector3(0, 1.03, 0.75), Vector3(1.3, 0.1, 0.35), "seat")
    _box(r, Vector3(0, 1.22, 0.85), Vector3(1.3, 0.38, 0.1), "seat_red")
    # steering wheel
    _box(r, Vector3(-0.35, 1.2, -0.05), Vector3(0.26, 0.26, 0.03), "dark", Vector3(35, 0, 0))
    # blocky driver (Steve style)
    _box(r, Vector3(-0.35, 1.16, 0.38), Vector3(0.38, 0.26, 0.22), "shirt")
    _box(r, Vector3(-0.35, 1.39, 0.38), Vector3(0.2, 0.2, 0.2), "skin")
    _box(r, Vector3(-0.35, 1.465, 0.38), Vector3(0.21, 0.06, 0.21), "hair")
    for ex in [-0.05, 0.05]:
        _box(r, Vector3(-0.35 + ex, 1.40, 0.278), Vector3(0.05, 0.04, 0.012), "eye")
    for ax in [-0.17, 0.17]:
        _box(r, Vector3(-0.35 + ax, 1.2, 0.17), Vector3(0.07, 0.07, 0.34), "skin")

func _lights(r: Node3D) -> void:
    # front
    for sx in [-1.0, 1.0]:
        var hx: float = sx * 0.65
        _box(r, Vector3(hx, 0.72, -2.21), Vector3(0.4, 0.12, 0.05), "head")
        _box(r, Vector3(hx, 0.635, -2.21), Vector3(0.4, 0.03, 0.055), "drl")
        var tx: float = sx * 0.86
        _box(r, Vector3(tx, 0.55, -2.21), Vector3(0.12, 0.07, 0.055), "orange")
        var ix: float = sx * 0.6
        _box(r, Vector3(ix, 0.4, -2.215), Vector3(0.55, 0.12, 0.05), "dark")
    # grille
    _box(r, Vector3(0, 0.58, -2.215), Vector3(0.7, 0.2, 0.05), "dark")
    for gy in [0.52, 0.58, 0.64]:
        _box(r, Vector3(0, gy, -2.225), Vector3(0.7, 0.018, 0.04), "chrome")
    _box(r, Vector3(0, 0.58, -2.235), Vector3(0.12, 0.09, 0.04), "gold")
    # front plate
    _box(r, Vector3(0, 0.40, -2.215), Vector3(0.42, 0.12, 0.03), "plate")
    _box(r, Vector3(0, 0.40, -2.23), Vector3(0.3, 0.04, 0.012), "plate_text")
    # rear
    for sx in [-1.0, 1.0]:
        var rx: float = sx * 0.62
        _box(r, Vector3(rx, 0.7, 2.215), Vector3(0.5, 0.13, 0.05), "tail")
        var vx: float = sx * 0.3
        _box(r, Vector3(vx, 0.5, 2.215), Vector3(0.1, 0.06, 0.055), "reverse")
        # exhausts
        var ex: float = sx * 0.4
        _box(r, Vector3(ex, 0.4, 2.3), Vector3(0.14, 0.14, 0.2), "chrome")
        _box(r, Vector3(ex, 0.4, 2.405), Vector3(0.1, 0.1, 0.02), "dark")
    _box(r, Vector3(0, 0.74, 2.215), Vector3(0.5, 0.03, 0.05), "tail")
    _box(r, Vector3(0, 0.58, 2.215), Vector3(0.42, 0.12, 0.03), "plate")
    _box(r, Vector3(0, 0.58, 2.23), Vector3(0.3, 0.04, 0.012), "plate_text")

func _details(r: Node3D) -> void:
    for sx in [-1.0, 1.0]:
        # door seams
        var lx: float = sx * 0.955
        for lz in [-0.55, 0.15, 0.85]:
            _box(r, Vector3(lx, 0.64, lz), Vector3(0.02, 0.68, 0.03), "dark")
        # door handles
        var hx: float = sx * 0.96
        for hz in [0.0, 0.7]:
            _box(r, Vector3(hx, 0.82, hz), Vector3(0.04, 0.05, 0.2), "chrome")
        # fuel flap
        var fx: float = sx * 0.955
        if sx < 0.0:
            _box(r, Vector3(fx, 0.9, 1.3), Vector3(0.02, 0.12, 0.12), "chrome")
        # side mirrors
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
    # octagon tire from 4 strips
    for i in range(4):
        var ang: float = i * 45.0
        var width: float = 0.3 - i * 0.003
        _box(w, Vector3.ZERO, Vector3(width, R * 2.0, t), "tire", Vector3(ang, 0, 0))
    # tread blocks (make rotation visible)
    for k in range(0, 8, 2):
        var a: float = k * 45.0
        var rad: float = deg_to_rad(a)
        _box(w, Vector3(0, R * cos(rad), R * sin(rad)), Vector3(0.26, 0.03, 0.22), "tread", Vector3(a, 0, 0))
    # rim disc
    var R2: float = 0.25
    for i in range(4):
        var ang2: float = i * 45.0
        var width2: float = 0.32 - i * 0.003
        _box(w, Vector3.ZERO, Vector3(width2, R2 * 2.0, 0.21), "rim", Vector3(ang2, 0, 0))
    # spokes
    for i in range(4):
        _box(w, Vector3.ZERO, Vector3(0.335, 0.46, 0.06), "spoke", Vector3(i * 45.0, 0, 0))
    # hub + lug nuts
    _box(w, Vector3.ZERO, Vector3(0.36, 0.16, 0.16), "gold")
    for ys in [-1.0, 1.0]:
        for zs in [-1.0, 1.0]:
            _box(w, Vector3(0, ys * 0.055, zs * 0.055), Vector3(0.375, 0.035, 0.035), "dark")
    # orange marker on the rim edge so the spin is easy to see
    var mr: float = deg_to_rad(22.5)
    _box(w, Vector3(0, 0.2 * cos(mr), 0.2 * sin(mr)), Vector3(0.345, 0.08, 0.05), "marker", Vector3(22.5, 0, 0))
