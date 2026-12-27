extends CanvasLayer
## Mech UI — Arabic HUD + title/pause/game-over/victory screens + touch controls.
## Fonts: Cairo Regular/Bold (assets/fonts, OFL). Runs ALWAYS so pause menus work while paused.

var font_reg: FontFile
var font_bold: FontFile

var title_root: Control
var hud_root: Control
var touch_root: Control
var pause_root: Control
var over_root: Control
var victory_root: Control

var hp_bar: ProgressBar
var energy_bar: ProgressBar
var score_label: Label
var wave_label: Label
var enemies_label: Label
var combo_label: Label
var boss_root: PanelContainer
var boss_name: Label
var boss_bar: ProgressBar
var banner_root: VBoxContainer
var banner_title: Label
var banner_sub: Label
var vignette: ColorRect
var best_label: Label
var over_stats: Label
var victory_stats: Label
var mute_buttons: Array = []
var mech_cards := {}

var _prev_hp := 999
var _vig_flash := 0.0
var _sec_t := 0.0
var _banner_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_fonts()
	_build_title()
	_build_hud()
	_build_touch()
	_build_pause()
	_build_end("gameover")
	_build_end("victory")
	GameState.state_changed.connect(_on_state)
	GameState.hp_changed.connect(_on_hp)
	GameState.energy_changed.connect(_on_energy)
	GameState.score_changed.connect(_on_score)
	GameState.wave_changed.connect(_on_wave)
	GameState.combo_changed.connect(_on_combo)
	GameState.banner_shown.connect(_on_banner)
	GameState.boss_hp_changed.connect(_on_boss_hp)
	GameState.mech_selected.connect(_on_mech_selected)
	_on_hp(GameState.hp, GameState.max_hp)
	_on_score(GameState.score)
	_on_wave(GameState.wave)
	_update_mute_texts()
	_update_mech_cards()
	_on_state(GameState.state)


# ---------------------------------------------------------------- helpers

func _load_fonts() -> void:
	font_reg = FontFile.new()
	font_reg.load_dynamic_font("res://assets/fonts/Cairo.ttf")
	font_bold = FontFile.new()
	font_bold.load_dynamic_font("res://assets/fonts/Cairo-Bold.ttf")


func _font(bold: bool) -> Font:
	return font_bold if bold else font_reg


func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font(bold))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _style(bg: Color, radius: int = 12, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	return s


func _button(text: String, color: Color, cb: Callable, font_size: int = 22) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", Color(1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	b.add_theme_stylebox_override("normal", _style(color, 14, Color(0, 0, 0, 0.35), 2))
	b.add_theme_stylebox_override("hover", _style(color.lightened(0.18), 14, Color(1, 1, 1, 0.5), 2))
	b.add_theme_stylebox_override("pressed", _style(color.darkened(0.22), 14, Color(1, 1, 1, 0.7), 2))
	b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), 14))
	b.pressed.connect(cb)
	return b


