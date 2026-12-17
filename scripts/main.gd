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
var ghost: Sprite2D

var deck := {}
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
var log_file: FileAccess
var pad_cursor := Vector2(120, -160)
var pad_cursor_active := false
var transitioning := false
var stone_dialog := false
var stone_index := 1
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
	overlay_label.position = Vector2(340, 240)
	overlay_label.add_theme_font_size_override("font_size", 40)
	overlay_label.text = "螺旋の塔\nEnter で開始"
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
	var cloth := Color(0.90, 0.45, 0.25)
	var pants := Color(0.25, 0.35, 0.70)
	var hair := Color(0.30, 0.20, 0.12)
	var rects := [
		[Rect2i(12 + lean, 2, 12, 12), skin],
		[Rect2i(12 + lean, 0, 12, 5), hair],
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
	rect.size = Vector2(28, 36)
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


func _start_run() -> void:
	for c in get_children():
		if c.is_in_group("world"):
			c.queue_free()
	deck = {"wide": p.deck_wide, "small": p.deck_small, "high": p.deck_high, "sturdy": p.deck_sturdy}
	mp = 0.0
	combo = 0
	combo_timer = 0.0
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
	var size := Vector2(p.platform_width, 24)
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
	_log("loop_start", {
		"loop": loop_index,
		"distance": next_distance,
		"deck": deck.duplicate(),
	})


func _placement_blocked(at: Vector2) -> bool:
	# Keep a clear space around the player so a block can never trap them.
	var def: Dictionary = p.block_defs[selected]
	var block_rect := Rect2(at - def.size * 0.5, def.size)
	var player_rect := Rect2(player.position - Vector2(14, 18), Vector2(28, 36))
	return block_rect.intersects(player_rect.grow(p.player_clearance))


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
		overlay_label.text = "%s がなくなりました" % selected.capitalize()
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
		overlay_label.text = "ブロックがなくなりました\nR でデッキリセット（次ループが短くなります）"
		overlay_label.visible = true
		_update_hud("Deck empty. Press R to reset (next loop gets shorter).")
		return
	_update_hud()


func _progression_distance(for_loop: int) -> float:
	return minf(p.loop_distance + p.loop_distance_step * for_loop,
		p.loop_distance_max)


func _deck_reset() -> void:
	if game_over or waiting_start or stone_dialog or transitioning or paused:
		return
	# Sturdy is one per loop and does not come back on deck reset.
	deck = {"wide": p.deck_wide, "small": p.deck_small, "high": p.deck_high, "sturdy": deck.sturdy}
	# The current goal is already placed; the shorter distance applies
	# to the next loop, overriding stage progression there.
	pending_next_distance = p.reset_distance
	_log("deck_reset", {"loop": loop_index,
		"pending_next_distance": pending_next_distance})
	_update_hud("Deck reset. Next loop is shorter (score sacrificed).")


func _lengthen_loop() -> void:
	if mp < p.mp_speed_cost or game_over or waiting_start or stone_dialog \
			or transitioning or paused:
		return
	var base: float = pending_next_distance if pending_next_distance >= 0.0 \
		else _progression_distance(loop_index + 1)
	# Cap at the one-screen maximum; do not spend MP past the cap.
	var lengthened := minf(base + p.mp_speed_step, p.loop_distance_max)
	if lengthened <= base:
		_update_hud("Next loop is already at the one-screen maximum.")
		return
	mp -= p.mp_speed_cost
	pending_next_distance = lengthened
	_log("speed_up", {"pending_next_distance": pending_next_distance})
	_update_hud("Next loop lengthened to %.0f px." % pending_next_distance)


func _open_stone_dialog() -> void:
	stone_dialog = true
	stone_index = 1
	sfx_loop.play()
	_refresh_stone_dialog()
	dialog_label.visible = true
	_log("stone_dialog", {"mp": mp})


func _refresh_stone_dialog() -> void:
	var base := _progression_distance(loop_index + 1)
	var lines := [
		"低く %.0fpx (MP6) 次ループ コンボ窓1.8倍・MP獲得1.5倍" % base,
		"標準 %.0fpx (MP0)" % minf(base + 60.0, 560.0),
		"高く %.0fpx (MP12)" % minf(base + 120.0, 560.0),
		"限界 560px (MP20)",
	]
	var text := "魔法石  MP %.1f  次のゴール高さを選択 (上下キー + Enter)\n" % mp
	for i in 4:
		text += ("> " if i == stone_index else "  ") + lines[i] + "\n"
	dialog_label.text = text


func _stone_choice(n: int) -> void:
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
	# Leftover blocks convert to MP: efficient construction is rewarded.
	var leftover: int = deck.wide + deck.small + deck.high + deck.sturdy
	if leftover > 0:
		mp = minf(mp + leftover * 1.0, p.mp_max)
		_log("leftover_bonus", {"blocks": leftover, "mp": mp})
	# Refill deck each loop.
	deck = {"wide": p.deck_wide, "small": p.deck_small, "high": p.deck_high, "sturdy": p.deck_sturdy}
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
	_update_hud("Loop %d reached. E: spend MP to lengthen next loop." % loop_index)


func _game_over(reason: String) -> void:
	if game_over:
		return
	game_over = true
	sfx_game_over.play()
	overlay_label.text = "ゲームオーバー\n高度 %.0f  ループ %d\nEnter で再開" % [total_height - player.position.y, loop_index]
	overlay_label.visible = true
	_log("run_end", {
		"reason": reason,
		"height": total_height - player.position.y,
		"loops": loop_index,
		"jumps": jumps, "landings": landings,
		"best_combo": best_combo, "mp": mp,
		"time_ms": Time.get_ticks_msec() - start_msec,
	})
	_update_hud("GAME OVER (%s). Height %.0f, loops %d. Enter: retry." %
		[reason, total_height - player.position.y, loop_index])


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
	hud.text += "Deck [1]Wide %d  [2]Small %d  [3]High %d  [4]Sturdy %d   Selected: %s\n" % [
		deck.wide, deck.small, deck.high, deck.sturdy, selected]
	hud.text += "Goal: %.0f px" % next_distance
	if pending_next_distance >= 0.0:
		hud.text += "   Next loop: %.0f px" % pending_next_distance
	# Seconds until the rising deadline reaches the player's height,
	# so the pressure is legible even while the line is off-screen.
	var rise: float = minf(p.tower_rise_speed + p.tower_rise_step * loop_index,
		p.tower_rise_max)
	hud.text += "   Time: %.0fs" % run_time_left
	hud.text += "   Deadline: %.0fs" % maxf((kill_y - player.position.y) / rise, 0.0)
	hud.text += "   Move A/D, Jump Space, Click place, R reset deck, E lengthen"
	if hud_note != "":
		hud.text += "\n" + hud_note


func _snapped_mouse(screen_pos: Vector2 = Vector2.INF) -> Vector2:
	var m := get_global_mouse_position()
	if screen_pos != Vector2.INF:
		m = get_canvas_transform().affine_inverse() * screen_pos
	return Vector2(snappedf(m.x, p.grid), snappedf(m.y, p.grid))


func _set_paused(value: bool) -> void:
	# Pause buys thinking time, but the panel hides the middle half of
	# the screen and no action (place / reset / lengthen / select) is
	# allowed while paused; otherwise it is free construction time.
	paused = value
	overlay_label.text = "ポーズ\nP / Esc で再開"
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
					stone_index = (stone_index + 3) % 4
					_refresh_stone_dialog()
				KEY_DOWN, KEY_S:
					stone_index = (stone_index + 1) % 4
					_refresh_stone_dialog()
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_stone_choice(stone_index + 1)
				KEY_1: _stone_choice(1)
				KEY_2: _stone_choice(2)
				KEY_3: _stone_choice(3)
				KEY_4: _stone_choice(4)
			return
		match event.keycode:
			KEY_1: selected = "wide"
			KEY_2: selected = "small"
			KEY_3: selected = "high"
			KEY_4: selected = "sturdy"
			KEY_R: _deck_reset()
			KEY_E: _lengthen_loop()
			KEY_ENTER, KEY_KP_ENTER:
				if waiting_start:
					waiting_start = false
					overlay_label.visible = false
				elif game_over:
					_start_run()
		_update_hud()
	if event is InputEventJoypadButton and event.pressed:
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
					stone_index = (stone_index + 3) % 4
					_refresh_stone_dialog()
				JOY_BUTTON_DPAD_DOWN:
					stone_index = (stone_index + 1) % 4
					_refresh_stone_dialog()
				JOY_BUTTON_A, JOY_BUTTON_START:
					_stone_choice(stone_index + 1)
			return
		if waiting_start and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_START]:
			waiting_start = false
			overlay_label.visible = false
			jump_held_prev = true
			return
		match event.button_index:
			JOY_BUTTON_X:
				selected = {"wide": "small", "small": "high", "high": "sturdy", "sturdy": "wide"}[selected]
			JOY_BUTTON_Y:
				selected = {"wide": "sturdy", "sturdy": "high", "high": "small", "small": "wide"}[selected]
			JOY_BUTTON_LEFT_SHOULDER:
				_lengthen_loop()
			JOY_BUTTON_RIGHT_SHOULDER:
				if not game_over:
					var at := Vector2(snappedf(pad_cursor.x, p.grid), snappedf(pad_cursor.y, p.grid))
					if at.distance_to(player.position) <= p.place_range:
						_place_block(at)
					else:
						sfx_denied.play()
			JOY_BUTTON_B:
				_deck_reset()
			JOY_BUTTON_START:
				if game_over:
					_start_run()
		_update_hud()
	if event is InputEventMouseMotion and not paused:
		pad_cursor_active = false
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT and not game_over \
			and not paused:
		pad_cursor_active = false
		var at := _snapped_mouse(event.position)
		if at.distance_to(player.position) <= p.place_range:
			_place_block(at)
		else:
			sfx_denied.play()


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

	pad_jump_held = Input.is_joy_button_pressed(0, JOY_BUTTON_A) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP)
	var jump_held := Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W) \
			or Input.is_key_pressed(KEY_UP) or pad_jump_held
	if jump_held and not jump_held_prev:
		jump_buffer = p.jump_buffer_time
	else:
		jump_buffer -= delta
	jump_held_prev = jump_held

	var dir := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir += 1.0
	if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
		dir -= 1.0
	if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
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
		combo += 1
		combo_timer = 0.0
		best_combo = maxi(best_combo, combo)
		jumps += 1
		var gain: float = p.mp_base * pow(p.combo_growth, combo - 1) * (1.5 if low_bonus else 1.0)
		gain = minf(gain, maxf(p.mp_max - mp, 0.0))
		mp += gain
		sfx_jump.play()
		_log("jump", {"combo": combo, "mp_gain": gain, "mp": mp})
		_update_hud()
	if not (Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W) \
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
	ghost.visible = not game_over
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
	player_sprite.scale = squash


func _draw() -> void:
	# Deadline line (drawn where it actually kills) and target marker.
	draw_line(Vector2(-640, kill_y), Vector2(640, kill_y),
		Color(0.9, 0.3, 0.3, 0.7), 3.0)
	if is_instance_valid(target_platform):
		var t := target_platform.position
		draw_line(Vector2(-640, t.y), Vector2(640, t.y),
			Color(0.3, 0.9, 0.9, 0.25), 2.0)
