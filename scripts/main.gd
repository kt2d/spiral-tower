extends Node2D

# Spiral Tower MVP.
# Core validation: place blocks from a finite deck, jump between fixed
# platforms, manage loop distance (tower speed) with MP and deck resets.
# Everything is built in code; sprites are generated textures so the
# project has no binary assets. Replace _make_sprite() textures with
# real art later without touching logic.

const ParamsScript := preload("res://scripts/params.gd")
# Bump on every zip handed over, so the build on screen can be
# identified at a glance (start / pause screen title).
const BUILD_TAG := "2026-12-22l"

var p = ParamsScript.new()

var player: CharacterBody2D
var player_sprite: Sprite2D
var camera: Camera2D
var hud: Label
var selector_buttons := {}
var selector_counts := {}
var slider_knob: Polygon2D
var ghost: Sprite2D

var deck := {}
var deck_build := {}
var shop_offers: Array = []
var selected := "wide"
var mp := 0.0
var combo := 0
var combo_timer := 0.0  # counts down after landing; jump again to keep combo
var best_combo := 0
var jumps := 0
var landings := 0
var blocks_used := 0
var loop_index := 0
var loop_start_y := 0.0
var next_distance := 0.0
var pending_next_distance := -1.0  # E/R override for the next loop; -1 = none
var current_platform_y := 0.0
var current_platform_x := -380.0
var target_platform: StaticBody2D
var kill_y := 0.0  # deadline line itself; crossing it ends the run
var hud_note := ""
var last_button := -1
var hud_note_until := 0
var game_over := false
var start_msec := 0
var loop_start_msec := 0
var coyote := 0.0
var jump_buffer := 0.0
var was_grounded := false
var standing_jump_mult := 1.0
var standing_friction := 1.0
var standing_body: Object = null
var combo_body_jumps := {}  # footing instance id -> credited jumps this combo
var log_file: FileAccess
var pad_cursor := Vector2(120, -160)
var pad_cursor_active := false
var transitioning := false
var stone_dialog := false
var shop_phase := true
var auto_mode := false
var auto_route: Array = []  # footing bodies, current footing first, goal last
var auto_hop := 1  # index into auto_route of the footing being aimed at
var auto_phase := ""  # position / run / air
var auto_source: Object = null
var auto_prev_body: Object = null
var auto_takeoff_x := 0.0
var auto_landing_x := 0.0
var auto_need_speed := 0.0
var auto_dir_sign := 1.0
var auto_jump_held := false
var auto_phase_time := 0.0
var auto_failures := 0
var stone_index := 1
var swap_offer := ""
var free_offer := ""
var seed_overridden := false
var carried_rise_loop := 0
var cumulative_mp := 0.0  # saved MP; carrying the deck over costs 100
var recovery_pushback_used := false  # deadline pushback once per loop
var fresh_button: TouchScreenButton
var dialog_nav_buttons: Array = []  # touch up/down, dialog only
var free_done := false  # free offer accepted or refused this dialog
var swap_free := false  # swap in progress is the free offer (no MP charge)
var confirm_offer := ""  # shop addition awaiting confirmation (below deck max)
var swap_index := 0
var dialog_label: Label
var overlay_label: Label
var pause_panel: ColorRect
var waiting_start := true
var paused := false
var pause_start_msec := 0
var total_height := 0.0
var run_time_left := 0.0
var low_bonus := false
var pad_jump_held := false
var trigger_prev := false
var trigger_prev_r := false
var touch_dir := 0.0
var touch_jump := false
var touch_left := false
var slider_index := -1
var slider_origin := 155.0
var touch_right := false
var touch_jump_x := false
var touch_jump_y := false
var touch_jump_zone := false
var touch_jump_zone_indices := {}  # fingers held in the bottom-right Jump zone
var touch_consumed := {}  # pad-zone fingers: their release must not place/flick
var touch_starts := {}  # placement/flick finger index -> press position
var touch_centers: Array[Vector2] = []  # virtual pad buttons, for direct-touch exclusion
var stone_stick_dir := 0  # left-stick dialog selection edge state
var jump_held_prev := false
var anim_time := 0.0
var facing := 1.0
var char_frames := {}
var sfx_jump: AudioStreamPlayer
var sfx_land: AudioStreamPlayer
var sfx_place: AudioStreamPlayer
var sfx_denied: AudioStreamPlayer
var sfx_loop: AudioStreamPlayer
var sfx_game_over: AudioStreamPlayer
var bgm: AudioStreamPlayer
var bgm_on := true
var air_peak_fall := 0.0
var ignore_next_landing := false  # spawn settling is not a landing  # fastest fall this airborne stretch, for landing sound

const VIEW_W := 1280.0
const VIEW_H := 720.0


func _ready() -> void:
	var font := load("res://assets/NotoSansJP-subset.ttf") as Font
	if font:
		var theme := Theme.new()
		theme.default_font = font
		theme.default_font_size = 20
		get_tree().root.theme = theme
	randomize()
	_apply_seed_override()
	_open_log()
	_build_background()
	_build_player()
	_build_hud()
	dialog_label = Label.new()
	dialog_label.position = Vector2(340, 180)
	dialog_label.add_theme_font_size_override("font_size", 26)
	dialog_label.visible = false
	var dl := CanvasLayer.new()
	dl.layer = 2
	dl.add_child(dialog_label)
	add_child(dl)
	overlay_label = Label.new()
	overlay_label.position = Vector2(300, 110)
	overlay_label.add_theme_font_size_override("font_size", 28)
	overlay_label.text = _manual_text() + ("\nJump で開始 (Enter)" if DisplayServer.is_touchscreen_available() else "\nEnter / A ボタンで開始")
	var ol := CanvasLayer.new()
	# Above the pause panel (layer 1), or the panel hides the pause text.
	ol.layer = 2
	ol.add_child(overlay_label)
	add_child(ol)
	pause_panel = ColorRect.new()
	pause_panel.color = Color(0.05, 0.05, 0.12, 0.92)
	pause_panel.position = Vector2(320, 0)
	pause_panel.size = Vector2(640, 720)
	pause_panel.visible = false
	pause_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pl := CanvasLayer.new()
	pl.layer = 1
	pl.add_child(pause_panel)
	add_child(pl)
	_build_touch()
	_build_ghost()
	_build_sfx()
	_start_run()
	_log("session_start", {"board_seed": p.board_seed})


func _open_log() -> void:
	log_file = FileAccess.open("user://playtest.jsonl", FileAccess.WRITE)


func _apply_seed_override() -> void:
	# Obstacle layout seed, passable from outside for debug replay:
	# desktop "-- --board-seed=123" (or --seed=123), Web "?seed=123".
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		for prefix in ["--board-seed=", "--seed="]:
			if arg.begins_with(prefix):
				p.board_seed = int(arg.trim_prefix(prefix))
				seed_overridden = true
				return
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("new URLSearchParams(location.search).get('seed')")
		if q != null and str(q) != "":
			p.board_seed = int(str(q))
			seed_overridden = true


func _log(event: String, data: Dictionary) -> void:
	if log_file == null:
		return
	data["event"] = event
	data["t"] = Time.get_ticks_msec()
	log_file.store_line(JSON.stringify(data))
	log_file.flush()


func _make_texture(size: Vector2, color: Color, border: Color,
		stripes: bool = false) -> ImageTexture:
	var img := Image.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
	img.fill(color)
	# Slight 3D: lighter top face, darker front, shadow at bottom.
	for x in int(size.x):
		for y in int(size.y):
			if y < 6:
				img.set_pixel(x, y, color.lightened(0.35))
			elif y >= int(size.y) - 4:
				img.set_pixel(x, y, color.darkened(0.45))
	# Chunky voxel cells.
	var cell := 14
	for x in int(size.x):
		for y in int(size.y):
			var cx := x / cell
			var cy := y / cell
			var shade := 0.85 + 0.15 * float((cx * 7 + cy * 13) % 3) / 2.0
			if x % cell == 0 or y % cell == 0:
				shade *= 0.65
			img.set_pixel(x, y, color * shade)
	if stripes:
		# Diagonal stripes mark the slippery Wide block at a glance.
		for x in int(size.x):
			for y in int(size.y):
				if (x + y) % 18 < 4:
					img.set_pixel(x, y, color.lightened(0.45))
	for x in int(size.x):
		img.set_pixel(x, 0, border)
		img.set_pixel(x, int(size.y) - 1, border)
	for y in int(size.y):
		img.set_pixel(0, y, border)
		img.set_pixel(int(size.x) - 1, y, border)
	return ImageTexture.create_from_image(img)


func _make_sprite(size: Vector2, color: Color, stripes: bool = false) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = _make_texture(size, color, color.darkened(0.45), stripes)
	return s


func _build_background() -> void:
	# Tower silhouette: repeating bands behind play field, moves with camera
	# via CanvasLayer so it reads as the tower passing by.
	var layer := CanvasLayer.new()
	layer.layer = -2
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.14)
	bg.size = Vector2(VIEW_W, VIEW_H)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bg)
	var tower := ColorRect.new()
	tower.color = Color(0.16, 0.15, 0.22)
	tower.position = Vector2(VIEW_W * 0.5 - 470, 0)
	tower.size = Vector2(940, VIEW_H)
	tower.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(tower)


func _make_char_frame(leg_a: int, leg_b: int, arm: int, lean: int) -> ImageTexture:
	# Tiny procedural character: head, body, arms, legs. Poses differ per frame.
	var img := Image.create(36, 44, false, Image.FORMAT_RGBA8)
	var skin := Color(0.98, 0.80, 0.62)
	var cloth := Color(0.35, 0.30, 0.75)
	var pants := Color(0.25, 0.22, 0.55)
	var hair := Color(0.20, 0.16, 0.45)
	var rects := [
		[Rect2i(12 + lean, 2, 12, 12), skin],
		[Rect2i(8 + lean, 0, 20, 4), hair],
		[Rect2i(14 + lean, -6, 8, 6), hair],
		[Rect2i(11 + lean, 14, 14, 14), cloth],
		[Rect2i(6 + lean, 15 + arm, 5, 12), cloth],
		[Rect2i(25 + lean, 15 - arm, 5, 12), cloth],
		[Rect2i(12, 28, 5, 12 - leg_a), pants],
		[Rect2i(19, 28, 5, 12 - leg_b), pants],
		[Rect2i(11, 40 - leg_a, 7, 3), hair],
		[Rect2i(18, 40 - leg_b, 7, 3), hair],
	]
	for r in rects:
		img.fill_rect(r[0], r[1])
	img.set_pixel(20 + lean, 8, Color(0.1, 0.1, 0.1))
	return ImageTexture.create_from_image(img)