func _bar(fill: Color, w: float, h: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(w, h)
	b.show_percentage = false
	b.add_theme_stylebox_override("background", _style(Color(0.07, 0.07, 0.1, 0.9), 6, Color(0, 0, 0, 0.6), 1))
	b.add_theme_stylebox_override("fill", _style(fill, 6))
	return b


func _fill(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	return c


func _box_sep(box: BoxContainer, sep: int) -> void:
	box.add_theme_constant_override("separation", sep)


func _center_box(parent: Control) -> VBoxContainer:
	var cc := CenterContainer.new()
	_fill(cc)
	parent.add_child(cc)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_box_sep(vb, 14)
	cc.add_child(vb)
	return vb


func _dim(parent: Control, alpha: float = 0.62) -> void:
	var d := ColorRect.new()
	d.color = Color(0.02, 0.02, 0.05, alpha)
	_fill(d)
	parent.add_child(d)


func _player_attack(kind: String) -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("try_attack"):
		p.try_attack(kind)


func _player_dash() -> void:
	var p = get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("try_dash"):
		p.try_dash()


func _toggle_mute() -> void:
	GameState.toggle_mute()
	_update_mute_texts()


func _update_mute_texts() -> void:
	var t := "الصوت: صامت" if GameState.muted else "الصوت: يعمل"
	for b in mute_buttons:
		(b as Button).text = t


# ---------------------------------------------------------------- title screen

func _build_title() -> void:
	title_root = Control.new()
	_fill(title_root)
	add_child(title_root)
	_dim(title_root, 0.58)
	var vb := _center_box(title_root)
	var title := _label("معركة الروبوتات", 68, Color(1.0, 0.8, 0.3), true)
	vb.add_child(title)
	vb.add_child(_label("قتال الميكا — موجات • زعماء • نصر", 25, Color(0.65, 0.85, 1.0), true))
	best_label = _label("", 20, Color(0.9, 0.9, 0.85))
	vb.add_child(best_label)
	var cards := HBoxContainer.new()
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_box_sep(cards, 16)
	vb.add_child(cards)
	for mech_id in ["George", "Mike", "Leela"]:
		var st: Dictionary = GameState.PLAYER_STATS[mech_id]
		var text := "%s\nالدرع %d • السرعة %.1f\nلكمة %d • ركلة %d • سيف %d\n%s" % [
			String(st["title"]), int(st["hp"]), float(st["speed"]),
			int(st["punch"]), int(st["kick"]), int(st["sword"]), String(st["desc"])]
		var b := _button(text, Color(0.11, 0.12, 0.18, 0.95), func() -> void: GameState.select_mech(mech_id), 19)
		b.custom_minimum_size = Vector2(305, 150)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		cards.add_child(b)
		mech_cards[mech_id] = b
	var start := _button("ابدأ المعركة", Color(0.16, 0.55, 0.22), func() -> void: GameState.start_requested.emit(), 34)
	start.custom_minimum_size = Vector2(480, 78)
	vb.add_child(start)
	var help := _label("التحكم: عصا اللمس أو WASD للحركة • J لكمة • K ركلة • L سيف • مسافة اندفاع • Esc إيقاف", 18, Color(0.75, 0.78, 0.85))
	vb.add_child(help)
	var mute := _button("الصوت: يعمل", Color(0.25, 0.27, 0.34), _toggle_mute, 18)
	mute.custom_minimum_size = Vector2(200, 44)
	vb.add_child(mute)
	mute_buttons.append(mute)
	vb.add_child(_label("Godot 4.8 — v1.0.0", 15, Color(0.55, 0.58, 0.65)))


func _update_mech_cards() -> void:
	for mech_id in mech_cards.keys():
		var b: Button = mech_cards[mech_id]
		if mech_id == GameState.selected_mech:
			b.add_theme_stylebox_override("normal", _style(Color(0.2, 0.17, 0.08, 0.98), 14, Color(1.0, 0.8, 0.3), 4))
		else:
			b.add_theme_stylebox_override("normal", _style(Color(0.11, 0.12, 0.18, 0.95), 14, Color(0.45, 0.5, 0.65), 2))


func _on_mech_selected(_mech_id: String) -> void:
	_update_mech_cards()


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	hud_root = Control.new()
	_fill(hud_root)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud_root)
	# damage vignette (manual decay in _process)
	vignette = ColorRect.new()
	vignette.color = Color(0.85, 0.1, 0.08, 0.0)
	_fill(vignette)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(vignette)
	# top bar
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 66
	bar.add_theme_stylebox_override("panel", _style(Color(0.05, 0.05, 0.09, 0.82), 0))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(bar)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(margin)
	var hb := HBoxContainer.new()
	_box_sep(hb, 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(hb)
	var hp_l := _label("الدرع:", 20, Color(1, 1, 1), true)
	hb.add_child(hp_l)
	hp_bar = _bar(Color(0.85, 0.2, 0.18), 250, 22)
	hb.add_child(hp_bar)
	var en_l := _label("طاقة الظل:", 20, Color(0.8, 0.7, 1.0), true)
	hb.add_child(en_l)
	energy_bar = _bar(Color(0.5, 0.3, 0.95), 180, 22)
	energy_bar.max_value = 100
	energy_bar.value = 100
	hb.add_child(energy_bar)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(spacer)
	score_label = _label("النقاط: 0", 24, Color(1.0, 0.85, 0.3), true)
	hb.add_child(score_label)
	wave_label = _label("الموجة 1", 24, Color(1, 1, 1), true)
	hb.add_child(wave_label)
	enemies_label = _label("الأعداء: 0", 20, Color(1.0, 0.6, 0.5), true)
	hb.add_child(enemies_label)
	var pause_btn := _button("إيقاف", Color(0.3, 0.32, 0.4, 0.95), func() -> void: GameState.pause_requested.emit(), 18)
	pause_btn.custom_minimum_size = Vector2(96, 42)
	hb.add_child(pause_btn)
	# boss bar
	boss_root = PanelContainer.new()
	boss_root.set_anchors_preset(Control.PRESET_CENTER_TOP)
	boss_root.offset_left = -320
	boss_root.offset_right = 320
	boss_root.offset_top = 78
	boss_root.offset_bottom = 126
	boss_root.add_theme_stylebox_override("panel", _style(Color(0.1, 0.02, 0.03, 0.85), 10, Color(0.9, 0.25, 0.2), 2))
	boss_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.visible = false
	hud_root.add_child(boss_root)
	var bv := VBoxContainer.new()
	_box_sep(bv, 4)
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_root.add_child(bv)
	boss_name = _label("الزعيم", 20, Color(1.0, 0.55, 0.45), true)
	bv.add_child(boss_name)
	boss_bar = _bar(Color(0.9, 0.22, 0.18), 600, 16)
	boss_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bv.add_child(boss_bar)
	# combo
	combo_label = _label("", 42, Color(1.0, 0.55, 0.12), true)
	combo_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	combo_label.offset_left = -400
	combo_label.offset_right = 400
	combo_label.offset_top = 150
	combo_label.offset_bottom = 210
	hud_root.add_child(combo_label)
	# wave banner
	banner_root = VBoxContainer.new()
	banner_root.set_anchors_preset(Control.PRESET_TOP_WIDE)
	banner_root.offset_top = 230
	banner_root.offset_bottom = 340
	banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box_sep(banner_root, 2)
	hud_root.add_child(banner_root)
	banner_title = _label("", 54, Color(1.0, 0.82, 0.3), true)
	banner_sub = _label("", 24, Color(0.9, 0.92, 1.0), true)
	banner_root.add_child(banner_title)
	banner_root.add_child(banner_sub)
	banner_root.modulate.a = 0.0


func _build_touch() -> void:
	touch_root = Control.new()
	_fill(touch_root)
	touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(touch_root)
	# virtual joystick (repo addon) — children Base/Tip expected by the addon
	var joy = load("res://addons/mobile_joystick/joystick.gd").new()
	joy.set("use_input_actions", false)
	joy.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joy.offset_left = 36
	joy.offset_top = -296
	joy.offset_right = 296
	joy.offset_bottom = -36
	var base_style := _style(Color(1, 1, 1, 0.1), 130, Color(1, 1, 1, 0.35), 2)
	var base_panel := Panel.new()
	base_panel.name = "Base"
	base_panel.position = Vector2.ZERO
	base_panel.size = Vector2(260, 260)
	base_panel.add_theme_stylebox_override("panel", base_style)
	base_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tip_panel := Panel.new()
	tip_panel.name = "Tip"
	tip_panel.position = Vector2(80, 80)
	tip_panel.size = Vector2(100, 100)
	tip_panel.add_theme_stylebox_override("panel", _style(Color(1, 1, 1, 0.32), 50, Color(1, 1, 1, 0.5), 2))
	tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_panel.add_child(tip_panel)
	joy.add_child(base_panel)
	touch_root.add_child(joy)
	joy.add_to_group("touch_joystick")
	# action buttons (bottom-right 2x2)
	_touch_btn("لكمة", Vector2(-370, -215), Vector2(160, 115), Color(0.78, 0.2, 0.2, 0.88), func() -> void: _player_attack("punch"), 26)
	_touch_btn("ركلة", Vector2(-200, -215), Vector2(160, 115), Color(0.2, 0.35, 0.85, 0.88), func() -> void: _player_attack("kick"), 26)
	_touch_btn("سيف", Vector2(-370, -85), Vector2(160, 115), Color(0.5, 0.25, 0.85, 0.88), func() -> void: _player_attack("sword"), 26)
	_touch_btn("اندفاع", Vector2(-200, -85), Vector2(160, 115), Color(0.15, 0.6, 0.6, 0.88), _player_dash, 26)


func _touch_btn(text: String, pos: Vector2, size: Vector2, color: Color, cb: Callable, font_size: int) -> void:
	var b := _button(text, color, cb, font_size)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = pos.x
	b.offset_top = pos.y
	b.offset_right = pos.x + size.x
	b.offset_bottom = pos.y + size.y
	touch_root.add_child(b)


func _build_pause() -> void:
	pause_root = Control.new()
	_fill(pause_root)
	add_child(pause_root)
	_dim(pause_root, 0.65)
	var vb := _center_box(pause_root)
	vb.add_child(_label("إيقاف مؤقت", 48, Color(1, 1, 1), true))
	var resume := _button("استئناف", Color(0.16, 0.55, 0.22), func() -> void: GameState.pause_requested.emit(), 28)
	resume.custom_minimum_size = Vector2(380, 64)
	vb.add_child(resume)
	var restart := _button("إعادة البدء", Color(0.3, 0.32, 0.42), func() -> void: GameState.restart_requested.emit(), 28)
	restart.custom_minimum_size = Vector2(380, 64)
	vb.add_child(restart)
	var mute := _button("الصوت: يعمل", Color(0.3, 0.32, 0.42), _toggle_mute, 24)
	mute.custom_minimum_size = Vector2(380, 56)
	vb.add_child(mute)
	mute_buttons.append(mute)
	var title_btn := _button("القائمة الرئيسية", Color(0.55, 0.3, 0.18), func() -> void: GameState.title_requested.emit(), 28)
	title_btn.custom_minimum_size = Vector2(380, 64)
	vb.add_child(title_btn)


func _build_end(kind: String) -> void:
	var root := Control.new()
	_fill(root)
	add_child(root)
	_dim(root, 0.66)
	var vb := _center_box(root)
	if kind == "gameover":
		over_root = root
		vb.add_child(_label("انتهت المعركة!", 56, Color(1.0, 0.4, 0.35), true))
		over_stats = _label("", 26, Color(1, 1, 1), true)
		vb.add_child(over_stats)
		var retry := _button("المحاولة مجدداً", Color(0.16, 0.55, 0.22), func() -> void: GameState.restart_requested.emit(), 30)
		retry.custom_minimum_size = Vector2(420, 68)
		vb.add_child(retry)
	else:
		victory_root = root
		vb.add_child(_label("النصر!", 60, Color(1.0, 0.82, 0.3), true))
		victory_stats = _label("", 26, Color(1, 1, 1), true)
		vb.add_child(victory_stats)
		var again := _button("العب مجدداً", Color(0.16, 0.55, 0.22), func() -> void: GameState.restart_requested.emit(), 30)
		again.custom_minimum_size = Vector2(420, 68)
		vb.add_child(again)
	var to_title := _button("القائمة الرئيسية", Color(0.3, 0.32, 0.42), func() -> void: GameState.title_requested.emit(), 26)
	to_title.custom_minimum_size = Vector2(420, 60)
	vb.add_child(to_title)


# ---------------------------------------------------------------- signal handlers

func _on_state(s: String) -> void:
	if title_root:
		title_root.visible = s == "title"
	if hud_root:
		hud_root.visible = s == "playing" or s == "paused"
	if touch_root:
		touch_root.visible = s == "playing"
	if pause_root:
		pause_root.visible = s == "paused"
	if over_root:
		over_root.visible = s == "gameover"
	if victory_root:
		victory_root.visible = s == "victory"
	if s == "title":
		_refresh_best()
	if s == "gameover" and over_stats:
		over_stats.text = _stats_text()
	if s == "victory" and victory_stats:
		victory_stats.text = _stats_text()


func _stats_text() -> String:
	return "النقاط: %d\nأعلى نقاط: %d\nوصلت للموجة: %d / %d\nميكا مدمّرة: %d" % [
		GameState.score, GameState.best_score, GameState.wave, GameState.TOTAL_WAVES, GameState.kills]


func _refresh_best() -> void:
	if best_label:
		if GameState.best_score > 0:
			best_label.text = "أعلى نقاط: %d • أبعد موجة: %d" % [GameState.best_score, GameState.best_wave]
		else:
			best_label.text = "لا توجد نتائج بعد — كن أول من ينتصر!"


func _on_hp(h: int, m: int) -> void:
	if hp_bar:
		hp_bar.max_value = m
		hp_bar.value = h
	if h < _prev_hp:
		_vig_flash = 1.0
	_prev_hp = h


func _on_energy(v: float) -> void:
	if energy_bar:
		energy_bar.value = v


func _on_score(s: int) -> void:
	if score_label:
		score_label.text = "النقاط: %d" % s


func _on_wave(w: int) -> void:
	if wave_label:
		wave_label.text = "الموجة %d / %d" % [w, GameState.TOTAL_WAVES]


func _on_combo(c: int) -> void:
	if combo_label:
		combo_label.text = ("كومبو ×%d!" % c) if c > 1 else ""


func _on_banner(title: String, subtitle: String) -> void:
	if banner_title == null:
		return
	banner_title.text = title
	banner_sub.text = subtitle
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	banner_root.modulate.a = 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(banner_root, "modulate:a", 1.0, 0.25)
	_banner_tween.tween_interval(1.7)
	_banner_tween.tween_property(banner_root, "modulate:a", 0.0, 0.5)


func _on_boss_hp(h: int, m: int, active: bool) -> void:
	if boss_root == null:
		return
	boss_root.visible = active
	if active:
		boss_name.text = GameState.boss_title
		boss_bar.max_value = m
		boss_bar.value = h


func _process(delta: float) -> void:
	# damage vignette: flash decay + low-hp pulse
	if _vig_flash > 0.0:
		_vig_flash = maxf(0.0, _vig_flash - delta * 1.8)
	var a := _vig_flash * 0.32
	if GameState.state == "playing" and GameState.max_hp > 0 and float(GameState.hp) / float(GameState.max_hp) < 0.3:
		a = maxf(a, 0.14 + sin(Time.get_ticks_msec() * 0.006) * 0.07)
	if vignette:
		vignette.color.a = a
	# enemies-left counter (throttled)
	_sec_t -= delta
	if _sec_t <= 0.0:
		_sec_t = 0.25
		if enemies_label and GameState.state == "playing":
			enemies_label.text = "الأعداء: %d" % get_tree().get_nodes_in_group("enemies").size()
