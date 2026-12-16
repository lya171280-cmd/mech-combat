extends Node3D
## Main — Mech Combat Arena!

var player: CharacterBody3D
var enemies_alive := 0

func _ready() -> void:
	_build_env()
	_spawn_player()
	_spawn_wave()
	_build_ui()
	_ambience()
	print("MECH_COMBAT_READY")
	if OS.get_environment("MK_SHOT") == "1":
		await get_tree().create_timer(3.5).timeout
		get_viewport().get_texture().get_image().save_png("/home/user/shots/mech_combat_01.png")
		print("SHOT_SAVED!")
		await get_tree().create_timer(3.0).timeout
		get_viewport().get_texture().get_image().save_png("/home/user/shots/mech_combat_02.png")
		print("SHOT_SAVED2!")
		get_tree().quit()

func _build_env() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color(0.15, 0.18, 0.25)
	mat.sky_horizon_color = Color(0.35, 0.3, 0.25)
	sky.sky_material = mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_density = 0.005
	env.glow_enabled = true
	env.glow_intensity = 0.3
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.light_color = Color(1, 0.95, 0.85)
	add_child(sun)
	# industrial floor!
	var floor_body := StaticBody3D.new()
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.25, 0.26, 0.28)
	m.metallic = 0.4
	m.roughness = 0.7
	plane.material = m
	floor_mesh.mesh = plane
	floor_body.add_child(floor_mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(60, 1, 60)
	col.shape = shape
	col.position.y = -0.5
	floor_body.add_child(col)
	add_child(floor_body)
	# industrial pillars!
	for i in range(8):
		var angle: float = TAU * i / 8.0
		_spawn_pillar(Vector3(cos(angle) * 18, 0, sin(angle) * 18))

func _spawn_pillar(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.5, 7, 2.5)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.32, 0.3)
	m.metallic = 0.5
	m.roughness = 0.6
	box.material = m
	mesh.mesh = box
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.5, 7, 2.5)
	col.shape = shape
	col.position.y = 3.5
	body.add_child(col)
	body.position = pos
	add_child(body)

func _spawn_player() -> void:
	player = CharacterBody3D.new()
	player.set_script(load("res://scripts/mech.gd"))
	player.is_player = true
	player.add_to_group("player")
	add_child(player)
	player.position = Vector3(0, 1, 0)

func _spawn_wave() -> void:
	var count := 2 + GameState.wave
	for i in range(count):
		await get_tree().create_timer(0.8).timeout
		var e := CharacterBody3D.new()
		e.set_script(load("res://scripts/mech.gd"))
		e.add_to_group("enemies")
		var angle: float = TAU * i / max(1, count) + randf() * 0.6
		var dist := 14.0 + randf() * 6.0
		e.position = Vector3(cos(angle) * dist, 1, sin(angle) * dist)
		add_child(e)
		enemies_alive += 1

func _process(_delta: float) -> void:
	if enemies_alive > 0:
		var alive := get_tree().get_nodes_in_group("enemies").size()
		if alive == 0:
			enemies_alive = -1
			GameState.next_wave()
			GameState.heal(30)
			await get_tree().create_timer(2.5).timeout
			_spawn_wave()

func _build_ui() -> void:
	add_child(load("res://scripts/mech_ui.gd").new())

func _ambience() -> void:
	var wind := AudioStreamPlayer.new()
	var abs_w := ProjectSettings.globalize_path("res://assets/audio/wind_ambient.mp3")
	if FileAccess.file_exists(abs_w):
		var st := AudioStreamMP3.new()
		st.data = FileAccess.get_file_as_bytes(abs_w)
		st.loop = true
		wind.stream = st
		wind.volume_db = -10
		add_child(wind)
		wind.play()
