extends CharacterBody3D
## Mech — unified controller for player / melee enemy / shooter / miniboss / boss.
## Visuals come from the repo GLB mechs (skinned, 18-20 animations each).
## Animation is driven by an AnimationTree state machine:
##   Idle / Walk / Run (locomotion) <-> Punch / Kick / SwordSlash / Shoot -> HitRecieve_1, Death.
## Combat: facing-checked melee arcs, projectiles for shooters, dash for the player,
## knockback, hit-flash materials, sparks/explosions, camera trauma (player only).
## Player poise: light hits never interrupt the player; only heavy hits (kick/sword) stagger.

signal died(mech)

const FX := preload("res://scripts/fx.gd")
const PROJECTILE := preload("res://scripts/projectile.gd")
const AUDIO_DIR := "res://assets/audio/"
const MODEL_YAW_OFFSET := 0.0  # verified visually via MK_SHOT screenshots
const ARENA_RADIUS := 24.6

const ATTACKS := {
	"punch": {"anim": "Punch", "cd": 0.5, "range": 3.2, "arc": 0.30, "hit_frac": 0.45, "knock": 3.0, "energy": 0.0},
	"kick": {"anim": "Kick", "cd": 0.85, "range": 3.5, "arc": 0.45, "hit_frac": 0.5, "knock": 6.5, "energy": 0.0},
	"sword": {"anim": "SwordSlash", "cd": 1.15, "range": 3.9, "arc": 0.60, "hit_frac": 0.45, "knock": 4.0, "energy": 18.0},
	"shoot": {"anim": "Shoot", "cd": 1.7, "range": 0.0, "arc": 0.0, "hit_frac": 0.3, "knock": 0.0, "energy": 0.0},
}
const LOCO_ANIMS := ["Idle", "Walk", "Run"]
const FX_COLORS := {"George": Color(1.0, 0.8, 0.3), "Mike": Color(1.0, 0.55, 0.2), "Leela": Color(0.3, 0.85, 1.0), "Stan": Color(0.75, 0.4, 1.0)}

# --- identity / stats (set by main.gd before add_child) ---
var role: String = "melee"  # player | melee | shooter | miniboss | boss
var model_path: String = "res://assets/mechs/Mike_opt.glb"
var mech_id: String = "Mike"
var max_hp: int = 100
var hp: int = 100
var move_speed: float = 5.0
var punch_dmg: int = 15
var kick_dmg: int = 22
var sword_dmg: int = 30
var shot_dmg: int = 12
var cd_mult: float = 1.0
var visual_scale: float = 1.0
var score_value: int = 100

# --- runtime state ---
var dead := false
var attacking := false
var hitstun := 0.0
var attack_cd := 0.0
var dash_cd := 0.0
var dash_time := 0.0
var dash_dir := Vector3.ZERO
var knockback := Vector3.ZERO
var _cur_yaw := 0.0
var _desired_yaw := 0.0
var _last_move_dir := Vector3(0, 0, 1)
var _attack_kind := ""
var _burst_shot := false
var attack_t := 0.0
var _hit_done := false
var shot_cd := 0.8
var burst_left := 0
var burst_timer := 5.0
var enraged := false
var flash_t := 0.0
var trauma := 0.0
var death_t := 0.0
var step_acc := 0.0
var strafe_phase := 0.0
var _last_check_pos := Vector3.ZERO
var _pos_check_t := 0.0
var _unstuck_t := 0.0
var _unstuck_dir := Vector3.ZERO
var title_t := 0.0
var gesture_t := 0.0

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var playback: AnimationNodeStateMachinePlayback
var loco_state := "Idle"
var model_root: Node3D
var camera: Camera3D
var _cam_pos := Vector3.ZERO
var hp_label: Label3D
var _anim_len := {}
var _flash_mats: Array = []
var _rng := RandomNumberGenerator.new()
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

static var _stream_cache := {}


func _ready() -> void:
	_rng.randomize()
	_cur_yaw = randf() * TAU if role != "player" else PI
	_desired_yaw = _cur_yaw
	strafe_phase = randf() * TAU
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.85 * clampf(visual_scale, 1.0, 1.5)
	cap.height = 2.6 * visual_scale
	col.shape = cap
	col.position.y = cap.height * 0.5
	add_child(col)
	_load_model()
	if role == "player":
		camera = Camera3D.new()
		camera.position = Vector3(0, 8.2, 12.5)
		camera.fov = 55.0
		camera.current = true
		add_child(camera)
		_cam_pos = camera.global_position
	else:
		_make_hp_label()
	print("MECH_READY role=%s id=%s hp=%d anims=%d" % [role, mech_id, hp, _anim_len.size()])


