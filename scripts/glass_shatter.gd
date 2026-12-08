class_name GlassShatter
extends Node2D
## A smashed bottle: green glass shards and a few drops fly out, slow down, lie there a moment and
## fade. Frees itself when done.

const LIFE := 1.4
const SHARDS := 14

var _t := 0.0
var _shards: Array = []  # [{pos, vel, len, ang, spin, col}]


static func spawn(parent: Node, at: Vector2) -> GlassShatter:
	var g := GlassShatter.new()
	g.position = at
	g.z_index = 14
	parent.add_child(g)
	return g


func _ready() -> void:
	var cols := [Color("2f6b3c"), Color("3d8a50"), Color("8fd0a0"), Color("1d4a29")]
	for i in SHARDS:
		var a := randf() * TAU
		_shards.append({
			"pos": Vector2.ZERO,
			"vel": Vector2(cos(a), sin(a)) * randf_range(40.0, 150.0),
			"len": randf_range(2.0, 5.0),
			"ang": randf() * TAU,
			"spin": randf_range(-12.0, 12.0),
			"col": cols[randi() % cols.size()],
		})


func _process(delta: float) -> void:
	_t += delta
	for s in _shards:
		s["pos"] += s["vel"] * delta
		s["vel"] *= pow(0.02, delta)  # shards skid and stop quickly
		s["ang"] += s["spin"] * delta * maxf(0.0, 1.0 - _t * 2.5)
	if _t >= LIFE:
		queue_free()
	queue_redraw()


func _draw() -> void:
	var fade := clampf((LIFE - _t) / 0.5, 0.0, 1.0)
	if _t < 0.12:
		draw_circle(Vector2.ZERO, 9.0 * (1.0 - _t / 0.12), Color(0.8, 1.0, 0.85, 0.5 * (1.0 - _t / 0.12)))  # flash of glass
	for s in _shards:
		var d := Vector2.RIGHT.rotated(float(s["ang"])) * float(s["len"])
		var c: Color = s["col"]
		c.a = fade
		draw_line(s["pos"] - d * 0.5, s["pos"] + d * 0.5, c, 1.8)
