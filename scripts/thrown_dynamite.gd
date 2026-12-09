class_name ThrownDynamite
extends Node2D
## A lit stick of dynamite in flight. It arcs from the thrower to the landing point (stopping
## short of any wall in the way), spinning with its fuse sparking, bounces once, then blows up: an Explosion
## effect plus damage to everything in the blast radius, falling off with distance. Walls shield
## whoever is behind them. The blast hurts everyone, the thrower included.

const MIN_FLIGHT := 0.3     # seconds, even for a short lob
const ARC_HEIGHT := 26.0    # px the stick rises (drawn upward, top-down view) at the top of its arc
const EDGE_DAMAGE := 0.4    # share of the damage dealt at the very edge of the blast
const WALL_STOP := 6.0      # px short of a wall the stick drops
const EXPLOSION_SIZE_PX := 64.0  # blast radius that matches Explosion size 1.0 visually

var kind := "dynamite"
var from := Vector2.ZERO
var to := Vector2.ZERO
var thrower: Node = null
var thrower_level := -1
var damage := 60
var radius := 72.0
var speed := 280.0
var _t := 0.0
var _flight := MIN_FLIGHT
var _spin := 0.0
var _spin_rate := 0.0
# Bottle only: it never explodes. Once down it bounces along the ground (phase 1) and comes to rest
# as a knocked-over bottle, or smashes on impact (BREAK_CHANCE) if it hit something.
const BREAK_CHANCE := 0.25   # chance a bottle that hit something breaks
const ROLL_DIST := 30.0      # px a bottle that hit nothing bounces on, in its direction of travel
const BOUNCE_OFF_DIST := 24.0  # px a bottle that hit something bounces back
const DYNAMITE_BOUNCE_DIST := 26.0  # px a stick that hit nothing bounces on before it explodes
var _phase := 0              # 0 = flying, 1 = bottle bouncing along the ground
var _hit_wall := false       # the throw was stopped by a wall
var _bounce: Array = []      # hops still to play: [{to, dur, h}]
var _hop_from := Vector2.ZERO
var _hop_t := 0.0
var _hop_h := 0.0            # current hop height in px


## Throws a stick from `from` toward `to` (already limited to the throw range by the caller).
## `kind` is "dynamite" (explodes) or "bottle" (smashes into glass).
static func throw(parent: Node, start: Vector2, end: Vector2, by: Node, dmg: int, blast_radius: float, throw_speed: float, throw_kind: String = "dynamite") -> ThrownDynamite:
	var d := ThrownDynamite.new()
	d.kind = throw_kind
	d.from = start
	d.to = end
	d.thrower = by
	d.thrower_level = int(by.get("level")) if is_instance_valid(by) and "level" in by else -1
	d.damage = dmg
	d.radius = blast_radius
	d.speed = throw_speed
	d.position = start
	d.z_index = 17
	parent.add_child(d)
	return d


func _ready() -> void:
	# A wall in the way stops the stick short of it. Characters don't block a throw.
	var space := get_world_2d().direct_space_state
	var q := PhysicsRayQueryParameters2D.create(from, to, Projectile.WORLD_MASK)
	q.exclude = _combatant_rids()
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		_hit_wall = true
		var back := (from - to).normalized()
		var p: Vector2 = hit["position"]
		to = p + back * WALL_STOP
		if (to - from).dot(p - from) < 0.0:
			to = from  # the wall is right in front of the thrower: it drops at their feet
	_flight = maxf(from.distance_to(to) / maxf(speed, 1.0), MIN_FLIGHT)
	_spin_rate = randf_range(9.0, 14.0) * (1.0 if randf() < 0.5 else -1.0)
	# The fuse spark lights the ground a little as it flies.
	if kind == "dynamite":
		var light := PointLight2D.new()
		light.texture = MapRenderer.light_texture()
		light.texture_scale = 0.35
		light.color = Color(1.0, 0.7, 0.3)
		light.energy = 0.8
		add_child(light)


func _combatant_rids() -> Array[RID]:
	var rids: Array[RID] = []
	for n in get_tree().get_nodes_in_group("combatants"):
		if n is CollisionObject2D:
			rids.append(n.get_rid())
	return rids


func _process(delta: float) -> void:
	_t += delta
	if _phase == 1:
		_tick_bounce(delta)
		return
	var k := minf(_t / _flight, 1.0)
	position = from.lerp(to, k)
	_spin += _spin_rate * delta
	if k >= 1.0:
		if kind == "bottle":
			_land_bottle()
		elif kind == "dynamite":
			_land_dynamite()
		else:
			_explode()
		return
	queue_redraw()


