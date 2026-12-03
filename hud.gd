extends Control

signal camera_drag(rel: Vector2)
signal cycle_camera
signal cycle_quality

const SETTINGS := "user://settings.cfg"
const TEX_GAS: Texture2D = preload("res://gas_pedal.png")
const TEX_BRAKE: Texture2D = preload("res://brake_pedal.png")

const COL_BG := Color(0.05, 0.06, 0.10, 0.74)
const COL_BG_HI := Color(0.14, 0.22, 0.34, 0.85)
const COL_BORDER := Color(1.0, 1.0, 1.0, 0.20)
const COL_CYAN := Color(0.24, 0.76, 0.98)
const COL_GOLD := Color(0.98, 0.80, 0.22)
const COL_RED := Color(0.96, 0.26, 0.28)
const COL_GREEN := Color(0.24, 0.88, 0.48)

var car
var traffic
var cam_name := "CHASE"
var steer_mode := 1  # 0 = buttons, 1 = steering wheel

var touches := {}
var owned := {}
var pressed := {"left": false, "right": false, "gas": false, "brake": false}
var gas_press := 0.0
var brake_press := 0.0
var paddle_flash := {"up": 0.0, "dn": 0.0}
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
    sb.set_corner_radius_all(12)
    sb.set_border_width_all(1)
    var g := Gradient.new()
    g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
    g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0.05, 0.02, 0.08, 0.45)])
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
    var m := u * 0.22
    var gap := maxf(m * 0.30, 6.0)
    var bh := u * 0.34
    var bw := u * 0.90

    # Top-left tachometer aligned inside (m, m)
    gauge_r = u * 0.70
    var outer_r := gauge_r * 1.15
    gauge_c = Vector2(m + outer_r, m + outer_r)

    # Top-right compact 3x2 flush dashboard grid aligned to (s.x - m, m)
    var grid_w := bw * 3.0 + gap * 2.0
    var gx0 := s.x - m - grid_w
    rects["cam"] = Rect2(gx0, m, bw, bh)
    rects["gear_mode"] = Rect2(gx0 + bw + gap, m, bw, bh)
    rects["steer"] = Rect2(gx0 + (bw + gap) * 2.0, m, bw, bh)
    var half_w := (grid_w - gap) * 0.5
    rects["flip"] = Rect2(gx0, m + bh + gap, half_w, bh)
    rects["reset"] = Rect2(gx0 + half_w + gap, m + bh + gap, half_w, bh)

    # Top-center unified telemetry bar centered in free span between gauge and right grid
    var left_lim := gauge_c.x + outer_r + gap * 2.0
    var right_lim := gx0 - gap * 2.0
    var bar_w := clampf(right_lim - left_lim, u * 2.0, u * 3.0)
    var bar_x := clampf((s.x - bar_w) * 0.5, left_lim, maxf(left_lim, right_lim - bar_w))
    var bar_h := bh * 1.18
    rects["topbar"] = Rect2(bar_x, m, bar_w, bar_h)
    rects["fps"] = Rect2(bar_x + bar_w * 0.62, m, bar_w * 0.38, bar_h)

    # Bottom-left steering paddles or wheel aligned to (m, s.y - m)
    var bot_y := s.y - m
    var btn_s := u * 0.88
    rects["left"] = Rect2(m, bot_y - btn_s, btn_s, btn_s)
    rects["right"] = Rect2(m + btn_s + gap * 1.6, bot_y - btn_s, btn_s, btn_s)
    wheel_r = u * 0.98
    wheel_center = Vector2(m + wheel_r * 1.05, bot_y - wheel_r * 1.05)

    # Bottom-right flush cluster: [GEAR MODULE above BRAKE] + [TALL GAS]
    var pgap := gap * 1.5
    var gas_h := u * 1.64
    var gas_w := gas_h * (195.0 / 384.0)
    var gas_x := s.x - m - gas_w
    rects["gas"] = Rect2(gas_x, bot_y - gas_h, gas_w, gas_h)

    var brk_w := u * 1.24
    var brk_h := brk_w * (216.0 / 384.0)
    var brk_x := gas_x - pgap - brk_w
    rects["brake"] = Rect2(brk_x, bot_y - brk_h, brk_w, brk_h)

    var mod_top := bot_y - gas_h
    var mod_h := maxf((bot_y - brk_h - pgap) - mod_top, u * 0.65)
    var hdr_h := mod_h * 0.32
    rects["gear_hdr"] = Rect2(brk_x, mod_top, brk_w, hdr_h)
    var pad_y := mod_top + hdr_h + 6.0
    var pad_h := maxf(mod_h - hdr_h - 6.0, bh)
    var pad_w := (brk_w - gap) * 0.5
    rects["gear_dn"] = Rect2(brk_x, pad_y, pad_w, pad_h)
    rects["gear_up"] = Rect2(brk_x + pad_w + gap, pad_y, pad_w, pad_h)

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
            elif e.physical_keycode == KEY_G:
                car.toggle_auto_gear()
            elif e.physical_keycode == KEY_E or e.physical_keycode == KEY_SHIFT:
                if car.auto_gear:
                    car.set_gear(1)
                else:
                    car.shift_up()
                paddle_flash["up"] = 0.16
            elif e.physical_keycode == KEY_Q:
                if car.auto_gear:
                    car.set_gear(-1)
                else:
                    car.shift_down()
                paddle_flash["dn"] = 0.16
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
    for k in ["cam", "gear_mode", "steer", "flip", "reset", "fps", "gear_up", "gear_dn"]:
        if (rects[k] as Rect2).grow(6.0).has_point(pos):
            owned[idx] = "btn"
            if k == "cam":
                cycle_camera.emit()
            elif k == "gear_mode":
                car.toggle_auto_gear()
            elif k == "steer":
                _toggle_steer()
            elif k == "flip":
                car.flip()
            elif k == "fps":
                cycle_quality.emit()
            elif k == "gear_up":
                if car.auto_gear:
                    car.set_gear(1)
                else:
                    car.shift_up()
                paddle_flash["up"] = 0.18
            elif k == "gear_dn":
                if car.auto_gear:
                    car.set_gear(-1)
                else:
                    car.shift_down()
                paddle_flash["dn"] = 0.18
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
    paddle_flash["up"] = maxf(float(paddle_flash["up"]) - dt, 0.0)
    paddle_flash["dn"] = maxf(float(paddle_flash["dn"]) - dt, 0.0)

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

    var prev_gp := gas_press
    var prev_bp := brake_press
    gas_press = move_toward(gas_press, 1.0 if gas else 0.0, 22.0 * dt)
    brake_press = move_toward(brake_press, 1.0 if brk else 0.0, 22.0 * dt)

    var animating := (wheel_held != -1) or (absf(gas_press - prev_gp) > 0.002) or (absf(brake_press - prev_bp) > 0.002)
    _redraw_acc += dt
    if animating or _redraw_acc >= 0.033:
        _redraw_acc = 0.0
        queue_redraw()

