extends Control

signal camera_drag(rel: Vector2)
signal cycle_camera
signal cycle_quality

const SETTINGS := "user://settings.cfg"
const TEX_GAS: Texture2D = preload("res://gas_pedal.png")
const TEX_BRAKE: Texture2D = preload("res://brake_pedal.png")
const TEX_KNOB: Texture2D = preload("res://shift_knob.png")
const SHIFTER_GEARS := [6, 5, 4, 3, 2, 1, 0, -1]
const SHIFTER_LABELS := ["6", "5", "4", "3", "2", "1", "N", "R"]

var car
var traffic
var cam_name := "CHASE"
var steer_mode := 1  # 0 = buttons, 1 = steering wheel

var touches := {}
var owned := {}
var pressed := {"left": false, "right": false, "gas": false, "brake": false}
var gas_press := 0.0
var brake_press := 0.0
var shifter_held := -1
var shifter_idx := 5.0  # index in SHIFTER_GEARS (5 = "1")
var shifter_pop := 0.0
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
    sb.set_corner_radius_all(16)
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

func _gear_to_idx(g: int) -> int:
    for i in range(SHIFTER_GEARS.size()):
        if int(SHIFTER_GEARS[i]) == g:
            return i
    return 5

func _layout() -> void:
    var s := get_viewport_rect().size
    if s == _last_size:
        return
    _last_size = s
    u = clampf(s.y * 0.2, 90.0, 170.0)
    var m := u * 0.24
    var bw := u * 1.28
    var bh := u * 0.40
    var gap := m * 0.36

    # Top-right 2x2 grid aligned to right edge (s.x - m) and top edge (m)
    rects["cam"] = Rect2(s.x - m - bw * 2.0 - gap, m, bw, bh)
    rects["steer"] = Rect2(s.x - m - bw, m, bw, bh)
    rects["flip"] = Rect2(s.x - m - bw * 2.0 - gap, m + bh + gap, bw, bh)
    rects["reset"] = Rect2(s.x - m - bw, m + bh + gap, bw, bh)

    # Top-left circular tachometer backdrop aligned flush inside (m, m)
    gauge_r = u * 0.78
    var outer_r := gauge_r * 1.14
    gauge_c = Vector2(m + outer_r, m + outer_r)

    # Top-center aligned Score + FPS/GFX stacked cards matching exact 2*bh + gap height
    var cw := u * 1.85
    var cx := (s.x - cw) * 0.5
    rects["score"] = Rect2(cx, m, cw, bh)
    rects["fps"] = Rect2(cx, m + bh + gap, cw, bh)

    # Bottom-left steering controls aligned to left edge (m) and bottom edge (s.y - m)
    var bot_y := s.y - m
    var btn_s := u * 0.94
    rects["left"] = Rect2(m, bot_y - btn_s, btn_s, btn_s)
    rects["right"] = Rect2(m + btn_s + gap * 1.5, bot_y - btn_s, btn_s, btn_s)
    wheel_r = u * 1.02
    wheel_center = Vector2(m + wheel_r * 1.05, bot_y - wheel_r * 1.05)

    # Bottom-right aligned control cluster: [SHIFTER] [BRAKE] [GAS] flush to bottom edge (bot_y)
    var pgap := m * 0.55
    var gas_h := u * 1.88
    var gas_w := gas_h * (195.0 / 384.0)
    var gas_x := s.x - m - gas_w
    rects["gas"] = Rect2(gas_x, bot_y - gas_h, gas_w, gas_h)

    var brk_w := u * 1.34
    var brk_h := brk_w * (216.0 / 384.0)
    var brk_x := gas_x - pgap - brk_w
    rects["brake"] = Rect2(brk_x, bot_y - brk_h, brk_w, brk_h)

    var sh_w := u * 0.96
    var sh_h := gas_h
    var sh_x := brk_x - pgap - sh_w
    rects["shifter"] = Rect2(sh_x, bot_y - sh_h, sh_w, sh_h)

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
                shifter_pop = 0.16
            elif e.physical_keycode == KEY_Q:
                car.shift_down()
                shifter_pop = 0.16
        return
    if e is InputEventScreenTouch:
        if e.pressed:
            _layout()
            touches[e.index] = e.position
            _begin_touch(e.index, e.position)
        else:
            if e.index == shifter_held:
                shifter_held = -1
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
        elif o == "shifter":
            _update_shifter_touch(e.position)

func _shifter_slot_bounds(r: Rect2) -> Array:
    var top_pad := r.size.y * 0.17
    var bot_pad := r.size.y * 0.17
    var y0 := r.position.y + top_pad
    var span := maxf(r.size.y - top_pad - bot_pad, 1.0)
    return [y0, span]

