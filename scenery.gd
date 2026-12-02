extends Node3D

const ROAD_HALF := 5.55
const AHEAD := 450.0
const BEHIND := 60.0
const L := 510.0
const TREE_SLOTS := 100
const LAMP_SLOTS := 20

var grass: MeshInstance3D
var road: MeshInstance3D
var wall_l: MeshInstance3D
var wall_r: MeshInstance3D
var mm_trunk: MultiMeshInstance3D
var mm_leaf: MultiMeshInstance3D
var mm_pole: MultiMeshInstance3D
var mm_arm: MultiMeshInstance3D
var mm_head: MultiMeshInstance3D

var t_s := PackedFloat32Array()
var t_x := PackedFloat32Array()
var t_sc := PackedFloat32Array()
var t_yaw := PackedFloat32Array()
var l_s := PackedFloat32Array()
var l_side := PackedFloat32Array()

func _ready() -> void:
    grass = _plane(Vector2(3200.0, 3200.0), "res://grass.gdshader")
    road = _plane(Vector2(ROAD_HALF * 2.0 + 0.8, 1000.0), "res://road.gdshader")
    var wmat := ShaderMaterial.new()
    wmat.shader = load("res://wall.gdshader")
    var wmesh := BoxMesh.new()
    wmesh.size = Vector3(0.8, 1.1, 1000.0)
    wall_l = _mesh_node(wmesh, wmat)
    wall_r = _mesh_node(wmesh, wmat)
    _make_trees()
    _make_lamps()

func _plane(size: Vector2, shader_path: String) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    var pm := PlaneMesh.new()
    pm.size = size
    mi.mesh = pm
    var sm := ShaderMaterial.new()
    sm.shader = load(shader_path)
    mi.material_override = sm
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
    return mi

func _mesh_node(mesh: Mesh, mat: Material) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    mi.mesh = mesh
    mi.material_override = mat
    add_child(mi)
    return mi

func _multi(mesh: Mesh, count: int, mat: Material, shadow: bool, colors: bool) -> MultiMeshInstance3D:
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.use_colors = colors
    mm.mesh = mesh
    mm.instance_count = count
    mm.custom_aabb = AABB(Vector3(-100.0, -5.0, -AHEAD - 20.0), Vector3(200.0, 40.0, AHEAD + BEHIND + 40.0))
    var mi := MultiMeshInstance3D.new()
    mi.multimesh = mm
    mi.material_override = mat
    mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mi)
    return mi

func _make_trees() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 20261106
    var trunk := CylinderMesh.new()
    trunk.top_radius = 0.2
    trunk.bottom_radius = 0.3
    trunk.height = 2.0
    trunk.radial_segments = 6
    trunk.rings = 1
    var leaf := CylinderMesh.new()
    leaf.top_radius = 0.0
    leaf.bottom_radius = 1.7
    leaf.height = 5.0
    leaf.radial_segments = 7
    leaf.rings = 1
    var mat := StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo = true
    mat.roughness = 1.0
    mm_trunk = _multi(trunk, TREE_SLOTS, mat, true, true)
    mm_leaf = _multi(leaf, TREE_SLOTS, mat, true, true)
    var palette: Array = [
        Color(0.13, 0.30, 0.14), Color(0.20, 0.38, 0.15), Color(0.30, 0.40, 0.12),
        Color(0.62, 0.30, 0.10), Color(0.72, 0.50, 0.12), Color(0.16, 0.28, 0.20)]
    var per := TREE_SLOTS / 2
    for j in TREE_SLOTS:
        var side := 1.0 if j % 2 == 0 else -1.0
        var k := floori(j / 2.0)
        t_s.append(float(k) * (L / float(per)) + (0.0 if side > 0.0 else L / float(per) * 0.5) + rng.randf() * 3.0)
        t_x.append(side * (ROAD_HALF + 3.0 + pow(rng.randf(), 1.6) * 30.0))
        t_sc.append(0.8 + rng.randf() * 1.0)
        t_yaw.append(rng.randf() * TAU)
        mm_trunk.multimesh.set_instance_color(j, Color(0.30, 0.20, 0.12))
        mm_leaf.multimesh.set_instance_color(j, palette[rng.randi() % palette.size()])

func _make_lamps() -> void:
    var pole := CylinderMesh.new()
    pole.top_radius = 0.06
    pole.bottom_radius = 0.09
    pole.height = 7.5
    pole.radial_segments = 6
    pole.rings = 1
    var arm := BoxMesh.new()
    arm.size = Vector3(1.3, 0.08, 0.08)
    var head := SphereMesh.new()
    head.radius = 0.24
    head.height = 0.48
    head.radial_segments = 8
    head.rings = 4
    var mp := StandardMaterial3D.new()
    mp.albedo_color = Color(0.12, 0.12, 0.14)
    mp.roughness = 0.7
    var mh := StandardMaterial3D.new()
    mh.albedo_color = Color(1.0, 0.8, 0.5)
    mh.emission_enabled = true
    mh.emission = Color(1.0, 0.7, 0.3)
    mh.emission_energy_multiplier = 5.0
    mm_pole = _multi(pole, LAMP_SLOTS, mp, false, false)
    mm_arm = _multi(arm, LAMP_SLOTS, mp, false, false)
    mm_head = _multi(head, LAMP_SLOTS, mh, false, false)
    var per := LAMP_SLOTS / 2
    for j in LAMP_SLOTS:
        var side := 1.0 if j % 2 == 0 else -1.0
        var k := floori(j / 2.0)
        l_s.append(float(k) * (L / float(per)) + (0.0 if side > 0.0 else L / float(per) * 0.5))
        l_side.append(side)

func update(cp: Vector3) -> void:
    var cz := cp.z
    grass.global_position = Vector3(cp.x, -0.03, cz)
    road.global_position = Vector3(0.0, 0.0, cz)
    wall_l.global_position = Vector3(-(ROAD_HALF + 0.4), 0.55, cz)
    wall_r.global_position = Vector3(ROAD_HALF + 0.4, 0.55, cz)
    for n in [mm_trunk, mm_leaf, mm_pole, mm_arm, mm_head]:
        n.global_position = Vector3(0.0, 0.0, cz)
    for j in TREE_SLOTS:
        var lz := BEHIND - fposmod(cz + BEHIND - t_s[j], L)
        var sc: float = t_sc[j]
        var b := Basis(Vector3.UP, t_yaw[j]).scaled(Vector3.ONE * sc)
        mm_trunk.multimesh.set_instance_transform(j, Transform3D(b, Vector3(t_x[j], sc * 1.0, lz)))
        mm_leaf.multimesh.set_instance_transform(j, Transform3D(b, Vector3(t_x[j], sc * 4.1, lz)))
    for j in LAMP_SLOTS:
        var lz := BEHIND - fposmod(cz + BEHIND - l_s[j], L)
        var sd: float = l_side[j]
        var px := sd * (ROAD_HALF + 0.9)
        mm_pole.multimesh.set_instance_transform(j, Transform3D(Basis.IDENTITY, Vector3(px, 3.75, lz)))
        mm_arm.multimesh.set_instance_transform(j, Transform3D(Basis.IDENTITY, Vector3(px - sd * 0.6, 7.45, lz)))
        mm_head.multimesh.set_instance_transform(j, Transform3D(Basis.IDENTITY, Vector3(px - sd * 1.2, 7.35, lz)))
