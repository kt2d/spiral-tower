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
const BUILD_TAG := "2026-12-26i"

var p = ParamsScript.new()

var player: CharacterBody2D
var player_sprite: Sprite2D
var camera: Camera2D
var hud: Label
var debug_hud_visible := false
var play_hud_layer: CanvasLayer
var hud_height_label: Label
var hud_height_fill: ColorRect
var hud_time_label: Label
var hud_time_fill: ColorRect
var hud_mp_label: Label
var hud_combo_label: Label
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
var stone_index := 1
var swap_offer := ""
var free_offer := ""
var seed_overridden := false
var carried_rise_loop := 0
var carried_loops := 0  # loops counted across restarts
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
var pause_dim: ColorRect
var pause_panel: TextureRect
var pause_title_button: Button
var pause_banner: TextureRect
var title_rect: TextureRect
var dialog_panel: TextureRect
var dialog_banner: TextureRect
var dialog_icons: Array[TextureRect] = []
var gameover_panel: TextureRect
var gameover_banner: TextureRect
var time_clear_bg: TextureRect
var result_show_at_msec := 0
var pending_name_entry := false
var gameover_rank_label: Label
var gameover_hint_label: Label
var gameover_divider: ColorRect
var menu_layer: CanvasLayer
var menu_index := 0
var deck_select_layer: CanvasLayer
var deck_select_open := false
var deck_select_index := 0
var custom_deck_build := {}
var custom_deck_draft := {}
var deck_row_count_labels: Array = []
var deck_row_highlight_panels: Array = []
var deck_total_label: Label
const DECK_EDIT_KEYS := ["wide", "small", "high"]
var deck_preset_buttons: Array = []
var deck_minus_buttons: Array = []
var deck_plus_buttons: Array = []
var deck_confirm_button: Button
var deck_close_button: Button
const RANK_CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"
var last_rank_name := "AAA"
var last_rank_index := -1
var name_entry_open := false
var name_entry_layer: CanvasLayer
var name_entry_slot := 0
var name_entry_chars := [0, 0, 0]
var name_slot_labels: Array = []
var name_slot_highlights: Array = []
var name_up_buttons: Array = []
var name_down_buttons: Array = []
var name_confirm_button: Button
var ranking_layer: CanvasLayer
var ranking_open := false
var ranking_list_label: Label
var ranking_rank_labels: Array = []
var ranking_name_labels: Array = []
var ranking_score_labels: Array = []
var ranking_close_button: Button
var menu_buttons: Array = []
var menu_help := false
var deadline_sprite: Sprite2D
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
var sfx_bonk: AudioStreamPlayer
var was_on_ceiling := false
var bgm: AudioStreamPlayer
var bgm_on := true
var swap_abxy := false
var options_layer: CanvasLayer
var options_open := false
var options_bgm_button: Button
var options_swap_button: Button
var options_close_button: Button
var options_index := 0
var air_peak_fall := 0.0
var ignore_next_landing := false  # spawn settling is not a landing  # fastest fall this airborne stretch, for landing sound

const VIEW_W := 1280.0
const VIEW_H := 720.0