func _update_shifter_touch(pos: Vector2) -> void:
    var r: Rect2 = rects["shifter"]
    var b := _shifter_slot_bounds(r)
    var y0: float = b[0]
    var span: float = b[1]
    var t := clampf((pos.y - y0) / span, 0.0, 1.0)
    var f_idx := t * float(SHIFTER_GEARS.size() - 1)
    shifter_idx = f_idx
    var nearest := clampi(roundi(f_idx), 0, SHIFTER_GEARS.size() - 1)
    var target_g: int = int(SHIFTER_GEARS[nearest])
    if target_g != int(car.gear):
        var prev_g: int = int(car.gear)
        car.set_gear(target_g)
        if int(car.gear) != prev_g:
            shifter_pop = 0.18

func _begin_touch(idx: int, pos: Vector2) -> void:
    for k in ["cam", "steer", "flip", "reset", "fps"]:
        if (rects[k] as Rect2).grow(6.0).has_point(pos):
            owned[idx] = "btn"
            if k == "cam":
                cycle_camera.emit()
            elif k == "steer":
                _toggle_steer()
            elif k == "flip":
                car.flip()
            elif k == "fps":
                cycle_quality.emit()
            else:
                car.reset()
            return
    if (rects["shifter"] as Rect2).grow(12.0).has_point(pos):
        owned[idx] = "shifter"
        shifter_held = idx
        _update_shifter_touch(pos)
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
        if (rects[k] as Rect2).grow(10.0).has_point(pos):
            owned[idx] = "ctrl"
            return
    owned[idx] = "camera"

func _process(dt: float) -> void:
    _layout()
    if traffic == null:
        traffic = get_tree().get_first_node_in_group("traffic_mgr")
    shifter_pop = maxf(shifter_pop - dt, 0.0)

    # Real FPS measurement over ~0.5 s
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
            if (rects[k] as Rect2).grow(10.0).has_point(p):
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

    var prev_gp := gas_press
    var prev_bp := brake_press
    gas_press = move_toward(gas_press, 1.0 if gas else 0.0, 20.0 * dt)
    brake_press = move_toward(brake_press, 1.0 if brk else 0.0, 20.0 * dt)

    var target_idx := float(_gear_to_idx(int(car.gear)))
    var prev_si := shifter_idx
    if shifter_held == -1:
        shifter_idx = move_toward(shifter_idx, target_idx, 26.0 * dt)
    else:
        # Clamp visually if reverse lockout holds the gearbox at Neutral
        if int(car.gear) == 0 and shifter_idx > 6.35 and float(car.speed) >= 4.0:
            shifter_idx = 6.2

    var anim_active := (wheel_held != -1) or (shifter_held != -1) or (absf(gas_press - prev_gp) > 0.001) or (absf(brake_press - prev_bp) > 0.001) or (absf(shifter_idx - prev_si) > 0.001)
    _redraw_acc += dt
    if anim_active or _redraw_acc >= 0.033:
        _redraw_acc = 0.0
        queue_redraw()

# ---------- drawing ----------

func _pill(r: Rect2, label: String, down: bool, fs: int) -> void:
    sb.bg_color = Color(1.0, 0.68, 0.30, 0.62) if down else Color(0.05, 0.05, 0.09, 0.62)
    sb.border_color = Color(1.0, 1.0, 1.0, 0.55 if down else 0.28)
    draw_style_box(sb, r)
    draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.get_center().y + fs * 0.36), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, Color(1, 1, 1, 0.96))