# ---------- drawing ----------

func _panel(r: Rect2, accent: Color = COL_BORDER, bg: Color = COL_BG, radius: int = 12) -> void:
    sb.set_corner_radius_all(radius)
    sb.bg_color = bg
    sb.border_color = accent
    draw_style_box(sb, r)

func _pill(r: Rect2, label: String, active: bool, fs: int, accent: Color = COL_CYAN) -> void:
    _panel(r, Color(accent.r, accent.g, accent.b, 0.72) if active else COL_BORDER, COL_BG_HI if active else COL_BG, 10)
    var tc := Color(1, 1, 1, 0.96) if not active else Color(1, 1, 1, 1.0)
    draw_string(ThemeDB.fallback_font, Vector2(r.position.x, r.get_center().y + float(fs) * 0.35), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, tc)

func _draw_gauge() -> void:
    var font := ThemeDB.fallback_font
    var c := gauge_c
    var rad := gauge_r
    var kmh: float = absf(car.speed) * 3.6
    var rpm_val: float = car.rpm
    var rpm_frac := clampf(rpm_val / 7500.0, 0.0, 1.0)
    draw_circle(c, rad * 1.15, COL_BG)
    draw_arc(c, rad * 1.14, 0.0, TAU, 36, COL_BORDER, 1.5, true)

    var a0 := deg_to_rad(135.0)
    var a1 := deg_to_rad(405.0)
    var red_a0 := a0 + (a1 - a0) * (6500.0 / 7500.0)
    draw_arc(c, rad, a0, a1, 28, Color(1, 1, 1, 0.14), 8.0, true)
    draw_arc(c, rad, red_a0, a1, 8, Color(COL_RED.r, COL_RED.g, COL_RED.b, 0.45), 8.0, true)
    var col := COL_RED if rpm_val >= 6500.0 else COL_CYAN.lerp(COL_GOLD, rpm_frac)
    if rpm_frac > 0.005:
        draw_arc(c, rad, a0, a0 + (a1 - a0) * rpm_frac, 24, col, 8.0, true)
    var tip := a0 + (a1 - a0) * rpm_frac
    draw_circle(c + Vector2(cos(tip), sin(tip)) * rad, 6.0, col)
    for i in range(9):
        var a := a0 + (a1 - a0) * float(i) / 8.0
        var d := Vector2(cos(a), sin(a))
        draw_line(c + d * rad * 0.78, c + d * rad * 0.87, Color(1, 1, 1, 0.32), 1.5)

    var mode_pfx := "D" if (car.auto_gear and int(car.gear) >= 1) else ("" if int(car.gear) <= 0 else "M")
    var g_str := mode_pfx + String(car.gear_label())
    var g_col := COL_GOLD if int(car.gear) == 0 else (COL_RED if (int(car.gear) == -1 or car.at_limiter) else COL_CYAN)
    draw_string(font, c + Vector2(-rad, -rad * 0.24), g_str, HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 20, g_col)
    if not car.auto_gear and (car.at_limiter or (int(car.gear) >= 1 and int(car.gear) < 6 and rpm_val >= 6600.0)):
        draw_string(font, c + Vector2(-rad, -rad * 0.50), "SHIFT!", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 13, COL_RED)
    draw_string(font, c + Vector2(-rad, rad * 0.34), str(int(kmh)), HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, int(rad * 0.56), Color(1, 1, 1, 0.98))
    draw_string(font, c + Vector2(-rad, rad * 0.58), "KM/H", HORIZONTAL_ALIGNMENT_CENTER, rad * 2.0, 14, Color(1, 1, 1, 0.62))

