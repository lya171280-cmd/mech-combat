extends Node
## GameState — سيف الظلال!

signal hp_changed(hp: int, max_hp: int)
signal score_changed(score: int)
signal wave_changed(wave: int)
signal player_died
signal enemy_killed(count: int)
signal combo_changed(combo: int)

var hp: int = 100
var max_hp: int = 100
var score: int = 0
var wave: int = 1
var enemies_killed: int = 0
var combo: int = 0
var combo_timer: float = 0.0
var shadow_energy: float = 100.0  # طاقة الظل!
var best_score: int = 0

func _ready() -> void:
	_load_best()

func _process(delta: float) -> void:
	if combo > 0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			combo = 0
			combo_changed.emit(combo)
	# shadow energy regen!
	if shadow_energy < 100.0:
		shadow_energy = min(100.0, shadow_energy + delta * 8.0)

func add_score(points: int) -> void:
	var multiplied: int = points * (1 + combo / 5)
	score += multiplied
	score_changed.emit(score)
	if score > best_score:
		best_score = score
		_save_best()

func add_combo() -> void:
	combo += 1
	combo_timer = 3.0
	combo_changed.emit(combo)

func take_damage(amount: int) -> void:
	hp = max(0, hp - amount)
	hp_changed.emit(hp, max_hp)
	if hp <= 0:
		player_died.emit()

func heal(amount: int) -> void:
	hp = min(max_hp, hp + amount)
	hp_changed.emit(hp, max_hp)

func next_wave() -> void:
	wave += 1
	wave_changed.emit(wave)

func on_enemy_killed() -> void:
	enemies_killed += 1
	enemy_killed.emit(enemies_killed)
	add_combo()
	add_score(100)

func reset() -> void:
	hp = max_hp
	score = 0
	wave = 1
	enemies_killed = 0
	combo = 0
	shadow_energy = 100.0
	hp_changed.emit(hp, max_hp)
	score_changed.emit(score)
	wave_changed.emit(wave)

func use_shadow(amount: float) -> bool:
	if shadow_energy >= amount:
		shadow_energy -= amount
		return true
	return false

func _save_best() -> void:
	var f := FileAccess.open("user://best.cfg", FileAccess.WRITE)
	if f:
		f.store_32(best_score)

func _load_best() -> void:
	if FileAccess.file_exists("user://best.cfg"):
		var f := FileAccess.open("user://best.cfg", FileAccess.READ)
		if f:
			best_score = f.get_32()