# ---------------------------------------------------------------- model / animation

func _load_model() -> void:
	var ps := load(model_path) as PackedScene
	if ps == null:
		printerr("MECH_MODEL_LOAD_FAILED: ", model_path)
		return
	model_root = ps.instantiate() as Node3D
	model_root.scale = Vector3.ONE * visual_scale
	model_root.rotation.y = _cur_yaw + MODEL_YAW_OFFSET
	add_child(model_root)
	anim_player = _find_animation_player(model_root)
	if anim_player == null:
		printerr("MECH_NO_ANIMPLAYER: ", model_path)
		return
	for anim_name in anim_player.get_animation_list():
		var a := anim_player.get_animation(anim_name)
		_anim_len[anim_name] = a.length if a else 0.6
		if a and anim_name in LOCO_ANIMS:
			a.loop_mode = Animation.LOOP_LINEAR
	_build_animation_tree()
	_collect_flash_materials()
	# no initial travel: the state machine starts at Idle (loco_state already "Idle")


func _find_animation_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var r := _find_animation_player(c)
		if r:
			return r
	return null


func _state_node(anim_name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = anim_name
	return n


func _tr(sm: AnimationNodeStateMachine, a: String, b: String, xf: float) -> void:
	var t := AnimationNodeStateMachineTransition.new()
	t.xfade_time = xf
	sm.add_transition(a, b, t)


func _build_animation_tree() -> void:
	anim_tree = AnimationTree.new()
	var sm := AnimationNodeStateMachine.new()
	var wanted: Array = LOCO_ANIMS.duplicate()
	for k in ATTACKS.keys():
		wanted.append(ATTACKS[k]["anim"])
	wanted.append("HitRecieve_1")
	wanted.append("Death")
	var present: Array = []
	for anim_name in wanted:
		if anim_player.has_animation(anim_name) and not (anim_name in present):
			sm.add_node(anim_name, _state_node(anim_name))
			present.append(anim_name)
	if not present.is_empty():
		sm.set("start_node", present[0])
	for a in LOCO_ANIMS:
		if not (a in present):
			continue
		for b in LOCO_ANIMS:
			if a != b and (b in present):
				_tr(sm, a, b, 0.12)
	for a in LOCO_ANIMS:
		if not (a in present):
			continue
		_tr(sm, a, "HitRecieve_1", 0.05)
		for k in ATTACKS.keys():
			var an: String = ATTACKS[k]["anim"]
			if an in present:
				_tr(sm, a, an, 0.05)
	for k in ATTACKS.keys():
		var an2: String = ATTACKS[k]["anim"]
		if not (an2 in present):
			continue
		for b in LOCO_ANIMS:
			if b in present:
				_tr(sm, an2, b, 0.18)
		_tr(sm, an2, "HitRecieve_1", 0.05)
	for a in present:
		_tr(sm, a, "Death", 0.08)
	anim_tree.tree_root = sm
	add_child(anim_tree)
	anim_tree.root_node = anim_tree.get_path_to(anim_player)
	anim_tree.active = true
	playback = anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback


func _travel(state_name: String) -> void:
	if playback == null or anim_tree == null:
		return
	if not anim_tree.is_inside_tree() or not anim_tree.active:
		return
	if not anim_player.has_animation(state_name):
		state_name = "Idle"
	if playback.get_current_node() != state_name:
		playback.travel(state_name)


func _anim_duration(anim_name: String) -> float:
	if _anim_len.has(anim_name):
		return float(_anim_len[anim_name])
	return 0.6


func _collect_flash_materials() -> void:
	if model_root == null:
		return
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		var mmi := mi as MeshInstance3D
		if mmi.mesh == null:
			continue
		for s in mmi.mesh.get_surface_count():
			var m := mmi.get_surface_override_material(s)
			if m == null:
				m = mmi.mesh.surface_get_material(s)
			if m is StandardMaterial3D:
				var dup: StandardMaterial3D = (m as StandardMaterial3D).duplicate()
				dup.emission_enabled = true
				dup.emission = Color(1.0, 0.35, 0.25)
				dup.emission_energy_multiplier = 0.0
				mmi.set_surface_override_material(s, dup)
				_flash_mats.append(dup)


func _make_hp_label() -> void:
	hp_label = Label3D.new()
	hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	hp_label.no_depth_test = true
	hp_label.pixel_size = 0.0075
	hp_label.font_size = 64
	hp_label.outline_size = 14
	hp_label.outline_modulate = Color(0, 0, 0, 0.9)
	hp_label.position = Vector3(0, 5.75 * visual_scale, 0)
	hp_label.text = str(hp)
	_update_hp_label()
	add_child(hp_label)


func _update_hp_label() -> void:
	if hp_label == null:
		return
	hp_label.text = str(hp)
	var f: float = clampf(float(hp) / float(maxi(1, max_hp)), 0.0, 1.0)
	hp_label.modulate = Color(1.0 - f, 0.35 + 0.65 * f, 0.25)


# ---------------------------------------------------------------- audio helpers

func _get_stream(file_name: String) -> AudioStream:
	if _stream_cache.has(file_name):
		return _stream_cache[file_name]
	var bytes := FileAccess.get_file_as_bytes(AUDIO_DIR + file_name)
	if bytes.is_empty():
		_stream_cache[file_name] = null
		return null
	var st := AudioStreamMP3.new()
	st.data = bytes
	st.loop = false
	_stream_cache[file_name] = st
	return st


func _sfx(file_name: String, vol_db: float = -8.0, pitch: float = 1.0, at_pos: Vector3 = Vector3.ZERO, positional: bool = true) -> void:
	if GameState.muted:
		return
	var stream := _get_stream(file_name)
	if stream == null:
		return
	if positional:
		var ap := AudioStreamPlayer3D.new()
		ap.stream = stream
		ap.volume_db = vol_db
		ap.pitch_scale = pitch
		ap.max_distance = 45.0
		var host := get_tree().current_scene
		if host == null:
			return
		host.add_child(ap)
		ap.global_position = at_pos if at_pos != Vector3.ZERO else global_position + Vector3(0, 1.5, 0)
		ap.play()
		ap.finished.connect(ap.queue_free)
	else:
		var ap2 := AudioStreamPlayer.new()
		ap2.stream = stream
		ap2.volume_db = vol_db
		ap2.pitch_scale = pitch
		get_tree().root.add_child(ap2)
		ap2.play()
		ap2.finished.connect(ap2.queue_free)


# ---------------------------------------------------------------- combat

func try_attack(kind: String) -> bool:
	if dead or attacking or hitstun > 0.0 or attack_cd > 0.0:
		return false
	if not ATTACKS.has(kind):
		return false
	if role == "player" and GameState.state != "playing":
		return false
	if kind == "shoot" and (role == "player" or shot_cd > 0.0):
		return false
	var a: Dictionary = ATTACKS[kind]
	if role == "player" and float(a.get("energy", 0.0)) > 0.0:
		if not GameState.use_energy(float(a["energy"])):
			_sfx("hit.mp3", -20.0, 0.6, Vector3.ZERO, false)
			return false
	_burst_shot = (kind == "shoot" and burst_left > 0)
	attacking = true
	_hit_done = false
	_attack_kind = kind
	var anim_name: String = _resolve_anim(String(a["anim"]))
	attack_t = _anim_duration(anim_name)
	_travel(anim_name)
	if kind == "sword":
		_sfx("chop.mp3", -14.0, 1.0)
	elif kind == "kick":
		_sfx("step.mp3", -16.0, 0.8)
	return true


func try_dash() -> bool:
	if role != "player" or dead or dash_cd > 0.0 or dash_time > 0.0:
		return false
	if GameState.state != "playing":
		return false
	if not GameState.use_energy(22.0):
		return false
	var d := _last_move_dir
	if d.length() < 0.1:
		d = Vector3(sin(_cur_yaw), 0, cos(_cur_yaw))
	dash_dir = d.normalized()
	dash_time = 0.18
	dash_cd = 0.55
	_sfx("step.mp3", -12.0, 1.5, Vector3.ZERO, false)
	FX.sparks(get_tree().current_scene, global_position + Vector3(0, 0.4, 0), Color(0.3, 0.85, 1.0), 12, 3.5, 0.35, 0.05)
	add_trauma(0.12)
	return true


func _resolve_anim(anim_name: String) -> String:
	if anim_player and anim_player.has_animation(anim_name):
		return anim_name
	return "Idle"


func _tick_attack(delta: float) -> void:
	if not attacking:
		return
	attack_t -= delta
	var a: Dictionary = ATTACKS[_attack_kind]
	var anim_name: String = _resolve_anim(String(a["anim"]))
	var dur := _anim_duration(anim_name)
	var hit_time: float = dur * float(a.get("hit_frac", 0.45))
	if not _hit_done and (dur - attack_t) >= hit_time:
		_hit_done = true
		if _attack_kind == "shoot":
			_fire_shot()
		else:
			_melee_hit(_attack_kind)
	if attack_t <= 0.0:
		attacking = false
		var cd: float = float(a["cd"]) * cd_mult
		if _attack_kind == "shoot":
			cd = 0.45 if _burst_shot else cd
			shot_cd = randf_range(0.1, 0.7)
		attack_cd = cd
		_burst_shot = false
		_travel(loco_state)


func _damage_for(kind: String) -> int:
	match kind:
		"punch":
			return punch_dmg
		"kick":
			return kick_dmg
		"sword":
			return sword_dmg
	return punch_dmg


func _melee_hit(kind: String) -> void:
	var a: Dictionary = ATTACKS[kind]
	var group := "enemies" if role == "player" else "player"
	var rng: float = float(a["range"])
	var arc: float = float(a["arc"])
	var knock: float = float(a["knock"])
	var heavy := kind == "kick" or kind == "sword"
	var fwd := Vector3(sin(_cur_yaw), 0, cos(_cur_yaw))
	var hits := 0
	var first_pos := global_position
	for t in get_tree().get_nodes_in_group(group):
		if t.get("dead") == true:
			continue
		var vr: float = 1.0
		var vv = t.get("visual_scale")
		if vv != null:
			vr = float(vv)
		var to: Vector3 = t.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > rng + 1.1 * vr or d < 0.01:
			continue
		if d > 1.1 * vr:
			if to.normalized().dot(fwd) < arc:
				continue
		# grappling-distance targets always connect (bodies are already touching)
		if t.has_method("take_damage"):
			t.take_damage(_damage_for(kind), global_position, knock, heavy)
			hits += 1
			if first_pos == global_position:
				first_pos = t.global_position + Vector3(0, 1.3 * vr, 0)
	if hits > 0:
		var col: Color = Color(1.0, 0.75, 0.3) if kind != "sword" else Color(0.7, 0.5, 1.0)
		FX.sparks(get_tree().current_scene, first_pos, col, 16, 6.0, 0.4, 0.07)
		if kind == "sword":
			_sfx("chop.mp3", -6.0, 1.0, first_pos)
		else:
			_sfx("hit.mp3", -6.0, 0.9 if kind == "punch" else 0.7, first_pos)
		if role == "player":
			add_trauma(0.1 if kind == "punch" else 0.18 if kind == "kick" else 0.24)
	else:
		_sfx("hit.mp3", -22.0, 1.5, global_position + fwd * 2.0)


func _fire_shot() -> void:
	var target := _get_target_node()
	if target == null:
		return
	var fwd := Vector3(sin(_cur_yaw), 0, cos(_cur_yaw))
	var from := global_position + fwd * 1.3 + Vector3(0, 1.75 * visual_scale, 0)
	var tvr: float = 1.0
	var tv = target.get("visual_scale")
	if tv != null:
		tvr = float(tv)
	var aim: Vector3 = (target.global_position + Vector3(0, 1.35 * tvr, 0)) - from
	var spread := 0.035 if role == "boss" else 0.06
	aim = aim.rotated(Vector3.UP, randf_range(-spread, spread))
	var scene := get_tree().current_scene
	if scene == null:
		return
	var p: Node3D = PROJECTILE.new()
	scene.add_child(p)
	p.setup(from, aim.normalized(), 24.0, shot_dmg, "player")
	p.global_position = from
	FX.muzzle(scene, from, aim.normalized(), Color(1.0, 0.6, 0.2))
	_sfx("hit.mp3", -10.0, 1.7, from)


func take_damage(amount: int, from_pos: Vector3, knock: float = 3.0, heavy: bool = false) -> void:
	if dead:
		return
	if role == "player" and GameState.state != "playing":
		return
	hp = maxi(0, hp - amount)
	flash_t = 1.0
	_update_hp_label()
	var away: Vector3 = global_position - from_pos
	away.y = 0.0
	if away.length() > 0.05:
		var kb := knock * (0.5 if role == "player" and not heavy else 1.0)
		knockback += away.normalized() * kb
		if knockback.length() > 9.0:
			knockback = knockback.normalized() * 9.0
	if role == "player":
		# player poise: light hits (punches/projectiles) never interrupt; only heavy hits stagger
		if heavy:
			hitstun = 0.28
			attacking = false
			_travel("HitRecieve_1")
	else:
		var armored := (role == "boss" or role == "miniboss") and amount < 35
		if not armored:
			hitstun = 0.32
			attacking = false
			burst_left = 0
			_travel("HitRecieve_1")
		else:
			hitstun = maxf(hitstun, 0.1)
	if role == "boss":
		GameState.boss_hp_changed.emit(hp, max_hp, true)
		if not enraged and hp < max_hp / 2 and hp > 0:
			enraged = true
			move_speed *= 1.15
			cd_mult *= 0.8
			GameState.show_banner("الزعيم غاضب!", "هجومه صار أسرع وأقوى!")
			FX.explosion(get_tree().current_scene, global_position + Vector3(0, 2.0, 0), Color(1.0, 0.3, 0.2), false)
	if role == "player":
		GameState.sync_player_hp(hp, max_hp)
		add_trauma(0.28)
	if hp <= 0:
		die()


func heal(amount: int) -> void:
	if dead:
		return
	hp = mini(max_hp, hp + amount)
	_update_hp_label()
	if role == "player":
		GameState.sync_player_hp(hp, max_hp)
	FX.sparks(get_tree().current_scene, global_position + Vector3(0, 1.2, 0), Color(0.4, 1.0, 0.5), 14, 2.5, 0.6, 0.06, Vector3.UP, 35.0)


func die() -> void:
	if dead:
		return
	dead = true
	attacking = false
	velocity = Vector3.ZERO
	knockback = Vector3.ZERO
	_travel("Death")
	if role != "player":
		remove_from_group("enemies")
		add_to_group("dying")
	var col: Color = FX_COLORS.get(mech_id, Color(1.0, 0.6, 0.2))
	var centre := global_position + Vector3(0, 1.5 * visual_scale, 0)
	FX.explosion(get_tree().current_scene, centre, col, role == "boss" or role == "miniboss")
	_sfx("hit.mp3", -5.0, 0.5, centre)
	_sfx("hit.mp3", -8.0, 0.32, centre)
	if role == "player":
		add_trauma(0.7)
		death_t = 999999.0  # player body stays (game-over scene keeps camera)
	else:
		death_t = 3.2 if role == "boss" else 2.4
	died.emit(self)


func add_trauma(v: float) -> void:
	trauma = minf(1.0, trauma + v)


func snap_camera() -> void:
	if camera != null and is_instance_valid(camera):
		_cam_pos = global_position + Vector3(0, 8.2, 12.5)
		camera.global_position = _cam_pos


# ---------------------------------------------------------------- movement / AI

func _physics_process(delta: float) -> void:
	if dead:
		if role != "player":
			death_t -= delta
			if death_t <= 0.0:
				queue_free()
		return
	attack_cd = maxf(0.0, attack_cd - delta)
	dash_cd = maxf(0.0, dash_cd - delta)
	hitstun = maxf(0.0, hitstun - delta)
	shot_cd = maxf(0.0, shot_cd - delta)
	_tick_attack(delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif velocity.y < 0.0:
		velocity.y = -1.0
	var desired := Vector3.ZERO
	if role == "player":
		desired = _player_desired(delta)
	else:
		desired = _ai_desired(delta, false)
	if role != "player" or GameState.autopilot:
		desired = _apply_unstuck(delta, desired)
	if attacking:
		desired *= 0.22
	if dash_time > 0.0:
		dash_time -= delta
		velocity.x = dash_dir.x * 15.0
		velocity.z = dash_dir.z * 15.0
	else:
		velocity.x = desired.x + knockback.x
		velocity.z = desired.z + knockback.z
	knockback = knockback.move_toward(Vector3.ZERO, 16.0 * delta)
	move_and_slide()
	_clamp_arena()
	_face_update(delta)
	_update_anim(Vector2(velocity.x, velocity.z).length())
	_footsteps(delta)


func _apply_unstuck(delta: float, desired: Vector3) -> Vector3:
	if _unstuck_t > 0.0:
		_unstuck_t -= delta
		return _unstuck_dir * move_speed
	_pos_check_t -= delta
	if _pos_check_t <= 0.0:
		_pos_check_t = 0.5
		var moved := Vector2(global_position.x - _last_check_pos.x, global_position.z - _last_check_pos.z).length()
		_last_check_pos = global_position
		if moved < 0.3 and desired.length() > 2.0 and not attacking:
			var perp := Vector3(-desired.z, 0, desired.x).normalized()
			if randf() < 0.5:
				perp = -perp
			_unstuck_dir = perp
			_unstuck_t = 0.7
			printerr("UNSTUCK_TRIGGER ", mech_id, " role=", role)
	return desired


func _clamp_arena() -> void:
	var flat := Vector2(global_position.x, global_position.z)
	var d := flat.length()
	if d > ARENA_RADIUS:
		var s := ARENA_RADIUS / d
		global_position.x *= s
		global_position.z *= s


func _face_update(delta: float) -> void:
	if model_root == null:
		return
	if attacking:
		_cur_yaw = _desired_yaw
	else:
		_cur_yaw = lerp_angle(_cur_yaw, _desired_yaw, 1.0 - exp(-11.0 * delta))
	model_root.rotation.y = _cur_yaw + MODEL_YAW_OFFSET


func _update_anim(speed: float) -> void:
	if dead or attacking or hitstun > 0.0 or gesture_t > 0.0:
		return
	var want := "Idle"
	if speed > 4.3:
		want = "Run"
	elif speed > 0.7:
		want = "Walk"
	loco_state = want
	_travel(want)


func _player_desired(delta: float) -> Vector3:
	if GameState.state == "title":
		_desired_yaw += delta * 0.35
		title_t += delta
		gesture_t = maxf(0.0, gesture_t - delta)
		if title_t > 6.0 and gesture_t <= 0.0:
			title_t = 0.0
			gesture_t = 1.6
			_travel("Hello")
		elif gesture_t <= 0.0 and title_t > 1.7:
			_travel("Idle")
		return Vector3.ZERO
	if GameState.state != "playing":
		return Vector3.ZERO
	if GameState.autopilot:
		return _ai_desired(delta, true)
	var iv := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		iv.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		iv.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		iv.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		iv.y += 1.0
	if iv == Vector2.ZERO:
		var joy = get_tree().get_first_node_in_group("touch_joystick")
		if joy != null and joy.get("is_pressed") == true:
			iv = joy.get("output")
	if iv.length() > 0.01:
		if iv.length() > 1.0:
			iv = iv.normalized()
		_last_move_dir = Vector3(iv.x, 0, iv.y)
		_desired_yaw = atan2(iv.x, iv.y)
	if Input.is_key_pressed(KEY_J):
		try_attack("punch")
	if Input.is_key_pressed(KEY_K):
		try_attack("kick")
	if Input.is_key_pressed(KEY_L):
		try_attack("sword")
	if Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_SHIFT):
		try_dash()
	return Vector3(iv.x, 0, iv.y) * move_speed


func _get_target_node() -> Node3D:
	if role == "player":
		var best: Node3D = null
		var bd := 1e9
		for e in get_tree().get_nodes_in_group("enemies"):
			if e.get("dead") == true:
				continue
			var d: float = global_position.distance_to(e.global_position)
			if d < bd:
				bd = d
				best = e
		return best
	var p = get_tree().get_first_node_in_group("player")
	if p != null and p.get("dead") != true:
		return p
	return null


func _separation() -> Vector3:
	var push := Vector3.ZERO
	for e in get_tree().get_nodes_in_group("enemies"):
		if e == self:
			continue
		var away: Vector3 = global_position - e.global_position
		away.y = 0.0
		var d := away.length()
		if d > 0.05 and d < 2.4 * maxf(visual_scale, 1.0):
			push += away.normalized() * (2.4 - d) * 1.6
	var p = get_tree().get_first_node_in_group("player")
	if p != null and p != self:
		var away2: Vector3 = global_position - p.global_position
		away2.y = 0.0
		var d2 := away2.length()
		if d2 > 0.05 and d2 < 1.9:
			push += away2.normalized() * (1.9 - d2) * 1.2
	if push.length() > 3.0:
		push = push.normalized() * 3.0
	return push


func _ai_desired(delta: float, as_player: bool) -> Vector3:
	var node := _get_target_node()
	if node == null:
		return Vector3.ZERO
	var to: Vector3 = node.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to.normalized() if dist > 0.05 else Vector3.ZERO
	_last_move_dir = dir
	var time := Time.get_ticks_msec() * 0.001
	var strafe := Vector3(-dir.z, 0, dir.x) * sin(time * 0.8 + strafe_phase)
	var move := Vector3.ZERO
	if role == "shooter" and not as_player:
		var radial := clampf((dist - 10.5) / 4.0, -1.0, 1.0)
		move = dir * radial + strafe * 0.85 + _separation() * 0.7
		_desired_yaw = atan2(dir.x, dir.z)
		if shot_cd <= 0.0 and attack_cd <= 0.0 and not attacking and hitstun <= 0.0 and dist < 18.0:
			_cur_yaw = _desired_yaw
			try_attack("shoot")
	else:
		var approach := clampf((dist - 2.35) / 3.0, -0.55, 1.0)
		var strafe_amt := 0.25 if role == "boss" else 0.5
		var sep_scale := 0.5 if as_player else 0.8
		if as_player and dist < 2.2:
			# back off from the crowd instead of grinding into them
			approach = minf(approach, -0.25)
			sep_scale = 1.2
		move = dir * approach + strafe * strafe_amt + _separation() * sep_scale
		if dist < 5.0:
			_desired_yaw = atan2(dir.x, dir.z)
		elif move.length() > 0.15:
			_desired_yaw = atan2(move.x, move.z)
		if not attacking and hitstun <= 0.0 and attack_cd <= 0.0:
			if role == "boss" and not as_player:
				burst_timer -= delta
				if burst_left > 0:
					_cur_yaw = atan2(dir.x, dir.z)
					_desired_yaw = _cur_yaw
					if try_attack("shoot"):
						burst_left -= 1
				elif dist > 4.2 and burst_timer <= 0.0:
					burst_left = 3
					burst_timer = 7.0
				elif dist < 3.2:
					_cur_yaw = atan2(dir.x, dir.z)
					try_attack(_pick_melee(false))
			elif dist < (3.4 if as_player else 3.1):
				_cur_yaw = atan2(dir.x, dir.z)
				_desired_yaw = _cur_yaw
				try_attack(_pick_melee(as_player))
			if as_player and dist > 4.5 and dist < 8.5 and dash_cd <= 0.0 and randf() < delta * 0.6:
				try_dash()
	if move.length() > 1.0:
		move = move.normalized()
	return move * move_speed


func _pick_melee(as_player: bool = false) -> String:
	var r := randf()
	if as_player:
		return "sword" if r < 0.35 else "kick" if r < 0.65 else "punch"
	if role == "boss":
		return "sword" if r < 0.4 else "kick" if r < 0.7 else "punch"
	return "punch" if r < 0.5 else "kick" if r < 0.8 else "sword"


func _footsteps(delta: float) -> void:
	var sp := Vector2(velocity.x, velocity.z).length()
	if sp < 3.5 or not is_on_floor():
		return
	step_acc += sp * delta
	if step_acc > 2.2:
		step_acc = 0.0
		var vol := -13.0 if role == "player" else -19.0
		_sfx("step.mp3", vol, randf_range(0.92, 1.08))


# ---------------------------------------------------------------- per-frame (camera / flash)

func _process(delta: float) -> void:
	if flash_t > 0.0:
		flash_t = maxf(0.0, flash_t - delta * 3.5)
		var v := flash_t * 2.8
		for m in _flash_mats:
			(m as StandardMaterial3D).emission_energy_multiplier = v
	if role == "player" and camera != null and is_instance_valid(camera):
		var target_pos := global_position + Vector3(0, 8.2, 12.5)
		_cam_pos = _cam_pos.lerp(target_pos, 1.0 - exp(-4.5 * delta))
		var look := global_position + Vector3(0, 1.6, 0)
		var near_e := _get_target_node()
		if near_e != null:
			look = look.lerp(near_e.global_position + Vector3(0, 1.6, 0), 0.16)
		camera.global_position = _cam_pos
		if camera.global_position.distance_squared_to(look) > 0.01:
			camera.look_at(look, Vector3.UP)
		if trauma > 0.0:
			trauma = maxf(0.0, trauma - delta * 1.6)
			var s := trauma * trauma * 0.45
			camera.global_position += Vector3(randf_range(-s, s), randf_range(-s, s) * 0.6, randf_range(-s, s))
			camera.h_offset = randf_range(-s, s) * 0.4
		else:
			camera.h_offset = 0.0