func _ready() -> void:
	var font := load("res://assets/spiral_tower_font.fnt") as Font
	if font:
		var theme := Theme.new()
		theme.default_font = font
		theme.default_font_size = 16
		get_tree().root.theme = theme
	randomize()
	_apply_seed_override()
	_open_log()
	_build_background()
	_build_player()
	_build_hud()
	dialog_panel = TextureRect.new()
	dialog_panel.texture = load("res://assets/dialog-panel.png")
	dialog_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dialog_panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dialog_panel.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dialog_panel.position = Vector2(190, 90)
	dialog_panel.size = Vector2(900, 540)
	dialog_panel.visible = false
	dialog_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dpl := CanvasLayer.new()
	dpl.layer = 1
	dialog_banner = TextureRect.new()
	dialog_banner.texture = load("res://assets/banner-shop.png")
	dialog_banner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dialog_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dialog_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dialog_banner.position = Vector2(460, 158)
	dialog_banner.size = Vector2(360, 82)
	dialog_banner.visible = false
	dialog_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dpl.add_child(dialog_panel)
	dpl.add_child(dialog_banner)
	add_child(dpl)
	gameover_panel = TextureRect.new()
	gameover_panel.texture = load("res://assets/gameover-panel.png")
	gameover_panel.position = Vector2(280, 170)
	gameover_panel.size = Vector2(720, 376)
	gameover_panel.stretch_mode = TextureRect.STRETCH_SCALE
	gameover_panel.visible = false
	gameover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gpl := CanvasLayer.new()
	gpl.layer = 1
	time_clear_bg = TextureRect.new()
	time_clear_bg.texture = load("res://assets/time-clear-bg.jpg")
	time_clear_bg.position = Vector2(0, 0)
	time_clear_bg.size = Vector2(1280, 720)
	time_clear_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	time_clear_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	time_clear_bg.visible = false
	time_clear_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpl.add_child(time_clear_bg)
	gpl.add_child(gameover_panel)
	gameover_banner = TextureRect.new()
	gameover_banner.texture = load("res://assets/banner-gameover.png")
	gameover_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gameover_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gameover_banner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	gameover_banner.position = Vector2(460, 162)
	gameover_banner.size = Vector2(360, 72)
	gameover_banner.visible = false
	gameover_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gpl.add_child(gameover_banner)
	add_child(gpl)
	dialog_label = Label.new()
	dialog_label.position = Vector2(326, 238)
	dialog_label.size = Vector2(628, 286)
	dialog_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog_label.add_theme_font_size_override("font_size", 20)
	dialog_label.visible = false
	var dl := CanvasLayer.new()
	dl.layer = 2
	dl.add_child(dialog_label)
	for i in 5:
		var ic := TextureRect.new()
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size = Vector2(56, 20)
		ic.visible = false
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dl.add_child(ic)
		dialog_icons.append(ic)
	add_child(dl)
	title_rect = TextureRect.new()
	title_rect.texture = load("res://assets/title.png")
	title_rect.size = Vector2(VIEW_W, VIEW_H)
	title_rect.stretch_mode = TextureRect.STRETCH_SCALE
	title_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_rect.modulate = Color.WHITE
	var tl := CanvasLayer.new()
	tl.layer = 2
	tl.add_child(title_rect)
	add_child(tl)
	overlay_label = Label.new()
	overlay_label.position = Vector2(360, 250)
	overlay_label.size = Vector2(560, 270)
	overlay_label.add_theme_font_override("font", SystemFont.new())
	overlay_label.add_theme_font_size_override("font_size", 16)
	overlay_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label_backing(overlay_label)
	var overlay_style := StyleBoxFlat.new()
	overlay_style.bg_color = Color(0.04, 0.05, 0.09, 0.35)
	overlay_label.add_theme_stylebox_override("normal", overlay_style)
	overlay_label.text = _manual_text()
	overlay_label.visible = false
	var ol := CanvasLayer.new()
	# Above the pause panel (layer 1), or the panel hides the pause text.
	ol.layer = 4
	ol.add_child(overlay_label)
	gameover_divider = ColorRect.new()
	gameover_divider.color = Color(0.72, 0.58, 0.28, 0.45)
	gameover_divider.position = Vector2(638, 246)
	gameover_divider.size = Vector2(2, 180)
	gameover_divider.visible = false
	gameover_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gameover_rank_label = Label.new()
	gameover_rank_label.position = Vector2(660, 248)
	gameover_rank_label.size = Vector2(275, 180)
	gameover_rank_label.add_theme_font_override("font", SystemFont.new())
	gameover_rank_label.add_theme_font_size_override("font_size", 18)
	gameover_rank_label.visible = false
	gameover_rank_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gameover_hint_label = Label.new()
	gameover_hint_label.position = Vector2(340, 448)
	gameover_hint_label.size = Vector2(600, 36)
	gameover_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gameover_hint_label.add_theme_font_override("font", SystemFont.new())
	gameover_hint_label.add_theme_font_size_override("font_size", 16)
	gameover_hint_label.visible = false
	gameover_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ol.add_child(gameover_divider)
	ol.add_child(gameover_rank_label)
	ol.add_child(gameover_hint_label)
	add_child(ol)
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 3
	add_child(menu_layer)
	var title_label := Label.new()
	title_label.text = "螺旋の塔"
	title_label.visible = false
	title_label.position = Vector2(490, 90)
	title_label.add_theme_font_size_override("font_size", 16)
	menu_layer.add_child(title_label)
	var menu_font := load("res://assets/spiral_tower_font_48.fnt") as Font
	if menu_font == null:
		menu_font = load("res://assets/spiral_tower_font.fnt") as Font
	var items := ["START GAME", "DECK SELECT", "RANKING", "OPTIONS"]
	for i in items.size():
		var b := Button.new()
		b.text = items[i]
		b.position = Vector2(420, 436 + i * 68)
		b.size = Vector2(440, 52)
		b.clip_contents = true
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if menu_font != null:
			b.add_theme_font_override("font", menu_font)
		b.add_theme_font_size_override("font_size", 24)
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_focus_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		b.add_theme_constant_override("outline_size", 0)
		b.add_theme_constant_override("shadow_offset_x", 0)
		b.add_theme_constant_override("shadow_offset_y", 0)
		var idx := i
		b.pressed.connect(func() -> void: _menu_choose(idx))
		menu_layer.add_child(b)
		menu_buttons.append(b)
	_update_menu()
	deck_select_layer = CanvasLayer.new()
	deck_select_layer.layer = 5
	deck_select_layer.add_child(_make_modal_panel(Vector2(360, 165), Vector2(560, 390)))
	var names := {"wide": "Slip", "small": "Narrow", "high": "Hop"}
	for i in DECK_EDIT_KEYS.size():
		var key: String = DECK_EDIT_KEYS[i]
		var icon := TextureRect.new()
		icon.texture = load("res://assets/blocks/" + key + ".png")
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_SCALE
		var bsize: Vector2 = p.block_defs[key].size
		icon.size = bsize
		icon.position = Vector2(478.0 - bsize.x * 0.5, float(214 + i * 70) + 34.0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		deck_select_layer.add_child(icon)
		var lbl := Label.new()
		lbl.text = names[key]
		lbl.position = Vector2(408, 214 + i * 70)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.size = Vector2(160, 48)
		deck_select_layer.add_child(lbl)
		var minus := Button.new()
		minus.text = "-"
		minus.position = Vector2(656, 220 + i * 70)
		minus.size = Vector2(44, 44)
		var idx := i
		minus.pressed.connect(func() -> void: _adjust_deck_draft(DECK_EDIT_KEYS[idx], -1))
		deck_select_layer.add_child(minus)
		deck_minus_buttons.append(minus)
		var cnt := Label.new()
		cnt.position = Vector2(708, 220 + i * 70)
		cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cnt.size = Vector2(56, 44)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		deck_select_layer.add_child(cnt)
		deck_row_count_labels.append(cnt)
		var plus := Button.new()
		plus.text = "+"
		plus.position = Vector2(772, 220 + i * 70)
		plus.size = Vector2(44, 44)
		plus.pressed.connect(func() -> void: _adjust_deck_draft(DECK_EDIT_KEYS[idx], 1))
		deck_select_layer.add_child(plus)
		deck_preset_buttons.append(plus)
		deck_plus_buttons.append(plus)
	deck_total_label = Label.new()
	deck_total_label.position = Vector2(360, 434)
	deck_total_label.size = Vector2(560, 28)
	deck_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_total_label.add_theme_font_override("font", SystemFont.new())
	deck_select_layer.add_child(deck_total_label)
	var ok := Button.new()
	ok.text = "決定"
	ok.position = Vector2(460, 486)
	ok.size = Vector2(160, 44)
	ok.pressed.connect(_confirm_deck_select)
	deck_select_layer.add_child(ok)
	deck_confirm_button = ok
	var cancel := Button.new()
	cancel.text = "閉じる"
	cancel.position = Vector2(660, 486)
	cancel.size = Vector2(160, 44)
	cancel.pressed.connect(_close_deck_select)
	deck_select_layer.add_child(cancel)
	deck_close_button = cancel
	deck_select_layer.visible = false
	add_child(deck_select_layer)
	name_entry_layer = CanvasLayer.new()
	name_entry_layer.layer = 6
	var n_font := SystemFont.new()
	var n_bg := _make_modal_panel(Vector2(380, 558), Vector2(520, 88))
	name_entry_layer.add_child(n_bg)
	var n_title := Label.new()
	n_title.text = "NEW RECORD!"
	n_title.position = Vector2(396, 566)
	n_title.size = Vector2(132, 72)
	n_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n_title.add_theme_font_override("font", n_font)
	n_title.add_theme_font_size_override("font_size", 16)
	n_title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
	name_entry_layer.add_child(n_title)
	name_slot_labels.clear()
	name_slot_highlights.clear()
	name_up_buttons.clear()
	name_down_buttons.clear()
	for i in 3:
		var sx := 540 + i * 72
		var hl := Panel.new()
		hl.position = Vector2(sx - 2, 564)
		hl.size = Vector2(58, 76)
		var hst := StyleBoxFlat.new()
		hst.bg_color = Color(0, 0, 0, 0)
		hst.border_color = Color(0.98, 0.84, 0.35, 1.0)
		hst.set_border_width_all(2)
		hst.set_corner_radius_all(4)
		hl.add_theme_stylebox_override("panel", hst)
		hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hl.visible = (i == 0)
		name_entry_layer.add_child(hl)
		name_slot_highlights.append(hl)
		var up := Button.new()
		up.text = "▲"
		up.position = Vector2(sx, 566)
		up.size = Vector2(54, 20)
		up.add_theme_font_override("font", n_font)
		var idx := i
		up.pressed.connect(func() -> void: _cycle_name_slot(idx, 1))
		name_entry_layer.add_child(up)
		name_up_buttons.append(up)
		var lbl := Label.new()
		lbl.position = Vector2(sx, 586)
		lbl.size = Vector2(54, 32)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_override("font", n_font)
		lbl.add_theme_font_size_override("font_size", 22)
		name_entry_layer.add_child(lbl)
		name_slot_labels.append(lbl)
		var dn := Button.new()
		dn.text = "▼"
		dn.position = Vector2(sx, 618)
		dn.size = Vector2(54, 20)
		dn.add_theme_font_override("font", n_font)
		dn.pressed.connect(func() -> void: _cycle_name_slot(idx, -1))
		name_entry_layer.add_child(dn)
		name_down_buttons.append(dn)
	name_confirm_button = Button.new()
	name_confirm_button.text = "登録"
	name_confirm_button.position = Vector2(772, 580)
	name_confirm_button.size = Vector2(108, 44)
	name_confirm_button.add_theme_font_override("font", n_font)
	name_confirm_button.pressed.connect(_confirm_name_entry)
	name_entry_layer.add_child(name_confirm_button)
	name_entry_layer.visible = false
	add_child(name_entry_layer)
	ranking_layer = CanvasLayer.new()
	ranking_layer.layer = 5
	ranking_layer.add_child(_make_modal_panel(Vector2(430, 110), Vector2(420, 500)))
	var r_title := Label.new()
	r_title.text = "【ランキング TOP10】"
	r_title.position = Vector2(430, 134)
	r_title.size = Vector2(420, 32)
	r_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r_title.add_theme_font_override("font", SystemFont.new())
	r_title.add_theme_font_size_override("font_size", 20)
	ranking_layer.add_child(r_title)
	var r_font := SystemFont.new()
	for i in 10:
		var ry := 180 + i * 33
		var lb_rank := Label.new()
		lb_rank.position = Vector2(475, ry)
		lb_rank.size = Vector2(52, 28)
		lb_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lb_rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb_rank.add_theme_font_override("font", r_font)
		lb_rank.add_theme_font_size_override("font_size", 19)
		ranking_layer.add_child(lb_rank)
		ranking_rank_labels.append(lb_rank)
		var lb_name := Label.new()
		lb_name.position = Vector2(545, ry)
		lb_name.size = Vector2(96, 28)
		lb_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb_name.add_theme_font_override("font", r_font)
		lb_name.add_theme_font_size_override("font_size", 19)
		ranking_layer.add_child(lb_name)
		ranking_name_labels.append(lb_name)
		var lb_score := Label.new()
		lb_score.position = Vector2(660, ry)
		lb_score.size = Vector2(128, 28)
		lb_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lb_score.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb_score.add_theme_font_override("font", r_font)
		lb_score.add_theme_font_size_override("font_size", 19)
		ranking_layer.add_child(lb_score)
		ranking_score_labels.append(lb_score)
	var rc := Button.new()
	rc.text = "閉じる"
	rc.position = Vector2(550, 540)
	rc.size = Vector2(180, 44)
	rc.pressed.connect(_close_ranking_panel)
	ranking_layer.add_child(rc)
	ranking_close_button = rc
	ranking_layer.visible = false
	add_child(ranking_layer)
	options_layer = CanvasLayer.new()
	options_layer.layer = 5
	var odim := ColorRect.new()
	odim.position = Vector2(0, 0)
	odim.size = Vector2(1280, 720)
	odim.color = Color(0.03, 0.04, 0.07, 0.78)
	odim.mouse_filter = Control.MOUSE_FILTER_STOP
	options_layer.add_child(odim)
	options_layer.add_child(_make_modal_panel(Vector2(420, 190), Vector2(440, 320)))
	var o_title := Label.new()
	o_title.text = "OPTIONS"
	o_title.position = Vector2(420, 214)
	o_title.size = Vector2(440, 32)
	o_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	o_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	o_title.add_theme_font_override("font", SystemFont.new())
	o_title.add_theme_font_size_override("font_size", 22)
	options_layer.add_child(o_title)
	options_bgm_button = Button.new()
	options_bgm_button.position = Vector2(470, 268)
	options_bgm_button.size = Vector2(340, 48)
	options_bgm_button.add_theme_font_override("font", SystemFont.new())
	options_bgm_button.pressed.connect(func() -> void:
		bgm_on = not bgm_on
		if bgm:
			bgm.stream_paused = not bgm_on
		_update_options_buttons())
	options_layer.add_child(options_bgm_button)
	options_swap_button = Button.new()
	options_swap_button.position = Vector2(470, 334)
	options_swap_button.size = Vector2(340, 48)
	options_swap_button.add_theme_font_override("font", SystemFont.new())
	options_swap_button.pressed.connect(func() -> void:
		swap_abxy = not swap_abxy
		_update_options_buttons())
	options_layer.add_child(options_swap_button)
	options_close_button = Button.new()
	options_close_button.text = "閉じる"
	options_close_button.position = Vector2(550, 428)
	options_close_button.size = Vector2(180, 44)
	options_close_button.add_theme_font_override("font", SystemFont.new())
	options_close_button.pressed.connect(_close_options_panel)
	options_layer.add_child(options_close_button)
	options_layer.visible = false
	add_child(options_layer)
	pause_dim = ColorRect.new()
	pause_dim.color = Color(0.03, 0.04, 0.08, 0.65)
	pause_dim.size = Vector2(VIEW_W, VIEW_H)
	pause_dim.visible = false
	pause_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_panel = TextureRect.new()
	pause_panel.texture = load("res://assets/pause-panel.png")
	pause_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pause_panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pause_panel.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pause_panel.position = Vector2(220, 100)
	pause_panel.size = Vector2(840, 520)
	pause_panel.visible = false
	pause_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_banner = TextureRect.new()
	pause_banner.texture = load("res://assets/banner-pause.png")
	pause_banner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pause_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pause_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pause_banner.position = Vector2(460, 148)
	pause_banner.size = Vector2(360, 84)
	pause_banner.visible = false
	pause_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pl := CanvasLayer.new()
	pl.layer = 1
	pl.add_child(pause_dim)
	pl.add_child(pause_panel)
	pl.add_child(pause_banner)
	pause_title_button = Button.new()
	pause_title_button.text = "タイトルへ"
	var shared_ui_font := overlay_label.get_theme_font("font")
	pause_title_button.add_theme_font_override("font", shared_ui_font)
	pause_title_button.position = Vector2(540, 500)
	pause_title_button.size = Vector2(200, 48)
	pause_title_button.visible = false
	pause_title_button.pressed.connect(_return_to_title_from_pause)
	pl.add_child(pause_title_button)
	add_child(pl)
	deadline_sprite = Sprite2D.new()
	deadline_sprite.texture = load("res://assets/deadline.png")
	deadline_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	deadline_sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	deadline_sprite.region_enabled = true
	var dtex: Texture2D = deadline_sprite.texture
	deadline_sprite.region_rect = Rect2(0, 0, 4000, dtex.get_size().y)
	add_child(deadline_sprite)
	_build_touch()
	_build_ghost()
	_build_sfx()
	_start_run()
	_log("session_start", {"board_seed": p.board_seed})


func _load_font_safe(path: String) -> Font:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Font:
			return res
	return null


func _hide_title_ui() -> void:
	waiting_start = false
	if play_hud_layer:
		play_hud_layer.visible = true
	_close_options_panel()
	menu_help = false
	if overlay_label:
		overlay_label.visible = false
	if title_rect:
		title_rect.visible = false
	if menu_layer:
		menu_layer.visible = false


func _show_title_ui() -> void:
	waiting_start = true
	if play_hud_layer:
		play_hud_layer.visible = false
	_close_options_panel()
	menu_help = false
	menu_index = 0
	if overlay_label:
		overlay_label.visible = false
	if time_clear_bg:
		time_clear_bg.visible = false
	if gameover_panel:
		gameover_panel.visible = false
	if gameover_banner:
		gameover_banner.visible = false
	if gameover_rank_label:
		gameover_rank_label.visible = false
	if gameover_hint_label:
		gameover_hint_label.visible = false
	if gameover_divider:
		gameover_divider.visible = false
	if fresh_button:
		fresh_button.visible = false
	if pause_dim:
		pause_dim.visible = false
	if pause_panel:
		pause_panel.visible = false
	if pause_banner:
		pause_banner.visible = false
	if pause_title_button:
		pause_title_button.visible = false
	if title_rect:
		title_rect.visible = true
	if menu_layer:
		menu_layer.visible = true
	if bgm:
		bgm.stream_paused = not bgm_on
	_update_menu()


func _update_menu() -> void:
	for i in menu_buttons.size():
		var b: Button = menu_buttons[i]
		var selected_item := i == menu_index
		b.modulate = Color(1.0, 0.95, 0.72) if selected_item else Color(0.85, 0.85, 0.92)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.20, 0.15, 0.07, 0.96) if selected_item else Color(0.08, 0.09, 0.13, 0.90)
		style.border_color = Color(0.72, 0.58, 0.28)
		style.set_border_width_all(2 if selected_item else 1)
		style.set_corner_radius_all(0)
		b.add_theme_stylebox_override("normal", style)
		b.add_theme_stylebox_override("hover", style)
		b.add_theme_stylebox_override("focus", style)
		b.add_theme_stylebox_override("pressed", style)