func _build_player() -> void:
	player = CharacterBody2D.new()
	player.position = Vector2(0, -40)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(20, 26)
	shape.shape = rect
	player.add_child(shape)
	char_frames = {"idle": [], "run_east": [], "run_west": [],
		"jump_east": [], "jump_west": []}
	for i in 4:
		char_frames.idle.append(load("res://assets/player/idle-frame_%03d.png" % i))
	for i in 6:
		char_frames.run_east.append(load("res://assets/player/run-east-frame_%03d.png" % i))
		char_frames.run_west.append(load("res://assets/player/run-west-frame_%03d.png" % i))
	for i in 8:
		char_frames.jump_east.append(load("res://assets/player/jump-east-frame_%03d.png" % i))
		char_frames.jump_west.append(load("res://assets/player/jump-west-frame_%03d.png" % i))
	player_sprite = Sprite2D.new()
	player_sprite.texture = char_frames.idle[0]
	player_sprite.position = Vector2(0, -1)
	player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player_sprite.scale = Vector2(0.5, 0.5)
	player_sprite.z_index = 10
	player.add_child(player_sprite)
	add_child(player)
	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	add_child(camera)
	camera.make_current()


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	# Block selector: three icons bottom-centre, tap/click to select.
	var kinds := ["wide", "small", "high"]
	for i in kinds.size():
		var kind: String = kinds[i]
		var b := Button.new()
		b.text = {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[kind]
		b.position = Vector2(495 + i * 110, 560)
		b.size = Vector2(100, 56)
		b.pressed.connect(func() -> void:
			if deck.get(kind, 0) > 0:
				selected = kind
				_update_hud())
		b.add_theme_font_size_override("font_size", 19)
		layer.add_child(b)
		selector_buttons[kind] = b
		var icon := TextureRect.new()
		icon.texture = _make_texture(Vector2(56, 20), p.block_defs[kind].color, p.block_defs[kind].color.darkened(0.45), kind == "wide")
		icon.position = Vector2(495 + i * 110 + 22, 560 + 34)
		icon.size = Vector2(56, 20)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(icon)
		# Remaining count as its own large, outlined label: testers
		# could not read it at button-text size. No bold face in the
		# subset font, so size + outline carries the emphasis.
		var count := Label.new()
		count.text = "x0"
		count.position = Vector2(495 + i * 110 + 52, 556)
		count.size = Vector2(48, 40)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.add_theme_font_size_override("font_size", 34)
		count.add_theme_constant_override("outline_size", 8)
		count.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(count)
		selector_counts[kind] = count
	var fs := Button.new()
	fs.text = "Full"
	fs.position = Vector2(16, 90)
	fs.size = Vector2(120, 64)
	fs.button_down.connect(_toggle_fullscreen)
	layer.add_child(fs)


func _toggle_fullscreen() -> void:
	if OS.has_feature("web"):
		# Older iPadOS Safari only has the webkit-prefixed form.
		JavaScriptBridge.eval("var el=document.documentElement;if(document.fullscreenElement||document.webkitFullscreenElement){(document.exitFullscreen||document.webkitExitFullscreen).call(document)}else if(el.requestFullscreen){el.requestFullscreen().catch(()=>{})}else if(el.webkitRequestFullscreen){el.webkitRequestFullscreen()}")
	elif DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _selector_kind_at(pos: Vector2) -> String:
	# emulate_mouse_from_touch is off, so Control Buttons never see
	# touches; the selector (and Full) are hit-tested in _input instead.
	for kind in selector_buttons:
		var b: Button = selector_buttons[kind]
		if Rect2(b.position - Vector2(10, 10),
				b.size + Vector2(20, 20)).has_point(pos):
			return kind
	return ""


func _build_ghost() -> void:
	ghost = Sprite2D.new()
	ghost.modulate = Color(1, 1, 1, 0.45)
	add_child(ghost)


func _make_tone(freq_from: float, freq_to: float, seconds: float,
		volume: float, noise_mix: float = 0.0) -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var phase := 0.0
	for i in frames:
		var t := float(i) / frames
		var freq := lerpf(freq_from, freq_to, t)
		phase += TAU * freq / rate
		var env := (1.0 - t) * (1.0 - t)
		var sample := sin(phase) * (1.0 - noise_mix) \
			+ randf_range(-1.0, 1.0) * noise_mix
		var value := int(clampf(sample * env * volume, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, value)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream


func _build_sfx() -> void:
	sfx_jump = AudioStreamPlayer.new()
	sfx_jump.stream = _make_tone(380.0, 760.0, 0.16, 0.5)
	add_child(sfx_jump)
	sfx_land = AudioStreamPlayer.new()
	sfx_land.stream = _make_tone(140.0, 60.0, 0.12, 0.7, 0.35)
	add_child(sfx_land)
	# Core feedback beyond jump/land: placement success vs refusal must
	# be distinguishable by ear (a refused click used to look like a bug),
	# and loop clear / game over need their own cues.
	sfx_place = AudioStreamPlayer.new()
	sfx_place.stream = _make_tone(540.0, 330.0, 0.09, 0.45, 0.15)
	add_child(sfx_place)
	sfx_denied = AudioStreamPlayer.new()
	sfx_denied.stream = _make_tone(170.0, 120.0, 0.14, 0.4)
	add_child(sfx_denied)
	sfx_loop = AudioStreamPlayer.new()
	sfx_loop.stream = _make_tone(660.0, 990.0, 0.28, 0.45)
	add_child(sfx_loop)
	sfx_game_over = AudioStreamPlayer.new()
	sfx_game_over.stream = _make_tone(330.0, 80.0, 0.5, 0.5, 0.1)
	add_child(sfx_game_over)
	# BGM is FM-synthesized into a looping stream here, same trick as the
	# tones above: no audio asset, no JS, one source for Web and native.
	# Playback starts on the first input (browser autoplay rules), M toggles.
	bgm = AudioStreamPlayer.new()
	bgm.stream = _make_fm_bgm()
	bgm.volume_db = p.bgm_volume_db
	add_child(bgm)


func _add_fm_note(buf: PackedFloat32Array, rate: int, start: float,
		midi: int, seconds: float, ratio: float, index0: float,
		tau: float, amp: float, attack: float = 0.005) -> void:
	# One 2-operator FM note added into the loop buffer (tails wrap around
	# the loop end so the seam stays clean). The modulation index decays
	# faster than the amplitude, which is what makes it read as FM rather
	# than a plain sine.
	var freq := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var frames := buf.size()
	var first := int(start * rate)
	var count := int(seconds * rate)
	for i in count:
		var t := float(i) / rate
		var env := minf(t / attack, 1.0) * exp(-t / tau)
		var index := index0 * exp(-t / (tau * 0.6)) + 0.15
		var sample := sin(TAU * freq * t \
				+ index * sin(TAU * freq * ratio * t)) * env * amp
		var at := (first + i) % frames
		buf[at] += sample


func _make_fm_bgm() -> AudioStreamWAV:
	# 8 bars, Am Am F G / Am Am Dm E. Bass + arpeggio + soft pad, all FM.
	var rate := 22050
	var beat: float = 60.0 / p.bgm_tempo
	var frames := int(rate * beat * 32.0)
	var buf := PackedFloat32Array()
	buf.resize(frames)
	# Per bar: [bass midi, arpeggio chord tones]
	var bars := [
		[45, [57, 60, 64, 69]], [45, [57, 60, 64, 69]],
		[41, [53, 57, 60, 65]], [43, [55, 59, 62, 67]],
		[45, [57, 60, 64, 69]], [45, [57, 60, 64, 69]],
		[38, [50, 53, 57, 62]], [40, [52, 56, 59, 64]],
	]
	var arp_pattern := [0, 1, 2, 3, 2, 1, 2, 3, 0, 1, 2, 3, 2, 3, 2, 1]
	var bass_pattern := [0, -1, 0, 7, 0, -1, 12, 7]
	for bar in 8:
		var bar_start: float = bar * 4.0 * beat
		var bass: int = bars[bar][0]
		var tones: Array = bars[bar][1]
		# Pad: root an octave up, slow attack, low index.
		_add_fm_note(buf, rate, bar_start, bass + 12, beat * 4.0,
				1.0, 0.8, beat * 4.0, 0.10, beat * 0.8)
		for step in 8:
			var offset: int = bass_pattern[step]
			if offset >= 0:
				_add_fm_note(buf, rate, bar_start + step * beat * 0.5,
						bass + offset, beat * 0.55, 1.0, 2.2, 0.16, 0.34)
		for step in 16:
			var accent := 1.0 if step % 4 == 0 else 0.7
			_add_fm_note(buf, rate, bar_start + step * beat * 0.25,
					tones[arp_pattern[step]], beat * 0.6,
					2.0, 2.8, 0.14, 0.16 * accent)
		# Sparse high bell on the phrase starts.
		if bar == 0 or bar == 4:
			_add_fm_note(buf, rate, bar_start, tones[3] + 12, beat * 2.0,
					3.01, 3.5, 0.7, 0.10)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var value := int(clampf(buf[i], -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, value)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	return stream


func _download_log() -> void:
	if not OS.has_feature("web"):
		return
	if log_file:
		log_file.flush()
	var text := FileAccess.get_file_as_string("user://playtest.jsonl")
	JavaScriptBridge.eval("""
		var blob = new Blob([%s], {type: 'application/json'});
		var a = document.createElement('a');
		a.href = URL.createObjectURL(blob);
		a.download = 'playtest.jsonl';
		a.click();
	""" % JSON.stringify(text))


func _is_touch() -> bool:
	return DisplayServer.is_touchscreen_available()


func _refresh_touch_state() -> void:
	# touch_dir belongs to the analog slider alone; other buttons
	# refreshing jump state must not overwrite it.
	touch_jump = touch_jump_x or touch_jump_y or touch_jump_zone


func _set_slider(x: float) -> void:
	# Linear one-axis value from finger position, small dead zone at
	# the centre so stopping does not need pixel precision.
	var raw := clampf((x - slider_origin) / 110.0, -1.0, 1.0)
	if absf(raw) < 0.08:
		touch_dir = 0.0
	else:
		touch_dir = clampf((raw - signf(raw) * 0.08) / 0.92, -1.0, 1.0)
	if slider_knob:
		slider_knob.position.x = slider_origin + touch_dir * 110.0


func _touch_button(text: String, center: Vector2, on_down: Callable,
		on_up: Callable, arrow := Vector2.ZERO, radius := 42.0,
		exclude_placement := true) -> TouchScreenButton:
	# TouchScreenButton handles multi-touch natively; the circle and
	# label are drawn in code so the pad reads as a pad, not bare text.
	# Smaller screens get relatively larger pad buttons; iPad landscape
	# (the reference size) keeps the current size.
	var win := DisplayServer.window_get_size()
	var scale_factor := clampf(1280.0 / maxf(float(win.x), 1.0), 1.0, 1.8)
	radius *= scale_factor
	var b := TouchScreenButton.new()
	var shape := CircleShape2D.new()
	shape.radius = radius
	b.shape = shape
	b.position = center
	var circle := Polygon2D.new()
	var circle_pts := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		circle_pts.append(Vector2(cos(a), sin(a)) * radius)
	circle.polygon = circle_pts
	circle.color = Color(0.08, 0.08, 0.14, 0.55)
	b.add_child(circle)
	if arrow != Vector2.ZERO:
		var tri := Polygon2D.new()
		var side := Vector2(-arrow.y, arrow.x)
		tri.polygon = PackedVector2Array([
			arrow * 18.0, -arrow * 12.0 + side * 14.0,
			-arrow * 12.0 - side * 14.0])
		tri.color = Color(1, 1, 1, 0.85)
		b.add_child(tri)
	else:
		var label := Label.new()
		label.text = text
		label.position = Vector2(-45, -24)
		label.size = Vector2(90, 48)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 16)
		b.add_child(label)
	b.pressed.connect(on_down)
	b.released.connect(on_up)
	if exclude_placement:
		touch_centers.append(center)
	var layer := CanvasLayer.new()
	layer.add_child(b)
	add_child(layer)
	return b


func _cycle_selected(step: int) -> void:
	# Keystone is abolished; cycling (flick, L/R, triggers) only ever
	# lands on a kind still in stock. If the current selection was
	# used up it stays until the player cycles, per the earlier rule.
	var order := ["wide", "small", "high"]
	var idx := order.find(selected)
	for _i in order.size():
		idx = (idx + step + order.size()) % order.size()
		if deck.get(order[idx], 0) > 0:
			selected = order[idx]
			break
	_update_hud()


func _touch_cycle(step: int) -> void:
	if paused or stone_dialog or game_over:
		return
	_cycle_selected(step)


func _build_touch() -> void:
	if not DisplayServer.is_touchscreen_available():
		return
	# Left side is a one-axis analog slider (no up/down): slide the
	# finger left/right without lifting to change direction linearly.
	# The stone dialog is direct-tap, so no dialog d-pad is needed.
	var layer := CanvasLayer.new()
	add_child(layer)
	var track := Polygon2D.new()
	track.polygon = PackedVector2Array([Vector2(45, 572), Vector2(265, 572), Vector2(265, 598), Vector2(45, 598)])
	track.color = Color(0.08, 0.08, 0.14, 0.55)
	layer.add_child(track)
	for dir_sign in [-1.0, 1.0]:
		var tri := Polygon2D.new()
		var cx: float = slider_origin + dir_sign * 92.0
		tri.polygon = PackedVector2Array([Vector2(cx + dir_sign * 16, 585), Vector2(cx - dir_sign * 10, 572), Vector2(cx - dir_sign * 10, 598)])
		tri.color = Color(1, 1, 1, 0.7)
		layer.add_child(tri)
	var centre := Polygon2D.new()
	centre.polygon = PackedVector2Array([Vector2(153, 566), Vector2(157, 566), Vector2(157, 604), Vector2(153, 604)])
	centre.color = Color(1, 1, 1, 0.5)
	layer.add_child(centre)
	slider_knob = Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		pts.append(Vector2(cos(a), sin(a)) * 34.0)
	slider_knob.polygon = pts
	slider_knob.color = Color(0.35, 0.4, 0.65, 0.8)
	slider_knob.position = Vector2(slider_origin, 585)
	layer.add_child(slider_knob)
	touch_centers.append(Vector2(slider_origin, 585))
	_touch_button("Jump", Vector2(1125, 585),
		func() -> void:
			if waiting_start:
				waiting_start = false
				overlay_label.visible = false
				jump_held_prev = true
			elif game_over:
				_start_run()
			elif stone_dialog:
				_stone_choice(stone_index + 1)
			touch_jump_y = true
			_refresh_touch_state(),
		func() -> void:
			touch_jump_y = false
			_refresh_touch_state(), Vector2.ZERO, 72.0)
	dialog_nav_buttons.append(_touch_button("", Vector2(155, 480),
		func() -> void:
			if stone_dialog:
				if swap_offer != "" or confirm_offer != "":
					swap_index = maxi(swap_index - 1, 0)
				else:
					stone_index = (stone_index - 1 + _stone_entry_count()) % _stone_entry_count()
				_refresh_stone_dialog(),
		func() -> void: pass, Vector2.UP, 42.0, false))
	dialog_nav_buttons.append(_touch_button("", Vector2(155, 670),
		func() -> void:
			if stone_dialog:
				if swap_offer != "" or confirm_offer != "":
					swap_index = mini(swap_index + 1, 1 if confirm_offer != "" else 4)
				else:
					stone_index = (stone_index + 1) % _stone_entry_count()
				_refresh_stone_dialog(),
		func() -> void: pass, Vector2.DOWN, 42.0, false))
	for b in dialog_nav_buttons:
		b.visible = false
	_touch_button("デッキ回復", Vector2(520, 670),
		func() -> void: _deck_reset(),
		func() -> void: pass)
	fresh_button = _touch_button("最初から", Vector2(760, 670),
		func() -> void:
			if game_over:
				_fresh_start(),
		func() -> void: pass)
	fresh_button.visible = false
	_touch_button("||", Vector2(1210, 70),
		func() -> void:
			if waiting_start:
				waiting_start = false
				overlay_label.visible = false
			elif game_over:
				_start_run()
			elif not stone_dialog and not transitioning:
				_set_paused(not paused),
		func() -> void: pass)


func _touch_place() -> void:
	if paused or waiting_start or game_over or stone_dialog or transitioning:
		return
	# Without a right stick the cursor never moves, so place relative
	# to the player; direct screen touch remains the precise route.
	var base := pad_cursor if pad_cursor_active \
			else player.position + Vector2(120, -160)
	var at := base  # player placement is free, no grid restriction
	if true:
		_place_block(at)
	else:
		sfx_denied.play()


func _fresh_start() -> void:
	# No carry-over at all: new random deck, deadline speed and saved
	# MP reset. The local ranking is a record and stays.
	deck_build = {}
	carried_rise_loop = 0
	cumulative_mp = 0.0
	_start_run()


func _start_run() -> void:
	_auto_stop()
	for c in get_children():
		if c.is_in_group("world"):
			c.queue_free()
	if not deck_build.is_empty() and cumulative_mp < 100.0:
		deck_build = {}
		carried_rise_loop = 0
	elif not deck_build.is_empty():
		cumulative_mp -= 100.0
	if deck_build.is_empty():
		deck_build = _random_deck()
		_log("deck_build", deck_build.duplicate())
	deck = deck_build.duplicate()
	mp = 0.0
	combo = 0
	combo_timer = 0.0
	combo_body_jumps.clear()
	best_combo = 0
	jumps = 0
	landings = 0
	blocks_used = 0
	loop_index = 0
	if not seed_overridden:
		p.board_seed = randi()
	total_height = 0.0
	run_time_left = p.run_time_limit
	transitioning = false
	stone_dialog = false
	_set_dialog_nav_visible(false)
	paused = false
	if pause_panel:
		pause_panel.visible = false
	if dialog_label:
		dialog_label.visible = false
	if overlay_label and not waiting_start:
		overlay_label.visible = false
	ignore_next_landing = true
	air_peak_fall = 0.0
	hud_note = ""
	game_over = false
	recovery_pushback_used = false
	if fresh_button:
		fresh_button.visible = false
	next_distance = p.loop_distance
	pending_next_distance = -1.0
	current_platform_y = 0.0
	current_platform_x = -380.0
	player.position = Vector2(current_platform_x, -40)
	pad_cursor = player.position + Vector2(120, -160)
	player.velocity = Vector2.ZERO
	kill_y = _deadline_start_y()
	start_msec = Time.get_ticks_msec()
	var zoom := _target_zoom()
	camera.zoom = Vector2(zoom, zoom)
	_spawn_platform(Vector2(current_platform_x, 0.0), true)
	_spawn_target()
	loop_start_y = current_platform_y
	loop_start_msec = Time.get_ticks_msec()
	_log("run_start", {"distance": next_distance, "board_seed": p.board_seed,
		"deck_build": deck_build.duplicate(), "kill_y": kill_y})
	_update_hud()


func _spawn_platform(pos: Vector2, is_start: bool) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.add_to_group("world")
	body.position = pos
	var width: float = p.platform_width
	if is_start:
		# After loop distance maxes out, the start platform shrinks.
		var max_loop := int((p.loop_distance_max - p.loop_distance) / p.loop_distance_step)
		var over := maxi(loop_index - max_loop, 0)
		width = maxf(p.platform_width - over * 30.0, 120.0)
	var size := Vector2(width, 24)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	var color := Color(0.45, 0.55, 0.85) if is_start else Color(0.30, 0.85, 0.85)
	body.add_child(_make_sprite(size, color))
	body.set_meta("jump_mult", 1.0)
	body.set_meta("is_fixed", true)
	body.set_meta("size", size)
	if not is_start:
		var stone := _make_sprite(Vector2(28, 40), Color(0.55, 0.85, 1.0))
		stone.position = Vector2(0, -32)
		body.add_child(stone)
	add_child(body)
	return body


func _target_zoom() -> float:
	# Camera distance follows the start-goal distance, not the loop
	# count: short loops keep the character large, long loops pull
	# back so the tower reads taller. A Low/Limit stone choice moves
	# the zoom with the distance it actually sets.
	var t := clampf((next_distance - p.loop_distance) \
			/ (p.loop_distance_max - p.loop_distance), 0.0, 1.0)
	return lerpf(1.25, 0.8, t)


func _spawn_target() -> void:
	target_platform = _spawn_platform(Vector2(380.0, current_platform_y - next_distance), false)
	_spawn_obstacles()


func _spawn_obstacles() -> void:
	# Bouldering board: random blocks between start and goal, more as
	# loops progress. One block per 80px grid cell, fixed at the cell
	# centre (no jitter), so random blocks never stick together.
	# Columns run from one cell inside the start platform's right
	# edge to one cell inside the goal platform's left edge, so no
	# block ever sits directly above the start or below the goal.
	# Rows run from the start platform's height up to the goal's.
	var count := mini(2 + loop_index, 10)
	var start_right: float = -380.0 + p.platform_width * 0.5
	var goal_left: float = 380.0 - p.platform_width * 0.5
	var cells: Array = []
	var cx: float = start_right + p.grid * 1.5
	while cx <= goal_left - p.grid * 0.5:
		var cy: float = current_platform_y - p.grid * 0.5
		while cy >= current_platform_y - next_distance + p.grid * 0.5:
			cells.append(Vector2(cx, cy))
			cy -= p.grid
		cx += p.grid
	var rng := RandomNumberGenerator.new()
	rng.seed = p.board_seed + loop_index
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	var placed: Array = []
	for i in mini(count, cells.size()):
		var cell: Vector2 = cells[i]
		placed.append(cell)
	for pos in placed:
		var body := StaticBody2D.new()
		body.add_to_group("world")
		body.position = pos
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(64, 18)
		shape.shape = rect
		body.add_child(shape)
		body.add_child(_make_sprite(Vector2(64, 18), Color(0.45, 0.42, 0.50)))
		body.set_meta("jump_mult", 1.0)
		body.set_meta("is_fixed", true)
		body.set_meta("is_obstacle", true)
		body.set_meta("obstacle_size", Vector2(64, 18))
		body.set_meta("size", Vector2(64, 18))
		add_child(body)
	# Log the board so a playtest log can reconstruct the route.
	var obstacle_log: Array = []
	for pos in placed:
		obstacle_log.append([pos.x, pos.y])
	_log("loop_start", {
		"loop": loop_index,
		"board_seed": p.board_seed,
		"distance": next_distance,
		"deck": deck.duplicate(),
		"obstacles": obstacle_log,
	})


func _placement_blocked(at: Vector2) -> bool:
	# Placement area: between start platform right edge / above it and
	# goal platform left edge / below it.
	var start_right: float = -380.0 + p.platform_width * 0.5
	# Right limit: a few blocks right of the goal's left edge is the
	# origin, placement only toward the start side from there.
	var goal_left: float = 380.0 - p.platform_width * 0.5
	var def0: Dictionary = p.block_defs[selected]
	if at.x < start_right or at.x > goal_left:
		return true
	if at.y > current_platform_y or at.y < current_platform_y - next_distance:
		return true
	# Keep a clear space around the player so a block can never trap them.
	var def: Dictionary = p.block_defs[selected]
	var block_rect := Rect2(at - def.size * 0.5, def.size)
	var player_rect := Rect2(player.position - Vector2(14, 18), Vector2(28, 36))
	if block_rect.intersects(player_rect.grow(p.player_clearance)):
		return true
	for body in get_tree().get_nodes_in_group("world"):
		if body.get_meta("is_obstacle", false):
			var osize: Vector2 = body.get_meta("obstacle_size", Vector2(64, 18))
			if block_rect.intersects(Rect2(body.position - osize * 0.5, osize)):
				return true
	return false


func _place_block(at: Vector2) -> void:
	if deck[selected] <= 0 or game_over or waiting_start or stone_dialog \
			or transitioning or paused or _placement_blocked(at):
		if not game_over:
			sfx_denied.play()
		return
	var def: Dictionary = p.block_defs[selected]
	var body := StaticBody2D.new()
	body.add_to_group("world")
	body.add_to_group("placed_blocks")
	body.position = at
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = def.size
	shape.shape = rect
	body.add_child(shape)
	body.add_child(_make_sprite(def.size, def.color,
		def.get("friction", 1.0) < 1.0))
	body.set_meta("jump_mult", def.jump_mult)
	body.set_meta("friction", def.get("friction", 1.0))
	body.set_meta("is_fixed", false)
	body.set_meta("kind", selected)
	body.set_meta("size", def.size)
	body.set_meta("durability", def.get("durability", 9999.0))
	add_child(body)
	deck[selected] -= 1
	blocks_used += 1
	if deck[selected] == 0:
		overlay_label.text = "%s がなくなりました" % {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[selected]
		overlay_label.visible = true
		var tw := create_tween()
		tw.tween_interval(1.6)
		tw.tween_callback(func() -> void:
			if not game_over and not paused:
				overlay_label.visible = false)
	sfx_place.play()
	_log("block_placed", {"kind": selected, "x": at.x, "y": at.y,
		"remaining": deck.duplicate()})
	if auto_mode and player.is_on_floor() and standing_body != null:
		_auto_plan(standing_body)  # a new footing may shorten the route
	if deck.wide + deck.small + deck.high + deck.sturdy == 0:
		overlay_label.text = "ブロックがなくなりました\n%s でデッキ回復（次ループが短くなります）" % ("デッキ回復" if _is_touch() else "R")
		overlay_label.visible = true
		_update_hud("Deck empty. Press %s to reset (next loop gets shorter)." % ("デッキ回復" if _is_touch() else "R"))
		return
	_update_hud()


func _progression_distance(for_loop: int) -> float:
	return minf(p.loop_distance + p.loop_distance_step * for_loop,
		p.loop_distance_max)


func _deck_reset() -> void:
	if game_over or waiting_start or stone_dialog or transitioning or paused:
		return
	_auto_stop()
	# Sturdy is one per loop and does not come back on deck reset.
	var sturdy_left: int = deck.sturdy
	deck = deck_build.duplicate()
	deck.sturdy = mini(sturdy_left, deck_build.sturdy)
	# The current goal is already placed; the shorter distance applies
	# to the next loop, overriding stage progression there.
	pending_next_distance = p.reset_distance
	# Push the deadline back by about 10 seconds of rise, once per
	# loop; repeating recovery must not park the deadline forever.
	var pushed := false
	if not recovery_pushback_used:
		recovery_pushback_used = true
		pushed = true
		kill_y += minf(p.tower_rise_speed + p.tower_rise_step * (loop_index + carried_rise_loop), p.tower_rise_max) * 10.0
	_log("deck_reset", {"loop": loop_index,
		"pending_next_distance": pending_next_distance,
		"deadline_pushed": pushed})
	_update_hud("デッキ回復。次ループが短くなります" + ("（デッドライン押し戻し）" if pushed else ""))


func _random_deck() -> Dictionary:
	# Per-kind caps are abolished (only the deck_max total remains), so
	# each of the deck_total initial slots is drawn freely from the
	# three kinds. Sturdy/Keystone is abolished and never appears.
	var kinds := ["wide", "small", "high"]
	var build := {"wide": 0, "small": 0, "high": 0, "sturdy": 0}
	for i in p.deck_total:
		build[kinds[randi() % kinds.size()]] += 1
	return build


func _shop_discard(offer: String) -> String:
	# The block given up in a shop swap: first held kind other than
	# the offer, in Wide/Small/High/Sturdy order. Shown in the dialog.
	for k in ["wide", "small", "high", "sturdy"]:
		if k != offer and deck_build.get(k, 0) > 0:
			return k
	return ""


func _deadline_start_y() -> float:
	# Deadline start is drawn up by the deck's jump power: a Hop-heavy
	# deck leaves less thinking time at stage start. Applies to the
	# first loop too (deck_build carries over game over).
	var jump_power := 0.0
	for k in deck_build:
		jump_power += deck_build[k] * p.block_defs[k].jump_mult
	return current_platform_y + 300.0 - jump_power * p.deadline_jump_power_scale


func _deck_total() -> int:
	return deck_build.wide + deck_build.small + deck_build.high + deck_build.sturdy


func _stone_entry_count() -> int:
	# 4 height choices + (free accept / refuse / reroll while the free
	# offer is unresolved) + 3 purchase offers.
	if shop_phase:
		return (0 if free_done else 3) + shop_offers.size() + 1
	return 5  # 4 height choices + close (standard height)


func _set_dialog_nav_visible(value: bool) -> void:
	for b in dialog_nav_buttons:
		b.visible = value


func _open_stone_dialog() -> void:
	_auto_stop()
	stone_dialog = true
	_set_dialog_nav_visible(true)
	shop_phase = true
	stone_index = 0
	shop_offers = []
	var kinds := ["wide", "small", "high"]
	kinds.shuffle()
	shop_offers = kinds
	free_offer = kinds[randi() % kinds.size()]
	free_done = false
	swap_free = false
	confirm_offer = ""
	swap_offer = ""
	stone_stick_dir = 0
	sfx_loop.play()
	_refresh_stone_dialog()
	dialog_label.visible = true
	_log("stone_dialog", {"mp": mp})


func _refresh_stone_dialog() -> void:
	if confirm_offer != "":
		var names0 := {"wide": "Slip", "small": "Narrow", "high": "Hop"}
		var text0: String = "追加の確認 (%s を追加 MP%.0f)\n" % [names0[confirm_offer], p.shop_costs[confirm_offer]]
		text0 += ("> " if swap_index == 0 else "  ") + "追加する\n"
		text0 += ("> " if swap_index == 1 else "  ") + "キャンセル\n"
		dialog_label.text = text0
		return
	if swap_offer != "":
		var names := {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}
		var text2: String = "入れ替えるブロックを選択 (%s を%s)\n" % [names[swap_offer], "無料で追加" if swap_free else "追加"]
		var opts: Array = []
		for k in ["wide", "small", "high", "sturdy"]:
			if deck_build.get(k, 0) > 0:
				opts.append(k)
		opts.append("cancel")
		for i in opts.size():
			var label: String = "キャンセル" if opts[i] == "cancel" else "%s x%d を外す" % [names[opts[i]], deck_build[opts[i]]]
			text2 += ("> " if i == swap_index else "  ") + label + "\n"
		dialog_label.text = text2
		return
	if shop_phase:
		var names3 := {"wide": "Slip", "small": "Narrow", "high": "Hop"}
		var text := "ショップ  MP %.1f  (デッキ %d/%d)\n" % [mp, _deck_total(), p.deck_max]
		var idx := 0
		if not free_done:
			text += ("> " if idx == stone_index else "  ") + "無料で受け取る -> %s%s\n" % [names3[free_offer], " (上限のため交換)" if _deck_total() >= p.deck_max else ""]
			idx += 1
			text += ("> " if idx == stone_index else "  ") + "無料を拒否する\n"
			idx += 1
			text += ("> " if idx == stone_index else "  ") + "再抽選する (MP%.0f)\n" % p.shop_reroll_cost
			idx += 1
		for i in shop_offers.size():
			text += ("> " if idx + i == stone_index else "  ") + "購入 -> " + names3[shop_offers[i]] + " (MP%.0f)\n" % p.shop_costs[shop_offers[i]]
		text += ("> " if idx + shop_offers.size() == stone_index else "  ") + "閉じる\n"
		dialog_label.text = text
		return
	var base := _progression_distance(loop_index + 1)
	var lines := [
		"低く %.0fpx (MP6) 次ループ コンボ窓1.8倍・MP獲得1.5倍" % base,
		"標準 %.0fpx (MP0)" % minf(base + 60.0, 560.0),
		"高く %.0fpx (MP12)" % minf(base + 120.0, 560.0),
		"限界 560px (MP20)",
	]
	var text := "魔法石  MP %.1f  次のゴール高さを選択 (%s)\n" % [mp, "項目をタップ" if _is_touch() else "上下キー + Enter"]
	for i in 4:
		text += ("> " if i == stone_index else "  ") + lines[i] + "\n"
	text += ("> " if stone_index == 4 else "  ") + "閉じる（標準の高さで進む）\n"
	dialog_label.text = text


func _stone_choice(n: int) -> void:
	if confirm_offer != "":
		if swap_index == 0:
			mp -= p.shop_costs[confirm_offer]
			deck_build[confirm_offer] += 1
			_log("shop_add", {"offer": confirm_offer, "mp": mp})
		confirm_offer = ""
		_refresh_stone_dialog()
		return
	if swap_offer != "":
		var opts: Array = []
		for k in ["wide", "small", "high", "sturdy"]:
			if deck_build.get(k, 0) > 0:
				opts.append(k)
		opts.append("cancel")
		var pick: String = opts[clampi(swap_index, 0, opts.size() - 1)]
		if pick != "cancel":
			if not swap_free:
				mp -= p.shop_costs[swap_offer]
			deck_build[pick] -= 1
			deck_build[swap_offer] += 1
			_log("shop_swap", {"discard": pick, "offer": swap_offer,
				"free": swap_free, "mp": mp})
			if swap_free:
				free_done = true
		swap_offer = ""
		swap_free = false
		stone_index = mini(stone_index, _stone_entry_count() - 1)
		_refresh_stone_dialog()
		return
	if shop_phase:
		if n == _stone_entry_count():
			shop_phase = false
			stone_index = 1
			_refresh_stone_dialog()
			return
		var entry := n - 1  # 0-based shop entry
		if not free_done and entry < 3:
			if entry == 0:
				# Free offer: unconditional below the deck max; at the
				# max it becomes a swap, still with no MP charge.
				if _deck_total() < p.deck_max:
					deck_build[free_offer] += 1
					free_done = true
					_log("shop_free", {"offer": free_offer, "mp": mp})
					stone_index = mini(stone_index, _stone_entry_count() - 1)
				else:
					swap_offer = free_offer
					swap_free = true
					swap_index = 0
				_refresh_stone_dialog()
				return
			if entry == 1:
				free_done = true
				_log("shop_free_refuse", {"offer": free_offer, "mp": mp})
				stone_index = mini(stone_index, _stone_entry_count() - 1)
				_refresh_stone_dialog()
				return
			# Reroll the free offer for MP; always a different kind so
			# the reroll visibly does something.
			if mp < p.shop_reroll_cost:
				sfx_denied.play()
				dialog_label.text += "\nMP が足りません"
				return
			mp -= p.shop_reroll_cost
			var others := ["wide", "small", "high"]
			others.erase(free_offer)
			free_offer = others[randi() % others.size()]
			_log("shop_reroll", {"offer": free_offer, "mp": mp})
			_refresh_stone_dialog()
			return
		# Purchase: pay MP; below the deck max just an addition
		# confirmation, at the max a swap.
		var offer: String = shop_offers[entry - (0 if free_done else 3)]
		if mp < p.shop_costs[offer]:
			sfx_denied.play()
			dialog_label.text += "\nMP が足りません"
			return
		if _deck_total() < p.deck_max:
			# Below the deck max there is nothing to swap out: just an
			# addition confirmation (with cancel), no swap dialog.
			confirm_offer = offer
			swap_index = 0
			_refresh_stone_dialog()
			return
		swap_offer = offer
		swap_free = false
		swap_index = 0
		_refresh_stone_dialog()
		return
	if n == 5:
		n = 2  # close without choosing: standard height, no MP
	var costs := {1: 6.0, 2: 0.0, 3: 12.0, 4: 20.0}
	var adds := {1: 0.0, 2: 60.0, 3: 120.0, 4: 9999.0}
	if mp < costs[n]:
		sfx_denied.play()
		dialog_label.text += "\nMP が足りません"
		return
	mp -= costs[n]
	# The confirm press (Space / pad A) must not become a jump on resume.
	jump_held_prev = true
	low_bonus = n == 1
	pending_next_distance = minf(_progression_distance(loop_index + 1) + adds[n], 560.0)
	_log("stone_choice", {"choice": n, "mp": mp})
	stone_dialog = false
	_set_dialog_nav_visible(false)
	dialog_label.visible = false
	_complete_loop()


func _complete_loop() -> void:
	if transitioning:
		return
	sfx_loop.play()
	loop_index += 1
	var completed_distance := current_platform_y - target_platform.position.y
	total_height += completed_distance
	# Direction is fixed left to right: shift the world so the platform
	# the player stands on comes back to the bottom-left, and pan the
	# camera to the new framing (background rotation feel comes later).
	var delta := Vector2(-760.0, completed_distance)
	for c in get_children():
		if c.is_in_group("world"):
			c.position += delta
	player.position += delta
	kill_y += delta.y
	pad_cursor += delta
	current_platform_y = 0.0
	current_platform_x = -380.0
	loop_start_y = current_platform_y
	_log("loop_end", {
		"loop": loop_index - 1,
		"time_ms": Time.get_ticks_msec() - loop_start_msec,
		"blocks_used_total": blocks_used,
		"mp": mp, "best_combo": best_combo,
	})
	# Stage progression: distance and deadline speed grow each loop.
	# An E/R override set during the previous loop wins over progression.
	next_distance = pending_next_distance if pending_next_distance >= 0.0 \
		else _progression_distance(loop_index)
	pending_next_distance = -1.0
	# Refill deck each loop from the current build.
	deck = deck_build.duplicate()
	recovery_pushback_used = false
	pad_cursor = Vector2(player.position.x + 120.0, current_platform_y - 160.0)
	kill_y = _deadline_start_y()
	_spawn_target()
	loop_start_msec = Time.get_ticks_msec()
	# Camera pan: start from the pre-shift view, tween to new framing.
	transitioning = true
	camera.position = Vector2(0, -next_distance * 0.5 + 40.0) - delta
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(camera, "position",
		Vector2(0, -next_distance * 0.5 + 40.0), 0.8) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var zoom := _target_zoom()
	tween.tween_property(camera, "zoom", Vector2(zoom, zoom), 0.8) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.set_parallel(false)
	tween.tween_callback(func() -> void: transitioning = false)
	_update_hud("Loop %d reached." % loop_index)


func _save_ranking(height: float) -> Array:
	var scores: Array = []
	if FileAccess.file_exists("user://ranking.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://ranking.json"))
		if parsed is Array:
			scores = parsed
	scores.append(height)
	scores.sort()
	scores.reverse()
	scores = scores.slice(0, 10)
	var f := FileAccess.open("user://ranking.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(scores))
	return scores


func _game_over(reason: String) -> void:
	if game_over:
		return
	_auto_stop()
	game_over = true
	cumulative_mp += mp
	carried_rise_loop += loop_index
	sfx_game_over.play()
	var scores := _save_ranking(total_height - player.position.y)
	var rank_text := "\nランキング\n"
	for i in scores.size():
		rank_text += "%d. %.0f\n" % [i + 1, scores[i]]
	var carry_text := "累計MP %.0f（引き継ぎに100必要）" % cumulative_mp
	if cumulative_mp >= 100.0:
		carry_text += " 引き継ぎ可能"
	overlay_label.text = ("タイムクリア" if reason == "time_up" else ("本当のゲームオーバー" if cumulative_mp < 100.0 else "ゲームオーバー")) + "\n高度 %.0f  ループ %d\n%s\n%s で再開 / %s" % [total_height - player.position.y, loop_index, carry_text, "Jump" if _is_touch() else "Enter", "最初からボタンで最初から" if _is_touch() else "N で最初から"] + rank_text
	overlay_label.visible = true
	if fresh_button:
		fresh_button.visible = true
	_log("run_end", {
		"reason": reason,
		"height": total_height - player.position.y,
		"loops": loop_index,
		"jumps": jumps, "landings": landings,
		"best_combo": best_combo, "mp": mp, "cumulative_mp": cumulative_mp,
		"time_ms": Time.get_ticks_msec() - start_msec,
	})
	_update_hud("GAME OVER (%s). Height %.0f, loops %d. %s: retry." %
		[reason, total_height - player.position.y, loop_index, "Jump" if _is_touch() else "Enter"])


func _update_hud(note: String = "") -> void:
	if note != "":
		hud_note = note
		hud_note_until = Time.get_ticks_msec() + 4000
	elif Time.get_ticks_msec() > hud_note_until and not game_over:
		hud_note = ""
	hud.text = "Height %.0f   Loop %d   MP %.1f/%.0f   累計MP %.0f   Combo %d" % [
		total_height - player.position.y, loop_index, mp, p.mp_max, cumulative_mp, combo]
	if combo > 0 and combo_timer > 0.0:
		hud.text += " (%.1fs)" % combo_timer
	hud.text += "\n"
	hud.text += "Deck [1]Slip %d  [2]Narrow %d  [3]Hop %d   Selected: %s\n" % [
		deck.wide, deck.small, deck.high, {"wide": "Slip", "small": "Narrow", "high": "Hop"}.get(selected, selected)]
	hud.text += "Goal: %.0f px" % next_distance
	if pending_next_distance >= 0.0:
		hud.text += "   Next loop: %.0f px" % pending_next_distance
	# Seconds until the rising deadline reaches the player's height,
	# so the pressure is legible even while the line is off-screen.
	var rise: float = minf(p.tower_rise_speed + p.tower_rise_step * (loop_index + carried_rise_loop),
		p.tower_rise_max)
	hud.text += "   Time: %.0fs" % run_time_left
	hud.text += "   Deadline: %.0fs" % maxf((kill_y - player.position.y) / rise, 0.0)
	hud.text += "   Slider move, Jump, Tap place, Flick select" if _is_touch() else "   Move A/D, Jump Space, Click place, R デッキ回復, G オート"
	if hud_note != "":
		hud.text += "\n" + hud_note
	for kind in selector_buttons:
		var b: Button = selector_buttons[kind]
		b.text = {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[kind]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.modulate = Color(1.4, 1.4, 0.6) if kind == selected else Color(1, 1, 1, 0.75)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.2, 0.2, 0.3, 0.8)
		style.border_color = Color(1, 0.9, 0.2) if kind == selected else Color(0.5, 0.5, 0.5, 0.5)
		style.set_border_width_all(6 if kind == selected else 1)
		b.add_theme_stylebox_override("normal", style)
		var count: Label = selector_counts.get(kind)
		if count:
			count.text = "x%d" % deck[kind]
			count.modulate = Color(1, 0.45, 0.45) if deck[kind] <= 0 else Color(1, 1, 1)


func _snapped_mouse(screen_pos: Vector2 = Vector2.INF) -> Vector2:
	var m := get_global_mouse_position()
	if screen_pos != Vector2.INF:
		m = get_canvas_transform().affine_inverse() * screen_pos
	return m


func _manual_text() -> String:
	if DisplayServer.is_touchscreen_available():
		return "螺旋の塔 (build " + BUILD_TAG + ")\n\n移動: 左下のスライダー (指を離さず左右)\nジャンプ: 右下の Jump / 右下全体 (Space)\nブロック配置: 中央〜上をタップ\nブロック変更: 左右フリック / セレクターをタップ\nショップ/魔法石: 項目を直接タップ、または左の上下ボタン+Jumpで決定\nデッキ回復: デッキ回復 (R、デッドライン押し戻しは1ループ1回)\nポーズ: 右上の || (P)\nゲームオーバー後: Jump で再開（累計MP100でデッキ引き継ぎ）/ 最初からボタン\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。高度ランキングは端末に保存。"
	return "螺旋の塔 (build " + BUILD_TAG + ")\n\n移動: A/D / 左スティック・十字キー\nジャンプ: Space / A・B ボタン\nブロック配置: クリック / 右スティック + X\nブロック変更: 1-3 / L・R ボタン\nデッキ回復: R / Y・十字キー上（デッドライン押し戻しは1ループ1回）\nオート: G（経路を組んでから押すと、最適経路を自動で登る。操作で解除）\nポーズ: P・Esc / Start、全画面: Select、BGM: M\nゲームオーバー後: Enter で再開（累計MP100でデッキ引き継ぎ）/ N で最初から\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。高度ランキングは端末に保存。"


func _set_paused(value: bool) -> void:
	# Pause buys thinking time, but the panel hides the middle half of
	# the screen and no action (place / reset / lengthen / select) is
	# allowed while paused; otherwise it is free construction time.
	paused = value
	if bgm:
		bgm.stream_paused = paused
	overlay_label.text = _manual_text() + "\n\nポーズ中: %s で再開" % ("右上の ||" if _is_touch() else "P / Esc")
	overlay_label.visible = paused
	pause_panel.visible = paused
	if paused:
		pause_start_msec = Time.get_ticks_msec()
		ghost.visible = false
		_log("pause_start", {"loop": loop_index})
	else:
		# A jump key held through the pause must not fire on resume.
		jump_held_prev = true
		_log("pause_end", {"duration_ms": Time.get_ticks_msec() - pause_start_msec})


func _input(event: InputEvent) -> void:
	# BGM starts on the first real input: browsers block audio before a
	# user gesture, and the start screen guarantees one happens.
	if bgm_on and bgm and not paused and not bgm.playing and (
			(event is InputEventKey and event.pressed)
			or (event is InputEventMouseButton and event.pressed)
			or (event is InputEventScreenTouch and event.pressed)
			or (event is InputEventJoypadButton and event.pressed)):
		bgm.play()
	if event is InputEventJoypadMotion and event.axis == 7 and stone_dialog:
		var ddir := 0
		if event.axis_value > 0.6:
			ddir = 1
		elif event.axis_value < -0.6:
			ddir = -1
		if ddir != 0 and ddir != stone_stick_dir:
			if swap_offer != "" or confirm_offer != "":
				swap_index = clampi(swap_index + ddir, 0, 1 if confirm_offer != "" else 4)
			else:
				stone_index = (stone_index + ddir + _stone_entry_count()) % _stone_entry_count()
			_refresh_stone_dialog()
		stone_stick_dir = ddir
		return
	if event is InputEventJoypadMotion and stone_dialog and not paused \
			and event.axis == JOY_AXIS_LEFT_Y:
		var dir := 0
		if event.axis_value > 0.6:
			dir = 1
		elif event.axis_value < -0.6:
			dir = -1
		if dir != 0 and dir != stone_stick_dir:
			if swap_offer != "" or confirm_offer != "":
				swap_index = clampi(swap_index + dir, 0, 1 if confirm_offer != "" else 4)
			else:
				stone_index = (stone_index + dir + _stone_entry_count()) % _stone_entry_count()
			_refresh_stone_dialog()
		stone_stick_dir = dir
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			bgm_on = not bgm_on
			if bgm_on:
				bgm.play()
			else:
				bgm.stop()
			return
		if event.keycode == KEY_L:
			_download_log()
			return
		if event.keycode in [KEY_P, KEY_ESCAPE] and not waiting_start \
				and not game_over and not stone_dialog and not transitioning:
			_set_paused(not paused)
			return
		if paused:
			return
		if stone_dialog:
			if event.keycode == KEY_ESCAPE:
				if swap_offer != "" or confirm_offer != "":
					swap_offer = ""
					swap_free = false
					confirm_offer = ""
					_refresh_stone_dialog()
				elif shop_phase:
					_stone_choice(_stone_entry_count())  # close shop, open stone
				else:
					_stone_choice(2)  # close stone: standard height
				return
			match event.keycode:
				KEY_UP, KEY_W:
					if swap_offer != "" or confirm_offer != "":
						swap_index = maxi(swap_index - 1, 0)
					else:
						stone_index = (stone_index - 1 + _stone_entry_count()) % _stone_entry_count()
					_refresh_stone_dialog()
				KEY_DOWN, KEY_S:
					if swap_offer != "" or confirm_offer != "":
						swap_index = mini(swap_index + 1, 1 if confirm_offer != "" else 4)
					else:
						stone_index = (stone_index + 1) % _stone_entry_count()
					_refresh_stone_dialog()
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_stone_choice(stone_index + 1)
				KEY_1: _stone_choice(1)
				KEY_2: _stone_choice(2)
				KEY_3: _stone_choice(3)
				KEY_4: _stone_choice(4)
			return
		match event.keycode:
			KEY_1:
				if deck.wide > 0: selected = "wide"
			KEY_2:
				if deck.small > 0: selected = "small"
			KEY_3:
				if deck.high > 0: selected = "high"
			KEY_4:
				if deck.sturdy > 0: selected = "sturdy"
			KEY_R: _deck_reset()
			KEY_G:
				if not game_over and not stone_dialog and not waiting_start \
						and not paused and not transitioning:
					if auto_mode:
						_auto_stop("オート解除")
					else:
						_auto_start()
			KEY_N:
				if game_over:
					_fresh_start()
			KEY_ENTER, KEY_KP_ENTER:
				if waiting_start:
					waiting_start = false
					overlay_label.visible = false
				elif game_over:
					_start_run()
		_update_hud()
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_BACK:
			_toggle_fullscreen()
			return
		last_button = event.button_index
		_update_hud("pad button: %d" % event.button_index)
		if paused:
			if event.button_index == JOY_BUTTON_START:
				_set_paused(false)
			return
		if event.button_index == JOY_BUTTON_START and not waiting_start \
				and not game_over and not stone_dialog and not transitioning:
			_set_paused(true)
			return
		pad_cursor_active = true
		if stone_dialog:
			match event.button_index:
				JOY_BUTTON_DPAD_UP:
					if swap_offer != "" or confirm_offer != "":
						swap_index = maxi(swap_index - 1, 0)
					else:
						stone_index = (stone_index - 1 + _stone_entry_count()) % _stone_entry_count()
					_refresh_stone_dialog()
				JOY_BUTTON_DPAD_DOWN:
					if swap_offer != "" or confirm_offer != "":
						swap_index = mini(swap_index + 1, 1 if confirm_offer != "" else 4)
					else:
						stone_index = (stone_index + 1) % _stone_entry_count()
					_refresh_stone_dialog()
				JOY_BUTTON_A:
					_stone_choice(stone_index + 1)
				JOY_BUTTON_B:
					if swap_offer != "" or confirm_offer != "":
						swap_offer = ""
						swap_free = false
						confirm_offer = ""
						_refresh_stone_dialog()
					elif shop_phase:
						_stone_choice(_stone_entry_count())  # close shop, open stone
					else:
						_stone_choice(2)  # close stone: standard height
			return
		if waiting_start and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_START]:
			waiting_start = false
			overlay_label.visible = false
			jump_held_prev = true
			return
		if game_over and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_B,
				JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_START]:
			_start_run()
			return
		match event.button_index:
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_Y:
				_deck_reset()
			JOY_BUTTON_LEFT_SHOULDER:
				_cycle_selected(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				_cycle_selected(1)
			JOY_BUTTON_X:
				if not game_over:
					var at := pad_cursor  # player placement is free, no grid restriction
					if true:
						_place_block(at)
					else:
						sfx_denied.play()
		_update_hud()
	if event is InputEventScreenTouch:
		# A finger that went down on the pad is consumed whole: sliding
		# off the pad and releasing must not turn into a flick/placement.
		if not event.pressed and event.index == slider_index:
			slider_index = -1
			_set_slider(slider_origin)
		if not event.pressed and touch_consumed.has(event.index):
			touch_consumed.erase(event.index)
			if touch_jump_zone_indices.has(event.index):
				touch_jump_zone_indices.erase(event.index)
				touch_jump_zone = not touch_jump_zone_indices.is_empty()
				_refresh_touch_state()
			return
		# Full button area: exclusive, and works while paused too.
		if event.pressed and event.position.x < 180.0 \
				and event.position.y > 60.0 and event.position.y < 200.0:
			touch_consumed[event.index] = true
			_toggle_fullscreen()
			return
		if paused:
			return
		if event.pressed and stone_dialog:
			# Direct tap on a dialog line selects it. Text layout:
			# line 0 header, then options; shop and stone phases
			# each list their own entries, and confirm/swap
			# sub-dialogs list theirs.
			if event.position.x >= 320.0 and event.position.x <= 1140.0:
				var line_h := dialog_label.get_line_height()
				var text_line := int((event.position.y - 180.0) / line_h)
				if confirm_offer != "":
					if text_line >= 1 and text_line <= 2:
						swap_index = text_line - 1
						_stone_choice(0)
				elif swap_offer != "":
					var opt_count := 1  # cancel
					for k in ["wide", "small", "high", "sturdy"]:
						if deck_build.get(k, 0) > 0:
							opt_count += 1
					if text_line >= 1 and text_line <= opt_count:
						swap_index = text_line - 1
						_stone_choice(0)
				elif text_line >= 1 and text_line <= _stone_entry_count():
					# Both phases list their entries from line 1 under
					# a one-line header (shop entries, then heights).
					stone_index = text_line - 1
					_stone_choice(text_line)
			touch_consumed[event.index] = true
			return
		# Block selector: tap selects, never places/flicks.
		if event.pressed:
			var kind := _selector_kind_at(event.position)
			if kind != "":
				if deck.get(kind, 0) > 0:
					selected = kind
					_update_hud()
				touch_consumed[event.index] = true
				return
		# Whole pad zones are excluded from direct-touch placement, and
		# the bottom-right zone is Jump itself, not just a dead area:
		# touching anywhere there presses (and holding holds) Jump,
		# with the same Enter equivalents as the Jump button.
		var in_jump_zone: bool = event.position.y > 430.0 \
				and event.position.x > 940.0
		var on_pad: bool = in_jump_zone or (event.position.y > 430.0 \
				and event.position.x < 340.0) \
				or (event.position.x < 180.0 and event.position.y > 60.0 \
				and event.position.y < 200.0)
		for c in touch_centers:
			if event.position.distance_to(c) <= 90.0:
				on_pad = true
				break
		if event.pressed and event.position.y > 430.0 and event.position.x < 340.0:
			# One-axis analog slider: finger position relative to the
			# slider centre gives a linear left/right value; sliding
			# without lifting changes direction.
			slider_index = event.index
			_set_slider(event.position.x)
			touch_consumed[event.index] = true
			return
		if event.pressed and on_pad:
			touch_consumed[event.index] = true
			if in_jump_zone:
				if waiting_start:
					waiting_start = false
					overlay_label.visible = false
					jump_held_prev = true
				elif game_over:
					_start_run()
				elif stone_dialog:
					_stone_choice(stone_index + 1)
				touch_jump_zone_indices[event.index] = true
				touch_jump_zone = true
				_refresh_touch_state()
			return
		if game_over or stone_dialog or waiting_start:
			return
		if event.pressed:
			touch_starts[event.index] = event.position
		else:
			if not touch_starts.has(event.index):
				return
			var start: Vector2 = touch_starts[event.index]
			touch_starts.erase(event.index)
			if on_pad:
				return  # slid onto the pad: cancel, do not place/flick
			var dx: float = event.position.x - start.x
			if absf(dx) > 60.0:
				# Horizontal flick cycles block selection.
				_touch_cycle(1 if dx > 0.0 else -1)
			else:
				var at := _snapped_mouse(event.position)
				if true:
					_place_block(at)
				else:
					sfx_denied.play()
	if event is InputEventScreenDrag and event.index == slider_index:
		_set_slider(event.position.x)
	if event is InputEventMouseMotion and not paused:
		pad_cursor_active = false
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT and not game_over \
			and not paused and not stone_dialog and not waiting_start \
			and _selector_kind_at(event.position) == "" \
			and not (event.position.x < 180.0 \
			and event.position.y > 60.0 and event.position.y < 200.0):
		pad_cursor_active = false
		var at := _snapped_mouse(event.position)
		if true:
			_place_block(at)
		else:
			sfx_denied.play()


func _combo_fx(n: int) -> void:
	# Burst of voxel sparks + floating combo text; flashier as n grows.
	var count := mini(6 + n * 3, 42)
	for i in count:
		var spark := Polygon2D.new()
		var sz := 4.0 + minf(n, 10) * 0.8
		spark.polygon = PackedVector2Array([Vector2(-sz, -sz), Vector2(sz, -sz), Vector2(sz, sz), Vector2(-sz, sz)])
		spark.color = Color.from_hsv(fmod(0.08 + n * 0.06, 1.0), 0.85, 1.0, 0.95)
		spark.position = player.position + Vector2(randf_range(-14, 14), randf_range(-6, 14))
		add_child(spark)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(spark, "position", spark.position + Vector2(randf_range(-90, 90), randf_range(-140, -40)), 0.55)
		tw.tween_property(spark, "modulate:a", 0.0, 0.55)
		tw.chain().tween_callback(spark.queue_free)
	var label := Label.new()
	label.text = "%d COMBO" % n
	label.add_theme_font_size_override("font_size", 22 + mini(n, 10) * 3)
	label.add_theme_color_override("font_color", Color.from_hsv(fmod(0.08 + n * 0.06, 1.0), 0.7, 1.0))
	label.position = player.position + Vector2(-50, -90)
	add_child(label)
	var tw2 := create_tween()
	tw2.set_parallel(true)
	tw2.tween_property(label, "position:y", label.position.y - 60.0, 0.7)
	tw2.tween_property(label, "modulate:a", 0.0, 0.7)
	tw2.chain().tween_callback(label.queue_free)


# --- Auto mode (G): watch the assembled route clear itself ---
# The route is the cheapest chain of footings from the one stood on
# to the goal platform (Dijkstra over every footing: start, board
# blocks, placed blocks, goal), where an edge exists only if the
# player's own jump can make it: jump velocity x footing jump_mult
# x run-up bonus, same gravity / fall gravity / move speed.
# Control then feeds the same inputs a player has -- an analog
# left/right amount and a held jump -- so acceleration, braking,
# air control and jump height are the player's, not a teleport
# along the route. Manual move/jump input cancels auto.

func _body_size(b: Object) -> Vector2:
	if b.has_meta("size"):
		return b.get_meta("size")
	if b.has_meta("obstacle_size"):
		return b.get_meta("obstacle_size")
	if b.has_meta("kind"):
		return p.block_defs[b.get_meta("kind")].size
	return Vector2(p.platform_width, 24)


func _body_top(b: Object) -> float:
	return b.position.y - _body_size(b).y * 0.5


func _body_span(b: Object) -> Vector2:  # left, right
	var half := _body_size(b).x * 0.5
	return Vector2(b.position.x - half, b.position.x + half)


func _jump_airtime(rise: float, jump_mult: float, speed_frac: float) -> float:
	# Seconds from takeoff to coming back down to `rise` px above it,
	# or -1 if that height is unreachable at this run-up speed.
	var v: float = -p.jump_velocity * jump_mult \
		* (1.0 + p.runup_jump_bonus * clampf(speed_frac, 0.0, 1.0))
	var max_h: float = v * v / (2.0 * p.gravity)
	if rise > max_h:
		return -1.0
	var t_up: float = v / p.gravity
	var t_down: float = sqrt(2.0 * (max_h - rise) / (p.gravity * p.fall_gravity_mult))
	return t_up + t_down


func _auto_edge(a: Object, b: Object, obstacles: Array = [],
		from_x: float = INF) -> Dictionary:
	# Feasibility and cost of jumping from footing a to footing b,
	# with the takeoff / landing x the controller should aim for.
	# For the hop the character is about to make, from_x is the
	# character's own position: the search starts there, not at
	# the end of the footing stood on, and the landing is the tip
	# of b nearest the character, 14px inside it -- never b's
	# centre. Later hops start from the near edge of their footing
	# with the same 14px margin.
	var span_a := _body_span(a)
	var span_b := _body_span(b)
	var rise := _body_top(a) - _body_top(b)
	var jump_mult: float = a.get_meta("jump_mult", 1.0)
	# Run-up speed fraction the height alone demands (an 80px grid
	# step from a Narrow needs the run-up bonus; standing jump is
	# ~77px). Above 1.0 the step is simply not makeable.
	var frac_for_height := 0.0
	if rise > 0.0:
		var v_need := sqrt(2.0 * p.gravity * rise)
		frac_for_height = (v_need / (-p.jump_velocity * jump_mult) - 1.0) \
			/ p.runup_jump_bonus
		if frac_for_height > 1.0:
			return {}
	var takeoff: float
	var landing: float
	if is_finite(from_x):
		takeoff = from_x
		landing = span_b.x + 14.0 if b.position.x >= from_x \
			else span_b.y - 14.0
	elif span_b.x > span_a.y:  # b is to the right, with a gap
		takeoff = span_a.y - 14.0
		landing = span_b.x + 14.0
	elif span_b.y < span_a.x:  # b is to the left, with a gap
		takeoff = span_a.x + 14.0
		landing = span_b.y - 14.0
	else:  # spans overlap: jump more or less straight up/down
		takeoff = clampf(b.position.x, span_a.x + 8.0, span_a.y - 8.0)
		landing = clampf(takeoff, span_b.x + 8.0, span_b.y - 8.0)
	var dist := absf(landing - takeoff)
	var airtime := _jump_airtime(rise, jump_mult, 1.0)
	if airtime <= 0.0:
		return {}
	var need_speed := maxf(dist / airtime, frac_for_height * p.move_speed)
	if need_speed > p.move_speed:
		return {}
	# Reject hops whose arc passes through another footing: blocks
	# are solid, so the player would bonk the underside. Sample the
	# jump parabola (feet height) against the other footings.
	if not obstacles.is_empty() and dist > 1.0:
		var v: float = -p.jump_velocity * jump_mult \
			* (1.0 + p.runup_jump_bonus * clampf(need_speed / p.move_speed, 0.0, 1.0))
		for i in range(1, 12):
			var t := airtime * float(i) / 12.0
			var x := lerpf(takeoff, landing, float(i) / 12.0)
			var feet_y: float = _body_top(a) - (v * t - 0.5 * p.gravity * t * t) \
				if t <= v / p.gravity else _body_top(a) \
				- (v * v / (2.0 * p.gravity) \
				- 0.5 * p.gravity * p.fall_gravity_mult * pow(t - v / p.gravity, 2.0))
			for o in obstacles:
				if o == a or o == b or not is_instance_valid(o):
					continue
				var rect := Rect2(o.position - _body_size(o) * 0.5, _body_size(o))
				if rect.grow(8.0).has_point(Vector2(x, feet_y - 18.0)):
					return {}
	# Cost ~ time in the air plus a per-jump penalty, so the route
	# prefers few, comfortable hops over many marginal ones.
	var cost: float = airtime + dist / p.move_speed * 0.3 + 0.25
	return {"cost": cost, "takeoff": takeoff, "landing": landing,
		"need_speed": need_speed, "rise": rise}


func _auto_plan(from_body: Object) -> bool:
	# Dijkstra from from_body to the goal over all footings.
	if from_body == null or not is_instance_valid(from_body) \
			or not is_instance_valid(target_platform):
		return false
	var nodes: Array = []
	for b in get_tree().get_nodes_in_group("world"):
		if is_instance_valid(b) and b.has_meta("jump_mult"):
			nodes.append(b)
	if not nodes.has(from_body) or not nodes.has(target_platform):
		return false
	var dist := {from_body: 0.0}
	var prev := {}
	var done := {}
	while true:
		var cur: Object = null
		var best := INF
		for b in nodes:
			if not done.has(b) and dist.get(b, INF) < best:
				best = dist[b]
				cur = b
		if cur == null or cur == target_platform:
			break
		done[cur] = true
		for b in nodes:
			if b == cur or done.has(b):
				continue
			if cur == from_body and b == auto_prev_body:
				continue  # do not go straight back to the previous footing
			var edge := _auto_edge(cur, b, nodes,
				player.position.x if cur == from_body else INF)
			if edge.is_empty():
				continue
			var nd: float = dist[cur] + edge.cost
			if nd < dist.get(b, INF):
				dist[b] = nd
				prev[b] = cur
	var goal_node: Object = target_platform
	if not dist.has(target_platform):
		var best_score := -INF
		for b in dist:
			if b == from_body:
				continue
			var score: float = b.position.x - b.position.y
			if score > best_score:
				best_score = score
				goal_node = b
		if goal_node == from_body:
			return false
	var route: Array = []
	var node: Object = goal_node
	while node != null:
		route.push_front(node)
		node = prev.get(node, null)
	if route.size() < 2 or route[0] != from_body:
		return false
	auto_route = route
	auto_hop = 1
	auto_failures = 0
	_auto_setup_hop()
	return true


func _auto_setup_hop() -> void:
	auto_source = auto_route[auto_hop - 1]
	var target: Object = auto_route[auto_hop]
	var edge := _auto_edge(auto_source, target, [],
		player.position.x if auto_hop == 1 else INF)
	if edge.is_empty():
		_auto_stop("オート: 経路が途切れました")
		return
	auto_takeoff_x = edge.takeoff
	auto_landing_x = edge.landing
	auto_need_speed = edge.need_speed
	auto_dir_sign = signf(auto_landing_x - auto_takeoff_x)
	if auto_dir_sign == 0.0:
		auto_dir_sign = signf(auto_landing_x - player.position.x)
	if auto_dir_sign == 0.0:
		auto_dir_sign = 1.0
	auto_phase = "position"
	auto_phase_time = 0.0
	auto_jump_held = false


func _auto_start() -> void:
	auto_prev_body = null  # a fresh start has no previous footing
	if not player.is_on_floor() or standing_body == null:
		_update_hud("オート: 足場の上で G を押してください")
		return
	if standing_body == target_platform:
		return
	if _auto_plan(standing_body) and auto_route.size() >= 2:
		auto_mode = true
		_log("auto_start", {"hops": auto_route.size() - 1})
		_update_hud("オート: %d ジャンプの経路 (G / 操作で解除)" % (auto_route.size() - 1))
	else:
		_log("auto_no_route", {})
		_update_hud("オート: 行ける足場がありません")


func _auto_stop(note: String = "") -> void:
	if auto_mode:
		_log("auto_stop", {"note": note})
	auto_mode = false
	auto_route = []
	auto_phase = ""
	auto_jump_held = false
	auto_prev_body = null
	if note != "":
		_update_hud(note)


func _auto_control(delta: float, grounded: bool) -> float:
	# Returns the analog left/right input for this frame, and sets
	# jump_buffer / auto_jump_held when it is time to jump.
	auto_phase_time += delta
	if auto_hop >= auto_route.size() \
			or not is_instance_valid(auto_route[auto_hop]) \
			or not is_instance_valid(auto_source):
		# A footing vanished (Hop collapses under the jump itself,
		# durability breaks): mid-air, keep steering for the landing
		# x and replan on landing; grounded, replan from here.
		if not grounded and auto_hop < auto_route.size():
			auto_phase = "air"
			if player.velocity.y > -80.0:
				auto_jump_held = false
			var desired_vx0 := clampf((auto_landing_x - player.position.x) / 0.35,
				-p.move_speed, p.move_speed)
			return clampf(desired_vx0 / p.move_speed, -1.0, 1.0)
		if grounded and standing_body != null and standing_body != auto_source \
				and is_instance_valid(auto_source):
			auto_prev_body = auto_source
		if grounded and standing_body != null and standing_body != target_platform \
				and _auto_plan(standing_body):
			return 0.0
		_auto_stop("オート: 経路が途切れました")
		return 0.0
	var target: Object = auto_route[auto_hop]
	if grounded and auto_phase == "air":
		# Landed somewhere: next hop, retry, or replan.
		auto_jump_held = false
		if standing_body == target:
			if target == target_platform:
				_auto_stop()
				return 0.0
			auto_prev_body = auto_source
			if _auto_plan(standing_body):
				return 0.0
			_auto_stop("オート: 経路が途切れました")
			return 0.0
		if standing_body == auto_source:
			auto_failures += 1
			if auto_failures >= 3:
				_auto_stop("オート: このジャンプが決まりませんでした")
				return 0.0
			_auto_setup_hop()
			return 0.0
		# Landed on an unintended footing: the footing just left is
		# still the previous one, so the replan must not go straight
		# back to it either.
		auto_prev_body = auto_source
		if standing_body != null and standing_body != target_platform \
				and _auto_plan(standing_body):
			return 0.0
		_auto_stop("オート: 経路が途切れました")
		return 0.0
	if not grounded:
		# Airborne (jumped, or walked off): steer for the landing x
		# with the same air control a player has.
		auto_phase = "air"
		if player.velocity.y > -80.0:
			auto_jump_held = false  # past the rise; no jump cut now
		var desired_vx := clampf((auto_landing_x - player.position.x) / 0.35,
			-p.move_speed, p.move_speed)
		return clampf(desired_vx / p.move_speed, -1.0, 1.0)
	if standing_body != auto_source:
		# Slipped onto another footing without jumping: replan,
		# with the footing just left as the previous one.
		auto_prev_body = auto_source
		if standing_body != null and standing_body != target_platform \
				and _auto_plan(standing_body):
			return 0.0
		_auto_stop("オート: 経路が途切れました")
		return 0.0
	var span := _body_span(auto_source)
	if auto_phase == "position":
		# Get to the run-up start: far enough back from the takeoff
		# point to reach the needed speed with the player's accel
		# (and this footing's friction), inside the footing.
		var friction: float = auto_source.get_meta("friction", 1.0)
		var runup_len := clampf(auto_need_speed * auto_need_speed \
			/ (2.0 * p.accel * maxf(friction, 0.05)) + 40.0, 40.0, 160.0)
		var start_x := clampf(auto_takeoff_x - auto_dir_sign * runup_len,
			span.x + 8.0, span.y - 8.0)
		var dx := start_x - player.position.x
		if absf(dx) < 10.0 or auto_phase_time > 1.5:
			auto_phase = "run"
			auto_phase_time = 0.0
			return 0.0
		# Walk there, easing off so braking does not overshoot.
		var desired := clampf(dx / 0.25, -p.move_speed, p.move_speed)
		return clampf(desired / p.move_speed, -1.0, 1.0)
	# Run phase: build speed toward the takeoff point and jump at
	# it (or at the footing's edge, whichever comes first). A slow
	# hop just walks to the takeoff point and jumps from there.
	var past_takeoff := (player.position.x - auto_takeoff_x) * auto_dir_sign >= -28.0
	var at_edge := (auto_dir_sign > 0.0 and player.position.x > span.y - 28.0) \
		or (auto_dir_sign < 0.0 and player.position.x < span.x + 28.0)
	var fast_enough := player.velocity.x * auto_dir_sign >= auto_need_speed * 0.92
	if (past_takeoff and (fast_enough or auto_need_speed < 70.0)) or at_edge \
			or auto_phase_time > 2.0:
		jump_buffer = p.jump_buffer_time
		auto_jump_held = true  # held jump: full height, no jump cut
		auto_phase = "air"
		auto_phase_time = 0.0
		return auto_dir_sign
	if auto_need_speed < 70.0:
		var dx2 := auto_takeoff_x - player.position.x
		return clampf(dx2 / 0.25 / p.move_speed, -1.0, 1.0)
	return auto_dir_sign


func _physics_process(delta: float) -> void:
	if game_over or transitioning or stone_dialog or waiting_start or paused:
		return
	var grounded := player.is_on_floor()
	if grounded:
		coyote = p.coyote_time
		if not was_grounded and not ignore_next_landing:
			landings += 1
			if air_peak_fall > 220.0:
				sfx_land.pitch_scale = clampf(air_peak_fall / 620.0, 0.8, 1.35)
				sfx_land.volume_db = clampf(-8.0 + air_peak_fall / 90.0, -8.0, 2.0)
				sfx_land.play()
			air_peak_fall = 0.0
			if combo > 0:
				combo_timer = p.combo_window * (1.8 if low_bonus else 1.0)
			_log("landing", {"combo": combo})
		ignore_next_landing = false
		standing_jump_mult = 1.0
		standing_friction = 1.0
		standing_body = null
		for i in player.get_slide_collision_count():
			# Only the surface actually stood on counts; a block beside
			# or above the player must not overwrite standing state.
			if player.get_slide_collision(i).get_normal().y > -0.7:
				continue
			var col := player.get_slide_collision(i).get_collider()
			if col and col.has_meta("jump_mult"):
				standing_jump_mult = col.get_meta("jump_mult")
				standing_friction = col.get_meta("friction", 1.0)
				standing_body = col
			if col == target_platform and not stone_dialog:
				_open_stone_dialog()
	else:
		coyote -= delta
		air_peak_fall = maxf(air_peak_fall, player.velocity.y)
	was_grounded = grounded
	if grounded and standing_body and is_instance_valid(standing_body) \
			and standing_body.has_meta("durability"):
		var dur: float = standing_body.get_meta("durability") - delta
		standing_body.set_meta("durability", dur)
		if dur <= 0.0:
			_log("block_broke", {"kind": standing_body.get_meta("kind", "")})
			standing_body.queue_free()
			standing_body = null
		if standing_body and standing_body.get_meta("kind", "") == "sturdy" and combo > 0:
			_log("combo_end", {"combo": combo, "reason": "sturdy"})
			combo = 0
			combo_timer = 0.0
			combo_body_jumps.clear()
	# Blink warning runs only while stood on (durability only
	# counts down then); stepping off restores full opacity so a
	# half-blinked block does not stay faded.
	for b in get_tree().get_nodes_in_group("placed_blocks"):
		var warn: bool = b == standing_body and grounded \
				and float(b.get_meta("durability", 9999.0)) < 1.0
		for c in b.get_children():
			if c is Sprite2D:
				c.modulate.a = (0.3 if int(Time.get_ticks_msec() / 120) % 2 == 0 else 1.0) if warn else 1.0
	# Combo is for consecutive jumps: pausing on a platform (placing
	# blocks, thinking) longer than the window ends it. Without this the
	# exponential gain accumulates across a whole run (852 MP in one
	# playtest run against an E cost of 12).
	if grounded and combo > 0 and combo_timer > 0.0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			_log("combo_end", {"combo": combo, "reason": "timeout"})
			combo = 0
			combo_timer = 0.0
			combo_body_jumps.clear()

	pad_jump_held = Input.is_joy_button_pressed(0, JOY_BUTTON_A) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_B)
	var jump_held := touch_jump or Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W) \
			or Input.is_key_pressed(KEY_UP) or pad_jump_held
	if jump_held and not jump_held_prev:
		jump_buffer = p.jump_buffer_time
		if combo >= 1 and standing_body and combo_body_jumps.get(standing_body.get_instance_id(), 0) < p.same_body_combo_limit:
			_combo_fx(combo + 1)
	else:
		jump_buffer -= delta
	jump_held_prev = jump_held

	var lt := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > 0.5
	var rt := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.5
	if lt and not trigger_prev:
		_cycle_selected(-1)
	if rt and not trigger_prev_r:
		_cycle_selected(1)
	trigger_prev = lt
	trigger_prev_r = rt
	var axis := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var manual_move := touch_dir != 0.0 \
		or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) \
		or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT) \
		or absf(axis) > 0.2
	if auto_mode and (manual_move or jump_held):
		_auto_stop("オート解除")
	var dir := touch_dir
	if auto_mode:
		# Same input a player gives: analog left/right amount,
		# plus jump_buffer / auto_jump_held set by the controller.
		dir = _auto_control(delta, grounded)
	else:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			dir -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			dir += 1.0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
			dir -= 1.0
		elif Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
			dir += 1.0
		if absf(axis) > 0.2:
			dir = clampf(signf(axis) * (absf(axis) - 0.2) / 0.8, -1.0, 1.0)
	dir = clampf(dir, -1.0, 1.0)
	var rate: float = p.accel if dir != 0.0 else p.decel
	if dir == 0.0:
		# Braking penalty: the faster you run, the harder it is to stop.
		rate *= lerpf(1.0, p.brake_penalty, clampf(absf(player.velocity.x) / p.move_speed, 0.0, 1.0))
	if grounded:
		rate *= standing_friction
	else:
		rate *= p.air_control
	player.velocity.x = move_toward(player.velocity.x, dir * p.move_speed, rate * delta)

	var grav: float = p.gravity * (p.fall_gravity_mult if player.velocity.y > 0.0 else 1.0)
	player.velocity.y = minf(player.velocity.y + grav * delta, p.max_fall_speed)

	if jump_buffer > 0.0 and coyote > 0.0:
		var runup: float = 1.0 + p.runup_jump_bonus * clampf(absf(player.velocity.x) / p.move_speed, 0.0, 1.0)
		player.velocity.y = p.jump_velocity * standing_jump_mult * runup
		# High blocks collapse after the first jump from them, so a
		# deck full of High cannot be reused as a permanent staircase.
		if standing_body and is_instance_valid(standing_body) \
				and standing_body.get_meta("kind", "") == "high":
			standing_body.queue_free()
			_log("high_collapsed", {})
		jump_buffer = 0.0
		coyote = 0.0
		# At most same_body_combo_limit credited jumps per footing in
		# one combo. Counting per footing (not just consecutive jumps)
		# also stops alternating between two footings to farm MP.
		if combo == 0:
			combo_body_jumps.clear()
		var body_id: int = standing_body.get_instance_id() \
			if standing_body and is_instance_valid(standing_body) else 0
		var body_jumps: int = combo_body_jumps.get(body_id, 0) + 1
		combo_body_jumps[body_id] = body_jumps
		var combo_ok: bool = body_jumps <= p.same_body_combo_limit
		if combo_ok:
			combo += 1
		combo_timer = 0.0
		best_combo = maxi(best_combo, combo)
		jumps += 1
		var gain: float = p.mp_base * pow(p.combo_growth, combo - 1) * (1.5 if low_bonus else 1.0) if combo_ok else 0.0
		gain = minf(gain, maxf(p.mp_max - mp, 0.0))
		mp += gain
		sfx_jump.pitch_scale = 1.0 + minf(combo, 12) * 0.12
		sfx_jump.play()
		pass
		_log("jump", {"combo": combo, "mp_gain": gain, "mp": mp})
		_update_hud()
	if not (touch_jump or Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W) \
			or Input.is_key_pressed(KEY_UP) or pad_jump_held or auto_jump_held) \
			and player.velocity.y < p.jump_velocity * p.jump_cut_mult:
		player.velocity.y = p.jump_velocity * p.jump_cut_mult

	player.move_and_slide()
	_animate_player(delta, grounded)
	player.position.x = clampf(player.position.x, -580.0, 580.0)

	# Tower pressure: the deadline line rises toward the player.
	# Standing on a platform does not stop it; once it reaches the
	# player's height the run ends, grounded or not. Falling below
	# the line is the same crossing.
	run_time_left -= delta
	if run_time_left <= 0.0:
		run_time_left = 0.0
		_game_over("time_up")
		return
	var rise: float = minf(p.tower_rise_speed + p.tower_rise_step * (loop_index + carried_rise_loop),
		p.tower_rise_max)
	kill_y -= rise * (0.5 if low_bonus else 1.0) * delta
	camera.position = Vector2(0, current_platform_y - next_distance * 0.5 + 40.0)  # one-screen loop framing
	var zoom := _target_zoom()
	camera.zoom = Vector2(zoom, zoom)
	if player.position.y > kill_y:
		_game_over("tower")
	_update_hud()

	# Ghost preview of selected block.
	var def: Dictionary = p.block_defs[selected]
	if ghost.texture == null or ghost.get_meta("kind", "") != selected:
		ghost.texture = _make_texture(def.size, def.color, Color.WHITE,
			def.get("friction", 1.0) < 1.0)
		ghost.set_meta("kind", selected)
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.2:
		pad_cursor_active = true
		var scaled := stick.normalized() * minf((stick.length() - 0.2) / 0.8, 1.0)
		pad_cursor += scaled * 520.0 * delta
	if pad_cursor_active:
		pad_cursor.x = clampf(pad_cursor.x, -600.0, 600.0)
		pad_cursor.y = clampf(pad_cursor.y, current_platform_y - 640.0, current_platform_y + 120.0)
	# Keep the pad preview after the stick is released; RB places where
	# the ghost is. Mouse motion hands the preview back to the mouse.
	ghost.position = pad_cursor if pad_cursor_active else _snapped_mouse()
	# Always show the cursor; tint red when placement would be refused
	# (out of range, player clearance, or empty deck) instead of hiding it.
	ghost.visible = not game_over and not _is_touch()
	var placeable: bool = deck[selected] > 0 and not _placement_blocked(ghost.position)
	ghost.modulate = Color(1, 1, 1, 0.45) if placeable \
		else Color(1, 0.35, 0.35, 0.55)
	queue_redraw()


