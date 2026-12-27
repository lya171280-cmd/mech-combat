extends Node3D
## Main — Mech Arena Combat
## Environment (dusk sky, ACES, glow, fog, SSAO/SSIL/SDFGI on Forward+), arena built from
## repo assets (temple/statue/crates/graves GLBs from the `arena` repo + mech GLBs),
## wave flow (6 waves + boss), title/pause/game-over/victory flow via GameState signals.
## Test hooks: MK_TEST=1 (headless autopilot assertions), MK_SHOT=1 (xvfb screenshots).

const MechScript := preload("res://scripts/mech.gd")
const FX := preload("res://scripts/fx.gd")

var player: CharacterBody3D
var spawn_queue: Array = []
var spawn_timer := 0.0
var wave_active := false
var inter_wave_t := 0.0
var victory_t := 0.0
var gameover_t := 0.0
var boss_ref: CharacterBody3D = null
var boss_adds_stage := 0
var wall_strip_mat: StandardMaterial3D
var ring_mat: StandardMaterial3D
var _pulse_t := 0.0
var _elapsed := 0.0
var _shot_taken := 0
var _test_log_t := 0.0
var _wind_player: AudioStreamPlayer
var _birds_player: AudioStreamPlayer
var _stream_cache := {}


func _ready() -> void:
	randomize()
	var mk_test := OS.get_environment("MK_TEST") == "1"
	var mk_shot := OS.get_environment("MK_SHOT") == "1"
	if mk_test or mk_shot:
		GameState.autopilot = true
		GameState.autostart = true
	if mk_test:
		Engine.time_scale = 2.0
		print("MK_TEST_MODE_START")
	_build_environment()
	_build_arena()
	if not GameState.autostart:
		_spawn_player(GameState.selected_mech)  # title showcase mech
	GameState.start_requested.connect(_on_start_requested)
	GameState.restart_requested.connect(_on_restart_requested)
	GameState.title_requested.connect(_on_title_requested)
	GameState.pause_requested.connect(_toggle_pause)
	GameState.mech_selected.connect(_on_mech_selected)
	var ui = load("res://scripts/mech_ui.gd").new()
	add_child(ui)
	if GameState.autostart:
		call_deferred("_start_run")  # avoid add_child during _ready propagation
	else:
		GameState.set_state("title")
	_ambience()
	print("MECH_COMBAT_READY state=%s autopilot=%s" % [GameState.state, str(GameState.autopilot)])


# ---------------------------------------------------------------- environment / arena

func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.04, 0.07, 0.16)
	sm.sky_horizon_color = Color(0.70, 0.42, 0.27)
	sm.sky_curve = 0.12
	sm.sky_energy_multiplier = 0.95
	sm.ground_bottom_color = Color(0.05, 0.05, 0.07)
	sm.ground_horizon_color = Color(0.45, 0.28, 0.18)
	sm.ground_curve = 0.08
	sm.sun_angle_max = 8.0
	sm.sun_curve = 0.06
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_strength = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.46, 0.37, 0.30)
	env.fog_density = 0.0032
	env.fog_sky_affect = 0.4
	# AAA Forward+ features (effective on the desktop/Forward+ renderer;
	# the mobile renderer used on Android ignores them gracefully).
	env.ssao_enabled = true
	env.ssil_enabled = true
	env.sdfgi_enabled = true
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 32, 0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.82, 0.6)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, -120, 0)
	fill.light_energy = 0.35
	fill.light_color = Color(0.5, 0.65, 1.0)
	fill.shadow_enabled = false
	add_child(fill)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 20, 0)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.spot_range = 36.0
	spot.spot_angle = 40.0
	spot.light_energy = 1.3
	spot.light_color = Color(1.0, 0.9, 0.75)
	spot.shadow_enabled = false
	add_child(spot)