func _map_joy_button(btn: int) -> int:
	if not swap_abxy:
		return btn
	match btn:
		JOY_BUTTON_A: return JOY_BUTTON_B
		JOY_BUTTON_B: return JOY_BUTTON_A
		JOY_BUTTON_X: return JOY_BUTTON_Y
		JOY_BUTTON_Y: return JOY_BUTTON_X
	return btn


func _update_options_buttons() -> void:
	if options_bgm_button:
		options_bgm_button.text = "BGM : " + ("ON" if bgm_on else "OFF")
	if options_swap_button:
		options_swap_button.text = "AB / XY 入替 (Switch) : " + ("ON" if swap_abxy else "OFF")


func _options_buttons() -> Array:
	return [options_bgm_button, options_swap_button, options_close_button]


func _refresh_options_selection() -> void:
	var btns := _options_buttons()
	for i in btns.size():
		var b: Button = btns[i]
		if b:
			b.modulate = Color(1.0, 0.95, 0.72) if i == options_index else Color(1, 1, 1)


func _activate_options_index() -> void:
	match options_index:
		0:
			bgm_on = not bgm_on
			if bgm:
				bgm.stream_paused = not bgm_on
		1:
			swap_abxy = not swap_abxy
		2:
			_close_options_panel()
			return
	_update_options_buttons()
	_refresh_options_selection()


func _open_options_panel() -> void:
	options_open = true
	options_index = 0
	if menu_layer:
		menu_layer.visible = false
	if options_layer:
		options_layer.visible = true
	_update_options_buttons()
	_refresh_options_selection()


func _close_options_panel() -> void:
	options_open = false
	if options_layer:
		options_layer.visible = false
	if waiting_start and menu_layer:
		menu_layer.visible = true


func _menu_choose(idx: int) -> void:
	menu_index = idx
	_update_menu()
	match idx:
		0:
			_hide_title_ui()
		1:
			_open_deck_select()
		2:
			_open_ranking_panel()
		3:
			_open_options_panel()

func _draft_total() -> int:
	return int(custom_deck_draft.get("wide", 0)) + int(custom_deck_draft.get("small", 0)) + int(custom_deck_draft.get("high", 0))


func _make_modal_panel(pos: Vector2, sz: Vector2) -> Panel:
	var panel := Panel.new()
	panel.position = pos
	panel.size = sz
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.11, 0.15, 0.20, 0.96)
	st.border_color = Color(0.76, 0.62, 0.34, 1.0)
	st.set_border_width_all(3)
	st.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", st)
	return panel


func _open_deck_select() -> void:
	if menu_layer:
		menu_layer.visible = false
	deck_select_open = true
	menu_help = false
	if overlay_label:
		overlay_label.visible = false
	var base: Dictionary = custom_deck_build if not custom_deck_build.is_empty() else (deck_build if not deck_build.is_empty() else _random_deck())
	custom_deck_draft = {"wide": int(base.get("wide", 0)), "small": int(base.get("small", 0)), "high": int(base.get("high", 0)), "sturdy": 0}
	deck_select_index = 0
	if deck_select_layer:
		deck_select_layer.visible = true
	_update_deck_select_ui()


