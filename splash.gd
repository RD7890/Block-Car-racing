extends Control
# Clean loading screen. Progress is REAL: main.gd reports every finished build step
# (car, textures, sky, track, trees, controls, shader warm-up). The screen stays up until
# the game is fully built and its shaders are compiled, then fades out - no blank gap.

const BG_TOP := Color(0.055, 0.040, 0.095)
const BG_MID := Color(0.090, 0.105, 0.190)
const BG_BOT := Color(0.560, 0.340, 0.130)
const ACCENT_A := Color(0.96, 0.28, 0.18)
const ACCENT_B := Color(1.00, 0.76, 0.30)
const TIPS := [
	"Drag the screen to look around",
	"Tap CAM to switch camera views",
	"Tap the FPS box to change graphics quality",
	"Hold GAS and steer with the wheel",
	"Barriers are sticky - ease off in corners",
]

var badge_tex: Texture2D
var bg_tex: GradientTexture2D
var ver_str := "1.5"
var t := 0.0
var shown := 0.0
var target := 0.0
var stage := "Starting"
var finishing := false
var hold := 0.0
var fade := 0.0
var track_sb := StyleBoxFlat.new()
var fill_sb := StyleBoxFlat.new()

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	badge_tex = load("res://splash_boot.png") as Texture2D
	ver_str = str(ProjectSettings.get_setting("application/config/version", "1.5"))
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([BG_TOP, BG_MID, BG_BOT])
	bg_tex = GradientTexture2D.new()
	bg_tex.gradient = g
	bg_tex.fill_from = Vector2(0.0, 0.0)
	bg_tex.fill_to = Vector2(0.0, 1.0)
	bg_tex.width = 8
	bg_tex.height = 128
	track_sb.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	track_sb.set_corner_radius_all(6)
	fill_sb.set_corner_radius_all(6)

func set_stage(text: String) -> void:
	stage = text

func set_progress(p: float) -> void:
	target = maxf(target, clampf(p, 0.0, 1.0))

func finish() -> void:
	stage = "Ready"
	target = 1.0
	finishing = true

func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	t += dt
	shown = lerpf(shown, target, 1.0 - exp(-7.0 * dt))
	if target - shown < 0.002:
		shown = target
	if finishing and shown >= 0.999:
		hold += dt
		if hold > 0.25:
			fade = minf(fade + dt / 0.45, 1.0)
			modulate.a = 1.0 - fade
			if fade >= 1.0:
				var p := get_parent()
				if p != null:
					p.queue_free()
				return
	queue_redraw()

func _draw() -> void:
	var s := size
	if s.x < 2.0 or s.y < 2.0:
		return
	var font := ThemeDB.fallback_font
	var minside := minf(s.x, s.y)
	var portrait := s.y > s.x
	var cx := s.x * 0.5

	draw_texture_rect(bg_tex, Rect2(Vector2.ZERO, s), false)

	# soft sunset glow rising from the bottom edge
	for i in range(5):
		var f := float(i) / 4.0
		draw_circle(Vector2(cx, s.y * 1.02), minside * (1.0 - f * 0.55), Color(1.0, 0.55, 0.25, 0.035))

	# logo with gentle breathing glow
	var u := clampf(minside * (0.46 if portrait else 0.40), 120.0, 300.0)
	var by := s.y * (0.30 if portrait else 0.34)
	var breathe := 0.5 + 0.5 * sin(t * 2.2)
	draw_circle(Vector2(cx, by), u * (0.78 + breathe * 0.05), Color(1.0, 0.52, 0.20, 0.10 + breathe * 0.04))
	if badge_tex != null:
		var bw := u * (1.0 + 0.012 * sin(t * 2.2))
		draw_texture_rect(badge_tex, Rect2(cx - bw * 0.5, by - bw * 0.5, bw, bw), false)

	# title + version
	var title_fs := int(clampf(minside * 0.085, 26.0, 60.0))
	var ty := by + u * 0.5 + title_fs * 1.15
	draw_string(font, Vector2(2.0, ty + 3.0), "BLOCK CAR RACING", HORIZONTAL_ALIGNMENT_CENTER, s.x, title_fs, Color(0.0, 0.0, 0.0, 0.55))
	draw_string(font, Vector2(0.0, ty), "BLOCK CAR RACING", HORIZONTAL_ALIGNMENT_CENTER, s.x, title_fs, Color(1.0, 0.96, 0.90, 1.0))
	var sub_fs := int(clampf(title_fs * 0.36, 13.0, 22.0))
	draw_string(font, Vector2(0.0, ty + sub_fs * 1.9), "GOLDEN HOUR HIGHWAY   v" + ver_str, HORIZONTAL_ALIGNMENT_CENTER, s.x, sub_fs, Color(1.0, 0.76, 0.44, 0.9))

	# real progress bar
	var bar_w := clampf(s.x * 0.56, 260.0, 620.0)
	var bar_h := 10.0
	var bar_x := (s.x - bar_w) * 0.5
	var bar_y := s.y * 0.80
	var txt_fs := int(clampf(sub_fs * 1.05, 13.0, 20.0))
	draw_string(font, Vector2(bar_x, bar_y - 14.0), stage + "...", HORIZONTAL_ALIGNMENT_LEFT, bar_w * 0.8, txt_fs, Color(0.96, 0.94, 0.96, 0.9))
	draw_string(font, Vector2(bar_x, bar_y - 14.0), "%d%%" % int(roundf(shown * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, bar_w, txt_fs, Color(1.0, 0.85, 0.55, 1.0))
	draw_style_box(track_sb, Rect2(bar_x, bar_y, bar_w, bar_h))
	if shown > 0.003:
		var fill_w := maxf(bar_h, bar_w * shown)
		fill_sb.bg_color = ACCENT_A.lerp(ACCENT_B, shown)
		draw_style_box(fill_sb, Rect2(bar_x, bar_y, fill_w, bar_h))
		var sx := fmod(t * 0.8, 1.6) - 0.3
		var x0 := clampf(bar_x + fill_w * sx - 22.0, bar_x + 3.0, bar_x + fill_w - 3.0)
		var x1 := clampf(bar_x + fill_w * sx + 22.0, bar_x + 3.0, bar_x + fill_w - 3.0)
		if x1 - x0 > 1.0:
			draw_rect(Rect2(x0, bar_y + 2.0, x1 - x0, bar_h - 4.0), Color(1.0, 1.0, 1.0, 0.30))

	# rotating tip
	var tip_i := int(t / 3.0) % TIPS.size()
	var tip_a := clampf(sin(fmod(t, 3.0) / 3.0 * PI) * 2.5, 0.0, 1.0)
	draw_string(font, Vector2(0.0, bar_y + bar_h + txt_fs * 2.4), String(TIPS[tip_i]), HORIZONTAL_ALIGNMENT_CENTER, s.x, txt_fs, Color(1.0, 1.0, 1.0, 0.55 * tip_a))