## The stick has come down: it bounces once (on along its flight, or back off a wall it hit) and
## explodes when that bounce ends (see _settle).
func _land_dynamite() -> void:
	var at := global_position
	var dir := (to - from).normalized() if from.distance_to(to) > 1.0 else Vector2.RIGHT
	var travel := DYNAMITE_BOUNCE_DIST
	if _hit_wall:
		dir = -dir  # bounces back off the wall
		travel = BOUNCE_OFF_DIST
	var rest := at + dir * travel
	var q := PhysicsRayQueryParameters2D.create(at, rest + dir * 4.0, Projectile.WORLD_MASK)
	q.exclude = _combatant_rids()
	var wall := get_world_2d().direct_space_state.intersect_ray(q)
	if not wall.is_empty():
		rest = (wall["position"] as Vector2) - dir * 5.0
		if (rest - at).dot(dir) < 0.0:
			rest = at
	_bounce = [{"to": rest, "dur": 0.3, "h": 12.0}]  # a single hop
	_phase = 1
	_hop_from = at
	_hop_t = 0.0


## The bottle has come down. Whatever it landed on is hurt either way. Then: if it hit something it
## breaks (BREAK_CHANCE) or bounces back off it; if it hit nothing it never breaks, it just
## bounces on a couple of times and settles as a knocked-over bottle.
func _land_bottle() -> void:
	var at := global_position
	var hits := _apply_damage(at)
	var dir := (to - from).normalized() if from.distance_to(to) > 1.0 else Vector2.RIGHT
	var travel := ROLL_DIST
	if hits > 0 or _hit_wall:
		if randf() < BREAK_CHANCE:
			GlassShatter.spawn(get_parent(), at)
			queue_free()
			return
		dir = -dir  # bounces off what it hit
		travel = BOUNCE_OFF_DIST
	# Don't bounce through a wall.
	var rest := at + dir * travel
	var q := PhysicsRayQueryParameters2D.create(at, rest + dir * 4.0, Projectile.WORLD_MASK)
	q.exclude = _combatant_rids()
	var wall := get_world_2d().direct_space_state.intersect_ray(q)
	if not wall.is_empty():
		rest = (wall["position"] as Vector2) - dir * 5.0
		if (rest - at).dot(dir) < 0.0:
			rest = at
	_bounce = [{"to": at.lerp(rest, 0.65), "dur": 0.26, "h": 9.0}, {"to": rest, "dur": 0.18, "h": 4.0}]
	_phase = 1
	_hop_from = at
	_hop_t = 0.0


func _tick_bounce(delta: float) -> void:
	_spin += _spin_rate * delta
	_spin_rate *= pow(0.05, delta)  # the tumble dies away
	var hop: Dictionary = _bounce[0]
	_hop_t += delta
	var k := minf(_hop_t / float(hop["dur"]), 1.0)
	position = _hop_from.lerp(hop["to"], k)
	_hop_h = 4.0 * k * (1.0 - k) * float(hop["h"])
	if k >= 1.0:
		_hop_from = hop["to"]
		_bounce.remove_at(0)
		_hop_t = 0.0
		_hop_h = 0.0
		if _bounce.is_empty():
			_settle()
			return
	queue_redraw()


## Comes to rest: a knocked-over bottle is left on the ground (it can be picked up again).
func _settle() -> void:
	if kind == "dynamite":
		_explode()  # one bounce, then it blows up where it came down
		return
	var rend := get_tree().get_first_node_in_group("map_renderer")
	if rend != null and rend.has_method("drop_bottle"):
		rend.call("drop_bottle", global_position, _spin, thrower_level if thrower_level >= 0 else MapRenderer.active_level)
	queue_free()


func _draw() -> void:
	var k := minf(_t / _flight, 1.0)
	var h := _hop_h if _phase == 1 else 4.0 * k * (1.0 - k) * ARC_HEIGHT  # 0 on the ground, ARC_HEIGHT at the top
	# Shadow stays on the ground and shrinks as the stick rises.
	draw_circle(Vector2(1.0, 2.0), 4.0 - h * 0.05, Color(0, 0, 0, 0.3))
	# The stick, spinning, lifted by its height.
	var up := Vector2(0, -h)
	var dir := Vector2.RIGHT.rotated(_spin)
	if kind == "bottle":
		var base := up - dir * 4.5
		var neck := up + dir * 1.5
		var tip := up + dir * 5.5
		draw_line(base, neck, Color("12301a"), 6.2)
		draw_line(base, neck, Color("2f6b3c"), 4.8)
		draw_line(neck, tip, Color("12301a"), 3.2)
		draw_line(neck, tip, Color("2f6b3c"), 2.0)
		draw_circle(up - dir * 2.5 + dir.orthogonal() * -1.2, 1.0, Color(1, 1, 1, 0.55))  # glint
		return
	var a := up - dir * 5.5
	var b := up + dir * 5.5
	draw_line(a, b, Color("7a1c10"), 5.0)
	draw_line(a, b, Color("b8321f"), 3.6)
	draw_line(up - dir * 1.0, up + dir * 1.0, Color("d8c08a"), 5.0)  # paper band
	# Fuse and spark at one end.
	var fuse_end := b + dir * 3.0 + dir.orthogonal() * 1.5
	draw_line(b, fuse_end, Color("5a4a2a"), 1.2)
	var flick := 0.7 + 0.3 * sin(_t * 70.0)
	draw_circle(fuse_end, 2.6 * flick, Color(1.0, 0.55, 0.15, 0.5))
	draw_circle(fuse_end, 1.4 * flick, Color(1.0, 0.95, 0.6))
	# A few sparks flying off the fuse.
	for i in 3:
		var ang := randf() * TAU
		draw_line(fuse_end, fuse_end + Vector2(cos(ang), sin(ang)) * randf_range(2.0, 5.0), Color(1.0, 0.8, 0.3, 0.8), 1.0)