func _close_deck_select() -> void:
	if waiting_start and menu_layer:
		menu_layer.visible = true
	deck_select_open = false
	if deck_select_layer:
		deck_select_layer.visible = false


func _adjust_deck_draft(kind: String, delta: int) -> void:
	var cur := int(custom_deck_draft.get(kind, 0))
	var total := _draft_total()
	if delta > 0:
		if total >= p.deck_total:
			return
		custom_deck_draft[kind] = cur + 1
	elif delta < 0:
		if cur <= 0 or total <= 1:
			return
		custom_deck_draft[kind] = cur - 1
	_update_deck_select_ui()


func _randomize_deck_draft() -> void:
	var r: Dictionary = _random_deck()
	custom_deck_draft = {"wide": int(r.get("wide", 0)), "small": int(r.get("small", 0)), "high": int(r.get("high", 0)), "sturdy": 0}
	_update_deck_select_ui()


func _confirm_deck_select() -> void:
	custom_deck_draft["sturdy"] = 0
	custom_deck_build = custom_deck_draft.duplicate()
	deck_build = custom_deck_build.duplicate()
	deck = deck_build.duplicate()
	_log("deck_custom_confirm", {"deck_build": deck_build.duplicate()})
	_update_hud()
	_close_deck_select()


func _update_deck_select_ui() -> void:
	for i in DECK_EDIT_KEYS.size():
		var kind: String = DECK_EDIT_KEYS[i]
		if i < deck_row_count_labels.size():
			deck_row_count_labels[i].text = str(int(custom_deck_draft.get(kind, 0)))
		if i < deck_row_highlight_panels.size():
			deck_row_highlight_panels[i].visible = (i == deck_select_index)
	if deck_total_label:
		deck_total_label.text = "TOTAL: %d / %d" % [_draft_total(), p.deck_total]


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


func _make_sprite(size: Vector2, color: Color, stripes: bool = false,
		asset: String = "") -> Sprite2D:
	var s := Sprite2D.new()
	if asset != "":
		s.texture = load("res://assets/blocks/" + asset + ".png")
		s.scale = size / s.texture.get_size()
	else:
		s.texture = _make_texture(size, color, color.darkened(0.45), stripes)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
	var wall_root := Control.new()
	wall_root.size = Vector2(VIEW_W, VIEW_H)
	wall_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wall_root.modulate = Color(0.55, 0.58, 0.66)
	var base_texs: Array[Texture2D] = [load("res://assets/wall/base_1.png"), load("res://assets/wall/base_2.png"), load("res://assets/wall/base_1.png"), load("res://assets/wall/base_3_moss.png"), load("res://assets/wall/crack_1.png")]
	var deco_texs: Array[Texture2D] = [load("res://assets/wall/deco_grate.png"), load("res://assets/wall/deco_carved.png"), load("res://assets/wall/deco_rivet.png"), load("res://assets/wall/crack_2.png"), load("res://assets/wall/moss_heavy.png")]
	var tile_sz := 64
	var cols := int(ceil(float(VIEW_W) / tile_sz))
	var rows := int(ceil(float(VIEW_H) / tile_sz))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261224
	for ry in rows:
		for cx in cols:
			var t_rect := TextureRect.new()
			t_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			t_rect.stretch_mode = TextureRect.STRETCH_SCALE
			t_rect.size = Vector2(tile_sz, tile_sz)
			t_rect.position = Vector2(cx * tile_sz, ry * tile_sz)
			t_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pool := deco_texs if rng.randf() < 0.08 else base_texs
			t_rect.texture = pool[rng.randi_range(0, pool.size() - 1)]
			wall_root.add_child(t_rect)
	layer.add_child(wall_root)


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
	player_sprite.scale = Vector2(1.0, 1.0)
	player_sprite.z_index = 10
	player.add_child(player_sprite)
	add_child(player)
	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	add_child(camera)
	camera.make_current()


