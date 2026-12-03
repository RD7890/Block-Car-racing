extends Control

signal camera_drag(rel: Vector2)
signal cycle_camera
signal cycle_quality

const SETTINGS := "user://settings.cfg"

var car
var traffic
var cam_name := "CHASE"
var steer_mode := 1  # 0 = buttons, 1 = steering wheel

var touches := {}
var owned := {}
var pressed := {"left": false, "right": false, "gas": false, "brake": false}
var shift_flash := {"up": 0.0, "down": 0.0}
var rects := {}
var u := 140.0
var gauge_c := Vector2.ZERO
var gauge_r := 100.0
var wheel_center := Vector2.ZERO
var wheel_r := 100.0
var wheel_angle := 0.0
var wheel_last := 0.0
var wheel_held := -1
var steer_axis := 0.0
var _last_size := Vector2(-1.0, -1.0)
var vignette: GradientTexture2D
var sb := StyleBoxFlat.new()
var fps := 0
var quality_label := ""
var low_fx := false
var _redraw_acc := 0.0
var _fps_frames := 0
var _fps_t0 := 0

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_preset(Control.PRESET_FULL_RECT)
    var cf := ConfigFile.new()
    if cf.load(SETTINGS) == OK:
        steer_mode = int(cf.get_value("ui", "steer_mode", 1))
    sb.set_corner_radius_all(20)
    sb.set_border_width_all(2)
    var g := Gradient.new()
    g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
    g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0.05, 0.02, 0.08, 0.5)])
    vignette = GradientTexture2D.new()
    vignette.gradient = g
    vignette.fill = GradientTexture2D.FILL_RADIAL
    vignette.fill_from = Vector2(0.5, 0.5)
    vignette.fill_to = Vector2(1.0, 0.5)
    vignette.width = 128
    vignette.height = 128
    _layout()

func _layout() -> void:
    var s := get_viewport_rect().size
    if s == _last_size:
        return
    _last_size = s
    u = clampf(s.y * 0.2, 90.0, 170.0)
    var m := u * 0.25
    var bw := u * 1.3
    var bh := u * 0.42
    var gap := m * 0.4
    rects["cam"] = Rect2(s.x - m - bw * 2.0 - gap, m, bw, bh)
    rects["steer"] = Rect2(s.x - m - bw, m, bw, bh)
    rects["flip"] = Rect2(s.x - m - bw * 2.0 - gap, m + bh + gap, bw, bh)
    rects["reset"] = Rect2(s.x - m - bw, m + bh + gap, bw, bh)
    rects["left"] = Rect2(m, s.y - m - u, u, u)
    rects["right"] = Rect2(m * 2.0 + u, s.y - m - u, u, u)
    rects["gas"] = Rect2(s.x - m - u * 1.1, s.y - m - u * 1.8, u * 1.1, u * 1.8)
    rects["brake"] = Rect2(s.x - m * 2.0 - u * 2.1, s.y - m - u * 1.1, u, u * 1.1)
    var sh_h := u * 0.52
    var brk_r: Rect2 = rects["brake"]
    rects["shift_down"] = Rect2(brk_r.position.x, brk_r.position.y - gap - sh_h, u, sh_h)
    rects["shift_up"] = Rect2(brk_r.position.x, brk_r.position.y - gap * 2.0 - sh_h * 2.0, u, sh_h)
    wheel_r = u * 1.05
    wheel_center = Vector2(m + wheel_r + 6.0, s.y - m - wheel_r)
    gauge_r = u * 0.8
    rects["fps"] = Rect2((s.x - bw * 1.3) * 0.5, m, bw * 1.3, bh * 1.15)
    rects["score"] = Rect2((s.x - bw * 1.55) * 0.5, m + bh * 1.15 + gap * 0.7, bw * 1.55, bh * 1.15)
    gauge_c = Vector2(m + gauge_r, m + gauge_r)

func _toggle_steer() -> void:
    steer_mode = 1 - steer_mode
    wheel_angle = 0.0
    var cf := ConfigFile.new()
    cf.set_value("ui", "steer_mode", steer_mode)
    cf.save(SETTINGS)