func _animate_player(delta: float, grounded: bool) -> void:
	anim_time += delta
	if absf(player.velocity.x) > 20.0:
		facing = signf(player.velocity.x)
	player_sprite.flip_h = false
	player_sprite.scale = Vector2(0.5, 0.5)
	if not grounded:
		var frames: Array = char_frames.jump_west if facing < 0.0 else char_frames.jump_east
		var idx := clampi(int((player.velocity.y + 500.0) / 1000.0 * 8.0), 0, 7)
		player_sprite.texture = frames[idx]
	elif absf(player.velocity.x) > 30.0:
		var frames2: Array = char_frames.run_west if facing < 0.0 else char_frames.run_east
		player_sprite.texture = frames2[int(anim_time * 12.0) % 6]
	else:
		player_sprite.texture = char_frames.idle[int(anim_time * 4.0) % 4]


func _draw() -> void:
	# Tower wall background: flat monotonous bricks, scrolling
	# horizontally with the player as if wrapping around the tower.
	var cam := get_viewport().get_camera_2d()
	var origin := cam.global_position if cam else Vector2.ZERO
	var scroll := player.position.x * 0.35
	var bw := 128.0
	var bh := 64.0
	for row in range(-1, 17):
		var y := origin.y - 360.0 + row * bh
		var offset := (bw * 0.5 if row % 2 == 0 else 0.0) - fmod(scroll, bw)
		for col in range(-1, 16):
			var x := origin.x - 640.0 + col * bw + offset
			var shade := 0.20 + 0.015 * float((row * 7 + col * 3) % 3)
			draw_rect(Rect2(x, y, bw - 4, bh - 4), Color(shade, shade * 0.92, shade * 1.3))
	# Deadline line (drawn where it actually kills) and target marker.
	draw_line(Vector2(-640, kill_y), Vector2(640, kill_y),
		Color(0.9, 0.3, 0.3, 0.7), 3.0)
	if is_instance_valid(target_platform):
		var t := target_platform.position
		draw_line(Vector2(-640, t.y), Vector2(640, t.y),
			Color(0.3, 0.9, 0.9, 0.25), 2.0)
	# Auto route as one stroke through the remaining footings, so
	# the assembled path reads as a single line being traced.
	if auto_mode and auto_route.size() > 1:
		var pts := PackedVector2Array()
		pts.append(player.position)
		for i in range(auto_hop, auto_route.size()):
			var a: Object = auto_route[i - 1]
			var b: Object = auto_route[i]
			if is_instance_valid(a) and is_instance_valid(b):
				var edge := _auto_edge(a, b, [],
					player.position.x if i == auto_hop else INF)
				if not edge.is_empty():
					if i > auto_hop:
						pts.append(Vector2(edge.takeoff, _body_top(a) - 6.0))
					pts.append(Vector2(edge.landing, _body_top(b) - 6.0))
		if pts.size() > 1:
			draw_polyline(pts, Color(1.0, 0.85, 0.3, 0.85), 4.0)
			for pt in pts:
				draw_circle(pt, 5.0, Color(1.0, 0.85, 0.3, 0.9))