func _metal(color: Color, metallic: float = 0.6, rough: float = 0.45) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = rough
	return m


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _ring(inner_r: float, outer_r: float, y: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = inner_r
	tor.outer_radius = outer_r
	tor.rings = 64
	tor.ring_segments = 10
	tor.material = mat
	mi.mesh = tor
	mi.position.y = y
	add_child(mi)
	return mi


func _build_arena() -> void:
	# platform (top at y=0, radius 27)
	var plat_body := StaticBody3D.new()
	add_child(plat_body)
	var plat := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 27.0
	cyl.bottom_radius = 28.0
	cyl.height = 2.0
	cyl.radial_segments = 48
	var pm := _metal(Color(0.17, 0.18, 0.21), 0.55, 0.5)
	var noise := NoiseTexture2D.new()
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_PERLIN
	fn.frequency = 0.35
	fn.fractal_octaves = 4
	noise.width = 512
	noise.height = 512
	noise.noise = fn
	pm.roughness_texture = noise
	cyl.material = pm
	plat.mesh = cyl
	plat.position.y = -1.0
	plat_body.add_child(plat)
	var pcol := CollisionShape3D.new()
	var pshape := CylinderShape3D.new()
	pshape.radius = 27.0
	pshape.height = 2.0
	pcol.shape = pshape
	pcol.position.y = -1.0
	plat_body.add_child(pcol)
	# void floor far below
	var void_mi := MeshInstance3D.new()
	var vp := PlaneMesh.new()
	vp.size = Vector2(400, 400)
	vp.material = _metal(Color(0.05, 0.05, 0.07), 0.1, 0.9)
	void_mi.mesh = vp
	void_mi.position.y = -6.0
	add_child(void_mi)
	# energy ring + centre emblem
	ring_mat = _emissive(Color(0.2, 0.85, 1.0), 1.8)
	_ring(19.65, 20.35, 0.06, ring_mat)
	_ring(3.6, 4.15, 0.05, _emissive(Color(1.0, 0.7, 0.25), 1.1))
	var disc := MeshInstance3D.new()
	var dc := CylinderMesh.new()
	dc.top_radius = 3.6
	dc.bottom_radius = 3.6
	dc.height = 0.05
	dc.radial_segments = 40
	dc.material = _metal(Color(0.3, 0.08, 0.08), 0.4, 0.5)
	disc.mesh = dc
	disc.position.y = 0.03
	add_child(disc)
	# boundary wall: visual torus + orange energy strip + 20 collision segments
	_ring(25.5, 26.7, 0.45, _metal(Color(0.2, 0.2, 0.24), 0.7, 0.4))
	wall_strip_mat = _emissive(Color(1.0, 0.45, 0.15), 1.25)
	_ring(25.62, 26.58, 0.98, wall_strip_mat)
	for i in range(20):
		var a: float = TAU * float(i) / 20.0
		var body := StaticBody3D.new()
		body.position = Vector3(cos(a) * 26.1, 2.0, sin(a) * 26.1)
		body.rotation.y = -a + PI * 0.5
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(8.6, 4.0, 1.2)
		cs.shape = bs
		body.add_child(cs)
		add_child(body)
	# light pylons
	for i in range(8):
		var a2: float = TAU * float(i) / 8.0 + PI / 8.0
		var ppos := Vector3(cos(a2) * 20.0, 0, sin(a2) * 20.0)
		_spawn_pylon(ppos, i % 2 == 0)
	# repo props: monumental backdrop + cover crates (collision from world AABBs)
	_add_prop("res://assets/arena/temple.glb", Vector3(0, 0, -42), 0.0, 1.3, false)
	_add_prop("res://assets/arena/statue.glb", Vector3(-32, 0, -17), deg_to_rad(35.0), 1.15, false)
	_add_prop("res://assets/arena/statue.glb", Vector3(32, 0, -17), deg_to_rad(-35.0), 1.15, false)
	_add_prop("res://assets/arena/graves.glb", Vector3(-10, 0, -32), 0.2, 1.0, false)
	_add_prop("res://assets/arena/graves.glb", Vector3(10, 0, -32), -0.3, 1.0, false)
	_add_prop("res://assets/arena/crates.glb", Vector3(11, 0, 6), 0.4, 0.8, true)
	_add_prop("res://assets/arena/crates.glb", Vector3(-12, 0, -4), 2.2, 0.8, true)
	_add_prop("res://assets/arena/crates.glb", Vector3(3, 0, -13), 1.1, 0.7, true)
	_add_prop("res://assets/arena/crates.glb", Vector3(-6, 0, 13), 2.8, 0.75, true)


func _spawn_pylon(pos: Vector3, with_light: bool) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.1, 6.0, 1.1)
	box.material = _metal(Color(0.22, 0.23, 0.27), 0.7, 0.4)
	mi.mesh = box
	mi.position.y = 3.0
	body.add_child(mi)
	var tip := MeshInstance3D.new()
	var tbox := BoxMesh.new()
	tbox.size = Vector3(1.35, 0.35, 1.35)
	tbox.material = _emissive(Color(0.3, 0.9, 1.0), 2.4)
	tip.mesh = tbox
	tip.position.y = 6.15
	body.add_child(tip)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.1, 6.0, 1.1)
	cs.shape = bs
	cs.position.y = 3.0
	body.add_child(cs)
	add_child(body)
	if with_light:
		var omni := OmniLight3D.new()
		omni.position = pos + Vector3(0, 6.0, 0)
		omni.light_color = Color(0.35, 0.85, 1.0)
		omni.light_energy = 0.9
		omni.omni_range = 14.0
		omni.shadow_enabled = false
		add_child(omni)