func _input(e: InputEvent) -> void:
    if e is InputEventKey:
        if e.pressed and not e.echo:
            if e.physical_keycode == KEY_C:
                cycle_camera.emit()
            elif e.physical_keycode == KEY_V:
                _toggle_steer()
            elif e.physical_keycode == KEY_E or e.physical_keycode == KEY_SHIFT:
                car.shift_up()
                shift_flash["up"] = 0.16
            elif e.physical_keycode == KEY_Q:
                car.shift_down()
                shift_flash["down"] = 0.16
        return
    if e is InputEventScreenTouch:
        if e.pressed:
            _layout()
            touches[e.index] = e.position
            _begin_touch(e.index, e.position)
        else:
            touches.erase(e.index)
            owned.erase(e.index)
            if e.index == wheel_held:
                wheel_held = -1
    elif e is InputEventScreenDrag:
        touches[e.index] = e.position
        var o: String = owned.get(e.index, "")
        if o == "camera":
            camera_drag.emit(e.relative)
        elif o == "wheel":
            var a: float = (e.position - wheel_center).angle()
            wheel_angle = clampf(wheel_angle + wrapf(a - wheel_last, -PI, PI), -1.8, 1.8)
            wheel_last = a

func _begin_touch(idx: int, pos: Vector2) -> void:
    for k in ["cam", "steer", "flip", "reset", "fps", "shift_up", "shift_down"]:
        if (rects[k] as Rect2).grow(8.0).has_point(pos):
            owned[idx] = "btn"
            if k == "cam":
                cycle_camera.emit()
            elif k == "steer":
                _toggle_steer()
            elif k == "flip":
                car.flip()
            elif k == "fps":
                cycle_quality.emit()
            elif k == "shift_up":
                car.shift_up()
                shift_flash["up"] = 0.16
            elif k == "shift_down":
                car.shift_down()
                shift_flash["down"] = 0.16
            else:
                car.reset()
            return
    if steer_mode == 1 and pos.distance_to(wheel_center) < wheel_r * 1.15:
        owned[idx] = "wheel"
        wheel_held = idx
        wheel_last = (pos - wheel_center).angle()
        return
    var keys := ["gas", "brake"]
    if steer_mode == 0:
        keys += ["left", "right"]
    for k in keys:
        if (rects[k] as Rect2).grow(8.0).has_point(pos):
            owned[idx] = "ctrl"
            return
    owned[idx] = "camera"

func _process(dt: float) -> void:
    _layout()
    if traffic == null:
        traffic = get_tree().get_first_node_in_group("traffic_mgr")
    shift_flash["up"] = maxf(float(shift_flash["up"]) - dt, 0.0)
    shift_flash["down"] = maxf(float(shift_flash["down"]) - dt, 0.0)

    # real FPS: frames actually rendered, measured over ~0.5 s of wall-clock time
    _fps_frames += 1
    var now: int = Time.get_ticks_usec()
    if _fps_t0 == 0:
        _fps_t0 = now
    elif now - _fps_t0 >= 500000:
        fps = roundi(float(_fps_frames) * 1000000.0 / float(now - _fps_t0))
        _fps_frames = 0
        _fps_t0 = now
    for k in pressed.keys():
        pressed[k] = false
    for idx in touches.keys():
        if owned.get(idx, "") != "ctrl":
            continue
        var p: Vector2 = touches[idx]
        for k in pressed.keys():
            if (rects[k] as Rect2).grow(8.0).has_point(p):
                pressed[k] = true
    var gas: bool = pressed["gas"] or Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
    var brk: bool = pressed["brake"] or Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_SPACE)
    var lft: bool = pressed["left"] or Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
    var rgt: bool = pressed["right"] or Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
    var kb := (1.0 if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT) else 0.0)
    if steer_mode == 1:
        if wheel_held == -1:
            wheel_angle = move_toward(wheel_angle, 0.0, 5.0 * dt)
        steer_axis = clampf(wheel_angle / 1.3, -1.0, 1.0)
        if kb != 0.0:
            steer_axis = kb
    else:
        steer_axis = (1.0 if rgt else 0.0) - (1.0 if lft else 0.0)
    car.in_throttle = 1.0 if gas else 0.0
    car.in_brake = 1.0 if brk else 0.0
    car.in_steer = steer_axis

    # Throttle 2D UI redraws to ~30Hz (or full rate while turning wheel) to keep MID at 60+ FPS
    _redraw_acc += dt
    if wheel_held != -1 or _redraw_acc >= 0.033:
        _redraw_acc = 0.0
        queue_redraw()

