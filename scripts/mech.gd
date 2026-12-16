extends CharacterBody3D
## Mech — Quaternius mech + 20 anims! Player OR enemy!

const SPEED := 6.0
var hp := 150
var max_hp := 150
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var anim_player: AnimationPlayer
var model_root: Node3D
var is_player := false
var dead := false
var attack_cd := 0.0
var target: Node3D

func _ready() -> void:
	# collision!
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.9
	cap.height = 2.6
	col.shape = cap
	col.position.y = 1.3
	add_child(col)
	_load_model()
	if is_player:
		# camera!
		var cam := Camera3D.new()
		cam.position = Vector3(0, 7, 11)
		cam.fov = 55
		cam.current = true
		add_child(cam)
		cam.look_at_from_position(global_position + Vector3(0, 7, 11), global_position + Vector3(0, 1.5, 0), Vector3.UP)

func _process(delta: float) -> void:
	if is_player:
		var cam := get_node_or_null("Camera3D")
		if cam:
			var target := global_position + Vector3(0, 8, 12)
			cam.global_position = cam.global_position.lerp(target, 3.5 * delta)
			cam.look_at(global_position + Vector3(0, 1.5, 0), Vector3.UP)

func _load_model() -> void:
	var path := "res://assets/mechs/George_opt.glb" if is_player else "res://assets/mechs/%s_opt.glb" % ["Mike", "Stan", "Leela"].pick_random()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_p := ProjectSettings.globalize_path(path)
	var f := FileAccess.open(abs_p, FileAccess.READ)
	if f == null:
		return
	doc.append_from_buffer(f.get_buffer(f.get_length()), path.get_base_dir() + "/", state)
	var scene := doc.generate_scene(state)
	if scene == null:
		return
	model_root = scene
	add_child(scene)
	# find anim player!
	anim_player = _find_ap(scene)
	if anim_player:
		anim_player.play("Idle")
	print("MECH LOADED: ", path.get_file(), " anims: ", anim_player.get_animation_list().size() if anim_player else 0)

func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var r := _find_ap(c)
		if r:
			return r
	return null

func _physics_process(delta: float) -> void:
	if dead:
		return
	if not is_on_floor():
		velocity.y -= gravity * delta
	if attack_cd > 0:
		attack_cd -= delta
	if is_player:
		_player_move(delta)
	else:
		_ai_move(delta)
	move_and_slide()

func _player_move(_delta: float) -> void:
	var input := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input.z -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input.z += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input.x += 1
	if Input.is_key_pressed(KEY_SPACE):
		attack("Punch")
	if input.length() > 0:
		input = input.normalized()
		velocity.x = input.x * SPEED
		velocity.z = input.z * SPEED
		if model_root:
			model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(input.x, input.z), 0.15)
		if anim_player and attack_cd <= 0 and anim_player.current_animation != "Run":
			anim_player.play("Run")
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)
		if anim_player and attack_cd <= 0 and anim_player.current_animation != "Idle":
			anim_player.play("Idle")

func _ai_move(_delta: float) -> void:
	if target == null or not is_instance_valid(target):
		target = get_tree().get_first_node_in_group("player")
		return
	var to_t := target.global_position - global_position
	to_t.y = 0
	var dist := to_t.length()
	if dist > 2.5:
		var dir := to_t.normalized()
		velocity.x = dir.x * SPEED * 0.8
		velocity.z = dir.z * SPEED * 0.8
		if model_root:
			model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(dir.x, dir.z), 0.1)
		if anim_player and attack_cd <= 0 and anim_player.current_animation != "Run":
			anim_player.play("Run")
	else:
		velocity.x = 0
		velocity.z = 0
		if attack_cd <= 0:
			attack(["Punch", "Kick", "SwordSlash"].pick_random())

func attack(anim_name: String = "Punch") -> void:
	if attack_cd > 0 or dead:
		return
	attack_cd = 0.8
	if anim_player:
		anim_player.play(anim_name)
	_sfx("hit.mp3")
	await get_tree().create_timer(0.25).timeout
	if dead:
		return
	# damage check!
	var group := "enemies" if is_player else "player"
	var targets := get_tree().get_nodes_in_group(group)
	for t in targets:
		if global_position.distance_to(t.global_position) < 3.5:
			var dmg := 20 if anim_name == "Punch" else 30 if anim_name == "Kick" else 45
			if t.has_method("take_damage"):
				t.take_damage(dmg)

func take_damage(amount: int) -> void:
	if dead:
		return
	hp -= amount
	if anim_player:
		anim_player.play("HitRecieve_1")
	if hp <= 0:
		die()

func die() -> void:
	dead = true
	velocity = Vector3.ZERO
	if anim_player:
		anim_player.play("Death")
	if is_player:
		GameState.player_died.emit()
	else:
		GameState.on_enemy_killed()
	await get_tree().create_timer(3.0).timeout
	queue_free()

func _sfx(file: String) -> void:
	var ap := AudioStreamPlayer.new()
	var abs_p := ProjectSettings.globalize_path("res://assets/audio/" + file)
	if FileAccess.file_exists(abs_p):
		var stream := AudioStreamMP3.new()
		stream.data = FileAccess.get_file_as_bytes(abs_p)
		ap.stream = stream
		get_tree().root.add_child(ap)
		ap.play()
		ap.finished.connect(ap.queue_free)