func _draw_gauge() -> void:
    var font := ThemeDB.fallback_font
    var c := gauge_c
    var rad := gauge_r
    var kmh: float = absf(car.speed) * 3.6
    var rpm_val: float = car.rpm
    var rpm_frac := clampf(rpm_val / 7500.0, 0.0, 1.0)
    draw_circle(c, rad * 1.14, Color(0.04, 0.04, 0.08, 0.65))
    draw_arc(c, rad * 1.13, 0.0, TAU, 48, Color(1, 1, 1, 0.16), 2.0, true)
    var a0 := deg_to_rad(135.0)
    var a1 := deg_to_rad(405.0)
    var red_a0 := a0 + (a1 - a0) * (6500.0 / 7500.0)
    draw_arc(c, rad, a0, a1, 36, Color(1, 1, 1, 0.14), 10.0, true)
    draw_arc(c, rad, red_a0, a1, 8, Color(1.0, 0.22, 0.18, 0.45), 10.0, true)
    var col := Color(1.0, 0.25, 0.20) if rpm_val >= 6500.0 else Color.from_hsv(lerpf(0.52, 0.08, rpm_frac), 0.78, 1.0)
    if rpm_frac > 0.005:
        draw_arc(c, rad, a0, a0 + (a1 - a0) * rpm_frac, 28, col, 10.0, true)
    var tip := a0 + (a1 - a0) * rpm_frac
    draw_circle(c + Vector2(cos(tip), sin(tip)) * rad, 7.5, col)
    for i in range(9):
        var a := a0 + (a1 - a0) * float(i) / 8.0
        var d := Vector2(cos(a), sin(a))
        draw_line(c + d * rad * 0.76, c + d * rad * 0.86, Color(1, 1, 1, 0.35), 2.0)

    var g_str: String = car.gear_label()
    var g_col := Color(1.0, 0.82, 0.25) if car.gear == 0 else (Color(1.0, 0.35, 0.25) if car.at_limiter else Color(1.0, 1.0, 1.0, 0.92))
    draw_string(font, c + Vector2(-rad, -rad * 0.24), "GEAR " + g_str, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 19, g_col)
    if (car.at_limiter or (car.gear >= 1 and car.gear < 6 and rpm_val >= 6600.0)):
        draw_string(font, c + Vector2(-rad, -rad * 0.48), "SHIFT!", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 14, Color(1.0, 0.38, 0.22))
    draw_string(font, c + Vector2(-rad, rad * 0.34), str(int(kmh)), HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, int(rad * 0.56), Color(1, 1, 1, 0.98))
    draw_string(font, c + Vector2(-rad, rad * 0.58), "KM/H", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 16, Color(1, 1, 1, 0.62))

func _draw_wheel() -> void:
    var c := wheel_center
    var r := wheel_r
    draw_circle(c, r * 1.05, Color(0.04, 0.04, 0.08, 0.42))
    draw_set_transform(c, wheel_angle, Vector2.ONE)
    var rim := Color(1, 1, 1, 0.68 if wheel_held != -1 else 0.38)
    draw_arc(Vector2.ZERO, r * 0.88, 0.0, TAU, 36, rim, 14.0, true)
    draw_arc(Vector2.ZERO, r * 0.88, deg_to_rad(-100.0), deg_to_rad(-80.0), 6, Color(1, 0.58, 0.22, 0.95), 14.0, true)
    draw_line(Vector2(-r * 0.88, 0.0), Vector2(-r * 0.2, 0.0), rim, 10.0, true)
    draw_line(Vector2(r * 0.88, 0.0), Vector2(r * 0.2, 0.0), rim, 10.0, true)
    draw_line(Vector2(0.0, r * 0.88), Vector2(0.0, r * 0.2), rim, 10.0, true)
    draw_circle(Vector2.ZERO, r * 0.2, Color(1, 1, 1, 0.32))
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_score_and_fps() -> void:
    var font := ThemeDB.fallback_font
    var sr: Rect2 = rects["score"]
    sb.bg_color = Color(0.05, 0.05, 0.09, 0.66)
    sb.border_color = Color(1.0, 0.78, 0.32, 0.48)
    draw_style_box(sb, sr)
    if traffic != null:
        var sc_str := "SCORE " + str(traffic.score)
        if int(traffic.combo) > 1:
            sc_str += "  x" + str(traffic.combo)
        draw_string(font, Vector2(sr.position.x + 12.0, sr.get_center().y + 7.0), sc_str, HORIZONTAL_ALIGNMENT_LEFT, sr.size.x * 0.62, 18, Color(1.0, 0.92, 0.45))
        draw_string(font, Vector2(sr.position.x, sr.get_center().y + 6.0), "BEST " + str(traffic.best_score) + "  ", HORIZONTAL_ALIGNMENT_RIGHT, sr.size.x - 8.0, 14, Color(1, 1, 1, 0.72))
    else:
        draw_string(font, Vector2(sr.position.x, sr.get_center().y + 6.0), "SCORE 0", HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 18, Color(1.0, 0.92, 0.45))

    var fr: Rect2 = rects["fps"]
    var fcol := Color(0.42, 1.0, 0.55) if fps >= 55 else (Color(1.0, 0.84, 0.28) if fps >= 30 else Color(1.0, 0.38, 0.34))
    sb.bg_color = Color(0.05, 0.05, 0.09, 0.62)
    sb.border_color = Color(1, 1, 1, 0.30)
    draw_style_box(sb, fr)
    draw_string(font, Vector2(fr.position.x + 12.0, fr.get_center().y + 6.0), "FPS " + str(fps), HORIZONTAL_ALIGNMENT_LEFT, fr.size.x * 0.44, 17, fcol)
    draw_string(font, Vector2(fr.position.x, fr.get_center().y + 5.0), "GFX: " + quality_label + "  ", HORIZONTAL_ALIGNMENT_RIGHT, fr.size.x - 8.0, 14, Color(1, 1, 1, 0.78))