# ---------- drawing ----------

func _pill(r: Rect2, label: String, down: bool, fs: int) -> void:
    sb.bg_color = Color(1.0, 0.7, 0.35, 0.55) if down else Color(0.05, 0.04, 0.08, 0.5)
    sb.border_color = Color(1, 1, 1, 0.35)
    draw_style_box(sb, r)
    draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.get_center().y + fs * 0.36), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, Color(1, 1, 1, 0.95))

func _draw_gauge() -> void:
    var font := ThemeDB.fallback_font
    var c := gauge_c
    var rad := gauge_r
    var kmh: float = absf(car.speed) * 3.6
    var rpm_val: float = car.rpm
    var rpm_frac := clampf(rpm_val / 7500.0, 0.0, 1.0)
    draw_circle(c, rad * 1.14, Color(0.04, 0.03, 0.07, 0.55))
    var a0 := deg_to_rad(135.0)
    var a1 := deg_to_rad(405.0)
    var red_a0 := a0 + (a1 - a0) * (6500.0 / 7500.0)
    draw_arc(c, rad, a0, a1, 36, Color(1, 1, 1, 0.15), 10.0, true)
    draw_arc(c, rad, red_a0, a1, 8, Color(1.0, 0.22, 0.18, 0.45), 10.0, true)
    var col := Color(1.0, 0.25, 0.20) if rpm_val >= 6500.0 else Color.from_hsv(lerpf(0.52, 0.08, rpm_frac), 0.75, 1.0)
    if rpm_frac > 0.005:
        draw_arc(c, rad, a0, a0 + (a1 - a0) * rpm_frac, 28, col, 10.0, true)
    var tip := a0 + (a1 - a0) * rpm_frac
    draw_circle(c + Vector2(cos(tip), sin(tip)) * rad, 8.0, col)
    for i in range(9):
        var a := a0 + (a1 - a0) * float(i) / 8.0
        var d := Vector2(cos(a), sin(a))
        draw_line(c + d * rad * 0.76, c + d * rad * 0.86, Color(1, 1, 1, 0.35), 2.0)

    var g_str: String = car.gear_label()
    var g_col := Color(1.0, 0.82, 0.25) if car.gear == 0 else (Color(1.0, 0.35, 0.25) if car.at_limiter else Color(1.0, 1.0, 1.0, 0.9))
    draw_string(font, c + Vector2(-rad, -rad * 0.24), "GEAR " + g_str, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 20, g_col)
    if (car.at_limiter or (car.gear >= 1 and car.gear < 6 and rpm_val >= 6600.0)):
        draw_string(font, c + Vector2(-rad, -rad * 0.48), "SHIFT!", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 15, Color(1.0, 0.38, 0.22))
    draw_string(font, c + Vector2(-rad, rad * 0.32), str(int(kmh)), HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, int(rad * 0.58), Color(1, 1, 1, 0.97))
    draw_string(font, c + Vector2(-rad, rad * 0.58), "KM/H", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 17, Color(1, 1, 1, 0.6))

func _draw_wheel() -> void:
    var c := wheel_center
    var r := wheel_r
    draw_circle(c, r * 1.05, Color(0.04, 0.03, 0.07, 0.35))
    draw_set_transform(c, wheel_angle, Vector2.ONE)
    var rim := Color(1, 1, 1, 0.6 if wheel_held != -1 else 0.35)
    draw_arc(Vector2.ZERO, r * 0.88, 0.0, TAU, 36, rim, 14.0, true)
    draw_arc(Vector2.ZERO, r * 0.88, deg_to_rad(-100.0), deg_to_rad(-80.0), 6, Color(1, 0.6, 0.25, 0.95), 14.0, true)
    draw_line(Vector2(-r * 0.88, 0.0), Vector2(-r * 0.2, 0.0), rim, 10.0, true)
    draw_line(Vector2(r * 0.88, 0.0), Vector2(r * 0.2, 0.0), rim, 10.0, true)
    draw_line(Vector2(0.0, r * 0.88), Vector2(0.0, r * 0.2), rim, 10.0, true)
    draw_circle(Vector2.ZERO, r * 0.2, Color(1, 1, 1, 0.3))
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_fps() -> void:
    var r: Rect2 = rects["fps"]
    var col := Color(0.45, 1.0, 0.55) if fps >= 55 else (Color(1.0, 0.85, 0.3) if fps >= 30 else Color(1.0, 0.4, 0.35))
    sb.bg_color = Color(0.05, 0.04, 0.08, 0.5)
    sb.border_color = Color(1, 1, 1, 0.35)
    draw_style_box(sb, r)
    var font := ThemeDB.fallback_font
    draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.52), "FPS " + str(fps), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, col)
    draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.86), "GFX: " + quality_label + "  (tap)", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, Color(1, 1, 1, 0.7))