func _draw_topbar() -> void:
    var font := ThemeDB.fallback_font
    var r: Rect2 = rects["topbar"]
    _panel(r, COL_BORDER, COL_BG, 12)
    var cy := r.get_center().y
    var x0 := r.position.x
    var w := r.size.x

    # Score + Combo (left 36%)
    var sc_txt := "SCORE " + (str(traffic.score) if traffic != null else "0")
    if traffic != null and int(traffic.combo) > 1:
        sc_txt += " x" + str(traffic.combo)
    draw_string(font, Vector2(x0 + 10.0, cy + 6.0), sc_txt, HORIZONTAL_ALIGNMENT_CENTER, w * 0.36 - 10.0, 17, COL_GOLD)

    # Divider 1
    var d1x := x0 + w * 0.36
    draw_line(Vector2(d1x, r.position.y + 8.0), Vector2(d1x, r.end.y - 8.0), COL_BORDER, 1.0)

    # Best Score (middle 26%)
    var best_txt := "BEST " + (str(traffic.best_score) if traffic != null else "0")
    draw_string(font, Vector2(d1x, cy + 5.0), best_txt, HORIZONTAL_ALIGNMENT_CENTER, w * 0.26, 15, Color(1, 1, 1, 0.80))

    # Divider 2
    var d2x := x0 + w * 0.62
    draw_line(Vector2(d2x, r.position.y + 8.0), Vector2(d2x, r.end.y - 8.0), COL_BORDER, 1.0)

    # FPS + GFX tap toggle (right 38%)
    var fcol := COL_GREEN if fps >= 55 else (COL_GOLD if fps >= 30 else COL_RED)
    var qshort := quality_label.replace("AUTO ", "A·").replace("MEDIUM", "MED")
    draw_string(font, Vector2(d2x + 4.0, cy + 5.0), str(fps) + " FPS · " + qshort, HORIZONTAL_ALIGNMENT_CENTER, w * 0.38 - 10.0, 14, fcol)