func _label_backing(label: Label) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.90)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	label.add_theme_stylebox_override("normal", style)
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.clip_text = true


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(16, 8)
	hud.size = Vector2(1248, 72)
	hud.add_theme_font_override("font", SystemFont.new())
	hud.add_theme_font_size_override("font_size", 16)
	_label_backing(hud)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	hud.visible = debug_hud_visible
	play_hud_layer = CanvasLayer.new()
	play_hud_layer.layer = 2
	add_child(play_hud_layer)
	var ph_font := SystemFont.new()
	hud_height_label = Label.new()
	hud_height_label.position = Vector2(16, 186)
	hud_height_label.size = Vector2(110, 24)
	hud_height_label.add_theme_font_override("font", ph_font)
	hud_height_label.add_theme_font_size_override("font_size", 16)
	hud_height_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_height_label.add_theme_constant_override("shadow_offset_x", 1)
	hud_height_label.add_theme_constant_override("shadow_offset_y", 1)
	hud_height_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hud_height_label)
	var hbg := Panel.new()
	hbg.position = Vector2(24, 214)
	hbg.size = Vector2(18, 200)
	var hst := StyleBoxFlat.new()
	hst.bg_color = Color(0.05, 0.07, 0.10, 0.75)
	hst.border_color = Color(0.76, 0.62, 0.34)
	hst.set_border_width_all(2)
	hbg.add_theme_stylebox_override("panel", hst)
	hbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hbg)
	hud_height_fill = ColorRect.new()
	hud_height_fill.color = Color(0.35, 0.85, 1.0, 0.95)
	hud_height_fill.position = Vector2(26, 412)
	hud_height_fill.size = Vector2(14, 0)
	hud_height_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hud_height_fill)
	hud_time_label = Label.new()
	hud_time_label.position = Vector2(440, 8)
	hud_time_label.size = Vector2(400, 26)
	hud_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_time_label.add_theme_font_override("font", ph_font)
	hud_time_label.add_theme_font_size_override("font_size", 20)
	hud_time_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_time_label.add_theme_constant_override("shadow_offset_x", 1)
	hud_time_label.add_theme_constant_override("shadow_offset_y", 1)
	hud_time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hud_time_label)
	var tbg := Panel.new()
	tbg.position = Vector2(440, 36)
	tbg.size = Vector2(400, 14)
	var tst := StyleBoxFlat.new()
	tst.bg_color = Color(0.05, 0.07, 0.10, 0.75)
	tst.border_color = Color(0.76, 0.62, 0.34)
	tst.set_border_width_all(2)
	tbg.add_theme_stylebox_override("panel", tst)
	tbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(tbg)
	hud_time_fill = ColorRect.new()
	hud_time_fill.position = Vector2(442, 38)
	hud_time_fill.size = Vector2(396, 10)
	hud_time_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hud_time_fill)
	hud_mp_label = Label.new()
	hud_mp_label.position = Vector2(920, 10)
	hud_mp_label.size = Vector2(236, 26)
	hud_mp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud_mp_label.add_theme_font_override("font", ph_font)
	hud_mp_label.add_theme_font_size_override("font_size", 18)
	hud_mp_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_mp_label.add_theme_constant_override("shadow_offset_x", 1)
	hud_mp_label.add_theme_constant_override("shadow_offset_y", 1)
	hud_mp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_hud_layer.add_child(hud_mp_label)
	hud_combo_label = Label.new()
	hud_combo_label.position = Vector2(920, 36)
	hud_combo_label.size = Vector2(236, 24)
	hud_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud_combo_label.add_theme_font_override("font", ph_font)
	hud_combo_label.add_theme_font_size_override("font_size", 18)
	hud_combo_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.35))
	hud_combo_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_combo_label.add_theme_constant_override("shadow_offset_x", 1)
	hud_combo_label.add_theme_constant_override("shadow_offset_y", 1)
	hud_combo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_combo_label.visible = false
	play_hud_layer.add_child(hud_combo_label)
	play_hud_layer.visible = not waiting_start
	# Block selector: three icons bottom-centre, tap/click to select.
	var kinds := ["wide", "small", "high"]
	for i in kinds.size():
		var kind: String = kinds[i]
		var b := Button.new()
		b.text = {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[kind]
		b.position = Vector2(495 + i * 110, 640)
		b.size = Vector2(100, 56)
		b.pressed.connect(func() -> void:
			if deck.get(kind, 0) > 0:
				selected = kind
				_update_hud())
		b.add_theme_font_size_override("font_size", 16)
		layer.add_child(b)
		selector_buttons[kind] = b
		var icon := TextureRect.new()
		icon.texture = load("res://assets/blocks/" + kind + ".png")
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var box := Vector2(80.0, 18.0)
		icon.size = box
		icon.position = Vector2(495 + i * 110 + (100.0 - box.x) * 0.5, 640 + 31)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(icon)
		# Remaining count as its own large, outlined label: testers
		# could not read it at button-text size. No bold face in the
		# subset font, so size + outline carries the emphasis.
		var count := Label.new()
		count.text = "x0"
		count.position = Vector2(495 + i * 110 + 58, 632)
		count.size = Vector2(48, 40)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.add_theme_font_size_override("font_size", 32)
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
	if play_hud_layer:
		play_hud_layer.visible = not waiting_start
		if hud_height_label:
			hud_height_label.text = "%.0fm" % maxf(0.0, total_height - player.position.y)
		if hud_height_fill:
			var h_ratio := clampf((current_platform_y - player.position.y) / maxf(next_distance, 1.0), 0.0, 1.0)
			var bar_h := 196.0 * h_ratio
			hud_height_fill.position = Vector2(26, 216.0 + (196.0 - bar_h))
			hud_height_fill.size = Vector2(14, bar_h)
		if hud_time_label:
			var sec := maxi(0, int(ceilf(run_time_left)))
			hud_time_label.text = "%d:%02d" % [sec / 60, sec % 60]
			var tcol := Color(0.35, 0.90, 0.65)
			if run_time_left <= 10.0:
				tcol = Color(1.0, 0.30, 0.25)
			elif run_time_left <= 30.0:
				tcol = Color(1.0, 0.78, 0.25)
			hud_time_label.add_theme_color_override("font_color", tcol)
			if hud_time_fill:
				var t_ratio := clampf(run_time_left / maxf(p.run_time_limit, 1.0), 0.0, 1.0)
				hud_time_fill.position = Vector2(442, 38)
				hud_time_fill.size = Vector2(396.0 * t_ratio, 10)
				hud_time_fill.color = tcol
		if hud_mp_label:
			hud_mp_label.text = "MP %.1f / %.0f" % [mp, p.mp_max]
		if hud_combo_label:
			hud_combo_label.visible = combo > 0
			if combo > 0:
				hud_combo_label.text = "COMBO %d (%.1fs)" % [combo, combo_timer] if combo_timer > 0.0 else "COMBO %d" % combo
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
	sfx_bonk = AudioStreamPlayer.new()
	sfx_bonk.stream = _make_tone(240.0, 95.0, 0.08, 0.55, 0.25)
	add_child(sfx_bonk)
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
				_hide_title_ui()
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
					swap_index = mini(swap_index + 1, maxi(_swap_options().size() - 1, 0))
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
				_hide_title_ui()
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
	carried_loops = 0
	cumulative_mp = 0.0
	_start_run()
	game_over = false
	_show_title_ui()


func _start_run() -> void:
	pending_name_entry = false
	result_show_at_msec = 0
	if time_clear_bg:
		time_clear_bg.visible = false
	for c in get_children():
		if c.is_in_group("world"):
			c.queue_free()
	if deck_build.is_empty():
		deck_build = custom_deck_build.duplicate() if not custom_deck_build.is_empty() else _random_deck()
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
	if pause_dim:
		pause_dim.visible = false
	if pause_panel:
		pause_panel.visible = false
	if pause_banner:
		pause_banner.visible = false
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
	var tex_key := "platform-start" if is_start else "platform-goal"
	var color := Color(0.45, 0.55, 0.85) if is_start else Color(0.30, 0.85, 0.85)
	var platform_sprite := _make_sprite(Vector2(width, 24), color, false, tex_key)
	var tex_sz := platform_sprite.texture.get_size()
	var s := width / tex_sz.x
	var visual_h := tex_sz.y * s
	var size := Vector2(width, visual_h)
	# Goal texture top is the raised socket (centre); its flat walking
	# surface sits 6px (at texture scale) below the texture top.
	# Align the collision top with that flat surface, not the socket.
	var top_inset := 0.0 if is_start else 6.0 * s
	var collision_h := visual_h - top_inset
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(width, collision_h)
	shape.shape = rect
	shape.position = Vector2(0, -12.0 + top_inset + collision_h * 0.5)
	body.add_child(shape)
	platform_sprite.scale = Vector2(s, s)
	platform_sprite.position = Vector2(0, -12.0 + visual_h * 0.5)
	body.add_child(platform_sprite)
	body.set_meta("jump_mult", 1.0)
	body.set_meta("is_fixed", true)
	body.set_meta("size", size)
	if not is_start:
		var stone := _make_sprite(Vector2(28, 40), Color(0.55, 0.85, 1.0))
		stone.texture = load("res://assets/magic-stone.png")
		stone.scale = Vector2(0.75, 0.75)
		stone.position = Vector2(0, -36)
		body.add_child(stone)
	add_child(body)
	return body


func _target_zoom() -> float:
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
		body.add_child(_make_sprite(Vector2(64, 18), Color(0.45, 0.42, 0.50), false, "board"))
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


func _show_floating_notice(world_pos: Vector2, text: String, color := Color(1.0, 0.86, 0.42)) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", SystemFont.new())
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	lbl.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	lbl.size = Vector2(220, 28)
	lbl.position = world_pos + Vector2(-110, -40)
	lbl.z_index = 20
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 28.0, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.finished.connect(lbl.queue_free)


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
		def.get("friction", 1.0) < 1.0, selected))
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
		var b_name: String = {"wide": "Slip", "small": "Narrow", "high": "Hop", "sturdy": "Keystone"}[selected]
		_show_floating_notice(at, "%s がなくなりました" % b_name)
	sfx_place.play()
	_log("block_placed", {"kind": selected, "x": at.x, "y": at.y,
		"remaining": deck.duplicate()})
	if deck.wide + deck.small + deck.high + deck.sturdy == 0:
		_show_floating_notice(at, "ブロックがなくなりました %s でデッキ回復" % ("デッキ回復" if _is_touch() else "R"))
		_update_hud("Deck empty. Press %s to reset (next loop gets shorter)." % ("デッキ回復" if _is_touch() else "R"))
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
	# Push the deadline back by about 10 seconds of rise, once per
	# loop; repeating recovery must not park the deadline forever.
	var pushed := false
	var mp_spent := 0.0
	var push_sec := 0.0
	if not recovery_pushback_used:
		mp_spent = minf(mp, p.reset_pushback_mp_cap)
		if mp_spent > 0.0:
			recovery_pushback_used = true
			pushed = true
			mp -= mp_spent
			push_sec = mp_spent * p.reset_pushback_sec_per_mp
			var rise_now: float = minf(p.tower_rise_speed + p.tower_rise_step * (loop_index + carried_rise_loop), p.tower_rise_max)
			kill_y += rise_now * push_sec
	_log("deck_reset", {
		"loop": loop_index,
		"pending_next_distance": pending_next_distance,
		"deadline_pushed": pushed,
		"mp_spent": mp_spent,
		"push_sec": push_sec,
		"mp": mp,
	})
	var note := ""
	if pushed:
		note = "（MP%.1f消費・デッドライン %.1f秒 押し戻し）" % [mp_spent, push_sec]
	elif not recovery_pushback_used:
		note = "（MP不足のため押し戻しなし）"
	_update_hud("デッキ回復。次ループが短くなります" + note)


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
		return 3 if not free_done else shop_offers.size() + 1
	return 5  # 4 height choices + close (standard height)


func _set_dialog_nav_visible(value: bool) -> void:
	for b in dialog_nav_buttons:
		b.visible = value


func _open_stone_dialog() -> void:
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


func _swap_options() -> Array:
	if confirm_offer != "":
		return ["confirm", "cancel"]
	var opts: Array = []
	for k in ["wide", "small", "high", "sturdy"]:
		if k != swap_offer and deck_build.get(k, 0) > 0:
			opts.append(k)
	opts.append("cancel")
	return opts


