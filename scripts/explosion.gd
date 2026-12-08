class_name Explosion
extends Node2D
## Dynamite blast: a white-hot flash and shockwave ring, a lumpy fireball that cools from yellow
## through orange to dark red, dark smoke clumps that billow out and linger, and sparks and
## debris thrown outward. Drawn in code (top-down, so everything spreads from the centre) with a
## point light that flares and dies. Lives in the world and frees itself when the smoke is gone.
##
## Usage: Explosion.spawn(get_tree().current_scene, blast_position)
## `size` scales the whole effect (1.0 is roughly a 60 px radius blast).

const FIRE_TIME := 0.7
const SMOKE_TIME := 2.0
const RING_TIME := 0.3
const FIRE_BLOBS := 16
const SMOKE_BLOBS := 14
const SPARKS := 34
const DEBRIS := 12

var size := 1.0
var _t := 0.0
var _light: PointLight2D
var _fire: Array = []    # [{pos, vel, r, grow, delay}]
var _smoke: Array = []   # [{pos, vel, r, grow, delay, shade}]
var _sparks: Array = []  # [{pos, vel, life}]
var _debris: Array = []  # [{pos, vel, r, life}]


static func spawn(parent: Node, at: Vector2, blast_size: float = 1.0) -> Explosion:
	var e := Explosion.new()
	e.position = at
	e.size = blast_size
	e.z_index = 18
	parent.add_child(e)
	return e


func _ready() -> void:
	for i in FIRE_BLOBS:
		var a := randf() * TAU
		var d := randf_range(0.0, 1.0)
		_fire.append({
			"pos": Vector2(cos(a), sin(a)) * d * 8.0 * size,
			"vel": Vector2(cos(a), sin(a)) * randf_range(25.0, 110.0) * size * d,
			"r": randf_range(7.0, 13.0) * size,
			"grow": randf_range(40.0, 75.0) * size,
			"delay": randf_range(0.0, 0.08),
		})
	for i in SMOKE_BLOBS:
		var a := randf() * TAU
		_smoke.append({
			"pos": Vector2(cos(a), sin(a)) * randf_range(0.0, 12.0) * size,
			"vel": Vector2(cos(a), sin(a)) * randf_range(35.0, 95.0) * size,
			"r": randf_range(8.0, 14.0) * size,
			"grow": randf_range(16.0, 30.0) * size,
			"delay": randf_range(0.05, 0.25),
			"shade": randf_range(0.08, 0.3),
		})
	for i in SPARKS:
		var a := randf() * TAU
		_sparks.append({
			"pos": Vector2.ZERO,
			"vel": Vector2(cos(a), sin(a)) * randf_range(120.0, 340.0) * size,
			"life": randf_range(0.3, 0.9),
		})
	for i in DEBRIS:
		var a := randf() * TAU
		_debris.append({
			"pos": Vector2.ZERO,
			"vel": Vector2(cos(a), sin(a)) * randf_range(70.0, 220.0) * size,
			"r": randf_range(1.2, 2.6) * size,
			"life": randf_range(0.6, 1.3),
		})
	_light = PointLight2D.new()
	_light.texture = MapRenderer.light_texture()
	_light.texture_scale = 3.2 * size
	_light.color = Color(1.0, 0.65, 0.25)
	_light.energy = 3.0
	add_child(_light)


func _process(delta: float) -> void:
	_t += delta
	# The light flares at once, then dies away with the fire.
	_light.energy = maxf(0.0, 3.0 * (1.0 - _t / (FIRE_TIME * 1.2)))
	for b in _fire:
		if _t < float(b["delay"]):
			continue
		b["pos"] += b["vel"] * delta
		b["vel"] *= pow(0.05, delta)
		b["r"] += b["grow"] * delta
		b["grow"] *= pow(0.2, delta)  # the fireball swells fast, then settles
	for b in _smoke:
		if _t < float(b["delay"]):
			continue
		b["pos"] += b["vel"] * delta
		b["vel"] *= pow(0.2, delta)
		b["r"] += b["grow"] * delta
		b["grow"] *= pow(0.55, delta)
	for s in _sparks:
		s["pos"] += s["vel"] * delta
		s["vel"] *= pow(0.12, delta)
	for d in _debris:
		d["pos"] += d["vel"] * delta
		d["vel"] *= pow(0.2, delta)
	if _t >= SMOKE_TIME:
		queue_free()
	queue_redraw()


func _draw() -> void:
	# Smoke first, so the fire glows on top of it.
	for b in _smoke:
		var age := _t - float(b["delay"])
		if age <= 0.0:
			continue
		var k := clampf(age / (SMOKE_TIME - float(b["delay"])), 0.0, 1.0)
		var s: float = b["shade"]
		var alpha := 0.7 * (1.0 - k) * minf(1.0, age * 8.0)
		var pos: Vector2 = b["pos"]
		var r: float = b["r"]
		# Scorched at first (warm brown), greying as it cools. A lighter lump on one side
		# gives the clump some shape.
		var warm := clampf(1.0 - age / 0.6, 0.0, 1.0) * 0.12
		draw_circle(pos, r, Color(s + warm, s + warm * 0.5, s, alpha))
		draw_circle(pos + Vector2(-r * 0.25, -r * 0.25), r * 0.6, Color(s + 0.12 + warm, s + 0.1 + warm * 0.5, s + 0.08, alpha * 0.7))

	# Debris: dark chunks flying out.
	for d in _debris:
		var dk := _t / float(d["life"])
		if dk >= 1.0:
			continue
		draw_circle(d["pos"], d["r"], Color(0.12, 0.08, 0.05, 1.0 - dk))

	# Fireball: each lump is a dark-red rim, orange body and yellow-white core, all cooling with age.
	if _t < FIRE_TIME:
		for b in _fire:
			var age := _t - float(b["delay"])
			if age <= 0.0:
				continue
			var k := clampf(age / (FIRE_TIME - float(b["delay"])), 0.0, 1.0)
			var pos: Vector2 = b["pos"]
			var r: float = b["r"]
			var fade := 1.0 - k * k
			draw_circle(pos, r, Color(0.75, 0.2, 0.05, 0.75 * fade))
			draw_circle(pos, r * 0.78, Color(1.0, lerpf(0.55, 0.3, k), 0.08, 0.9 * fade))
			draw_circle(pos, r * 0.5, Color(1.0, lerpf(0.9, 0.55, k), lerpf(0.4, 0.1, k), fade))
			draw_circle(pos, r * 0.22, Color(1.0, 1.0, 0.9, fade * (1.0 - k)))

	# Opening flash and shockwave ring.
	if _t < 0.12:
		var f := 1.0 - _t / 0.12
		draw_circle(Vector2.ZERO, 26.0 * size * (1.0 + (1.0 - f)), Color(1.0, 0.95, 0.8, 0.9 * f))
	if _t < RING_TIME:
		var rk := _t / RING_TIME
		var radius := lerpf(8.0, 85.0, 1.0 - pow(1.0 - rk, 3.0)) * size
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(1.0, 0.9, 0.7, 0.6 * (1.0 - rk)), 2.5 * size)

	# Sparks: short streaks along their direction of travel, yellow cooling to orange.
	for s in _sparks:
		var sk := _t / float(s["life"])
		if sk >= 1.0:
			continue
		var v: Vector2 = s["vel"]
		var tail: Vector2 = s["pos"] - v * 0.035
		draw_line(tail, s["pos"], Color(1.0, lerpf(0.9, 0.4, sk), lerpf(0.4, 0.05, sk), 1.0 - sk), 1.6)
