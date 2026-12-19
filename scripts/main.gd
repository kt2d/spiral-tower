extends Node2D

# Spiral Tower MVP.
# Core validation: place blocks from a finite deck, jump between fixed
# platforms, manage loop distance (tower speed) with MP and deck resets.
# Everything is built in code; sprites are generated textures so the
# project has no binary assets. Replace _make_sprite() textures with
# real art later without touching logic.

const ParamsScript := preload("res://scripts/params.gd")

var p = ParamsScript.new()

var player: CharacterBody2D
var player_sprite: Sprite2D
var camera: Camera2D
var hud: Label
var selector_buttons := {}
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
var stone_index := 1
var swap_offer := ""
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
	_log("session_start", {})


func _open_log() -> void:
	log_file = FileAccess.open("user://playtest.jsonl", FileAccess.WRITE)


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
	char_frames = {
		"idle": _make_char_frame(0, 0, 0, 0),
		"run1": _make_char_frame(6, 0, 3, 1),
		"run2": _make_char_frame(0, 6, -3, 1),
		"jump": _make_char_frame(5, 2, -5, 0),
		"fall": _make_char_frame(1, 4, 5, 0),
	}
	player_sprite = Sprite2D.new()
	player_sprite.texture = char_frames.idle
	player_sprite.position = Vector2(0, -4)
	player_sprite.scale = Vector2(0.72, 0.72)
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
	# Block selector: four icons bottom-centre, tap/click to select.
	var kinds := ["wide", "small", "high", "sturdy"]
	for i in kinds.size():
		var kind: String = kinds[i]
		var b := Button.new()
		b.text = {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[kind]
		b.position = Vector2(440 + i * 110, 560)
		b.size = Vector2(100, 56)
		b.pressed.connect(func() -> void:
			if deck.get(kind, 0) > 0:
				selected = kind
				_update_hud())
		layer.add_child(b)
		selector_buttons[kind] = b
		var icon := TextureRect.new()
		icon.texture = _make_texture(Vector2(56, 20), p.block_defs[kind].color, p.block_defs[kind].color.darkened(0.45), kind == "wide")
		icon.position = Vector2(440 + i * 110 + 22, 560 + 34)
		icon.size = Vector2(56, 20)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(icon)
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
	# Track each side/button separately so releasing one of two held
	# buttons does not cancel the other (multi-touch).
	touch_dir = (1.0 if touch_right else 0.0) - (1.0 if touch_left else 0.0)
	touch_jump = touch_jump_x or touch_jump_y or touch_jump_zone


func _touch_button(text: String, center: Vector2, on_down: Callable,
		on_up: Callable, arrow := Vector2.ZERO, radius := 42.0) -> void:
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
	touch_centers.append(center)
	var layer := CanvasLayer.new()
	layer.add_child(b)
	add_child(layer)


func _touch_cycle(step: int) -> void:
	if paused or stone_dialog or game_over:
		return
	var order := ["wide", "small", "high", "sturdy"]
	for _i in 4:
		selected = order[(order.find(selected) + step + 4) % 4]
		if deck.get(selected, 0) > 0:
			break
	_update_hud()


func _build_touch() -> void:
	if not DisplayServer.is_touchscreen_available():
		return
	# Standard pad layout, mirroring the controller mapping:
	# d-pad left, A/B/X/Y diamond right (Y top, X left, B right,
	# A bottom), L/R shoulders, Select/Start/+Loop bottom centre.
	_touch_button("", Vector2(155, 500),
		func() -> void:
			if stone_dialog:
				if swap_offer != "":
					swap_index = maxi(swap_index - 1, 0)
				else:
					stone_index = (stone_index + 6) % 7
				_refresh_stone_dialog(),
		func() -> void: pass, Vector2.UP)
	_touch_button("", Vector2(70, 585),
		func() -> void:
			touch_left = true
			_refresh_touch_state(),
		func() -> void:
			touch_left = false
			_refresh_touch_state(), Vector2.LEFT)
	_touch_button("", Vector2(240, 585),
		func() -> void:
			touch_right = true
			_refresh_touch_state(),
		func() -> void:
			touch_right = false
			_refresh_touch_state(), Vector2.RIGHT)
	_touch_button("", Vector2(155, 670),
		func() -> void:
			if stone_dialog:
				if swap_offer != "":
					swap_index = mini(swap_index + 1, 4)
				else:
					stone_index = (stone_index + 1) % 7
				_refresh_stone_dialog(),
		func() -> void: pass, Vector2.DOWN)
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
	_touch_button("Select\nReset", Vector2(520, 670),
		func() -> void: _deck_reset(),
		func() -> void: pass)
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
	var at := Vector2(snappedf(base.x, p.grid), snappedf(base.y, p.grid))
	if at.distance_to(player.position) <= p.place_range:
		_place_block(at)
	else:
		sfx_denied.play()


func _start_run() -> void:
	for c in get_children():
		if c.is_in_group("world"):
			c.queue_free()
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
	total_height = 0.0
	run_time_left = p.run_time_limit
	transitioning = false
	stone_dialog = false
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
	next_distance = p.loop_distance
	pending_next_distance = -1.0
	current_platform_y = 0.0
	current_platform_x = -380.0
	player.position = Vector2(current_platform_x, -40)
	pad_cursor = player.position + Vector2(120, -160)
	player.velocity = Vector2.ZERO
	kill_y = 260.0
	start_msec = Time.get_ticks_msec()
	_spawn_platform(Vector2(current_platform_x, 0.0), true)
	_spawn_target()
	loop_start_y = current_platform_y
	loop_start_msec = Time.get_ticks_msec()
	_log("run_start", {"distance": next_distance})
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
	if not is_start:
		var stone := _make_sprite(Vector2(28, 40), Color(0.55, 0.85, 1.0))
		stone.position = Vector2(0, -32)
		body.add_child(stone)
	add_child(body)
	return body


func _spawn_target() -> void:
	target_platform = _spawn_platform(Vector2(380.0, current_platform_y - next_distance), false)
	_spawn_obstacles()


func _spawn_obstacles() -> void:
	# Bouldering board: random blocks between start and goal, more as
	# loops progress. Positions are jittered inside their grid cell.
	# No thinning: deck blocks can be placed anywhere within
	# place_range and may overlap these, so the board alone cannot
	# make a loop impossible. (The old check treated these blocks as
	# stepping stones within 260px -- jump height is ~77px -- and
	# halved the count on most loops, removing the very footholds a
	# route would need.)
	var count := mini(2 + loop_index, 10)
	var cells: Array = []
	for gx in range(-4, 5):
		for gy in range(1, 6):
			cells.append(Vector2(gx * 90.0, current_platform_y - gy * next_distance / 6.0))
	cells.shuffle()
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
		add_child(body)
	# Log the board so a playtest log can reconstruct the route.
	var obstacle_log: Array = []
	for pos in placed:
		obstacle_log.append([pos.x, pos.y])
	_log("loop_start", {
		"loop": loop_index,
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
	if at.x < start_right + p.grid or at.x > goal_left - p.grid:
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
	if deck.wide + deck.small + deck.high + deck.sturdy == 0:
		overlay_label.text = "ブロックがなくなりました\n%s でデッキリセット（次ループが短くなります）" % ("Select/Reset" if _is_touch() else "R")
		overlay_label.visible = true
		_update_hud("Deck empty. Press %s to reset (next loop gets shorter)." % ("Select/Reset" if _is_touch() else "R"))
		return
	_update_hud()


func _progression_distance(for_loop: int) -> float:
	return minf(p.loop_distance + p.loop_distance_step * for_loop,
		p.loop_distance_max)


func _deck_reset() -> void:
	if game_over or waiting_start or stone_dialog or transitioning or paused:
		return
	# Sturdy is one per loop and does not come back on deck reset.
	var sturdy_left: int = deck.sturdy
	deck = deck_build.duplicate()
	deck.sturdy = mini(sturdy_left, deck_build.sturdy)
	# The current goal is already placed; the shorter distance applies
	# to the next loop, overriding stage progression there.
	pending_next_distance = p.reset_distance
	_log("deck_reset", {"loop": loop_index,
		"pending_next_distance": pending_next_distance})
	_update_hud("Deck reset. Next loop is shorter (score sacrificed).")


func _random_deck() -> Dictionary:
	# Draw deck_total slots from the Wide/Small/High capped pool;
	# Sturdy is not in the initial pool (shop only).
	var caps := {"wide": p.deck_wide, "small": p.deck_small, "high": p.deck_high}
	var pool: Array = []
	for k in caps:
		for i in caps[k]:
			pool.append(k)
	pool.shuffle()
	var build := {"wide": 0, "small": 0, "high": 0, "sturdy": 0}
	for i in mini(p.deck_total, pool.size()):
		build[pool[i]] += 1
	return build


func _shop_discard(offer: String) -> String:
	# The block given up in a shop swap: first held kind other than
	# the offer, in Wide/Small/High/Sturdy order. Shown in the dialog.
	for k in ["wide", "small", "high", "sturdy"]:
		if k != offer and deck_build.get(k, 0) > 0:
			return k
	return ""


func _open_stone_dialog() -> void:
	stone_dialog = true
	stone_index = 1
	shop_offers = []
	var kinds := ["wide", "small", "high"]
	kinds.shuffle()
	shop_offers = kinds
	stone_stick_dir = 0
	sfx_loop.play()
	_refresh_stone_dialog()
	dialog_label.visible = true
	_log("stone_dialog", {"mp": mp})


func _refresh_stone_dialog() -> void:
	if swap_offer != "":
		var names := {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}
		var text2: String = "入れ替えるブロックを選択 (%s を追加)\n" % names[swap_offer]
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
	var base := _progression_distance(loop_index + 1)
	var lines := [
		"低く %.0fpx (MP6) 次ループ コンボ窓1.8倍・MP獲得1.5倍" % base,
		"標準 %.0fpx (MP0)" % minf(base + 60.0, 560.0),
		"高く %.0fpx (MP12)" % minf(base + 120.0, 560.0),
		"限界 560px (MP20)",
	]
	var text := "魔法石  MP %.1f  次のゴール高さを選択 (%s)\n" % [mp, "十字キー上下 + Jump" if _is_touch() else "上下キー + Enter"]
	for i in 4:
		text += ("> " if i == stone_index else "  ") + lines[i] + "\n"
	text += "ショップ: 追加\n"
	for i in shop_offers.size():
		text += ("> " if 4 + i == stone_index else "  ") + "追加 -> " \
			+ {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[shop_offers[i]] + " (MP%.0f)\n" % p.shop_costs[shop_offers[i]]
	dialog_label.text = text


func _stone_choice(n: int) -> void:
	if swap_offer != "":
		var opts: Array = []
		for k in ["wide", "small", "high", "sturdy"]:
			if deck_build.get(k, 0) > 0:
				opts.append(k)
		opts.append("cancel")
		var pick: String = opts[clampi(swap_index, 0, opts.size() - 1)]
		if pick != "cancel":
			mp -= p.shop_costs[swap_offer]
			deck_build[pick] -= 1
			deck_build[swap_offer] += 1
			_log("shop_swap", {"discard": pick, "offer": swap_offer, "mp": mp})
		swap_offer = ""
		_refresh_stone_dialog()
		return
	if n >= 5:
		# Shop: discard one held block, pay MP, swap in the offer.
		var offer0: String = shop_offers[n - 5]
		if mp < p.shop_costs[offer0]:
			sfx_denied.play()
			dialog_label.text += "\nMP が足りません"
			return
		var offer: String = shop_offers[n - 5]
		var total: int = deck_build.wide + deck_build.small + deck_build.high + deck_build.sturdy
		if total >= p.deck_max:
			sfx_denied.play()
			dialog_label.text += "\nデッキは最大数です"
			return
		swap_offer = offer
		swap_index = 0
		_refresh_stone_dialog()
		return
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
	pad_cursor = Vector2(player.position.x + 120.0, current_platform_y - 160.0)
	kill_y = current_platform_y + 300.0
	_spawn_target()
	loop_start_msec = Time.get_ticks_msec()
	# Camera pan: start from the pre-shift view, tween to new framing.
	transitioning = true
	camera.position = Vector2(0, -next_distance * 0.5 + 40.0) - delta
	var tween := create_tween()
	tween.tween_property(camera, "position",
		Vector2(0, -next_distance * 0.5 + 40.0), 0.8) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func() -> void: transitioning = false)
	_update_hud("Loop %d reached." % loop_index)


func _game_over(reason: String) -> void:
	if game_over:
		return
	game_over = true
	sfx_game_over.play()
	overlay_label.text = "ゲームオーバー\n高度 %.0f  ループ %d\n%s で再開" % [total_height - player.position.y, loop_index, "Jump" if _is_touch() else "Enter"]
	overlay_label.visible = true
	_log("run_end", {
		"reason": reason,
		"height": total_height - player.position.y,
		"loops": loop_index,
		"jumps": jumps, "landings": landings,
		"best_combo": best_combo, "mp": mp,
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
	hud.text = "Height %.0f   Loop %d   MP %.1f/%.0f   Combo %d" % [
		total_height - player.position.y, loop_index, mp, p.mp_max, combo]
	if combo > 0 and combo_timer > 0.0:
		hud.text += " (%.1fs)" % combo_timer
	hud.text += "\n"
	hud.text += "Deck [1]Slip %d  [2]Narrow %d  [3]Hop %d  [4]Keystone %d   Selected: %s\n" % [
		deck.wide, deck.small, deck.high, deck.sturdy, {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[selected]]
	hud.text += "Goal: %.0f px" % next_distance
	if pending_next_distance >= 0.0:
		hud.text += "   Next loop: %.0f px" % pending_next_distance
	# Seconds until the rising deadline reaches the player's height,
	# so the pressure is legible even while the line is off-screen.
	var rise: float = minf(p.tower_rise_speed + p.tower_rise_step * loop_index,
		p.tower_rise_max)
	hud.text += "   Time: %.0fs" % run_time_left
	hud.text += "   Deadline: %.0fs" % maxf((kill_y - player.position.y) / rise, 0.0)
	hud.text += "   D-pad move, Jump, Tap place, Flick select, Reset" if _is_touch() else "   Move A/D, Jump Space, Click place, R reset deck"
	if hud_note != "":
		hud.text += "\n" + hud_note
	for kind in selector_buttons:
		var b: Button = selector_buttons[kind]
		b.text = "%s x%d" % [{"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[kind], deck[kind]]
		b.modulate = Color(1.4, 1.4, 0.6) if kind == selected else Color(1, 1, 1, 0.75)


func _snapped_mouse(screen_pos: Vector2 = Vector2.INF) -> Vector2:
	var m := get_global_mouse_position()
	if screen_pos != Vector2.INF:
		m = get_canvas_transform().affine_inverse() * screen_pos
	return Vector2(snappedf(m.x, p.grid), snappedf(m.y, p.grid))


func _manual_text() -> String:
	if DisplayServer.is_touchscreen_available():
		return "螺旋の塔\n\n移動: 左の十字キー (A/D)\nジャンプ: 右下の Jump / 右下全体 (Space)\nブロック配置: 中央〜上をタップ\nブロック変更: 左右フリック (1-4)\nデッキリセット: Select/Reset (R)\nポーズ: 右上の || (P)\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。"
	return "螺旋の塔\n\n移動: A/D / 左スティック・十字キー\nジャンプ: Space / A・B ボタン\nブロック配置: クリック / 右スティック + X\nブロック変更: 1-4 / L・R ボタン\nデッキリセット: R / Y・十字キー上\nポーズ: P・Esc / Start\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。"


func _set_paused(value: bool) -> void:
	# Pause buys thinking time, but the panel hides the middle half of
	# the screen and no action (place / reset / lengthen / select) is
	# allowed while paused; otherwise it is free construction time.
	paused = value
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
	if event is InputEventJoypadMotion and event.axis == 7 and stone_dialog:
		var ddir := 0
		if event.axis_value > 0.6:
			ddir = 1
		elif event.axis_value < -0.6:
			ddir = -1
		if ddir != 0 and ddir != stone_stick_dir:
			stone_index = (stone_index + ddir + 7) % 7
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
			stone_index = (stone_index + dir + 7) % 7
			_refresh_stone_dialog()
		stone_stick_dir = dir
		return
	if event is InputEventKey and event.pressed and not event.echo:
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
			match event.keycode:
				KEY_UP, KEY_W:
					if swap_offer != "":
						swap_index = maxi(swap_index - 1, 0)
					else:
						stone_index = (stone_index + 6) % 7
					_refresh_stone_dialog()
				KEY_DOWN, KEY_S:
					if swap_offer != "":
						swap_index = mini(swap_index + 1, 4)
					else:
						stone_index = (stone_index + 1) % 7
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
			KEY_ENTER, KEY_KP_ENTER:
				if waiting_start:
					waiting_start = false
					overlay_label.visible = false
				elif game_over:
					_start_run()
		_update_hud()
	if event is InputEventJoypadButton and event.pressed:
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
					if swap_offer != "":
						swap_index = maxi(swap_index - 1, 0)
					else:
						stone_index = (stone_index + 6) % 7
					_refresh_stone_dialog()
				JOY_BUTTON_DPAD_DOWN:
					if swap_offer != "":
						swap_index = mini(swap_index + 1, 4)
					else:
						stone_index = (stone_index + 1) % 7
					_refresh_stone_dialog()
				JOY_BUTTON_A:
					_stone_choice(stone_index + 1)
				JOY_BUTTON_B:
					_stone_choice(2)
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
				selected = {"wide": "sturdy", "sturdy": "high", "high": "small", "small": "wide"}[selected]
			JOY_BUTTON_RIGHT_SHOULDER:
				selected = {"wide": "small", "small": "high", "high": "sturdy", "sturdy": "wide"}[selected]
			JOY_BUTTON_X:
				if not game_over:
					var at := Vector2(snappedf(pad_cursor.x, p.grid), snappedf(pad_cursor.y, p.grid))
					if at.distance_to(player.position) <= p.place_range:
						_place_block(at)
					else:
						sfx_denied.play()
		_update_hud()
	if event is InputEventScreenTouch:
		# A finger that went down on the pad is consumed whole: sliding
		# off the pad and releasing must not turn into a flick/placement.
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
		# Block selector: tap selects, never places/flicks.
		if event.pressed:
			var kind := _selector_kind_at(event.position)
			if kind != "":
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
				if at.distance_to(player.position) <= p.place_range:
					_place_block(at)
				else:
					sfx_denied.play()
	if event is InputEventMouseMotion and not paused:
		pad_cursor_active = false
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT and not game_over \
			and not paused and _selector_kind_at(event.position) == "" \
			and not (event.position.x < 180.0 \
			and event.position.y > 60.0 and event.position.y < 200.0):
		pad_cursor_active = false
		var at := _snapped_mouse(event.position)
		if at.distance_to(player.position) <= p.place_range:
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
		selected = {"wide": "sturdy", "sturdy": "high", "high": "small", "small": "wide"}[selected]
		_update_hud()
	if rt and not trigger_prev_r:
		selected = {"wide": "small", "small": "high", "high": "sturdy", "sturdy": "wide"}[selected]
		_update_hud()
	trigger_prev = lt
	trigger_prev_r = rt
	var dir := touch_dir
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir += 1.0
	if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
		dir -= 1.0
	elif Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
		dir += 1.0
	var axis := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	if absf(axis) > 0.2:
		dir = clampf(signf(axis) * (absf(axis) - 0.2) / 0.8, -1.0, 1.0)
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
			or Input.is_key_pressed(KEY_UP) or pad_jump_held) \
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
	var rise: float = minf(p.tower_rise_speed + p.tower_rise_step * loop_index,
		p.tower_rise_max)
	kill_y -= rise * (0.5 if low_bonus else 1.0) * delta
	camera.position = Vector2(0, current_platform_y - next_distance * 0.5 + 40.0)  # one-screen loop framing
	# Zoom out as loops progress: character looks smaller, tower taller.
	var zoom := lerpf(1.25, 0.8, clampf(float(loop_index) / 10.0, 0.0, 1.0))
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
	ghost.position = Vector2(snappedf(pad_cursor.x, p.grid), snappedf(pad_cursor.y, p.grid)) \
		if pad_cursor_active else _snapped_mouse()
	# Always show the cursor; tint red when placement would be refused
	# (out of range, player clearance, or empty deck) instead of hiding it.
	ghost.visible = not game_over and not _is_touch()
	var placeable: bool = deck[selected] > 0 and not _placement_blocked(ghost.position) \
		and ghost.position.distance_to(player.position) <= p.place_range
	ghost.modulate = Color(1, 1, 1, 0.45) if placeable \
		else Color(1, 0.35, 0.35, 0.55)
	queue_redraw()


func _animate_player(delta: float, grounded: bool) -> void:
	anim_time += delta
	if absf(player.velocity.x) > 20.0:
		facing = signf(player.velocity.x)
	player_sprite.flip_h = facing < 0.0
	var squash := Vector2.ONE
	if not grounded:
		player_sprite.texture = char_frames.jump if player.velocity.y < 0.0 else char_frames.fall
		var stretch := clampf(absf(player.velocity.y) / 900.0, 0.0, 0.22)
		squash = Vector2(1.0 - stretch * 0.6, 1.0 + stretch)
	elif absf(player.velocity.x) > 30.0:
		var phase := int(anim_time * 10.0) % 2
		player_sprite.texture = char_frames.run1 if phase == 0 else char_frames.run2
		squash = Vector2(1.0, 1.0 + sin(anim_time * 20.0) * 0.04)
	else:
		player_sprite.texture = char_frames.idle
		squash = Vector2(1.0, 1.0 + sin(anim_time * 3.0) * 0.03)
	# 0.72 is the character's base scale (smaller against the stage);
	# squash is relative to it, not a replacement for it.
	player_sprite.scale = squash * 0.72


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
	# Placement range around the player (important without a cursor).
	draw_arc(player.position, p.place_range, 0.0, TAU, 64,
		Color(1, 1, 1, 0.18), 2.0)
	# Deadline line (drawn where it actually kills) and target marker.
	draw_line(Vector2(-640, kill_y), Vector2(640, kill_y),
		Color(0.9, 0.3, 0.3, 0.7), 3.0)
	if is_instance_valid(target_platform):
		var t := target_platform.position
		draw_line(Vector2(-640, t.y), Vector2(640, t.y),
			Color(0.3, 0.9, 0.9, 0.25), 2.0)
