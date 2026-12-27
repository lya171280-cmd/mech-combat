extends Node
## GameState — Mech Arena Combat (autoload)
## Run state, waves, score/combo, mech stats, persistent save.
## NOTE: player HP is authoritative in the player mech; this node mirrors
## it to the HUD via hp_changed (sync_player_hp).

signal state_changed(new_state: String)
signal hp_changed(hp: int, max_hp: int)
signal energy_changed(value: float)
signal score_changed(score: int)
signal wave_changed(wave: int)
signal combo_changed(combo: int)
signal banner_shown(title: String, subtitle: String)
signal boss_hp_changed(hp: int, max_hp: int, active: bool)
signal mech_selected(mech_id: String)
signal start_requested
signal restart_requested
signal title_requested
signal pause_requested

const SAVE_PATH := "user://mech_combat_save.cfg"
const TOTAL_WAVES := 6

var state: String = "title"  # title | playing | paused | gameover | victory
var hp: int = 165
var max_hp: int = 165
var shadow_energy: float = 100.0
var score: int = 0
var best_score: int = 0
var best_wave: int = 0
var wave: int = 1
var kills: int = 0
var combo: int = 0
var combo_timer: float = 0.0
var selected_mech: String = "George"
var muted: bool = false
var boss_title: String = ""
var autopilot: bool = false
var autostart: bool = false

const PLAYER_STATS := {
	"George": {"model": "res://assets/mechs/George.glb", "hp": 200, "speed": 6.3, "punch": 23, "kick": 33, "sword": 45, "cd_mult": 1.0, "scale": 1.0, "title": "جورج — المتوازن", "desc": "درع متوسط • سرعة جيدة • هجوم متوازن"},
	"Mike": {"model": "res://assets/mechs/Mike.glb", "hp": 250, "speed": 5.3, "punch": 27, "kick": 41, "sword": 52, "cd_mult": 1.15, "scale": 1.08, "title": "مايك — الدبابة", "desc": "درع ضخم وضربات ثقيلة • حركة أبطأ"},
	"Leela": {"model": "res://assets/mechs/Leela.glb", "hp": 165, "speed": 7.5, "punch": 17, "kick": 25, "sword": 35, "cd_mult": 0.8, "scale": 0.95, "title": "ليلا — السريعة", "desc": "أخف وزناً وأسرع حركة • ضربات سريعة متتالية"},
}

const ENEMY_STATS := {
	"Mike": {"model": "res://assets/mechs/Mike.glb", "role": "melee", "hp": 95, "speed": 5.0, "punch": 10, "kick": 15, "sword": 20, "shot": 0, "cd_mult": 1.35, "scale": 1.0, "score": 100},
	"Stan": {"model": "res://assets/mechs/Stan.glb", "role": "melee", "hp": 125, "speed": 4.6, "punch": 13, "kick": 19, "sword": 26, "shot": 0, "cd_mult": 1.4, "scale": 1.05, "score": 150},
	"Leela": {"model": "res://assets/mechs/Leela.glb", "role": "shooter", "hp": 75, "speed": 5.7, "punch": 10, "kick": 12, "sword": 0, "shot": 14, "cd_mult": 1.0, "scale": 0.95, "score": 150},
	"MiniBoss": {"model": "res://assets/mechs/George.glb", "role": "miniboss", "hp": 420, "speed": 5.9, "punch": 24, "kick": 36, "sword": 48, "shot": 0, "cd_mult": 1.0, "scale": 1.28, "score": 600},
	"Boss": {"model": "res://assets/mechs/Stan.glb", "role": "boss", "hp": 1050, "speed": 5.3, "punch": 30, "kick": 45, "sword": 62, "shot": 16, "cd_mult": 1.0, "scale": 1.7, "score": 2500},
}

