class_name XpDrop
extends Node2D
## A bright blue XP box left where a defeated NPC / animal fell (see NpcNode._die). It pops out a
## little way, then bobs on the ground with a soft blue glow. When the player comes within
## ATTRACT_RANGE it flies to them, and on reaching them it adds its XP (Player.add_xp, which
## updates the XP in the header) and disappears.

const ATTRACT_RANGE := Weapons.TILE   # 1 tile
const COLLECT_RADIUS := 8.0           # px from the player's centre that counts as reaching them
const FLY_ACCEL := 1400.0             # px/s² while flying to the player
const POP_TIME := 0.35                # seconds of the little hop out of the body
const MAX_BOXES := 5
const XP_PER_BOX := 5                 # the XP is split into boxes of about this much

const BOX := Color(0.25, 0.7, 1.0)
const BOX_LIGHT := Color(0.7, 0.92, 1.0)
const BOX_DARK := Color(0.08, 0.3, 0.6)
const GLOW := Color(0.35, 0.7, 1.0)

var amount := 1
var _from := Vector2.ZERO
var _rest := Vector2.ZERO
var _t := 0.0
var _flying := false
var _speed := 0.0


## Drops `total` XP at `pos` as a few boxes scattered around it.
static func spawn_split(parent: Node, pos: Vector2, total: int) -> void:
	if total <= 0 or parent == null:
		return
	var count := clampi(ceili(float(total) / XP_PER_BOX), 1, MAX_BOXES)
	@warning_ignore("integer_division")
	var base := total / count
	var extra := total % count
	var turn := randf() * TAU
	for i in count:
		var d := XpDrop.new()
		d.amount = base + (1 if i < extra else 0)
		d._from = pos
		var a := turn + TAU * float(i) / float(count) + randf_range(-0.3, 0.3)
		d._rest = pos + Vector2.from_angle(a) * (randf_range(10.0, 18.0) if count > 1 else 0.0)
		d.position = pos
		d.z_index = 12
		d._t = -randf() * 0.1  # boxes leave a moment apart
		parent.add_child(d)


## A single box of `total` XP already resting at `pos` (no hop), e.g. an XP prop placed on the map.
static func spawn_resting(parent: Node, pos: Vector2, total: int) -> void:
	if total <= 0 or parent == null:
		return
	var d := XpDrop.new()
	d.amount = total
	d._from = pos
	d._rest = pos
	d.position = pos
	d.z_index = 12
	d._t = POP_TIME + randf() * 2.0  # past the hop; random bob phase so boxes don't move in step
	parent.add_child(d)


func _ready() -> void:
	# Unshaded so the box stays bright on night maps, plus a small blue light on the ground.
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	var glow := PointLight2D.new()
	glow.texture = MapRenderer.light_texture()
	glow.texture_scale = 0.22
	glow.color = GLOW
	glow.energy = 0.9
	add_child(glow)


func _process(delta: float) -> void:
	_t += delta
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var alive := player != null and int(player.get("hp")) > 0
	if _flying:
		if not alive:
			_flying = false  # player went down mid-flight: drop where it is
			_rest = global_position
			_from = global_position
			_t = POP_TIME
		else:
			_speed += FLY_ACCEL * delta
			var to := player.global_position - global_position
			var step := _speed * delta
			if to.length() <= maxf(step, COLLECT_RADIUS):
				if player.has_method("add_xp"):
					player.call("add_xp", amount)
				queue_free()
				return
			global_position += to.normalized() * step
	elif _t < POP_TIME:
		# Hop out of the body in a small arc.
		var k := clampf(_t / POP_TIME, 0.0, 1.0)
		global_position = _from.lerp(_rest, k) + Vector2(0, -14.0 * sin(k * PI))
	else:
		global_position = _rest
		if alive and player.global_position.distance_to(global_position) <= ATTRACT_RANGE:
			_flying = true
			_speed = 120.0
	queue_redraw()


func _draw() -> void:
	var bob := 0.0 if _flying or _t < POP_TIME else sin(_t * 3.5) * 1.5
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	var s := 6.0  # half the box size
	var c := Vector2(0, bob)
	if not _flying:
		draw_rect(Rect2(Vector2(-s, s - 1.0), Vector2(s * 2.0, 3.0)), Color(0, 0, 0, 0.3))  # shadow
	# Soft glow: layered translucent squares around the box.
	for i in 3:
		var g := s + 3.0 + float(i) * 2.5 + pulse * 1.5
		draw_rect(Rect2(c - Vector2(g, g), Vector2(g, g) * 2.0), Color(GLOW, 0.12 - 0.03 * i))
	# The box: bright body, lighter lid band, dark outline and a highlight.
	draw_rect(Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), BOX)
	draw_rect(Rect2(c - Vector2(s, s), Vector2(s * 2.0, s * 0.7)), BOX_LIGHT)
	draw_rect(Rect2(c - Vector2(1.2, s), Vector2(2.4, s * 2.0)), BOX_LIGHT)  # ribbon
	draw_rect(Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), BOX_DARK, false, 1.2)
	draw_rect(Rect2(c + Vector2(-s + 1.5, -s + 1.5), Vector2(2.0, 2.0)), Color(1, 1, 1, 0.9))