func _draw_pedal(r: Rect2, tex: Texture2D, press_t: float, glow_col: Color, label: String) -> void:
    # Subtle drop shadow underneath pedal that tightens as pedal is pushed down
    var shadow_off := Vector2(3.0, 8.0) * (1.0 - press_t * 0.75)
    var shadow_rect := Rect2(r.position + shadow_off, r.size)
    draw_texture_rect(tex, shadow_rect, false, Color(0.0, 0.0, 0.0, 0.45))

    # Press animation: compress slightly and translate downward along pedal travel
    var scale := 1.0 - press_t * 0.085
    var c := r.get_center() + Vector2(0.0, press_t * 7.0)
    var sz := r.size * scale
    var dr := Rect2(c - sz * 0.5, sz)
    var tint := Color(1.0, 1.0, 1.0, 0.94).lerp(glow_col, press_t * 0.65)
    draw_texture_rect(tex, dr, false, tint)

    if press_t > 0.05:
        draw_rect(dr.grow(2.0), Color(glow_col.r, glow_col.g, glow_col.b, 0.30 * press_t), false, 2.5)

    var font := ThemeDB.fallback_font
    var ty := dr.end.y - 10.0
    draw_string(font, Vector2(dr.position.x + 1.0, ty + 1.0), label, HORIZONTAL_ALIGNMENT_CENTER, dr.size.x, 14, Color(0, 0, 0, 0.85))
    draw_string(font, Vector2(dr.position.x, ty), label, HORIZONTAL_ALIGNMENT_CENTER, dr.size.x, 14, Color(1.0, 1.0, 1.0, 0.78 + 0.22 * press_t))

func _draw_shifter() -> void:
    var r: Rect2 = rects["shifter"]
    var font := ThemeDB.fallback_font
    var held := shifter_held != -1

    # Metallic housing plate
    sb.bg_color = Color(0.05, 0.05, 0.09, 0.78)
    sb.border_color = Color(0.95, 0.38, 0.28, 0.85) if held else Color(1.0, 1.0, 1.0, 0.34)
    draw_style_box(sb, r)

    var b := _shifter_slot_bounds(r)
    var y0: float = b[0]
    var span: float = b[1]
    var step := span / float(SHIFTER_GEARS.size() - 1)
    var track_x := r.position.x + r.size.x * 0.66
    var active_g: int = int(car.gear)
    var active_i := _gear_to_idx(active_g)

    # Vertical recessed gate channel
    var gate_w := 10.0
    var gate_rect := Rect2(track_x - gate_w * 0.5, y0 - 8.0, gate_w, span + 16.0)
    draw_rect(gate_rect, Color(0.01, 0.01, 0.02, 0.92))
    draw_rect(gate_rect, Color(0.55, 0.58, 0.65, 0.35), false, 1.5)

    # Gear notch ticks + labels
    for i in range(SHIFTER_GEARS.size()):
        var ny := y0 + step * float(i)
        var g_val: int = int(SHIFTER_GEARS[i])
        var is_cur := (g_val == active_g)
        var tcol := Color(0.45, 0.48, 0.56, 0.70)
        if g_val == 0:
            tcol = Color(0.95, 0.78, 0.28, 0.92 if is_cur else 0.65)
        elif g_val == -1:
            tcol = Color(1.0, 0.34, 0.30, 0.95 if is_cur else 0.65)
        elif is_cur:
            tcol = Color(0.42, 0.95, 1.0, 1.0)
        elif (car.at_limiter or float(car.rpm) >= 6600.0) and active_g >= 1 and active_g < 6 and i == active_i - 1:
            tcol = Color(1.0, 0.45, 0.22, 0.95)

        draw_line(Vector2(track_x - 16.0, ny), Vector2(track_x + 11.0, ny), tcol if is_cur else Color(1, 1, 1, 0.28), 3.0 if is_cur else 1.5)
        var lbl_str: String = String(SHIFTER_LABELS[i])
        var fs := 17 if is_cur else 13
        draw_string(font, Vector2(r.position.x + 6.0, ny + float(fs) * 0.36), lbl_str, HORIZONTAL_ALIGNMENT_CENTER, track_x - r.position.x - 24.0, fs, tcol)

    # Chrome linkage rod + leather/chrome shift knob sprite at smooth handle position
    var knob_y := y0 + step * shifter_idx
    var rod_top := Vector2(track_x, knob_y)
    var rod_bot := Vector2(track_x, clampf(knob_y + 22.0, y0, y0 + span + 8.0))
    draw_line(rod_top, rod_bot, Color(0.75, 0.78, 0.85, 0.85), 6.0, true)

    var kw := u * 0.48 * (1.0 + 0.06 * (1.0 if held else 0.0) + shifter_pop * 0.45)
    var kh := kw * (256.0 / 183.0)
    var kc := Vector2(track_x, clampf(knob_y - kh * 0.05, r.position.y + kh * 0.48, r.end.y - kh * 0.48))
    var krect := Rect2(kc - Vector2(kw * 0.5, kh * 0.5), Vector2(kw, kh))
    draw_texture_rect(TEX_KNOB, Rect2(krect.position + Vector2(3.0, 6.0), krect.size), false, Color(0, 0, 0, 0.48))
    draw_texture_rect(TEX_KNOB, krect, false, Color(1, 1, 1, 0.98))

    # Active gear etched on top cap of shift knob
    var cap_y := krect.position.y + krect.size.y * 0.26
    var g_lbl: String = car.gear_label()
    var g_col := Color(1.0, 0.84, 0.28) if active_g == 0 else (Color(1.0, 0.34, 0.28) if active_g == -1 else Color(0.95, 0.98, 1.0))
    draw_string(font, Vector2(krect.position.x, cap_y), g_lbl, HORIZONTAL_ALIGNMENT_CENTER, krect.size.x, 15, g_col)