func _draw_wheel() -> void:
    var c := wheel_center
    var r := wheel_r
    draw_circle(c, r * 1.05, Color(0.04, 0.05, 0.08, 0.44))
    draw_set_transform(c, wheel_angle, Vector2.ONE)
    var rim := Color(1, 1, 1, 0.72 if wheel_held != -1 else 0.40)
    draw_arc(Vector2.ZERO, r * 0.88, 0.0, TAU, 32, rim, 13.0, true)
    draw_arc(Vector2.ZERO, r * 0.88, deg_to_rad(-100.0), deg_to_rad(-80.0), 6, COL_GOLD, 13.0, true)
    draw_line(Vector2(-r * 0.88, 0.0), Vector2(-r * 0.2, 0.0), rim, 9.0, true)
    draw_line(Vector2(r * 0.88, 0.0), Vector2(r * 0.2, 0.0), rim, 9.0, true)
    draw_line(Vector2(0.0, r * 0.88), Vector2(0.0, r * 0.2), rim, 9.0, true)
    draw_circle(Vector2.ZERO, r * 0.2, Color(1, 1, 1, 0.32))
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_pedal(r: Rect2, tex: Texture2D, press_t: float, led_col: Color) -> void:
    var scale := 1.0 - press_t * 0.085
    var c := r.get_center() + Vector2(0.0, press_t * 6.0)
    var sz := r.size * scale
    var dr := Rect2(c - sz * 0.5, sz)
    draw_texture_rect(tex, Rect2(r.position + Vector2(2.0, 6.0) * (1.0 - press_t * 0.7), r.size), false, Color(0, 0, 0, 0.45))
    var tint := Color(1.0, 1.0, 1.0, 0.96).lerp(Color(1.0 + led_col.r * 0.16, 1.0 + led_col.g * 0.16, 1.0 + led_col.b * 0.16, 1.0), press_t * 0.65)
    draw_texture_rect(tex, dr, false, tint)
    # Crisp bottom LED bar showing live press intensity without covering artwork
    var bar_w := dr.size.x * 0.56
    var bar_r := Rect2(c.x - bar_w * 0.5, dr.end.y + 4.0, bar_w, 3.5)
    draw_rect(bar_r, Color(led_col.r, led_col.g, led_col.b, 0.28 + 0.72 * press_t))

func _draw_gear_module() -> void:
    var font := ThemeDB.fallback_font
    var hr: Rect2 = rects["gear_hdr"]
    var dn_r: Rect2 = rects["gear_dn"]
    var up_r: Rect2 = rects["gear_up"]
    var g_val: int = int(car.gear)
    var g_lbl: String = car.gear_label()

    if car.auto_gear:
        _panel(hr, COL_CYAN, COL_BG, 9)
        var hdr_txt := "AUTO · " + ("REVERSE" if g_val == -1 else ("DRIVE " + g_lbl))
        draw_string(font, Vector2(hr.position.x, hr.get_center().y + 5.0), hdr_txt, HORIZONTAL_ALIGNMENT_CENTER, hr.size.x, 14, COL_CYAN)
        _pill(dn_r, "R", g_val == -1, 22, COL_RED)
        _pill(up_r, "D", g_val >= 1, 22, COL_CYAN)
    else:
        var shift_alert: bool = bool(car.at_limiter) or (g_val >= 1 and g_val < 6 and float(car.rpm) >= 6600.0)
        var hdr_col := COL_RED if (g_val == -1 or bool(car.at_limiter)) else (COL_GOLD if g_val == 0 else COL_CYAN)
        _panel(hr, hdr_col, COL_BG, 9)
        draw_string(font, Vector2(hr.position.x, hr.get_center().y + 6.0), "MANUAL · GEAR " + g_lbl, HORIZONTAL_ALIGNMENT_CENTER, hr.size.x, 15, hdr_col)
        _pill(dn_r, "-  DN", float(paddle_flash["dn"]) > 0.0, 19, COL_GOLD)
        _pill(up_r, "+  UP", float(paddle_flash["up"]) > 0.0 or shift_alert, 19, COL_RED if shift_alert else COL_GREEN)

