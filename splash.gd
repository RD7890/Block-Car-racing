extends Control

const SceneryScript = preload("res://scenery.gd")

var badge_tex: Texture2D
var ver_str := "1.2"
var t := 0.0
var progress := 0.0
var target_progress := 0.0
var status_text := "INITIALIZING ENGINE..."
var packed_main: PackedScene = null
var textures_ready := false
var load_started := false
var finishing := false
var fade_out := 0.0
var load_prog := []

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	badge_tex = load("res://splash_boot.png")
	ver_str = str(ProjectSettings.get_setting("application/config/version", "1.2"))

func _input(e: InputEvent) -> void:
	if packed_main == null or finishing:
		return
	if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed) or (e is InputEventKey and e.pressed):
		if t > 0.8:
			progress = 1.0
			finishing = true

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	t += dt

	if not textures_ready and t > 0.05:
		status_text = "PREPARING TRACK TEXTURES..."
		SceneryScript.ensure_noise_textures()
		textures_ready = true
		target_progress = 0.25

	if textures_ready and not load_started:
		load_started = true
		status_text = "LOADING 3D CIRCUIT..."
		ResourceLoader.load_threaded_request("res://main.tscn")

	if load_started and packed_main == null:
		var st := ResourceLoader.load_threaded_get_status("res://main.tscn", load_prog)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var lp := float(load_prog[0]) if load_prog.size() > 0 else 0.0
			target_progress = maxf(target_progress, 0.25 + lp * 0.70)
		elif st == ResourceLoader.THREAD_LOAD_LOADED:
			packed_main = ResourceLoader.load_threaded_get("res://main.tscn") as PackedScene
			target_progress = 1.0
			status_text = "STARTING ENGINE..."
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			packed_main = load("res://main.tscn") as PackedScene
			target_progress = 1.0
			status_text = "STARTING ENGINE..."

	var min_time_cap := clampf(t / 1.75, 0.0, 1.0)
	var desired := minf(target_progress, min_time_cap if packed_main == null or t < 1.75 else 1.0)
	progress = move_toward(progress, desired, dt * 1.4)

	if packed_main != null and progress >= 0.995 and t >= 1.85:
		finishing = true

	if finishing:
		fade_out = minf(fade_out + dt * 3.2, 1.0)
		if fade_out >= 1.0:
			get_tree().change_scene_to_packed(packed_main)
			return

	queue_redraw()