func _refresh_stone_dialog() -> void:
	if overlay_label:
		overlay_label.visible = false
	for ic in dialog_icons:
		ic.visible = false
	if dialog_banner:
		var use_shop := shop_phase or confirm_offer != "" or swap_offer != ""
		dialog_banner.texture = load("res://assets/banner-shop.png" if use_shop else "res://assets/banner-next-stage.png")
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
		var opts := _swap_options()
		for i in opts.size():
			var label: String = "キャンセル" if opts[i] == "cancel" else "%s x%d を外す" % [names[opts[i]], deck_build[opts[i]]]
			text2 += ("> " if i == swap_index else "  ") + label + "\n"
		dialog_label.text = text2
		return
	if shop_phase and not free_done:
		var names3 := {"wide": "Slip", "small": "Narrow", "high": "Hop"}
		var descs := {"wide": "広い・すべる・6秒", "small": "標準・安定・4秒", "high": "高跳び1.35倍・3秒", "sturdy": "超耐久・ほぼ不壊"}
		var text := "ボーナスブロック  MP %.1f  (デッキ %d/%d)\n" % [mp, _deck_total(), p.deck_max]
		text += ("> " if stone_index == 0 else "  ") + "受け取る -> %s（%s）%s\n" % [names3[free_offer], descs[free_offer], " [要交換]" if _deck_total() >= p.deck_max else ""]
		text += ("> " if stone_index == 1 else "  ") + "受け取らない（ショップへ）\n"
		text += ("> " if stone_index == 2 else "  ") + "再抽選する (MP%.0f)\n" % p.shop_reroll_cost
		dialog_label.text = text
		var lh := float(dialog_label.get_line_height())
		var ic0: TextureRect = dialog_icons[0]
		ic0.texture = load("res://assets/blocks/" + free_offer + ".png")
		ic0.position = Vector2(885.0, dialog_label.position.y + maxf(lh, 32.0) + 4.0)
		ic0.visible = true
		return
	if shop_phase:
		var names3 := {"wide": "Slip", "small": "Narrow", "high": "Hop"}
		var descs := {"wide": "広い・すべる・6秒", "small": "標準・安定・4秒", "high": "高跳び1.35倍・3秒", "sturdy": "超耐久・ほぼ不壊"}
		var text := "ショップ  MP %.1f  (デッキ %d/%d)\n" % [mp, _deck_total(), p.deck_max]
		for i in shop_offers.size():
			var ok: String = shop_offers[i]
			text += ("> " if i == stone_index else "  ") + "%s (MP%.0f) %s\n" % [names3[ok], p.shop_costs[ok], descs[ok]]
		text += ("> " if shop_offers.size() == stone_index else "  ") + "次へ（ゴール高さ選択）\n"
		dialog_label.text = text
		var lh := float(dialog_label.get_line_height())
		for i in shop_offers.size():
			if i >= dialog_icons.size():
				break
			var ic: TextureRect = dialog_icons[i]
			ic.texture = load("res://assets/blocks/" + shop_offers[i] + ".png")
			ic.position = Vector2(885.0, dialog_label.position.y + float(1 + i) * lh + 4.0)
			ic.visible = true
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
		var opts := _swap_options()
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
					stone_index = 0
				else:
					swap_offer = free_offer
					swap_free = true
					swap_index = 0
				_refresh_stone_dialog()
				return
			if entry == 1:
				free_done = true
				_log("shop_free_refuse", {"offer": free_offer, "mp": mp})
				stone_index = 0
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
		var offer: String = shop_offers[entry]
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


func _load_ranking() -> Array:
	var result: Array = []
	if FileAccess.file_exists("user://ranking.json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://ranking.json"))
		if parsed is Array:
			for item in parsed:
				if item is Dictionary:
					var nm := str(item.get("name", "---")).to_upper().substr(0, 3)
					while nm.length() < 3:
						nm += "-"
					result.append({"name": nm, "score": float(item.get("score", 0.0))})
				elif item is float or item is int:
					result.append({"name": "---", "score": float(item)})
	result.sort_custom(func(a, b): return a.score > b.score)
	return result.slice(0, 10)