func _draw() -> void:
    _layout()
    var s := get_viewport_rect().size
    var skip_vig := low_fx or ("LOW" in quality_label) or ("MEDIUM" in quality_label)
    if not skip_vig:
        draw_texture_rect(vignette, Rect2(Vector2.ZERO, s), false)
    _draw_gauge()
    _draw_topbar()

    _pill(rects["cam"], "CAM: " + cam_name, false, 15)
    _pill(rects["gear_mode"], "GEAR: " + ("AUTO" if bool(car.auto_gear) else "MANUAL"), bool(car.auto_gear), 15, COL_CYAN)
    _pill(rects["steer"], "STEER: " + ("WHEEL" if steer_mode == 1 else "BTN"), false, 15)
    _pill(rects["flip"], "FLIP CAR", false, 15)
    _pill(rects["reset"], "RESET", false, 15, COL_RED)

    if steer_mode == 1:
        _draw_wheel()
    else:
        for k in ["left", "right"]:
            var r: Rect2 = rects[k]
            _panel(r, COL_CYAN if pressed[k] else COL_BORDER, COL_BG_HI if pressed[k] else COL_BG, 14)
            var c := r.get_center()
            var w := r.size.x
            var sign_x := -1.0 if k == "left" else 1.0
            draw_colored_polygon(PackedVector2Array([
                c + Vector2(-sign_x * w * 0.20, 0.0),
                c + Vector2(sign_x * w * 0.14, -w * 0.22),
                c + Vector2(sign_x * w * 0.14, w * 0.22)]), Color(1, 1, 1, 0.94 if pressed[k] else 0.78))

    _draw_gear_module()
    _draw_pedal(rects["brake"], TEX_BRAKE, brake_press, COL_RED)
    _draw_pedal(rects["gas"], TEX_GAS, gas_press, COL_GREEN)

    var font := ThemeDB.fallback_font
    if traffic != null and float(traffic.popup_timer) > 0.0:
        var pa := clampf(float(traffic.popup_timer) / 0.4, 0.0, 1.0)
        var pcol: Color = traffic.popup_color
        pcol.a = pa
        draw_string(font, Vector2(0, s.y * 0.28), String(traffic.popup_text), HORIZONTAL_ALIGNMENT_CENTER, s.x, 30, pcol)

    var t := Time.get_ticks_msec() / 1000.0
    var hint_a := clampf(1.0 - (t - 6.0) / 2.0, 0.0, 1.0)
    if hint_a > 0.0:
        var h_txt := "AUTO / MANUAL toggle at top right  |  Overtake traffic cleanly to score!"
        draw_string(font, Vector2(0, s.y * 0.20), h_txt, HORIZONTAL_ALIGNMENT_CENTER, s.x, 20, Color(1, 1, 1, 0.85 * hint_a))
    if not car.model_found:
        draw_multiline_string(font, Vector2(0, s.y * 0.34), "No car model found.\nPut car.glb in res://assets/car/  (see README.txt)", HORIZONTAL_ALIGNMENT_CENTER, s.x, 28, -1, Color(1, 0.8, 0.4))
