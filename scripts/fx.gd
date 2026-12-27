class_name MechFX
extends RefCounted
## MechFX — reusable combat effects: sparks, explosions, portals, muzzle flashes.
## All effects are built from engine primitives + emissive materials (no external art),
## CPU particles for reliable mobile/headless behaviour, and auto-free via bound tweens.


static func _emissive_mat(color: Color, energy: float = 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static func _autofree(node: Node, delay: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	var t := node.create_tween()
	if t:
		t.tween_interval(delay)
		t.tween_callback(node.queue_free)


static func sparks(parent: Node, pos: Vector3, color: Color, amount: int = 18, speed: float = 6.0, lifetime: float = 0.45, size: float = 0.07, dir: Vector3 = Vector3.UP, spread: float = 180.0) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var p := CPUParticles3D.new()
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 1.0
	p.lifetime = lifetime
	p.randomness = 0.65
	p.direction = dir
	p.spread = spread
	p.gravity = Vector3(0, -10, 0)
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.damping_min = 1.0
	p.damping_max = 2.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size, size, size)
	mesh.material = _emissive_mat(color)
	p.mesh = mesh
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_autofree(p, lifetime + 0.35)


static func explosion(parent: Node, pos: Vector3, color: Color, big: bool = false) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	sparks(parent, pos, color, 46 if big else 28, 9.5 if big else 7.0, 0.85, 0.1)
	sparks(parent, pos, Color(1.0, 0.85, 0.4), 18, 5.0, 0.55, 0.06)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 4.5 if big else 3.0
	light.omni_range = 12.0 if big else 8.0
	light.shadow_enabled = false
	parent.add_child(light)
	light.global_position = pos
	var lt := light.create_tween()
	if lt:
		lt.tween_property(light, "light_energy", 0.0, 0.45)
		lt.tween_callback(light.queue_free)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.82
	tor.outer_radius = 1.0
	tor.rings = 40
	tor.ring_segments = 10
	var rm := _emissive_mat(color, 2.6)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var c := color
	c.a = 0.9
	rm.albedo_color = c
	tor.material = rm
	ring.mesh = tor
	parent.add_child(ring)
	ring.global_position = pos + Vector3(0, 0.3, 0)
	ring.scale = Vector3.ONE * 0.6
	var rt := ring.create_tween()
	if rt:
		rt.set_parallel(true)
		rt.tween_property(ring, "scale", Vector3.ONE * (10.0 if big else 6.5), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rt.tween_property(rm, "emission_energy_multiplier", 0.0, 0.55)
		rt.set_parallel(false)
		rt.tween_interval(0.6)
		rt.tween_callback(ring.queue_free)


static func portal(parent: Node, pos: Vector3, color: Color) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var holder := Node3D.new()
	parent.add_child(holder)
	holder.global_position = pos
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 1.15
	tor.outer_radius = 1.45
	tor.rings = 36
	tor.ring_segments = 10
	tor.material = _emissive_mat(color, 3.2)
	ring.mesh = tor
	ring.rotation_degrees = Vector3(90, randf() * 360.0, 0)
	ring.position = Vector3(0, 2.0, 0)
	holder.add_child(ring)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 2.0
	light.omni_range = 7.0
	light.position = Vector3(0, 2.0, 0)
	holder.add_child(light)
	sparks(holder, Vector3(0, 0.4, 0), color, 26, 3.2, 0.8, 0.06, Vector3.UP, 22.0)
	var t := holder.create_tween()
	if t:
		t.set_parallel(true)
		t.tween_property(ring, "scale", Vector3.ONE * 0.05, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_property(light, "light_energy", 0.0, 0.8)
		t.set_parallel(false)
		t.tween_interval(0.85)
		t.tween_callback(holder.queue_free)


static func muzzle(parent: Node, pos: Vector3, dir: Vector3, color: Color) -> void:
	sparks(parent, pos, color, 9, 8.0, 0.18, 0.05, dir, 20.0)