func _add_prop(path: String, pos: Vector3, yaw: float, scl: float, collide: bool) -> Node3D:
	var ps := load(path) as PackedScene
	if ps == null:
		printerr("PROP_MISSING: ", path)
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation.y = yaw
	inst.scale = Vector3.ONE * scl
	add_child(inst)
	if collide:
		_collision_for(inst)
	return inst


func _collision_for(inst: Node3D) -> void:
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mmi := mi as MeshInstance3D
		if mmi.mesh == null:
			continue
		var wa: AABB = mmi.global_transform * mmi.get_aabb()
		if wa.size.length() < 0.05:
			continue
		var body := StaticBody3D.new()
		body.position = wa.get_center()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(maxf(wa.size.x, 0.2), maxf(wa.size.y, 0.2), maxf(wa.size.z, 0.2))
		cs.shape = bs
		body.add_child(cs)
		add_child(body)


# ---------------------------------------------------------------- spawning / waves

func _spawn_player(mech_id: String) -> void:
	if is_instance_valid(player):
		player.remove_from_group("player")
		player.queue_free()
	var stats: Dictionary = GameState.PLAYER_STATS[mech_id]
	player = CharacterBody3D.new()
	player.set_script(MechScript)
	player.role = "player"
	player.mech_id = mech_id
	player.model_path = String(stats["model"])
	player.max_hp = int(stats["hp"])
	player.hp = player.max_hp
	player.move_speed = float(stats["speed"])
	player.punch_dmg = int(stats["punch"])
	player.kick_dmg = int(stats["kick"])
	player.sword_dmg = int(stats["sword"])
	player.cd_mult = float(stats["cd_mult"])
	player.visual_scale = float(stats["scale"])
	player.score_value = 0
	add_child(player)
	player.global_position = Vector3(0, 0.25, 7)
	player.snap_camera()
	player.add_to_group("player")
	player.died.connect(_on_player_died)
	GameState.sync_player_hp(player.hp, player.max_hp)


func _spawn_enemy(key: String, at_pos: Vector3 = Vector3.ZERO, use_pos: bool = false) -> void:
	var def: Dictionary = GameState.ENEMY_STATS[key]
	var mult: Dictionary = GameState.enemy_mult(GameState.wave)
	var e := CharacterBody3D.new()
	e.set_script(MechScript)
	e.role = String(def["role"])
	e.mech_id = {"Mike": "Mike", "Stan": "Stan", "Leela": "Leela", "MiniBoss": "George", "Boss": "Stan"}[key]
	e.model_path = String(def["model"])
	e.max_hp = int(int(def["hp"]) * float(mult["hp"]))
	e.hp = e.max_hp
	e.move_speed = float(def["speed"]) * float(mult["speed"])
	e.punch_dmg = int(int(def["punch"]) * float(mult["dmg"]))
	e.kick_dmg = int(int(def["kick"]) * float(mult["dmg"]))
	e.sword_dmg = int(int(def["sword"]) * float(mult["dmg"]))
	e.shot_dmg = int(int(def["shot"]) * float(mult["dmg"]))
	e.cd_mult = float(def["cd_mult"])
	e.visual_scale = float(def["scale"])
	e.score_value = int(def["score"])
	add_child(e)
	var spawn_pos := at_pos
	if not use_pos:
		var tries := 0
		while tries < 8:
			var ang := randf() * TAU
			var dist := randf_range(12.0, 19.0)
			spawn_pos = Vector3(cos(ang) * dist, 0.25, sin(ang) * dist)
			if spawn_pos.distance_to(player.global_position) > 9.0:
				break
			tries += 1
	e.global_position = spawn_pos
	e.add_to_group("enemies")
	e.died.connect(_on_enemy_died)
	var col: Color = {"George": Color(1.0, 0.8, 0.3), "Mike": Color(1.0, 0.55, 0.2), "Leela": Color(0.3, 0.85, 1.0), "Stan": Color(0.75, 0.4, 1.0)}[e.mech_id]
	FX.portal(self, e.global_position + Vector3(0, 0.15, 0), col)
	if e.role == "boss" or e.role == "miniboss":
		boss_ref = e
		boss_adds_stage = 0
		GameState.boss_title = "الزعيم: ستان العملاق" if e.role == "boss" else "حارس البوابة: جورج"
		GameState.boss_hp_changed.emit(e.hp, e.max_hp, true)
		if e.role == "boss":
			GameState.show_banner("الزعيم ظهر!", "اهزم ستان العملاق لإنهاء المعركة!")