func _write_ranking(entries: Array) -> void:
	var f := FileAccess.open("user://ranking.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(entries))


func _save_ranking(height: float) -> Array:
	var entries := _load_ranking()
	var new_entry := {"name": last_rank_name, "score": height}
	entries.append(new_entry)
	entries.sort_custom(func(a, b): return a.score > b.score)
	entries = entries.slice(0, 10)
	last_rank_index = entries.find(new_entry)
	_write_ranking(entries)
	return entries


func _format_ranking_text(entries: Array, max_count: int, title: String) -> String:
	var t := title
	if entries.is_empty():
		return t + "\n\nまだ記録がありません"
	for i in mini(entries.size(), max_count):
		var e: Dictionary = entries[i]
		t += "\n%2d.  %s   %6.0f" % [i + 1, str(e.get("name", "---")), float(e.get("score", 0.0))]
	return t


func _open_name_entry() -> void:
	name_entry_open = true
	name_entry_slot = 0
	for i in 3:
		var ch := last_rank_name.substr(i, 1) if i < last_rank_name.length() else "A"
		var pos := RANK_CHARS.find(ch)
		name_entry_chars[i] = pos if pos >= 0 else 0
	if name_entry_layer:
		name_entry_layer.visible = true
	_update_name_entry_ui()


func _close_name_entry() -> void:
	name_entry_open = false
	if name_entry_layer:
		name_entry_layer.visible = false


func _cycle_name_slot(slot: int, delta: int) -> void:
	name_entry_slot = clampi(slot, 0, 2)
	name_entry_chars[name_entry_slot] = (name_entry_chars[name_entry_slot] + delta + RANK_CHARS.length()) % RANK_CHARS.length()
	_update_name_entry_ui()


func _update_name_entry_ui() -> void:
	for i in 3:
		if i < name_slot_labels.size():
			name_slot_labels[i].text = RANK_CHARS[name_entry_chars[i]]
		if i < name_slot_highlights.size():
			name_slot_highlights[i].visible = (i == name_entry_slot)


func _confirm_name_entry() -> void:
	var nm := ""
	for i in 3:
		nm += RANK_CHARS[name_entry_chars[i]]
	last_rank_name = nm
	var entries := _load_ranking()
	if last_rank_index >= 0 and last_rank_index < entries.size():
		entries[last_rank_index]["name"] = nm
		_write_ranking(entries)
	if gameover_rank_label:
		gameover_rank_label.text = _format_ranking_text(entries, 5, "【ランキング TOP5】")
	_close_name_entry()


func _open_ranking_panel() -> void:
	if menu_layer:
		menu_layer.visible = false
	ranking_open = true
	menu_help = false
	if overlay_label:
		overlay_label.visible = false
	var entries := _load_ranking()
	for i in 10:
		if i < entries.size():
			var e: Dictionary = entries[i]
			ranking_rank_labels[i].text = "%d." % (i + 1)
			ranking_name_labels[i].text = str(e.get("name", "---"))
			ranking_score_labels[i].text = "%.0f" % float(e.get("score", 0.0))
		else:
			ranking_rank_labels[i].text = ""
			ranking_name_labels[i].text = ""
			ranking_score_labels[i].text = ""
	if ranking_layer:
		ranking_layer.visible = true


func _close_ranking_panel() -> void:
	if waiting_start and menu_layer:
		menu_layer.visible = true
	ranking_open = false
	if ranking_layer:
		ranking_layer.visible = false


func _game_over(reason: String) -> void:
	if game_over:
		return
	game_over = true
	cumulative_mp += mp
	carried_rise_loop += loop_index
	carried_loops += loop_index
	var is_time_up := reason == "time_up"
	result_show_at_msec = Time.get_ticks_msec() + 1400 if is_time_up else 0
	pending_name_entry = is_time_up
	if time_clear_bg:
		if is_time_up:
			time_clear_bg.modulate = Color(1, 1, 1, 0)
			time_clear_bg.visible = true
			var tw := create_tween()
			tw.tween_property(time_clear_bg, "modulate:a", 1.0, 0.7)
		else:
			time_clear_bg.visible = false
	if is_time_up:
		sfx_loop.play()
	else:
		sfx_game_over.play()
	if gameover_panel:
		gameover_panel.texture = load("res://assets/pause-panel.png" if is_time_up else "res://assets/gameover-panel.png")
	if gameover_banner:
		gameover_banner.texture = load("res://assets/banner-result.png" if is_time_up else "res://assets/banner-gameover.png")
	var entries := _save_ranking(total_height - player.position.y)
	var rank_text := _format_ranking_text(entries, 5, "【ランキング TOP5】")
	gameover_rank_label.text = rank_text
	gameover_rank_label.visible = true
	if is_time_up:
		_close_name_entry()
	elif last_rank_index >= 0:
		_open_name_entry()
	else:
		_close_name_entry()
	gameover_hint_label.text = "%s で再開  /  %s" % ["Jump" if _is_touch() else "Enter", "最初からボタンでタイトルへ" if _is_touch() else "N でタイトルへ"]
	gameover_hint_label.visible = true
	gameover_divider.visible = true
	if fresh_button:
		fresh_button.visible = not is_time_up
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
	if hud_note != "":
		hud.text += "   " + hud_note.left(48)
	else:
		hud.text += "   Slider/Jump/Tap/Flick" if _is_touch() else "   A/D Move, Space Jump, Click Place, R Recovery"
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
			count.text = "x%d" % deck.get(kind, 0)
			count.modulate = Color(1, 0.45, 0.45) if deck.get(kind, 0) <= 0 else Color(1, 1, 1)


func _snapped_mouse(screen_pos: Vector2 = Vector2.INF) -> Vector2:
	var m := get_global_mouse_position()
	if screen_pos != Vector2.INF:
		m = get_canvas_transform().affine_inverse() * screen_pos
	return m


func _manual_text() -> String:
	if DisplayServer.is_touchscreen_available():
		return "螺旋の塔 (build " + BUILD_TAG + ")\n\n移動: 左下のスライダー (指を離さず左右)\nジャンプ: 右下の Jump / 右下全体 (Space)\nブロック配置: 中央〜上をタップ\nブロック変更: 左右フリック / セレクターをタップ\nショップ/魔法石: 項目を直接タップ、または左の上下ボタン+Jumpで決定\nデッキ回復: デッキ回復 (R、デッドライン押し戻しは1ループ1回)\nポーズ: 右上の || (P)\nゲームオーバー後: Jump で再開（デッキ引き継ぎ、ループ回数は累計）/ 最初からボタン\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。高度ランキングは端末に保存。"
	return "螺旋の塔 (build " + BUILD_TAG + ")\n\n移動: A/D / 左スティック・十字キー\nジャンプ: Space / A・B ボタン\nブロック配置: クリック / 右スティック + X\nブロック変更: 1-3 / L・R ボタン\nデッキ回復: R / Y・十字キー上（デッドライン押し戻しは1ループ1回）\nポーズ: P・Esc / Start、全画面: Select、BGM: M\nゲームオーバー後: Enter で再開（デッキ引き継ぎ、ループ回数は累計）/ N でタイトルへ\n\n制限時間内に高く登る。赤いラインに追いつかれると終わり。高度ランキングは端末に保存。"


func _return_to_title_from_pause() -> void:
	paused = false
	if pause_title_button:
		pause_title_button.visible = false
	_start_run()
	_show_title_ui()


func _set_paused(value: bool) -> void:
	# Pause buys thinking time, but the panel hides the middle half of
	# the screen and no action (place / reset / lengthen / select) is
	# allowed while paused; otherwise it is free construction time.
	paused = value
	if bgm:
		bgm.stream_paused = paused
	overlay_label.text = _manual_text() + "\n\n▶ %s で再開 / %s" % ["右上の ||" if _is_touch() else "P / Esc", "「タイトルへ」で戻る" if _is_touch() else "T でタイトルへ"]
	overlay_label.position = Vector2(332, 236)
	overlay_label.size = Vector2(616, 290)
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	overlay_label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	overlay_label.visible = paused
	if pause_dim:
		pause_dim.visible = paused
	pause_panel.visible = paused
	if pause_banner:
		pause_banner.visible = paused
	if pause_title_button:
		pause_title_button.visible = paused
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
				swap_index = clampi(swap_index + ddir, 0, maxi(_swap_options().size() - 1, 0))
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
				swap_index = clampi(swap_index + dir, 0, maxi(_swap_options().size() - 1, 0))
			else:
				stone_index = (stone_index + dir + _stone_entry_count()) % _stone_entry_count()
			_refresh_stone_dialog()
		stone_stick_dir = dir
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F3:
			debug_hud_visible = not debug_hud_visible
			if hud:
				hud.visible = debug_hud_visible
			return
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
			if event.keycode == KEY_T:
				_return_to_title_from_pause()
			return
		if name_entry_open:
			match event.keycode:
				KEY_LEFT, KEY_A:
					name_entry_slot = (name_entry_slot + 2) % 3
					_update_name_entry_ui()
				KEY_RIGHT, KEY_D:
					name_entry_slot = (name_entry_slot + 1) % 3
					_update_name_entry_ui()
				KEY_UP, KEY_W:
					_cycle_name_slot(name_entry_slot, 1)
				KEY_DOWN, KEY_S:
					_cycle_name_slot(name_entry_slot, -1)
				KEY_ENTER, KEY_KP_ENTER:
					_confirm_name_entry()
				KEY_ESCAPE:
					_close_name_entry()
			return
		if waiting_start:
			if options_open:
				match event.keycode:
					KEY_ESCAPE:
						_close_options_panel()
					KEY_UP, KEY_W:
						options_index = (options_index + 2) % 3
						_refresh_options_selection()
					KEY_DOWN, KEY_S:
						options_index = (options_index + 1) % 3
						_refresh_options_selection()
					KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
						_activate_options_index()
				return
			if ranking_open and event.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_close_ranking_panel()
				return
			if deck_select_open:
				match event.keycode:
					KEY_UP, KEY_W:
						deck_select_index = (deck_select_index + 2) % 3
						_update_deck_select_ui()
					KEY_DOWN, KEY_S:
						deck_select_index = (deck_select_index + 1) % 3
						_update_deck_select_ui()
					KEY_LEFT, KEY_A:
						_adjust_deck_draft(DECK_EDIT_KEYS[deck_select_index], -1)
					KEY_RIGHT, KEY_D:
						_adjust_deck_draft(DECK_EDIT_KEYS[deck_select_index], 1)
					KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
						_confirm_deck_select()
					KEY_ESCAPE:
						_close_deck_select()
				return
			match event.keycode:
				KEY_UP, KEY_W:
					menu_index = (menu_index + 3) % 4
					_update_menu()
				KEY_DOWN, KEY_S:
					menu_index = (menu_index + 1) % 4
					_update_menu()
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_menu_choose(menu_index)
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
						swap_index = mini(swap_index + 1, maxi(_swap_options().size() - 1, 0))
					else:
						stone_index = (stone_index + 1) % _stone_entry_count()
					_refresh_stone_dialog()
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_stone_choice(stone_index + 1)
				KEY_1, KEY_2, KEY_3, KEY_4:
					var num: int = event.keycode - KEY_1
					if swap_offer != "" or confirm_offer != "":
						var opts := _swap_options()
						if num < opts.size():
							swap_index = num
							_stone_choice(0)
					else:
						_stone_choice(num + 1)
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
			KEY_N:
				if game_over and not name_entry_open:
					_fresh_start()
			KEY_ENTER, KEY_KP_ENTER:
				if waiting_start:
					_hide_title_ui()
				elif game_over and not name_entry_open:
					_start_run()
		_update_hud()
	if event is InputEventJoypadButton and event.pressed:
		var btn := _map_joy_button(event.button_index)
		if event.button_index == JOY_BUTTON_BACK:
			_toggle_fullscreen()
			return
		last_button = event.button_index
		_update_hud("pad button: %d" % event.button_index)
		if paused:
			if event.button_index == JOY_BUTTON_START:
				_set_paused(false)
			elif btn == JOY_BUTTON_Y:
				_return_to_title_from_pause()
			return
		if event.button_index == JOY_BUTTON_START and not waiting_start \
				and not game_over and not stone_dialog and not transitioning:
			_set_paused(true)
			return
		pad_cursor_active = true
		if stone_dialog:
			match btn:
				JOY_BUTTON_DPAD_UP:
					if swap_offer != "" or confirm_offer != "":
						swap_index = maxi(swap_index - 1, 0)
					else:
						stone_index = (stone_index - 1 + _stone_entry_count()) % _stone_entry_count()
					_refresh_stone_dialog()
				JOY_BUTTON_DPAD_DOWN:
					if swap_offer != "" or confirm_offer != "":
						swap_index = mini(swap_index + 1, maxi(_swap_options().size() - 1, 0))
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
		if name_entry_open:
			match btn:
				JOY_BUTTON_DPAD_LEFT:
					name_entry_slot = (name_entry_slot + 2) % 3
					_update_name_entry_ui()
				JOY_BUTTON_DPAD_RIGHT:
					name_entry_slot = (name_entry_slot + 1) % 3
					_update_name_entry_ui()
				JOY_BUTTON_DPAD_UP:
					_cycle_name_slot(name_entry_slot, 1)
				JOY_BUTTON_DPAD_DOWN:
					_cycle_name_slot(name_entry_slot, -1)
				JOY_BUTTON_A, JOY_BUTTON_START:
					_confirm_name_entry()
				JOY_BUTTON_B:
					_close_name_entry()
			return
		if waiting_start and ranking_open:
			if btn in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_START]:
				_close_ranking_panel()
			return
		if waiting_start and deck_select_open:
			match btn:
				JOY_BUTTON_DPAD_UP:
					deck_select_index = (deck_select_index + 2) % 3
					_update_deck_select_ui()
				JOY_BUTTON_DPAD_DOWN:
					deck_select_index = (deck_select_index + 1) % 3
					_update_deck_select_ui()
				JOY_BUTTON_DPAD_LEFT:
					_adjust_deck_draft(DECK_EDIT_KEYS[deck_select_index], -1)
				JOY_BUTTON_DPAD_RIGHT:
					_adjust_deck_draft(DECK_EDIT_KEYS[deck_select_index], 1)
				JOY_BUTTON_A, JOY_BUTTON_START:
					_confirm_deck_select()
				JOY_BUTTON_B:
					_close_deck_select()
			return
		if waiting_start and options_open:
			match btn:
				JOY_BUTTON_DPAD_UP:
					options_index = (options_index + 2) % 3
					_refresh_options_selection()
				JOY_BUTTON_DPAD_DOWN:
					options_index = (options_index + 1) % 3
					_refresh_options_selection()
				JOY_BUTTON_A:
					_activate_options_index()
				JOY_BUTTON_B:
					_close_options_panel()
			return
		if waiting_start and not ranking_open and not deck_select_open:
			if btn == JOY_BUTTON_DPAD_UP:
				menu_index = (menu_index + 3) % 4
				_update_menu()
				return
			if btn == JOY_BUTTON_DPAD_DOWN:
				menu_index = (menu_index + 1) % 4
				_update_menu()
				return
			if btn == JOY_BUTTON_A:
				_menu_choose(menu_index)
				if menu_index == 0:
					jump_held_prev = true
				return
		if waiting_start and btn in [JOY_BUTTON_X, JOY_BUTTON_START]:
			_hide_title_ui()
			jump_held_prev = true
			return
		if game_over and btn in [JOY_BUTTON_A, JOY_BUTTON_B,
				JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_START]:
			_start_run()
			return
		match btn:
			JOY_BUTTON_Y:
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
			if event.pressed and pause_title_button and Rect2(pause_title_button.position, pause_title_button.size).has_point(event.position):
				touch_consumed[event.index] = true
				_return_to_title_from_pause()
			return
		if event.pressed and name_entry_open:
			for i in name_up_buttons.size():
				var ub: Button = name_up_buttons[i]
				if ub and Rect2(ub.position, ub.size).has_point(event.position):
					touch_consumed[event.index] = true
					_cycle_name_slot(i, 1)
					return
			for i in name_down_buttons.size():
				var db: Button = name_down_buttons[i]
				if db and Rect2(db.position, db.size).has_point(event.position):
					touch_consumed[event.index] = true
					_cycle_name_slot(i, -1)
					return
			if name_confirm_button and Rect2(name_confirm_button.position, name_confirm_button.size).has_point(event.position):
				touch_consumed[event.index] = true
				_confirm_name_entry()
				return
			touch_consumed[event.index] = true
			return
		if event.pressed and waiting_start and ranking_open:
			if ranking_close_button and Rect2(ranking_close_button.position, ranking_close_button.size).has_point(event.position):
				touch_consumed[event.index] = true
				_close_ranking_panel()
				return
			touch_consumed[event.index] = true
			return
		if event.pressed and waiting_start and deck_select_open:
			for i in deck_minus_buttons.size():
				var mb2: Button = deck_minus_buttons[i]
				if mb2 and Rect2(mb2.position, mb2.size).has_point(event.position):
					touch_consumed[event.index] = true
					deck_select_index = i
					_adjust_deck_draft(DECK_EDIT_KEYS[i], -1)
					return
			for i in deck_plus_buttons.size():
				var pb2: Button = deck_plus_buttons[i]
				if pb2 and Rect2(pb2.position, pb2.size).has_point(event.position):
					touch_consumed[event.index] = true
					deck_select_index = i
					_adjust_deck_draft(DECK_EDIT_KEYS[i], 1)
					return
			if deck_confirm_button and Rect2(deck_confirm_button.position, deck_confirm_button.size).has_point(event.position):
				touch_consumed[event.index] = true
				_confirm_deck_select()
				return
			if deck_close_button and Rect2(deck_close_button.position, deck_close_button.size).has_point(event.position):
				touch_consumed[event.index] = true
				_close_deck_select()
				return
			touch_consumed[event.index] = true
			return
		if event.pressed and waiting_start and options_open:
			var obtns := _options_buttons()
			for i in obtns.size():
				var ob: Button = obtns[i]
				if ob and Rect2(ob.position, ob.size).has_point(event.position):
					touch_consumed[event.index] = true
					options_index = i
					_activate_options_index()
					return
			touch_consumed[event.index] = true
			return
		if event.pressed and waiting_start:
			for i in menu_buttons.size():
				var mb: Button = menu_buttons[i]
				if Rect2(mb.position, mb.size).has_point(event.position):
					touch_consumed[event.index] = true
					_menu_choose(i)
					return
			touch_consumed[event.index] = true
			return
		if event.pressed and stone_dialog:
			# Direct tap on a dialog line selects it. Text layout:
			# line 0 header, then options; shop and stone phases
			# each list their own entries, and confirm/swap
			# sub-dialogs list theirs.
			if event.position.x >= 320.0 and event.position.x <= 1140.0:
				var line_h := dialog_label.get_line_height()
				var text_line := int((event.position.y - dialog_label.position.y) / line_h)
				if confirm_offer != "":
					if text_line >= 1 and text_line <= 2:
						swap_index = text_line - 1
						_stone_choice(0)
				elif swap_offer != "":
					var opt_count := _swap_options().size()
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
					_hide_title_ui()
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
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color.from_hsv(fmod(0.08 + n * 0.06, 1.0), 0.7, 1.0))
	label.position = player.position + Vector2(-50, -90)
	add_child(label)
	var tw2 := create_tween()
	tw2.set_parallel(true)
	tw2.tween_property(label, "position:y", label.position.y - 60.0, 0.7)
	tw2.tween_property(label, "modulate:a", 0.0, 0.7)
	tw2.chain().tween_callback(label.queue_free)



