extends CanvasLayer
## UI — سيف الظلال! Cairo + Arabic!

var cairo: FontFile
var hp_bar: ProgressBar
var score_label: Label
var wave_label: Label
var combo_label: Label
var shadow_bar: ProgressBar

func _ready() -> void:
	_load_font()
	_build()
	GameState.hp_changed.connect(_on_hp)
	GameState.score_changed.connect(_on_score)
	GameState.wave_changed.connect(_on_wave)
	GameState.combo_changed.connect(_on_combo)

func _load_font() -> void:
	var abs_p := ProjectSettings.globalize_path("res://assets/fonts/Cairo.ttf")
	cairo = FontFile.new()
	cairo.load_dynamic_font(abs_p)

func _build() -> void:
	# top bar!
	var top := PanelContainer.new()
	top.position = Vector2(0, 0)
	top.size = Vector2(1280, 70)
	top.add_theme_stylebox_override("panel", _panel_style(Color(0.08, 0.06, 0.12, 0.85)))
	add_child(top)
	# HP!
	var hp_label := Label.new()
	hp_label.text = "درع:"
	hp_label.add_theme_font_override("font", cairo)
	hp_label.add_theme_font_size_override("font_size", 20)
	hp_label.position = Vector2(30, 10)
	top.add_child(hp_label)
	hp_bar = ProgressBar.new()
	hp_bar.position = Vector2(30, 38)
	hp_bar.size = Vector2(250, 18)
	hp_bar.max_value = 100
	hp_bar.value = 100
	hp_bar.add_theme_stylebox_override("fill", _fill_style(Color(0.85, 0.15, 0.15)))
	top.add_child(hp_bar)
	# score!
	score_label = Label.new()
	score_label.text = "النقاط: 0"
	score_label.add_theme_font_override("font", cairo)
	score_label.add_theme_font_size_override("font_size", 22)
	score_label.position = Vector2(350, 15)
	score_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	top.add_child(score_label)
	# wave!
	wave_label = Label.new()
	wave_label.text = "الموجة 1"
	wave_label.add_theme_font_override("font", cairo)
	wave_label.add_theme_font_size_override("font_size", 22)
	wave_label.position = Vector2(600, 15)
	top.add_child(wave_label)
	# shadow energy!
	var sh_label := Label.new()
	sh_label.text = "الطاقة:"
	sh_label.add_theme_font_override("font", cairo)
	sh_label.add_theme_font_size_override("font_size", 18)
	sh_label.position = Vector2(950, 10)
	top.add_child(sh_label)
	shadow_bar = ProgressBar.new()
	shadow_bar.position = Vector2(950, 38)
	shadow_bar.size = Vector2(200, 14)
	shadow_bar.max_value = 100
	shadow_bar.value = 100
	shadow_bar.add_theme_stylebox_override("fill", _fill_style(Color(0.4, 0.2, 0.9)))
	top.add_child(shadow_bar)
	# combo!
	combo_label = Label.new()
	combo_label.text = ""
	combo_label.add_theme_font_override("font", cairo)
	combo_label.add_theme_font_size_override("font_size", 36)
	combo_label.add_theme_color_override("font_color", Color(1, 0.5, 0.1))
	combo_label.position = Vector2(600, 120)
	combo_label.size = Vector2(300, 50)
	combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(combo_label)
	# buttons!
	_add_btn("لكمة", Vector2(1080, 560), Vector2(160, 120), Color(0.8, 0.2, 0.2), _punch)
	_add_btn("ركلة", Vector2(900, 560), Vector2(160, 120), Color(0.3, 0.4, 0.9), _kick)
	_add_btn("سيف", Vector2(720, 560), Vector2(160, 120), Color(0.5, 0.2, 0.8), _sword)
	# mobile joystick (ADDON!)!
	var joystick = load("res://addons/mobile_joystick/joystick.gd").new()
	joystick.position = Vector2(40, 440)
	joystick.size = Vector2(260, 260)
	var base_style := StyleBoxFlat.new()
	base_style.bg_color = Color(1, 1, 1, 0.12)
	base_style.set_corner_radius_all(130)
	var base_panel := Panel.new()
	base_panel.name = "Base"
	base_panel.size = Vector2(260, 260)
	base_panel.add_theme_stylebox_override("panel", base_style)
	joystick.add_child(base_panel)
	var tip_style := StyleBoxFlat.new()
	tip_style.bg_color = Color(1, 1, 1, 0.35)
	tip_style.set_corner_radius_all(50)
	var tip_panel := Panel.new()
	tip_panel.name = "Tip"
	tip_panel.size = Vector2(100, 100)
	tip_panel.position = Vector2(80, 80)
	tip_panel.add_theme_stylebox_override("panel", tip_style)
	base_panel.add_child(tip_panel)
	add_child(joystick)

func _panel_style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(10)
	return s

func _fill_style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(5)
	return s

func _add_btn(text: String, pos: Vector2, size: Vector2, color: Color, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.add_theme_font_override("font", cairo)
	b.add_theme_font_size_override("font_size", 22)
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(16)
	b.add_theme_stylebox_override("normal", s)
	var s2 := s.duplicate()
	s2.bg_color = color * 1.3
	b.add_theme_stylebox_override("pressed", s2)
	b.pressed.connect(cb)
	add_child(b)

func _punch() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p:
		p.attack("Punch")

func _kick() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p:
		p.attack("Kick")

func _sword() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p:
		p.attack("SwordSlash")

func _process(_delta: float) -> void:
	shadow_bar.value = GameState.shadow_energy

func _on_hp(hp: int, max_hp: int) -> void:
	hp_bar.max_value = max_hp
	hp_bar.value = hp

func _on_score(score: int) -> void:
	score_label.text = "تدمير: %d" % score

func _on_wave(wave: int) -> void:
	wave_label.text = "الموجة %d" % wave

func _on_combo(combo: int) -> void:
	combo_label.text = ("COMBO ×%d!" % combo) if combo > 1 else ""