func _spawn_wave(w: int) -> void:
	spawn_queue = GameState.wave_spawn_list(w)
	wave_active = true
	spawn_timer = 0.5
	GameState.show_banner("الموجة %d" % w, GameState.wave_subtitle(w))
	_sfx2d("build.mp3", -9.0, 1.0)
	print("WAVE_START %d spawns=%s" % [w, str(spawn_queue)])


func _wave_cleared() -> void:
	if victory_t > 0.0 or GameState.wave >= GameState.TOTAL_WAVES:
		return
	wave_active = false
	if is_instance_valid(player) and not player.get("dead"):
		player.heal(int(int(player.max_hp) * 0.3))
	GameState.set_energy_full()
	GameState.next_wave()
	GameState.show_banner("انتهت الموجة!", "تم إصلاح الدرع جزئياً — استعد!")
	_sfx2d("build.mp3", -10.0, 1.25)
	inter_wave_t = 2.5
	print("WAVE_CLEARED next=%d" % GameState.wave)


func _spawn_adds() -> void:
	GameState.show_banner("وصلت تعزيزات!", "")
	for k in ["Leela", "Mike"]:
		_spawn_enemy(k)
	print("BOSS_ADDS_SPAWNED stage=%d" % boss_adds_stage)


func _on_enemy_died(mech: Node) -> void:
	GameState.on_enemy_killed(int(mech.get("score_value")))
	if mech.get("role") == "boss":
		victory_t = 1.8
		boss_ref = null
		GameState.boss_hp_changed.emit(0, 1, false)
	elif mech.get("role") == "miniboss":
		boss_ref = null
		GameState.boss_hp_changed.emit(0, 1, false)


func _on_player_died(_mech: Node) -> void:
	if GameState.state == "playing":
		gameover_t = 1.4


func _victory() -> void:
	victory_t = 0.0
	wave_active = false
	GameState.set_state("victory")
	_sfx2d("build.mp3", -6.0, 1.1)
	print("VICTORY score=%d kills=%d" % [GameState.score, GameState.kills])


func _game_over() -> void:
	gameover_t = 0.0
	wave_active = false
	GameState.set_state("gameover")
	print("GAMEOVER wave=%d score=%d kills=%d" % [GameState.wave, GameState.score, GameState.kills])


func _start_run() -> void:
	get_tree().paused = false
	GameState.set_state("playing")
	_spawn_player(GameState.selected_mech)
	GameState.reset_run()
	boss_ref = null
	boss_adds_stage = 0
	victory_t = 0.0
	gameover_t = 0.0
	inter_wave_t = 0.0
	_spawn_wave(1)


func _on_start_requested() -> void:
	if GameState.state == "title":
		_start_run()


func _on_restart_requested() -> void:
	get_tree().paused = false
	GameState.autostart = true
	get_tree().reload_current_scene()


func _on_title_requested() -> void:
	get_tree().paused = false
	GameState.autostart = false
	get_tree().reload_current_scene()


func _toggle_pause() -> void:
	if GameState.state == "playing":
		get_tree().paused = true
		GameState.set_state("paused")
	elif GameState.state == "paused":
		get_tree().paused = false
		GameState.set_state("playing")


func _on_mech_selected(mech_id: String) -> void:
	if GameState.state == "title":
		_spawn_player(mech_id)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE or kc == KEY_P:
			if GameState.state == "playing" or GameState.state == "paused":
				_toggle_pause()


# ---------------------------------------------------------------- loop / tests