func _physics_process(delta: float) -> void:
	dialog_panel.visible = dialog_label.visible
	if dialog_banner:
		dialog_banner.visible = dialog_label.visible
	if not dialog_label.visible:
		for ic in dialog_icons:
			ic.visible = false
	var show_result := game_over and Time.get_ticks_msec() >= result_show_at_msec
	if show_result and pending_name_entry:
		pending_name_entry = false
		if last_rank_index >= 0:
			_open_name_entry()
		if fresh_button:
			fresh_button.visible = true
	gameover_panel.visible = show_result
	if gameover_banner:
		gameover_banner.visible = show_result
	if gameover_divider:
		gameover_divider.visible = show_result
	if gameover_rank_label:
		gameover_rank_label.visible = show_result
	if gameover_hint_label:
		gameover_hint_label.visible = show_result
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
	if grounded and combo > 0:
		var window: float = p.combo_window * (1.8 if low_bonus else 1.0)
		if absf(player.velocity.x) > p.combo_keep_speed:
			combo_timer = window
		elif combo_timer > 0.0:
			combo_timer -= delta
			if combo_timer <= 0.0:
				_log("combo_end", {"combo": combo, "reason": "stop"})
				combo = 0
				combo_timer = 0.0
				combo_body_jumps.clear()

	pad_jump_held = Input.is_joy_button_pressed(0, _map_joy_button(JOY_BUTTON_A)) \
		or Input.is_joy_button_pressed(0, _map_joy_button(JOY_BUTTON_B))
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
	var dir := touch_dir
	if true:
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
	var rate: float
	if grounded:
		rate = (p.accel if dir != 0.0 else p.decel) * standing_friction
		if dir == 0.0:
			# Braking penalty: the faster you run, the harder it is to stop.
			rate *= lerpf(1.0, p.brake_penalty, clampf(absf(player.velocity.x) / p.move_speed, 0.0, 1.0))
	else:
		if dir != 0.0:
			rate = p.air_accel
		else:
			rate = p.decel * p.air_control * lerpf(1.0, p.brake_penalty, clampf(absf(player.velocity.x) / p.move_speed, 0.0, 1.0))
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
	var on_ceil := player.is_on_ceiling()
	if on_ceil and not was_on_ceiling and sfx_bonk:
		sfx_bonk.play()
	was_on_ceiling = on_ceil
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
		ghost.texture = load("res://assets/blocks/" + selected + ".png")
		ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ghost.scale = def.size / ghost.texture.get_size()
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
	player_sprite.scale = Vector2(1.0, 1.0)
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
	# Deadline line (drawn where it actually kills) and target marker.
	if deadline_sprite:
		deadline_sprite.position = Vector2(0, kill_y)
		draw_rect(Rect2(-3000, kill_y, 6000, 3000), Color(0.78, 0.06, 0.06, 0.24))
	if is_instance_valid(target_platform):
		var t := target_platform.position
		draw_line(Vector2(-640, t.y), Vector2(640, t.y),
			Color(0.3, 0.9, 0.9, 0.25), 2.0)