func _draw_score() -> void:
    if traffic == null:
        return
    var r: Rect2 = rects["score"]
    sb.bg_color = Color(0.05, 0.04, 0.08, 0.55)
    sb.border_color = Color(1.0, 0.78, 0.35, 0.45)
    draw_style_box(sb, r)
    var font := ThemeDB.fallback_font
    var sc_str := "SCORE " + str(traffic.score)
    if int(traffic.combo) > 1:
        sc_str += "  x" + str(traffic.combo)
    draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.50), sc_str, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20, Color(1.0, 0.92, 0.55))
    draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.86), "BEST " + str(traffic.best_score), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, Color(1, 1, 1, 0.72))

func _draw() -> void:
    _layout()
    var s := get_viewport_rect().size
    var skip_vig := low_fx or ("LOW" in quality_label) or ("MEDIUM" in quality_label)
    if not skip_vig:
        draw_texture_rect(vignette, Rect2(Vector2.ZERO, s), false)
    _draw_gauge()

    _pill(rects["cam"], "CAM: " + cam_name, false, 20)
    _pill(rects["steer"], "STEER: " + ("WHEEL" if steer_mode == 1 else "BUTTONS"), false, 20)
    _pill(rects["flip"], "FLIP CAR", false, 20)
    _pill(rects["reset"], "RESET", false, 20)
    _draw_fps()
    _draw_score()

    if steer_mode == 1:
        _draw_wheel()
    else:
        for k in ["left", "right"]:
            var r: Rect2 = rects[k]
            sb.bg_color = Color(1.0, 0.7, 0.35, 0.55) if pressed[k] else Color(0.05, 0.04, 0.08, 0.5)
            sb.border_color = Color(1, 1, 1, 0.35)
            draw_style_box(sb, r)
            var c := r.get_center()
            var w := r.size.x
            var sign_x := -1.0 if k == "left" else 1.0
            draw_colored_polygon(PackedVector2Array([
                c + Vector2(-sign_x * w * 0.2, 0.0),
                c + Vector2(sign_x * w * 0.14, -w * 0.22),
                c + Vector2(sign_x * w * 0.14, w * 0.22)]), Color(1, 1, 1, 0.85))
    _pill(rects["shift_up"], "GEAR +", float(shift_flash["up"]) > 0.0, 22)
    _pill(rects["shift_down"], "GEAR -", float(shift_flash["down"]) > 0.0, 22)
    _pill(rects["gas"], "GAS", pressed["gas"], 30)
    _pill(rects["brake"], "BRAKE", pressed["brake"], 26)

    var font := ThemeDB.fallback_font
    if traffic != null and float(traffic.popup_timer) > 0.0:
        var pa := clampf(float(traffic.popup_timer) / 0.4, 0.0, 1.0)
        var pcol: Color = traffic.popup_color
        pcol.a = pa
        draw_string(font, Vector2(0, s.y * 0.28), String(traffic.popup_text), HORIZONTAL_ALIGNMENT_CENTER, s.x, 32, pcol)

    var t := Time.get_ticks_msec() / 1000.0
    var hint_a := clampf(1.0 - (t - 6.0) / 2.0, 0.0, 1.0)
    if hint_a > 0.0:
        draw_string(font, Vector2(0, s.y * 0.20), "Drag to rotate camera  |  GEAR +/- (Q/E) to shift", HORIZONTAL_ALIGNMENT_CENTER, s.x, 24, Color(1, 1, 1, 0.8 * hint_a))
    if not car.model_found:
        draw_multiline_string(font, Vector2(0, s.y * 0.34), "No car model found.\nPut car.glb in res://assets/car/  (see README.txt)", HORIZONTAL_ALIGNMENT_CENTER, s.x, 28, -1, Color(1, 0.8, 0.4))
