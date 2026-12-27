extends Node3D
## Projectile — fast emissive energy bolt.
## Moved manually (no physics body) for deterministic behaviour on mobile and headless tests.
## Collision = swept distance check against the target group's mech hit-centres each frame.

const FX := preload("res://scripts/fx.gd")

var velocity := Vector3.ZERO
var damage := 12
var target_group := "player"
var life := 3.0
var hit_during := 0.05


func setup(from_pos: Vector3, dir: Vector3, speed: float, dmg: int, group: String) -> void:
	velocity = dir.normalized() * speed
	damage = dmg
	target_group = group


func _ready() -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.55, 0.15)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.5, 0.12)
	m.emission_energy_multiplier = 4.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var bolt := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.1, 0.1, 0.85)
	box.material = m
	bolt.mesh = box
	add_child(bolt)
	var core := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.12
	sph.height = 0.24
	sph.material = m
	core.mesh = sph
	add_child(core)


func _process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	global_position += velocity * delta
	if global_position.y < 0.03:
		_impact()
		return
	if Vector2(global_position.x, global_position.z).length() > 30.0:
		queue_free()
		return
	var dir := velocity.normalized()
	if dir.length() > 0.1:
		var target_pos := global_position + dir * 2.0
		if target_pos.distance_squared_to(global_position) > 0.0001:
			look_at(target_pos, Vector3.UP)
	if hit_during > 0.0:
		hit_during -= delta
		return
	_check_hit()


func _check_hit() -> void:
	for t in get_tree().get_nodes_in_group(target_group):
		if t.get("dead") == true:
			continue
		var vr: float = 1.0
		var v = t.get("visual_scale")
		if v != null:
			vr = float(v)
		var centre: Vector3 = t.global_position + Vector3(0, 1.4 * vr, 0)
		if global_position.distance_to(centre) < 0.95 * vr + 0.4:
			if t.has_method("take_damage"):
				t.take_damage(damage, global_position, 2.0)
			_impact()
			return


func _impact() -> void:
	var parent := get_parent()
	if parent != null:
		FX.sparks(parent, global_position, Color(1.0, 0.6, 0.2), 12, 5.0, 0.35, 0.06)
	queue_free()