func _process(delta: float) -> void:
	_elapsed += delta
	_pulse_t += delta
	if wall_strip_mat:
		wall_strip_mat.emission_energy_multiplier = 1.25 + sin(_pulse_t * 2.4) * 0.7
	if ring_mat:
		ring_mat.emission_energy_multiplier = 1.8 + sin(_pulse_t * 1.7) * 0.35
	if _wind_player:
		_wind_player.volume_db = -60.0 if GameState.muted else -16.0
	if _birds_player:
		_birds_player.volume_db = -60.0 if GameState.muted else -27.0
	if OS.get_environment("MK_TEST") == "1":
		_test_log_t -= delta
		if _test_log_t <= 0.0:
			_test_log_t = 5.0
			var ppos := Vector3.ZERO
			if is_instance_valid(player):
				ppos = player.global_position
			var epos := Vector3.ZERO
			var earr := get_tree().get_nodes_in_group("enemies")
			if not earr.is_empty():
				epos = earr[0].global_position
			print("MK_TEST_STATUS t=%.0f state=%s wave=%d kills=%d score=%d player_hp=%d enemies=%d ppos=(%.1f,%.1f) e0pos=(%.1f,%.1f) dist_p0=%.1f" % [
				_elapsed * Engine.time_scale, GameState.state, GameState.wave, GameState.kills,
				GameState.score, GameState.hp, earr.size(), ppos.x, ppos.z, epos.x, epos.z,
				ppos.distance_to(epos)])
		if GameState.wave >= 2 or GameState.state == "victory":
			print("TEST_PASS wave=%d kills=%d score=%d player_hp=%d elapsed=%.1f" % [GameState.wave, GameState.kills, GameState.score, GameState.hp, _elapsed])
			get_tree().quit(0)
		elif GameState.state == "gameover":
			print("TEST_FAIL_EARLY player_died wave=%d kills=%d score=%d elapsed=%.1f" % [GameState.wave, GameState.kills, GameState.score, _elapsed])
			get_tree().quit(1)
		elif _elapsed > 90.0:
			print("TEST_FAIL timeout state=%s wave=%d kills=%d player_hp=%d" % [GameState.state, GameState.wave, GameState.kills, GameState.hp])
			get_tree().quit(1)
	if OS.get_environment("MK_SHOT") == "1":
		if _shot_taken == 0 and _elapsed > 9.0:
			_take_shot(1)
		elif _shot_taken == 1 and _elapsed > 18.0:
			_take_shot(2)
			print("MK_SHOT_DONE")
			get_tree().quit(0)
	if GameState.state != "playing":
		return
	if victory_t > 0.0:
		victory_t -= delta
		if victory_t <= 0.0:
			_victory()
		return
	if gameover_t > 0.0:
		gameover_t -= delta
		if gameover_t <= 0.0:
			_game_over()
		return
	if wave_active:
		if not spawn_queue.is_empty():
			spawn_timer -= delta
			if spawn_timer <= 0.0:
				spawn_timer = 0.85
				_spawn_enemy(String(spawn_queue.pop_front()))
		elif get_tree().get_nodes_in_group("enemies").is_empty():
			_wave_cleared()
	elif inter_wave_t > 0.0:
		inter_wave_t -= delta
		if inter_wave_t <= 0.0:
			_spawn_wave(GameState.wave)
	if is_instance_valid(boss_ref) and not boss_ref.get("dead"):
		var frac: float = float(boss_ref.hp) / float(maxi(1, int(boss_ref.max_hp)))
		if boss_adds_stage == 0 and frac < 0.66:
			boss_adds_stage = 1
			_spawn_adds()
		elif boss_adds_stage == 1 and frac < 0.33:
			boss_adds_stage = 2
			_spawn_adds()


func _take_shot(n: int) -> void:
	_shot_taken = n
	DirAccess.make_dir_absolute("/home/user/shots")
	var path := "/home/user/shots/mech_shot_%d.png" % n
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(path)
		print("SHOT_SAVED ", path, " size=", img.get_size())


# ---------------------------------------------------------------- audio

func _get_stream(file_name: String) -> AudioStream:
	if _stream_cache.has(file_name):
		return _stream_cache[file_name]
	var bytes := FileAccess.get_file_as_bytes("res://assets/audio/" + file_name)
	if bytes.is_empty():
		_stream_cache[file_name] = null
		return null
	var st := AudioStreamMP3.new()
	st.data = bytes
	_stream_cache[file_name] = st
	return st


func _sfx2d(file_name: String, vol_db: float = -8.0, pitch: float = 1.0) -> void:
	if GameState.muted:
		return
	var stream := _get_stream(file_name)
	if stream == null:
		return
	var ap := AudioStreamPlayer.new()
	ap.stream = stream
	ap.volume_db = vol_db
	ap.pitch_scale = pitch
	get_tree().root.add_child(ap)
	ap.play()
	ap.finished.connect(ap.queue_free)


func _ambience() -> void:
	var wind_stream := _get_stream("wind_ambient.mp3")
	if wind_stream:
		_wind_player = AudioStreamPlayer.new()
		_wind_player.stream = wind_stream
		_wind_player.volume_db = -16.0
		add_child(_wind_player)
		_wind_player.play()
	var birds_stream := _get_stream("birds.mp3")
	if birds_stream:
		_birds_player = AudioStreamPlayer.new()
		_birds_player.stream = birds_stream
		_birds_player.volume_db = -27.0
		add_child(_birds_player)
		_birds_player.play()