const WAVE_DEFS := [
	["Mike", "Mike", "Stan"],
	["Mike", "Stan", "Mike", "Leela"],
	["Mike", "Leela", "Stan", "Mike", "Stan"],
	["Stan", "Leela", "Mike", "Leela", "Mike", "Stan"],
	["Leela", "Mike", "MiniBoss", "Stan", "Leela", "Mike"],
	["Boss", "Leela", "Mike", "Leela"],
]

const WAVE_SUBTITLES := [
	"أعداء يقتربون من كل الجهات!",
	"اشتدت المعركة!",
	"القناصة في الساحة!",
	"موجة ثقيلة قادمة!",
	"حارس البوابة ظهر!",
	"الزعيم الأخير — ستان العملاق!",
]


func _ready() -> void:
	_load_save()


func _process(delta: float) -> void:
	if state != "playing":
		return
	if combo > 0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			combo = 0
			combo_changed.emit(combo)
	if shadow_energy < 100.0:
		shadow_energy = minf(100.0, shadow_energy + delta * 10.0)
		energy_changed.emit(shadow_energy)


func set_state(new_state: String) -> void:
	state = new_state
	state_changed.emit(new_state)


func sync_player_hp(new_hp: int, new_max: int) -> void:
	hp = new_hp
	max_hp = new_max
	hp_changed.emit(hp, max_hp)


func use_energy(amount: float) -> bool:
	if shadow_energy >= amount:
		shadow_energy -= amount
		energy_changed.emit(shadow_energy)
		return true
	return false


func set_energy_full() -> void:
	shadow_energy = 100.0
	energy_changed.emit(shadow_energy)


func add_score(points: int) -> void:
	var multiplied: int = points * (1 + combo / 5)
	score += multiplied
	score_changed.emit(score)
	if score > best_score:
		best_score = score
		_save()


func on_enemy_killed(points: int) -> void:
	kills += 1
	combo += 1
	combo_timer = 2.5
	combo_changed.emit(combo)
	add_score(points)


func next_wave() -> void:
	wave += 1
	wave_changed.emit(wave)
	if wave > best_wave:
		best_wave = wave
		_save()


func reset_run() -> void:
	score = 0
	kills = 0
	combo = 0
	combo_timer = 0.0
	wave = 1
	shadow_energy = 100.0
	if wave > best_wave:
		best_wave = wave
	score_changed.emit(score)
	combo_changed.emit(combo)
	wave_changed.emit(wave)
	energy_changed.emit(shadow_energy)


func show_banner(title: String, subtitle: String) -> void:
	banner_shown.emit(title, subtitle)


func wave_spawn_list(w: int) -> Array:
	var idx: int = clampi(w - 1, 0, WAVE_DEFS.size() - 1)
	return (WAVE_DEFS[idx] as Array).duplicate()


func wave_subtitle(w: int) -> String:
	var idx: int = clampi(w - 1, 0, WAVE_SUBTITLES.size() - 1)
	return WAVE_SUBTITLES[idx]


func enemy_mult(w: int) -> Dictionary:
	var t: float = float(maxi(0, w - 1))
	return {"hp": 1.0 + 0.15 * t, "dmg": 1.0 + 0.07 * t, "speed": 1.0 + 0.02 * t}


func select_mech(mech_id: String) -> void:
	if PLAYER_STATS.has(mech_id):
		selected_mech = mech_id
		_save()
		mech_selected.emit(mech_id)


func toggle_mute() -> bool:
	muted = not muted
	_save()
	return muted


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("records", "best_score", best_score)
	cfg.set_value("records", "best_wave", best_wave)
	cfg.set_value("settings", "selected_mech", selected_mech)
	cfg.set_value("settings", "muted", muted)
	cfg.save(SAVE_PATH)


func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best_score = int(cfg.get_value("records", "best_score", 0))
		best_wave = int(cfg.get_value("records", "best_wave", 0))
		selected_mech = String(cfg.get_value("settings", "selected_mech", "George"))
		muted = bool(cfg.get_value("settings", "muted", false))
		if not PLAYER_STATS.has(selected_mech):
			selected_mech = "George"