func _draw() -> void:
    _layout()
    var s := get_viewport_rect().size
    var skip_vig := low_fx or ("LOW" in quality_label) or ("MEDIUM" in quality_label)
    if not skip_vig:
        draw_texture_rect(vignette, Rect2(Vector2.ZERO, s), false)
    _draw_gauge()
    _draw_score_and_fps()

    _pill(rects["cam"], "CAM: " + cam_name, false, 18)
    _pill(rects["steer"], "STEER: " + ("WHEEL" if steer_mode == 1 else "BTN"), false, 18)
    _pill(rects["flip"], "FLIP CAR", false, 18)
    _pill(rects["reset"], "RESET", false, 18)

    if steer_mode == 1:
        _draw_wheel()
    else:
        for k in ["left", "right"]:
            var r: Rect2 = rects[k]
            sb.bg_color = Color(1.0, 0.7, 0.35, 0.55) if pressed[k] else Color(0.05, 0.05, 0.09, 0.58)
            sb.border_color = Color(1, 1, 1, 0.35)
            draw_style_box(sb, r)
            var c := r.get_center()
            var w := r.size.x
            var sign_x := -1.0 if k == "left" else 1.0
            draw_colored_polygon(PackedVector2Array([
                c + Vector2(-sign_x * w * 0.2, 0.0),
                c + Vector2(sign_x * w * 0.14, -w * 0.22),
                c + Vector2(sign_x * w * 0.14, w * 0.22)]), Color(1, 1, 1, 0.88))

    _draw_shifter()
    _draw_pedal(rects["brake"], TEX_BRAKE, brake_press, Color(1.18, 0.82, 0.82, 1.0), "BRAKE")
    _draw_pedal(rects["gas"], TEX_GAS, gas_press, Color(0.95, 1.16, 0.98, 1.0), "GAS")

    var font := ThemeDB.fallback_font
    if traffic != null and float(traffic.popup_timer) > 0.0:
        var pa := clampf(float(traffic.popup_timer) / 0.4, 0.0, 1.0)
        var pcol: Color = traffic.popup_color
        pcol.a = pa
        draw_string(font, Vector2(0, s.y * 0.30), String(traffic.popup_text), HORIZONTAL_ALIGNMENT_CENTER, s.x, 30, pcol)

    var t := Time.get_ticks_msec() / 1000.0
    var hint_a := clampf(1.0 - (t - 6.0) / 2.0, 0.0, 1.0)
    if hint_a > 0.0:
        draw_string(font, Vector2(0, s.y * 0.22), "Slide Gear Handle to Shift  |  Pass Same-Direction Traffic to Score!", HORIZONTAL_ALIGNMENT_CENTER, s.x, 22, Color(1, 1, 1, 0.82 * hint_a))
    if not car.model_found:
        draw_multiline_string(font, Vector2(0, s.y * 0.34), "No car model found.\nPut car.glb in res://assets/car/  (see README.txt)", HORIZONTAL_ALIGNMENT_CENTER, s.x, 28, -1, Color(1, 0.8, 0.4))