func _draw() -> void:
	var s := get_viewport_rect().size
	if s.x <= 1.0 or s.y <= 1.0:
		return

	# 1. Sunset gradient sky background matching game sky shader
	var top_c := Color(0.055, 0.040, 0.095)
	var mid_c := Color(0.180, 0.095, 0.260)
	var hor_c := Color(0.860, 0.420, 0.280)
	var gnd_c := Color(0.045, 0.035, 0.070)
	var hor_y := s.y * 0.64

	var bands := 18
	for i in range(bands):
		var f0 := float(i) / float(bands)
		var f1 := float(i + 1) / float(bands)
		var y0 := f0 * hor_y
		var y1 := f1 * hor_y
		var c := top_c.lerp(mid_c, smoothstep(0.0, 0.55, f0)).lerp(hor_c, smoothstep(0.45, 1.0, f0))
		draw_rect(Rect2(0.0, y0, s.x, y1 - y0 + 1.0), c)

	draw_rect(Rect2(0.0, hor_y, s.x, s.y - hor_y), gnd_c)

	# Horizon sunset glow halo
	var glow_r := minf(s.x, s.y) * 0.45
	var sun_c := Vector2(s.x * 0.5, hor_y)
	for g_i in range(4):
		var frac := float(g_i + 1) / 4.0
		draw_circle(sun_c, glow_r * (1.2 - frac * 0.22), Color(1.0, 0.55, 0.24, 0.055))

	# 2. Animated perspective racing road grid below horizon
	var road_half_top := s.x * 0.045
	var road_half_bot := s.x * 0.46
	var road_poly := PackedVector2Array([
		Vector2(s.x * 0.5 - road_half_top, hor_y),
		Vector2(s.x * 0.5 + road_half_top, hor_y),
		Vector2(s.x * 0.5 + road_half_bot, s.y),
		Vector2(s.x * 0.5 - road_half_bot, s.y),
	])
	draw_colored_polygon(road_poly, Color(0.075, 0.070, 0.110, 0.92))

	# Side shoulder amber edge lines
	draw_line(Vector2(s.x * 0.5 - road_half_top, hor_y), Vector2(s.x * 0.5 - road_half_bot, s.y), Color(1.0, 0.62, 0.22, 0.65), 3.0, true)
	draw_line(Vector2(s.x * 0.5 + road_half_top, hor_y), Vector2(s.x * 0.5 + road_half_bot, s.y), Color(1.0, 0.62, 0.22, 0.65), 3.0, true)

	# Scrolling dashed center & lane markers in perspective
	var speed_scroll := fmod(t * 2.4, 1.0)
	for lane_v in [-0.33, 0.33]:
		var lane_u: float = lane_v
		for seg in range(7):
			var z0 := fmod(float(seg) / 7.0 + speed_scroll / 7.0, 1.0)
			var z1 := minf(z0 + 0.075, 1.0)
			var p0 := pow(z0, 2.2)
			var p1 := pow(z1, 2.2)
			var y0 := lerpf(hor_y, s.y, p0)
			var y1 := lerpf(hor_y, s.y, p1)
			var x0 := s.x * 0.5 + lane_u * lerpf(road_half_top, road_half_bot, p0) * 2.0
			var x1 := s.x * 0.5 + lane_u * lerpf(road_half_top, road_half_bot, p1) * 2.0
			var alpha := smoothstep(0.0, 0.2, z0) * 0.85
			draw_line(Vector2(x0, y0), Vector2(x1, y1), Color(1.0, 0.92, 0.82, alpha), lerpf(1.5, 5.0, p0), true)

	# Horizontal speed scanlines across road
	for r_i in range(6):
		var z := fmod(float(r_i) / 6.0 + speed_scroll / 6.0, 1.0)
		var pz := pow(z, 2.4)
		var ry := lerpf(hor_y, s.y, pz)
		var rw := lerpf(road_half_top, road_half_bot, pz)
		draw_line(Vector2(s.x * 0.5 - rw, ry), Vector2(s.x * 0.5 + rw, ry), Color(1.0, 0.55, 0.25, 0.14 * pz), 1.5)

	# Diagonal side speed streaks
	for s_i in range(8):
		var phase := fmod(t * 1.45 + float(s_i) * 0.13, 1.0)
		var side := -1.0 if s_i % 2 == 0 else 1.0
		var y_base := hor_y * (0.25 + float(s_i % 4) * 0.16)
		var x_start := s.x * 0.5 + side * (s.x * 0.12 + phase * s.x * 0.45)
		var len_x := side * s.x * 0.09
		var a := sin(phase * PI) * 0.35
		draw_line(Vector2(x_start, y_base), Vector2(x_start + len_x, y_base + 14.0), Color(1.0, 0.78, 0.45, a), 2.5, true)

	# 3. Animated car icon badge in upper-center
	var u := clampf(minf(s.x, s.y) * 0.26, 95.0, 210.0)
	var bounce := sin(t * 6.5) * 4.0
	var enter := smoothstep(0.0, 0.45, t)
	var badge_pos := Vector2(s.x * 0.5, lerpf(s.y * 0.34, s.y * 0.30, enter) + bounce)
	var pulse := 0.5 + 0.5 * sin(t * 4.2)

	draw_circle(badge_pos, u * (0.72 + pulse * 0.05), Color(1.0, 0.52, 0.18, 0.14 * enter))
	if badge_tex != null:
		var bw := u * 1.25 * lerpf(0.85, 1.0, enter)
		var rect := Rect2(badge_pos.x - bw * 0.5, badge_pos.y - bw * 0.5, bw, bw)
		draw_texture_rect(badge_tex, rect, false, Color(1, 1, 1, enter))

	# 4. Title & version badge
	var font := ThemeDB.fallback_font
	var title_fs := int(clampf(s.y * 0.068, 28.0, 56.0))
	var title_y := badge_pos.y + u * 0.66
	draw_string(font, Vector2(2.0, title_y + 3.0), "BLOCK CAR RACING", HORIZONTAL_ALIGNMENT_CENTER, s.x, title_fs, Color(0.0, 0.0, 0.0, 0.65 * enter))
	draw_string(font, Vector2(0.0, title_y), "BLOCK CAR RACING", HORIZONTAL_ALIGNMENT_CENTER, s.x, title_fs, Color(1.0, 0.96, 0.90, enter))

	var sub_fs := int(clampf(title_fs * 0.38, 13.0, 22.0))
	var sub_txt := "SUNSET HIGHWAY  •  v" + ver_str
	draw_string(font, Vector2(0.0, title_y + sub_fs * 1.65), sub_txt, HORIZONTAL_ALIGNMENT_CENTER, s.x, sub_fs, Color(1.0, 0.76, 0.44, 0.9 * enter))

	# 5. Animated racing progress bar at bottom
	var bar_w := clampf(s.x * 0.54, 240.0, 560.0)
	var bar_h := clampf(s.y * 0.024, 12.0, 18.0)
	var bar_x := (s.x - bar_w) * 0.5
	var bar_y := s.y * 0.83
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.06, 0.05, 0.10, 0.85)
	bar_bg.border_color = Color(1.0, 0.72, 0.38, 0.45)
	bar_bg.set_border_width_all(2)
	bar_bg.set_corner_radius_all(int(bar_h * 0.5))
	draw_style_box(bar_bg, Rect2(bar_x, bar_y, bar_w, bar_h))

	if progress > 0.01:
		var fill_w := maxf(bar_h, (bar_w - 4.0) * progress)
		var fill_sb := StyleBoxFlat.new()
		fill_sb.bg_color = Color(0.95, 0.25, 0.16).lerp(Color(1.0, 0.72, 0.22), progress)
		fill_sb.set_corner_radius_all(int((bar_h - 4.0) * 0.5))
		draw_style_box(fill_sb, Rect2(bar_x + 2.0, bar_y + 2.0, fill_w, bar_h - 4.0))
		draw_circle(Vector2(bar_x + 2.0 + fill_w - bar_h * 0.35, bar_y + bar_h * 0.5), bar_h * 0.55, Color(1.0, 0.92, 0.65, 0.75))

	var pct := "%d%%" % int(roundf(progress * 100.0))
	var st_fs := int(clampf(sub_fs * 0.9, 12.0, 18.0))
	draw_string(font, Vector2(0.0, bar_y - 10.0), status_text + "  " + pct, HORIZONTAL_ALIGNMENT_CENTER, s.x, st_fs, Color(0.95, 0.94, 0.96, 0.85))

	# Smooth fade-out curtain into main race
	if fade_out > 0.0:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.055, 0.040, 0.095, fade_out))