func _explode() -> void:
	var scene := get_parent()
	var at := global_position
	Explosion.spawn(scene, at, radius / EXPLOSION_SIZE_PX)
	# Very loud: hostile NPCs nearby join the fight, animals bolt.
	var tree := get_tree()
	tree.call_group("combat", "on_shot_heard", at, thrower)
	tree.call_group("npcs", "on_gunshot", at, thrower)
	_apply_damage(at)
	queue_free()


## Hurts everything in the radius (walls shield). Returns how many things were hit.
func _apply_damage(at: Vector2) -> int:
	var hit_count := 0
	var space := get_world_2d().direct_space_state
	var rids := _combatant_rids()
	var seen := {}
	for group in ["combatants", "breakable"]:
		for n in get_tree().get_nodes_in_group(group):
			if seen.has(n) or not (n is Node2D) or not n.has_method("take_damage"):
				continue
			seen[n] = true
			if "off_level" in n and n.get("off_level"):
				continue
			if thrower_level >= 0 and "level" in n and int(n.get("level")) != thrower_level \
					and MapRenderer.floor_blocks_at(thrower_level, from, n):
				continue
			var c: Vector2 = n.global_position
			var d := at.distance_to(c)
			if d > radius:
				continue
			# Walls shield: a wall between the blast and the victim stops it. (A breakable prop's
			# own body doesn't count as a wall for that prop.)
			var q := PhysicsRayQueryParameters2D.create(at, c, Projectile.WORLD_MASK)
			q.exclude = rids
			var wall := space.intersect_ray(q)
			if not wall.is_empty():
				var col := wall.get("collider") as Node
				if col == null or col.get_parent() != n:
					continue
			# A blast falls off with distance; a bottle just hits for its full damage.
			var amount := damage if kind == "bottle" else roundi(float(damage) * lerpf(1.0, EDGE_DAMAGE, clampf(d / radius, 0.0, 1.0)))
			var away := (c - at).normalized() if d > 1.0 else Vector2.ZERO
			if "last_hit_dir" in n:
				n.set("last_hit_dir", away)  # a killed NPC falls away from the blast
			# Cover doesn't help against a blast, so the player takes it without a source.
			var source: Node = null if n.is_in_group("player") else (thrower if is_instance_valid(thrower) else null)
			n.call("take_damage", amount, source)
			hit_count += 1
			if n.has_method("knockback"):
				n.call("knockback", away)
	# Barred windows: only a dynamite blast (not bullets, not a bottle) tears the bars out.
	if kind == "dynamite":
		for w in get_tree().get_nodes_in_group("barred_windows"):
			var win := w as OpeningNode
			if win == null or win.bars_destroyed or (thrower_level >= 0 and win.level != thrower_level):
				continue
			if at.distance_to(win.global_position) > radius + win.width * 0.5:
				continue
			# Walls shield, as for everything else (the window's own frame doesn't count).
			var wq := PhysicsRayQueryParameters2D.create(at, win.global_position, Projectile.WORLD_MASK)
			wq.exclude = rids
			var wwall := space.intersect_ray(wq)
			if not wwall.is_empty():
				var wcol := wwall.get("collider") as Node
				if wcol == null or wcol.get_parent() != win:
					continue
			win.blast_out(win.global_position - at)
			hit_count += 1
		# Locked doors: a dynamite blast blows them off their hinges.
		for dn in get_tree().get_nodes_in_group("locked_doors"):
			var door := dn as OpeningNode
			if door == null or door.destroyed or (thrower_level >= 0 and door.level != thrower_level):
				continue
			if at.distance_to(door.global_position) > radius + door.width * 0.5:
				continue
			var dq := PhysicsRayQueryParameters2D.create(at, door.global_position, Projectile.WORLD_MASK)
			dq.exclude = rids
			var dwall := space.intersect_ray(dq)
			if not dwall.is_empty():
				var dcol := dwall.get("collider") as Node
				if dcol == null or dcol.get_parent() != door:
					continue
			door.blast_open(door.global_position - at)
			hit_count += 1
	return hit_count
