class_name AnimalNode
extends NpcNode
## An animal (rat, boar, ...) drawn procedurally, top-down. Placed with the editor's Animal tool.
## Play-test (`animate` on): it wanders near where it was placed (or inside its patrol area).
## A hostile animal attacks (and starts combat) once the player comes within `aggro_tiles`;
## a friendly one ignores the player until it is hurt, then goes for them from PROVOKED_RANGE.
## It extends NpcNode, so Combat treats it like any other fighter: the moment it attacks, a
## turn-based fight starts (see can_spot), and on its turns it runs up and bites (take_combat_turn)
## for a random amount in dmg_min..dmg_max. Name, hp, disposition, patrol, targeting, being shot,
## hearing gunshots and dying (dust puff, "defeated") all come from NpcNode.

const BITE_COOLDOWN := 1.0    # real time (no fight on): seconds between bites
const WANDER_RADIUS := 70.0   # px an idle animal strays from where it was placed
const LEASH_FACTOR := 2.5     # real-time chase: gives up beyond aggro range * this
## A hurt animal goes for the player from this far. Also the most any animal attacks from: Combat
## keeps a fight going while an alerted enemy is within hearing range, so an animal attacking from
## farther would end the fight ("slipped away") and start it again straight after.
const PROVOKED_RANGE := NpcNode.HEARING_RANGE

var species := "boar"
var dmg_min := 5
var dmg_max := 10
var aggro_tiles := 8.0
var saddled := false  # horses only: wears a saddle
var size_scale := 1.0  # multiplies the species' drawn size and body radius
var color_key := MapData.SNAKE_COLOR_DEFAULT  # snakes / horses: key into MapData.SNAKE_COLORS / HORSE_COLORS
# `patrol` (inherited): closed area (3+ points) the animal wanders inside when idle; empty = strays
# near where it was placed.

var stay := false             # editor "Stay put": never wanders from where it was placed
var start_facing := 0.0       # editor "Facing": initial direction (radians)
var has_start_facing := false

var _solid: StaticBody2D  # collision body (play-test only)
var _solid_polys: Array = []  # horse: the body's convex polygons (local space), for the overlap test
var _solid_radius := 0.0      # other animals: the body's circle radius
var _home := Vector2.ZERO
var _chasing := false
var _provoked := false
var _phase := 0.0  # animation clock (legs / tail / snake wiggle)
var _walk := 0.0  # 0 = standing, 1 = moving (eased); drives the rat's tail swish
var _last_pos := Vector2.ZERO  # position last frame: legs and tail animate whenever it moves
var _idle_t := 0.0      # horse: clock for the occasional tail swish / head movement
var _idle_seed := 0     # horse: per-animal seed that makes those motions come at random moments
const DEER_RUN_SPEED := 90.0  # px/s: faster than this the deer leaps instead of walking
const DEER_WIDTH := 0.7       # the deer's body is squashed to this fraction of its width
var _run := 0.0         # 0 = walking / standing, 1 = running (eased)
var _leap_phase := 0.0
var _lift := 0.0        # 0..1 height of the current leap


func _ready() -> void:
	super()  # NpcNode: seeds the random generator, sets processing, joins "combatants" / "npcs"
	_home = position
	_last_pos = position
	_target = position
	_wait = _rng.randf_range(0.2, 2.0)
	_facing = Vector2.from_angle(start_facing if has_start_facing else _rng.randf() * TAU)
	_aim = _facing
	_phase = _rng.randf() * TAU
	_idle_seed = _rng.randi()
	_idle_t = _rng.randf() * 100.0
	if animate:
		# Solid body on its own layer: blocks the player (move_and_slide) and, through the ray masks,
		# NPCs and other animals. It follows this node, and is switched off when dead / off-level.
		_solid = StaticBody2D.new()
		_solid.collision_layer = ANIMAL_MASK
		_solid.collision_mask = 0
		if species == "horse":
			# Follows the drawn horse (facing +x, scaled by `s`): barrel and rump, plus neck and head.
			var s := float(_def()["size"]) * size_scale
			var parts: Array = [
				[Vector2(-14, -2.4), Vector2(-11, -5.0), Vector2(-3, -5.6), Vector2(5, -5.2), Vector2(10, -3.4),
						Vector2(12, -2.0), Vector2(12, 2.0), Vector2(10, 3.4), Vector2(5, 5.2), Vector2(-3, 5.6),
						Vector2(-11, 5.0), Vector2(-14, 2.4)],
				[Vector2(10, -3.2), Vector2(19, -2.4), Vector2(25, -2.4), Vector2(30, -1.5), Vector2(31.6, 0),
						Vector2(30, 1.5), Vector2(25, 2.4), Vector2(19, 2.4), Vector2(10, 3.2)],
			]
			for part in parts:
				var pts := PackedVector2Array()
				for p in part:
					pts.append((p as Vector2) * s)
				var hull := ConvexPolygonShape2D.new()
				hull.points = pts
				_solid_polys.append(pts)
				var hcs := CollisionShape2D.new()
				hcs.shape = hull
				_solid.add_child(hcs)
		else:
			var cs := CollisionShape2D.new()
			var circle := CircleShape2D.new()
			circle.radius = body_radius() * 0.8
			_solid_radius = circle.radius
			cs.shape = circle
			_solid.add_child(cs)
		_solid.rotation = _facing.angle()
		add_child(_solid)


## True when the player's body overlaps this animal's solid body (not just touching it).
func _player_inside_solid() -> bool:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null or player.global_position.distance_to(global_position) > 45.0 * float(_def()["size"]) * size_scale + 20.0:
		return false
	# Geometric test (works while the body's layer is off): player circle, a little under its real
	# 10 px so resting against the body doesn't count, against the body shapes in local space.
	var p := _solid.to_local(player.global_position)
	const R := 9.0
	if _solid_polys.is_empty():
		return p.length() < _solid_radius + R
	for poly: PackedVector2Array in _solid_polys:
		if Geometry2D.is_point_in_polygon(p, poly):
			return true
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < R:
				return true
	return false


func _sync_solid() -> void:
	if _solid != null:
		var on := hp > 0 and not off_level and level == MapRenderer.active_level
		if on and _player_inside_solid():
			on = false  # the animal turned or stepped onto the player: let them walk out instead of sticking
		_solid.collision_layer = ANIMAL_MASK if on else 0
		if species == "horse":
			_solid.rotation = _facing.angle()  # the long body turns with the horse


func _def() -> Dictionary:
	return MapData.ANIMALS.get(species, MapData.ANIMALS[MapData.ANIMAL_DEFAULT])


func _speed() -> float:
	return float(_def()["speed"]) * (0.5 if chilled() else 1.0)


## Rough body radius in px (how far its body reaches from its centre).
func body_radius() -> float:
	return 11.0 * float(_def()["size"]) * size_scale


## Centre-to-centre distance at which a bite reaches the player.
func _bite_reach() -> float:
	if species == "horse":  # the player is held off by the head, so reach from the nose
		return 14.0 + 31.0 * float(_def()["size"]) * size_scale
	return 14.0 + body_radius()


func _process(delta: float) -> void:
	if _hurt_flash > 0.0:
		_hurt_flash = maxf(_hurt_flash - delta, 0.0)
		queue_redraw()
	if _facing != _aim:  # turn gradually toward where it wants to look
		var diff := angle_difference(_facing.angle(), _aim.angle())
		var max_turn := TURN_SPEED * delta
		_facing = _aim if absf(diff) <= max_turn else _facing.rotated(signf(diff) * max_turn)
		queue_redraw()
	# Legs and tail follow actual movement: real-time walking and combat-turn runs (tweens) alike.
	var moved := position.distance_to(_last_pos) > 0.05
	var run_speed := position.distance_to(_last_pos) / maxf(delta, 0.0001)
	_last_pos = position
	if species == "deer":  # running (not wandering) makes it bound: _lift is the height of the leap
		_run = move_toward(_run, 1.0 if run_speed > DEER_RUN_SPEED else 0.0, delta * 6.0)
		if _run > 0.0:
			_leap_phase += delta * 9.0
		_lift = absf(sin(_leap_phase)) * _run
		if _run > 0.0:
			queue_redraw()
	if species == "horse":  # tail and head idle motions run continuously
		_idle_t += delta
		queue_redraw()
	var walk_before := _walk
	_walk = move_toward(_walk, 1.0 if moved else 0.0, delta * 4.0)
	if moved or _walk != walk_before:
		_phase += delta * (_speed() / 12.0) * (1.0 if moved else _walk)  # tail keeps flowing as it settles
		queue_redraw()


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_tick_push(delta)
	_sync_solid()
	if off_level or level != MapRenderer.active_level:
		return  # another floor: animals only act on the player's level
	if combat_mode:
		return  # turn-based fight on: Combat calls take_combat_turn() on this animal's turn
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var moved := false
	if disposition == "flee":
		_flee_process(player, delta)
		return
	if disposition == "hostile" and is_instance_valid(player) and int(player.get("hp")) > 0:
		moved = _hostile_step(player, delta)
	else:
		_chasing = false
	if not moved:
		_wander_step(delta)


# ---------------------------------------------------------------- Flee attitude

## Flee animals run (twice their speed) directly away from the player once the player comes within
## the aggro range, for `aggro_tiles` tiles. Running off the edge of the map removes them. A
## gunshot within aggro + SHOT_EXTRA_TILES tiles makes them run too, after SHOT_DELAY seconds.
const SHOT_EXTRA_TILES := 4.0
const SHOT_DELAY := 1.0

var _fleeing := false
var _flee_dir := Vector2.RIGHT
var _flee_left := 0.0
var _flee_delay := 0.0
var _flee_from := Vector2.ZERO


## Called for every gunshot (see Projectile.fire).
func on_gunshot(origin: Vector2, shooter: Node) -> void:
	if disposition != "flee" or hp <= 0 or shooter == self or _fleeing or _flee_delay > 0.0 or off_level:
		return
	if global_position.distance_to(origin) > (aggro_tiles + SHOT_EXTRA_TILES) * Weapons.TILE:
		return
	_flee_delay = SHOT_DELAY
	_flee_from = origin


func _start_flee(from: Vector2) -> void:
	var away := global_position - from
	_flee_dir = away.normalized() if away.length() > 0.5 else Vector2.from_angle(_rng.randf() * TAU)
	_flee_left = aggro_tiles * Weapons.TILE
	_fleeing = true
	_face(_flee_dir)


func _map_rect() -> Rect2:
	var p := get_tree().get_first_node_in_group("player")
	var sz := Vector2(2048, 1728)
	if p != null and p.get("map_size") != null:
		sz = p.get("map_size")
	return Rect2(Vector2.ZERO, sz)


func _flee_process(player: Node2D, delta: float) -> void:
	if hp <= 0:
		return
	if _flee_delay > 0.0:  # heard a shot: freeze for a moment, then bolt
		_flee_delay -= delta
		if _flee_delay <= 0.0:
			_start_flee(_flee_from)
		return
	if not _fleeing:
		if is_instance_valid(player) and int(player.get("hp")) > 0 \
				and global_position.distance_to(player.global_position) <= aggro_tiles * Weapons.TILE:
			_start_flee(player.global_position)
		else:
			_wander_step(delta)
		return
	if not _facing_ready():
		return  # swing round to face away first, then bolt
	var step := minf(_speed() * 2.0 * delta, _flee_left)
	if not _map_rect().grow(-2.0).has_point(global_position + _flee_dir * (step + 2.0)):
		queue_free()  # ran off the edge of the map
		return
	if step <= 0.0 or not _move(_flee_dir, step):
		_fleeing = false  # covered the distance, or boxed in
		_target = position
		_wait = 0.5
		return
	_flee_left -= step
	if _flee_left <= 0.0:
		_fleeing = false
		_target = position
		_wait = 1.0


## The range this animal attacks from: its aggro range, or PROVOKED_RANGE once it has been hurt.
func _attack_range() -> float:
	return PROVOKED_RANGE if _provoked else minf(aggro_tiles * Weapons.TILE, PROVOKED_RANGE)


## True when this (hostile) animal goes for `foe`: the player is inside its aggro range. Walls and
## props don't matter: animals smell and hear the player, so a hostile one always starts the fight.
func _wants_attack(foe: Node2D) -> bool:
	return hp > 0 and disposition == "hostile" and is_instance_valid(foe) and level == MapRenderer.active_level \
			and global_position.distance_to(foe.global_position) <= _attack_range()


## Combat asks this every frame: an animal that attacks starts the fight (and joins one in
## progress). Animals don't need the player in a view arc; they sense them all round.
func can_spot(foe: Node2D, _max_dist: float) -> bool:
	return _wants_attack(foe)


## Real-time chase and bite (only while no fight is on; normally the fight starts at once).
## Returns true when it moved this frame.
func _hostile_step(player: Node2D, delta: float) -> bool:
	var to := player.global_position - global_position
	var dist := to.length()
	if _chasing:
		if dist > (PROVOKED_RANGE if _provoked else aggro_tiles * Weapons.TILE * LEASH_FACTOR):
			# The player got away: give up and wander back home / into the patrol area.
			_chasing = false
			_provoked = false
			alerted = false
			_target = _pick_wander_target()
			_wait = 0.3
	elif _wants_attack(player):
		_chasing = true
		alerted = true
	if not _chasing:
		return false
	_face(to)
	if dist <= _bite_reach():
		if _cooldown <= 0.0:
			_cooldown = BITE_COOLDOWN
			_bite(player)
		return false
	if not _facing_ready():
		return false  # turn to face the player first
	return _move(_aim, _speed() * delta)


func _face(to: Vector2) -> void:
	if to.length() > 0.5:
		_aim = to.normalized()  # the body swings round to it in _process, not a snap


func _bite(foe: Node2D) -> void:
	if hp <= 0 or not is_instance_valid(foe) or not foe.has_method("take_damage"):
		return
	foe.call("take_damage", _rng.randi_range(dmg_min, maxi(dmg_max, dmg_min)), self)
	queue_redraw()


# ---------------------------------------------------------------- turn-based combat (see combat.gd)

## One combat turn: bite if the player is in reach; otherwise run at them (up to COMBAT_MOVE,
## more for fast animals) and bite at the end of the run if that got it close enough.
func take_combat_turn(foe: Node2D) -> void:
	if hp <= 0 or not is_instance_valid(foe):
		return
	alerted = true
	var to := foe.global_position - global_position
	_face(to)
	if to.length() <= _bite_reach():
		_bite(foe)
		return
	var want := minf(move_px(), to.length() - (_bite_reach() - 6.0))
	if want <= 4.0:
		return
	var dest := global_position
	for f in [1.0, 0.75, 0.5, 0.25]:
		var cand: Vector2 = global_position + _aim * want * float(f)
		if not _blocked(cand + _aim * 8.0):
			dest = cand
			break
	if dest.distance_to(global_position) < 4.0:
		return  # boxed in this turn
	var secs := dest.distance_to(global_position) / (COMBAT_WALK_SPEED * _speed() / 100.0)
	var turn := _turn_secs()
	combat_walk_time = turn + secs + 0.25  # Combat waits for the turn, the run and the bite
	var tw := create_tween()
	if turn > 0.0:
		tw.tween_interval(turn)  # turn to face it before running
	tw.tween_property(self, "position", position + (dest - global_position), secs)
	tw.tween_callback(func() -> void:
		if is_instance_valid(foe) and global_position.distance_to(foe.global_position) <= _bite_reach():
			_face(foe.global_position - global_position)
			_bite(foe))


## Combat turn while the player is sneaking and it hasn't noticed them: sniffs about on the spot.
func idle_step() -> float:
	if hp <= 0:
		return 0.0
	_aim = _facing.rotated(_rng.randf_range(-0.9, 0.9))
	return 0.4


## Animals turn at once (NpcNode only sets where it wants to look; its smooth turning isn't used here).
func look_toward(p: Vector2) -> void:
	super(p)
	_face(p - global_position)


func face_toward(pos: Vector2) -> void:
	super(pos)
	if hp > 0:
		_face(pos - global_position)


func _wander_step(delta: float) -> bool:
	if stay:
		return false
	if _wait > 0.0:
		_wait -= delta
		return false
	var to := _target - position
	if to.length() < 3.0:
		_target = _pick_wander_target()
		_wait = _rng.randf_range(0.8, 3.0)
		return false
	_aim = to.normalized()
	if not _facing_ready():
		return false  # turn first, then walk
	if not _move(_aim, _speed() * 0.45 * delta):
		_target = position  # blocked: pick a new spot next time
		_wait = _rng.randf_range(0.3, 1.0)
		return false
	return true


## Next idle destination: a random point inside the patrol area, or near home without one.
func _pick_wander_target() -> Vector2:
	if patrol.size() < 3:
		return _home + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(10.0, WANDER_RADIUS)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in patrol:
		lo = lo.min(v)
		hi = hi.max(v)
	for i in 30:
		var p := Vector2(_rng.randf_range(lo.x, hi.x), _rng.randf_range(lo.y, hi.y))
		if Geometry2D.is_point_in_polygon(p, patrol):
			return p
	return position


## Moves `dist` px along `dir`, sliding around walls / props / water. Returns true if it moved.
func _move(dir: Vector2, dist: float) -> bool:
	for turn in [0.0, 0.7, -0.7, 1.4, -1.4]:
		var d := dir.rotated(turn)
		var step := d * dist
		if _blocked(global_position + d * (dist + 8.0)):
			continue
		position += step
		return true
	return false


func _blocked(p: Vector2) -> bool:
	var q := PhysicsRayQueryParameters2D.create(global_position, p, SIGHT_MASK | 2 | Projectile.LOW_MASK | ANIMAL_MASK)
	var exclude: Array[RID] = []
	if _solid != null:
		exclude.append(_solid.get_rid())
	for n in get_tree().get_nodes_in_group("combatants"):
		if n is CollisionObject2D:
			exclude.append((n as CollisionObject2D).get_rid())  # walk up to the player, not into a wall of them
	q.exclude = exclude
	if not get_world_2d().direct_space_state.intersect_ray(q).is_empty():
		return true
	for r in get_tree().get_nodes_in_group("map_renderer"):
		if r.has_method("is_water_at") and r.is_water_at(p):
			return true
	return false


## Nothing solid (walls, props, closed doors, low props) between this animal and `to`.
func _clear_to(to: Vector2) -> bool:
	var q := PhysicsRayQueryParameters2D.create(global_position, to, SIGHT_MASK | Projectile.LOW_MASK)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit["collider"] == get_tree().get_first_node_in_group("player")


## Hurting an animal makes it fight back (NpcNode turns it hostile) from up to PROVOKED_RANGE.
func take_damage(amount: int, from: Node) -> void:
	if hp <= 0:
		return
	if disposition == "flee":  # wounded fleeing animals keep running instead of turning on the player
		super(amount, from)
		if hp > 0:
			disposition = "flee"
			alerted = false
			_flee_delay = 0.0
			_start_flee((from as Node2D).global_position if is_instance_valid(from) and from is Node2D else global_position - _facing)
		return
	_provoked = true
	_chasing = true
	if is_instance_valid(from) and from is Node2D:
		_face((from as Node2D).global_position - global_position)
	super(amount, from)  # hp, hurt flash, alerted, hostile; at 0 hp: dust puff, "defeated", freed


# ---------------------------------------------------------------- drawing

func _ellipse(c: Vector2, rx: float, ry: float, n: int = 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return out


func _draw() -> void:
	var def := _def()
	var s: float = float(def["size"]) * size_scale
	var body: Color = def["color"]
	var coats := MapData.animal_colors(species)
	if coats.has(color_key):
		body = coats[color_key][1]
	var dark := body.darkened(0.45)
	var light := body.lightened(0.25)
	if _hurt_flash > 0.0:
		body = body.lerp(Color.WHITE, 0.7)
	var ring := HOSTILE_COL if disposition == "hostile" else FRIENDLY_COL
	var wag := sin(_phase * 1.6)

	if _turn_marker:  # its turn in a fight (same marker as NPCs)
		var mr := 13.0 * s + 5.0
		draw_circle(Vector2.ZERO, mr, Color(1.0, 0.85, 0.25, 0.35))
		draw_arc(Vector2.ZERO, mr, 0.0, TAU, 28, Color(1.0, 0.85, 0.25, 0.95), 2.5)
	if species != "rat" and species != "horse":  # the rat and horse draw their own shaped shadows
		var shadow_r := 11.0 * s
		if species == "deer":  # narrower, and shrinking/fading while it is in the air
			draw_colored_polygon(_ellipse(Vector2(2, 3) * s, 13.0 * s * (1.0 - 0.2 * _lift), 11.0 * s * DEER_WIDTH * (1.0 - 0.3 * _lift), 20), MapData.shadow_color(0.28 - 0.1 * _lift))
		else:
			draw_circle(Vector2(2, 3) * s, shadow_r, MapData.shadow_color(0.28))
	if species != "horse":  # horses have no disposition ring
		draw_arc(Vector2.ZERO, 13.0 * s + 2.0, 0.0, TAU, 24, Color(ring, 0.65), 1.5)

	# Everything below is drawn facing +x, then turned to face where the animal looks.
	draw_set_transform(Vector2.ZERO, _facing.angle(), Vector2.ONE)
	match species:
		"snake":
			_draw_snake(s, body, dark)
		"rat":
			_draw_rat(s, body, dark, light, wag)
		"horse":
			_draw_horse(s, body)
		"boar":
			_draw_boar(s, body)
		"deer":
			# Narrow body; at the top of a leap it is drawn bigger (closer to the camera).
			var grow := 1.0 + 0.22 * _lift
			draw_set_transform(Vector2.ZERO, _facing.angle(), Vector2(grow, grow * DEER_WIDTH))
			_draw_deer(s, body)
		_:
			_draw_quadruped(s, body, dark, light, wag)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-60, -16.0 * s - 6.0), str(_def()["label"]), HORIZONTAL_ALIGNMENT_CENTER, 120, 12, Color.WHITE)
	if hp < max_hp:
		var w := 24.0
		var y := -16.0 * s - 2.0
		draw_rect(Rect2(Vector2(-w * 0.5, y), Vector2(w, 3)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(Vector2(-w * 0.5, y), Vector2(w * float(hp) / float(max_hp), 3)), Color(0.9, 0.25, 0.2))


## Boar: a shaggy brown top-down body (shoulder humps, a tall tufted mane down the spine, a ragged
## fur outline), a narrow head with a blunt snout and two cream tusks, blue-grey hooves that step
## front and back as it walks, and a thin tail with a tuft. The head sways a little while moving.
## Facing +x, scaled by `s`.
func _draw_boar(s: float, body: Color) -> void:
	var shade := body.darkened(0.25)
	var deep := body.darkened(0.5)
	var hi := body.lightened(0.15)
	var tusk := Color("efe3bd")
	var tusk_dark := Color("c9b98a")
	var hoof := Color("6f86b5")
	var hoof_dark := Color("4d628c")
	var snout_col := Color("3a2a22")
	var swing := sin(_phase) * _walk
	var ho := Vector2(0.0, swing * 1.3)  # head sways side to side as it walks

	# Tail: thin cord ending in a tuft, swishing with the stride.
	var tail_end := Vector2(-23, swing * 3.0 + sin(_phase * 1.6) * 1.0)
	draw_line(Vector2(-15, 0) * s, tail_end * s, deep, maxf(1.3 * s, 1.0))
	draw_circle(tail_end * s, 2.2 * s, deep)

	# Hooves: blue-grey, front pair and rear pair stepping in opposite directions.
	for sy in [-1.0, 1.0]:
		var f: float = swing * 3.0 * sy
		draw_colored_polygon(_pts(s, [Vector2(6 + f, 8.8 * sy), Vector2(9 + f, 9.6 * sy), Vector2(10.5 + f, 12 * sy), Vector2(7 + f, 12 * sy)]), hoof)
		draw_colored_polygon(_pts(s, [Vector2(-9 - f, 8.0 * sy), Vector2(-6 - f, 8.6 * sy), Vector2(-5 - f, 11 * sy), Vector2(-9.5 - f, 11 * sy)]), hoof)
		draw_line(Vector2(7 + f, 12 * sy) * s, Vector2(10.5 + f, 12 * sy) * s, hoof_dark, maxf(1.0 * s, 0.8))

	# Body: heavy oval with a ragged fur edge (alternating long and short tufts).
	var fur := PackedVector2Array()
	var n := 28
	for i in n:
		var a := TAU * float(i) / float(n)
		var k := 1.0 + (0.08 if i % 2 == 0 else -0.04)
		fur.append(Vector2(-2.0 + cos(a) * 14.5 * k, sin(a) * 10.5 * k) * s)
	draw_colored_polygon(fur, body)
	var fur_outline := fur.duplicate()
	fur_outline.append(fur[0])
	draw_polyline(fur_outline, deep, maxf(1.3 * s, 1.0), true)  # dark cartoon outline, like the reference art
	draw_colored_polygon(_pts(s, [Vector2(-14, 4), Vector2(-9, 9), Vector2(0, 10.5), Vector2(9, 9), Vector2(13, 4),
			Vector2(4, 4.5), Vector2(-8, 5.5)]), shade)  # shaded flank (+y)
	draw_colored_polygon(_pts(s, [Vector2(-14, -4), Vector2(-9, -9), Vector2(0, -10.5), Vector2(9, -9), Vector2(13, -4),
			Vector2(4, -4.5), Vector2(-8, -5.5)]), hi)  # lit flank (-y)

	# Shoulder humps either side of the neck.
	for sy in [-1.0, 1.0]:
		draw_colored_polygon(_ellipse(Vector2(8.0, 7.0 * sy) * s, 5.2 * s, 4.2 * s, 12), body if sy < 0.0 else shade)
		draw_arc(Vector2(8.0, 7.0 * sy) * s, 5.2 * s, 0.0, TAU, 14, deep, maxf(0.9 * s, 0.7))

	# Mane: tall tufted ridge from the neck to the rump, jagged on both edges.
	var mane_l: Array = []
	var mane_r: Array = []
	for i in 8:
		var x := 11.0 - float(i) * 3.6
		var w := 4.2 - absf(float(i) - 2.5) * 0.55
		var jag := 1.0 if i % 2 == 0 else 0.55
		mane_l.append(Vector2(x, -w * jag))
		mane_r.append(Vector2(x - 1.5, w * jag))
	mane_r.reverse()
	draw_colored_polygon(_pts(s, mane_l + mane_r), deep)
	draw_line(Vector2(10, 0) * s, Vector2(-14, 0) * s, shade, maxf(1.2 * s, 1.0))
	for i in 5:
		var x := 7.0 - float(i) * 4.6
		draw_line(Vector2(x, -0.5) * s, Vector2(x - 2.6, -3.2) * s, body, maxf(1.0 * s, 0.8))
		draw_line(Vector2(x, 0.5) * s, Vector2(x - 2.6, 3.2) * s, body, maxf(1.0 * s, 0.8))

	# Head: a narrow block with a flat, dark snout; sways with the stride.
	var head_shape: Array = []
	for p in [Vector2(11, -5), Vector2(19, -3.9), Vector2(24, -3.5), Vector2(24, 3.5), Vector2(19, 3.9), Vector2(11, 5)]:
		head_shape.append(p + ho)
	draw_colored_polygon(_pts(s, head_shape), body)
	var head_outline := _pts(s, head_shape)
	head_outline.append(head_outline[0])
	draw_polyline(head_outline, deep, maxf(1.2 * s, 1.0), true)
	draw_colored_polygon(_pts(s, [Vector2(11, -5) + ho, Vector2(19, -3.9) + ho, Vector2(24, -3.5) + ho, Vector2(24, 0) + ho, Vector2(12, 0) + ho]), hi)
	draw_colored_polygon(_pts(s, [Vector2(21.5, -3.5) + ho, Vector2(25, -3.5) + ho, Vector2(25, 3.5) + ho, Vector2(21.5, 3.5) + ho]), snout_col)
	draw_circle((Vector2(24.2, -1.1) + ho) * s, 0.55 * s, Color.BLACK)
	draw_circle((Vector2(24.2, 1.1) + ho) * s, 0.55 * s, Color.BLACK)

	# Tusks: cream, curving out from the sides of the snout.
	for sy in [-1.0, 1.0]:
		draw_colored_polygon(_pts(s, [Vector2(20.0, 3.4 * sy) + ho, Vector2(22.0, 7.4 * sy) + ho, Vector2(26.5, 7.2 * sy) + ho,
				Vector2(23.4, 5.0 * sy) + ho, Vector2(22.6, 3.2 * sy) + ho]), tusk)
		draw_line((Vector2(21.0, 3.8 * sy) + ho) * s, (Vector2(25.0, 6.0 * sy) + ho) * s, tusk_dark, maxf(0.8 * s, 0.6))

	# Eyes (red when hostile).
	var eye := Color(1.0, 0.25, 0.2) if disposition == "hostile" else Color("f2e9c9")
	draw_circle((Vector2(16.5, -2.6) + ho) * s, 0.9 * s, eye)
	draw_circle((Vector2(16.5, 2.6) + ho) * s, 0.9 * s, eye)


## Low-poly deer (flat-shaded facets, like the rat): a long angular body with a lit back and a
## shaded flank, a pointed tail, a narrow head and cream branching antlers. Facing +x, scaled by `s`.
## Light comes from -y, so the +y side is darker.
func _draw_deer(s: float, body: Color) -> void:
	var hi := body.lightened(0.12)
	var shade := body.darkened(0.2)
	var deep := body.darkened(0.4)
	var horn := Color("e6d6ae")
	var horn_dark := Color("c4b184")
	var eye := Color.BLACK
	var step := sin(_phase) * 2.0 * (1.0 - _run)

	# Hooves: little dark diamonds under the body, stepping while it walks. In a leap the front
	# hooves reach forward and the hind ones kick back, both pairs together.
	for sy in [-1.0, 1.0]:
		for fx in [7.0, -8.0]:
			var reach := 5.0 * _lift * (1.0 if fx > 0.0 else -1.0)
			var c := Vector2(fx + reach + step * sy * (1.0 if fx > 0.0 else -1.0), 6.6 * sy)
			draw_colored_polygon(_pts(s, [c + Vector2(-1.8, 0), c + Vector2(0, -1.3), c + Vector2(1.8, 0), c + Vector2(0, 1.3)]), deep)

	# Tail: a small point at the rump.
	draw_colored_polygon(_pts(s, [Vector2(-13, -1.6), Vector2(-17.5, 0), Vector2(-13, 1.6)]), hi)

	# Body: rump, narrower waist, broad chest.
	var body_shape := [Vector2(-13, -2.6), Vector2(-10, -5.4), Vector2(-4, -5.0), Vector2(2, -6.2),
			Vector2(9, -5.4), Vector2(11, -2.6), Vector2(11, 2.6), Vector2(9, 5.4), Vector2(2, 6.2),
			Vector2(-4, 5.0), Vector2(-10, 5.4), Vector2(-13, 2.6)]
	draw_colored_polygon(_pts(s, body_shape), body)
	draw_colored_polygon(_pts(s, [Vector2(-10, -5.4), Vector2(-4, -5.0), Vector2(2, -6.2), Vector2(9, -5.4),
			Vector2(11, -2.6), Vector2(0, -1.0), Vector2(-11, -1.6), Vector2(-13, -2.6)]), hi)
	draw_colored_polygon(_pts(s, [Vector2(-13, 2.6), Vector2(-10, 5.4), Vector2(-4, 5.0), Vector2(2, 6.2),
			Vector2(9, 5.4), Vector2(11, 2.6), Vector2(0, 1.4), Vector2(-11, 1.8)]), shade)
	draw_polyline(_pts(s, [Vector2(-12, 0), Vector2(0, 0), Vector2(10, 0)]), deep, maxf(0.9 * s, 0.8))  # spine crease

	# Antlers (behind the head): a main beam sweeping out and back, with tines pointing outward.
	for sy in [-1.0, 1.0]:
		var base := Vector2(12.5, 1.6 * sy)
		var beam: Array = [base, Vector2(11.0, 6.0 * sy), Vector2(7.5, 10.5 * sy), Vector2(4.0, 14.0 * sy)]
		var w := maxf(1.5 * s, 1.0)
		for i in beam.size() - 1:
			draw_line((beam[i] as Vector2) * s, (beam[i + 1] as Vector2) * s, horn, w * (1.0 - 0.18 * i))
		# Tines: [point on beam, tip]
		for t in [[1, Vector2(15.0, 8.5 * sy)], [2, Vector2(13.0, 13.0 * sy)], [2, Vector2(5.0, 8.0 * sy)], [3, Vector2(1.5, 18.0 * sy)]]:
			var from: Vector2 = beam[t[0]]
			draw_line(from * s, (t[1] as Vector2) * s, horn_dark, maxf(1.0 * s, 0.8))

	# Head: a narrow wedge with a lit top facet and a shaded lower facet, dark nose tip.
	var head := [Vector2(10, -3.2), Vector2(16, -2.8), Vector2(22, -0.8), Vector2(22.5, 0), Vector2(22, 0.8),
			Vector2(16, 2.8), Vector2(10, 3.2)]
	draw_colored_polygon(_pts(s, head), body)
	draw_colored_polygon(_pts(s, [Vector2(10, -3.2), Vector2(16, -2.8), Vector2(22.5, 0), Vector2(12, 0)]), hi)
	draw_colored_polygon(_pts(s, [Vector2(10, 3.2), Vector2(16, 2.8), Vector2(22.5, 0), Vector2(12, 0.4)]), shade)
	draw_colored_polygon(_pts(s, [Vector2(20.5, -1.0), Vector2(23, 0), Vector2(20.5, 1.0)]), Color("1a1410"))  # nose
	# Ears
	for sy in [-1.0, 1.0]:
		draw_colored_polygon(_pts(s, [Vector2(11, 3.0 * sy), Vector2(9.5, 6.2 * sy), Vector2(13.2, 4.2 * sy)]), deep)
	# Eyes
	for sy in [-1.0, 1.0]:
		draw_circle(Vector2(15.5, 2.3 * sy) * s, 0.8 * s, eye)


## Occasional idle motion (horse): a 0..1 pulse that is 0 most of the time. Time is cut into windows
## of about `period` s (each animal and `chan` gets its own window length and phase); in each window
## the motion plays with probability `chance`, at a random moment, lasting about `dur` s.
## Returns (pulse, side): side is a random direction and strength per window (±0.6..1).
func _burst(period: float, dur: float, chan: int, chance: float = 0.7) -> Vector2:
	var p := period * (0.75 + 0.5 * _h01(chan, -1))
	var t := _idle_t + _h01(chan, -2) * p
	var cycle := int(floor(t / p))
	var side := (1.0 if _h01(chan + 20, cycle) < 0.5 else -1.0) * (0.6 + 0.4 * _h01(chan + 80, cycle))
	if _h01(chan, cycle) > chance:
		return Vector2(0.0, side)
	var d := minf(dur * (0.7 + 0.6 * _h01(chan + 40, cycle)), p)
	var local := t - float(cycle) * p - _h01(chan + 60, cycle) * (p - d)
	return Vector2(sin(local / d * PI) if local >= 0.0 and local < d else 0.0, side)


## Stable pseudo-random 0..1 for this animal, motion channel `chan` and window `n`.
func _h01(chan: int, n: int) -> float:
	return float(hash([_idle_seed, chan, n]) & 0xffff) / 65535.0


## Horse seen from above (cartoon style, dark outline): a rounded rump, a slightly narrower waist,
## broad shoulders, a long neck with a braided mane and a long head with the ears at the back and a
## rounded, darker muzzle. Every few seconds the tail swishes and the head swings to one side; now
## and then the head lowers to graze. Facing +x, scaled by `s`.
func _draw_horse(s: float, body: Color) -> void:
	var hi := body.lightened(0.12)
	var shade := body.darkened(0.18)
	var deep := body.darkened(0.45)
	var mane := body.darkened(0.55)
	if color_key == "black" or color_key == "black_blaze":
		mane = Color("0f0d0c")
		hi = body.lightened(0.2)
		deep = Color("0f0d0c")
	var line := Color(0.07, 0.05, 0.04, 0.95)
	var lw := maxf(0.75 * s, 0.9)
	var step := sin(_phase) * 1.6
	# Idle motions come at random moments per horse (see _burst), so a herd doesn't move in step.
	# Tail: swings from the rump, strongly during a swish, a little while walking.
	var sw := _burst(5.3, 1.1, 1, 0.65)
	var swish_rate := 11.0 + 6.0 * _h01(2, -1)  # per-horse swish speed
	var swish := sw.x * sin(_idle_t * swish_rate) * sw.y
	var tail_ang := swish * 0.55 + sin(_phase) * 0.12 * _walk
	# Head: now and then it turns to a random side and back, by a random amount.
	var turn := _burst(7.1, 2.4, 3, 0.6)
	var head_ang := turn.x * 0.4 * turn.y
	# Lowering the head (grazing): seen from above, neck and head shorten towards the chest, leaving
	# mostly the ears and mane showing. Holds for a moment at the bottom.
	var drop := clampf(_burst(11.3, 4.6, 5, 0.6).x * 1.6, 0.0, 1.0)
	var squash := 1.0 - 0.6 * drop

	# Shapes. Half outlines run along the -y side from back to front and are mirrored across the spine.
	var body_half := [Vector2(-15.2, 0), Vector2(-15.0, -1.7), Vector2(-14.3, -3.4), Vector2(-13.0, -4.8),
			Vector2(-11.2, -5.7), Vector2(-9.0, -6.0), Vector2(-6.6, -5.6), Vector2(-4.0, -5.0), Vector2(-1.5, -5.0),
			Vector2(1.5, -5.3), Vector2(4.0, -5.2), Vector2(6.3, -4.5), Vector2(7.9, -3.3), Vector2(8.8, -1.7), Vector2(9.0, 0)]
	var body_shape := _mirror_half(body_half)
	var neck_half := [Vector2(5.0, -3.9), Vector2(7.6, -3.65), Vector2(10.0, -3.4), Vector2(13.0, -3.0), Vector2(17.0, -2.7), Vector2(20.0, -2.6)]
	var head_half := [Vector2(18.5, -2.5), Vector2(20.6, -2.6), Vector2(23.0, -2.1), Vector2(26.0, -1.8),
			Vector2(28.6, -2.0), Vector2(30.4, -1.7), Vector2(31.3, -0.9), Vector2(31.6, 0)]
	var pivot := Vector2(7, 0)  # base of the neck: the neck bends from here and shortens towards it
	var neck := _neck_pts(_mirror_half(neck_half), pivot, squash, head_ang)
	var head := _neck_pts(_mirror_half(head_half), pivot, squash, head_ang)
	var dock := Vector2(-14.6, 0)
	var tail: Array = []
	for p: Vector2 in _mirror_half([Vector2(-14.6, -1.3), Vector2(-17.0, -1.7), Vector2(-19.4, -2.1), Vector2(-20.8, -1.3), Vector2(-21.4, 0)]):
		tail.append(dock + (p - dock).rotated(tail_ang))

	# Ground shadow: the whole silhouette merged into one shape (so overlaps don't darken), offset
	# down-right in world space.
	var sh := _pts(s, body_shape)
	for part in [neck, head, tail]:
		var merged := Geometry2D.merge_polygons(sh, _pts(s, part))
		if merged.size() > 0:
			var best: PackedVector2Array = merged[0]
			for m: PackedVector2Array in merged:
				if m.size() > best.size():
					best = m
			sh = best
	var sh_off := Vector2(2.0, 3.0).rotated(-_facing.angle()) * s * 1.2
	for i in sh.size():
		sh[i] += sh_off
	draw_colored_polygon(sh, MapData.shadow_color(0.28))

	# Hooves peeking out under the shoulders and hips, stepping while it walks.
	for sy in [-1.0, 1.0]:
		for leg in [[5.0, 4.6], [-10.0, 5.5]]:
			var fx: float = leg[0]
			var c := Vector2(fx + step * sy * (1.0 if fx > 0.0 else -1.0), float(leg[1]) * sy)
			var hoof := [c + Vector2(-1.6, 0), c + Vector2(0, -1.3), c + Vector2(1.6, 0), c + Vector2(0, 1.3)]
			draw_colored_polygon(_pts(s, hoof), deep)
			_horse_line(s, hoof, line, lw * 0.7)

	# Tail: a short, fanned tuft of hair with a lighter strand down the middle.
	draw_colored_polygon(_pts(s, tail), mane)
	draw_polyline(_pts(s, [(tail[0] as Vector2).lerp(tail[tail.size() - 1], 0.5), tail[4]]), mane.lightened(0.18), maxf(0.5 * s, 0.6))
	_horse_line(s, tail, line, lw)

	# Body, lit along the -y side and shaded along the +y side.
	draw_colored_polygon(_pts(s, body_shape), body)
	draw_colored_polygon(_pts(s, body_half + [Vector2(6.5, -1.0), Vector2(-13.5, -1.0)]), hi)
	var lower: Array = body_shape.slice(body_half.size() - 1) + [body_shape[0], Vector2(-13.5, 1.2), Vector2(6.5, 1.2)]
	draw_colored_polygon(_pts(s, lower), shade)
	_horse_line(s, body_shape, line, lw)

	if saddled:  # round western saddle just behind the withers: skirt, seat, cantle, horn
		var leather := Color("9c3f24")
		var leather_hi := Color("c15a32")
		var leather_dk := Color("4a1f10")
		var sc := Vector2(-1.2, 0)
		for sy in [-1.0, 1.0]:  # fenders hanging down the sides
			var fender := [Vector2(-2.6, 3.8 * sy), Vector2(0.2, 3.8 * sy), Vector2(0.0, 5.7 * sy), Vector2(-2.4, 5.7 * sy)]
			draw_colored_polygon(_pts(s, fender), leather_dk)
			_horse_line(s, fender, line, lw * 0.7)
		var skirt := _ellipse(sc * s, 4.2 * s, 4.4 * s, 22)
		draw_colored_polygon(skirt, leather_dk)
		skirt.append(skirt[0])
		draw_polyline(skirt, line, lw, true)
		draw_colored_polygon(_ellipse(sc * s, 3.6 * s, 3.8 * s, 22), leather)
		draw_colored_polygon(_ellipse((sc + Vector2(-0.5, -0.3)) * s, 2.3 * s, 2.5 * s, 18), leather_hi)
		draw_arc(sc * s, 3.2 * s, PI * 0.62, PI * 1.38, 10, leather_dk, maxf(1.0 * s, 1.0))  # cantle
		var horn := (sc + Vector2(3.3, 0)) * s
		draw_circle(horn, 1.15 * s, line)
		draw_circle(horn, 0.9 * s, leather_dk)
		draw_circle(horn + Vector2(-0.2, -0.25) * s, 0.45 * s, leather)

	# Neck (no outline across the shoulders, where it joins the body).
	draw_colored_polygon(_pts(s, neck), body)
	draw_colored_polygon(_pts(s, _neck_pts(neck_half + [Vector2(20.0, -0.8), Vector2(5.0, -1.0)], pivot, squash, head_ang)), hi)
	var neck_lo: Array = []
	for p: Vector2 in neck_half:
		neck_lo.append(Vector2(p.x, -p.y))
	draw_colored_polygon(_pts(s, _neck_pts(neck_lo + [Vector2(20.0, 1.0), Vector2(5.0, 1.2)], pivot, squash, head_ang)), shade)
	draw_polyline(_pts(s, neck.slice(1, neck.size() - 1)), line, lw, true)

	# Braided mane: a chain of knots from the withers to the poll, thinning towards the head.
	var kx := 4.6
	while kx < 19.4:
		var hw := lerpf(1.3, 0.9, (kx - 4.6) / 14.8)
		var knot := _neck_pts([Vector2(kx - 1.1, 0), Vector2(kx - 0.1, -hw), Vector2(kx + 1.1, 0), Vector2(kx - 0.1, hw)], pivot, squash, head_ang)
		draw_colored_polygon(_pts(s, knot), mane)
		var glint := _neck_pts([Vector2(kx - 0.6, -0.15), Vector2(kx - 0.1, -hw * 0.7), Vector2(kx + 0.5, -0.25)], pivot, squash, head_ang)
		draw_colored_polygon(_pts(s, glint), mane.lightened(0.22))
		kx += 1.6

	# Head: lit / shaded halves, darker muzzle, optional white blaze, nostrils, eyes, ears, forelock.
	draw_colored_polygon(_pts(s, head), body)
	draw_colored_polygon(_pts(s, _neck_pts(head_half + [Vector2(29.0, -0.5), Vector2(19.0, -0.5)], pivot, squash, head_ang)), hi)
	var head_lo: Array = []
	for p: Vector2 in head_half:
		head_lo.append(Vector2(p.x, -p.y))
	draw_colored_polygon(_pts(s, _neck_pts(head_lo + [Vector2(29.0, 0.7), Vector2(19.0, 0.7)], pivot, squash, head_ang)), shade)
	var muzzle := _neck_pts(_mirror_half([Vector2(28.6, -2.0), Vector2(30.4, -1.7), Vector2(31.3, -0.9), Vector2(31.6, 0)]), pivot, squash, head_ang)
	draw_colored_polygon(_pts(s, muzzle), body.darkened(0.3))
	if color_key == "blaze" or color_key == "black_blaze":  # white face stripe
		var blaze := _mirror_half([Vector2(20.8, -0.8), Vector2(24.0, -1.0), Vector2(27.5, -0.8), Vector2(30.6, -0.9), Vector2(31.4, 0)])
		draw_colored_polygon(_pts(s, _neck_pts(blaze, pivot, squash, head_ang)), Color("f0ece4"))
	for sy in [-1.0, 1.0]:
		var nos: Array = _neck_pts([Vector2(30.6, 0.85 * sy)], pivot, squash, head_ang)
		draw_circle((nos[0] as Vector2) * s, 0.35 * s, Color("1a1410"))
		var ep: Array = _neck_pts([Vector2(23.2, 1.95 * sy)], pivot, squash, head_ang)
		draw_circle((ep[0] as Vector2) * s, 0.45 * s, Color.BLACK)
	draw_polyline(_pts(s, head), line, lw, true)
	for sy in [-1.0, 1.0]:
		var ear := _neck_pts([Vector2(18.6, -1.6 * sy), Vector2(19.4, -4.0 * sy), Vector2(20.6, -1.9 * sy)], pivot, squash, head_ang)
		draw_colored_polygon(_pts(s, ear), body)
		var inner := _neck_pts([Vector2(19.0, -1.9 * sy), Vector2(19.4, -3.3 * sy), Vector2(20.1, -2.0 * sy)], pivot, squash, head_ang)
		draw_colored_polygon(_pts(s, inner), deep)
		_horse_line(s, ear, line, lw * 0.8)
	var forelock := _neck_pts(_mirror_half([Vector2(18.8, -1.0), Vector2(21.6, -0.7), Vector2(22.4, 0)]), pivot, squash, head_ang)
	draw_colored_polygon(_pts(s, forelock), mane)


## Closes a half outline (on the -y side, listed back to front) with its mirror image on the +y side.
func _mirror_half(half: Array) -> Array:
	var out: Array = half.duplicate()
	for i in range(half.size() - 1, -1, -1):
		var p: Vector2 = half[i]
		if absf(p.y) > 0.001:
			out.append(Vector2(p.x, -p.y))
	return out


## Horse neck / head points: pulled towards `pivot` along x by `squash` (head lowering), then bent by
## `ang`: not at all at the neck base (x = 5), growing to the full angle where the head starts (x = 18.5).
func _neck_pts(pts: Array, pivot: Vector2, squash: float, ang: float) -> Array:
	var out: Array = []
	for p: Vector2 in pts:
		var t := clampf((p.x - 5.0) / 13.5, 0.0, 1.0)
		var q := Vector2(pivot.x + (p.x - pivot.x) * squash, p.y)
		out.append(pivot + (q - pivot).rotated(ang * t))
	return out


## Closed outline round `pts` (design units, scaled by `s`).
func _horse_line(s: float, pts: Array, col: Color, w: float) -> void:
	var outline := _pts(s, pts)
	if outline.size() > 0:
		outline.append(outline[0])
	draw_polyline(outline, col, w, true)


func _draw_quadruped(s: float, body: Color, dark: Color, light: Color, wag: float) -> void:
	var big := species == "bear"
	# Tail
	if species == "wolf" or species == "coyote":
		draw_colored_polygon(_ellipse(Vector2(-15, wag * 2.0) * s, 6.0 * s, 2.6 * s, 10), dark)
	elif species == "dog":
		draw_line(Vector2(-10, 0) * s, Vector2(-17, wag * 5.0) * s, body, 2.5 * s)
	else:
		draw_circle(Vector2(-11, 0) * s, 2.4 * s, dark)
	# Legs (little paws that swing as it walks)
	var swing := sin(_phase) * 3.0 * s
	for sy in [-1.0, 1.0]:
		draw_circle(Vector2(6.0 * s + swing * sy, 6.5 * s * sy), 2.4 * s, dark)
		draw_circle(Vector2(-6.0 * s - swing * sy, 6.5 * s * sy), 2.4 * s, dark)
	# Body and head
	draw_colored_polygon(_ellipse(Vector2.ZERO, 11.5 * s, (7.5 if big else 6.0) * s), body)
	draw_colored_polygon(_ellipse(Vector2(-1, 0) * s, 7.0 * s, 3.2 * s, 12), light)  # lighter back
	var head := Vector2(11.5, 0) * s
	draw_colored_polygon(_ellipse(head, (5.5 if big else 4.6) * s, (4.6 if big else 3.8) * s, 12), body)
	if not big:
		draw_colored_polygon(PackedVector2Array([head + Vector2(3, -2.4) * s, head + Vector2(8.5, 0) * s, head + Vector2(3, 2.4) * s]), light)  # snout
	draw_circle(head + Vector2(8.0, 0) * s if not big else head + Vector2(5.0, 0) * s, 1.4 * s, Color("1a1410"))  # nose
	# Ears
	draw_circle(head + Vector2(-1.5, -3.6) * s, 1.9 * s, dark)
	draw_circle(head + Vector2(-1.5, 3.6) * s, 1.9 * s, dark)
	# Eyes (red when hostile)
	var eye := Color(1.0, 0.25, 0.2) if disposition == "hostile" else Color("f2e9c9")
	draw_circle(head + Vector2(2.0, -1.9) * s, 0.9 * s, eye)
	draw_circle(head + Vector2(2.0, 1.9) * s, 0.9 * s, eye)


## Points in rat design units (facing +x), scaled by `s`.
func _pts(s: float, arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in arr:
		out.append((p as Vector2) * s)
	return out


## Low-poly rat (flat-shaded facets, like the reference art): angular body with a lit flank and a
## shaded flank, a crease on the back, pink ears in darker rims, angular black eyes, pink nose and a
## bent, segmented tail. Light comes from the rat's left (-y), so the right flank (+y) is darker.
func _draw_rat(s: float, body: Color, _dark: Color, _light: Color, _wag: float) -> void:
	var shade := body.darkened(0.2)
	var deep := body.darkened(0.4)
	var hi := body.lightened(0.12)
	var pink := Color("e5907e")
	var pink_dark := Color("c96f60")
	var eye := Color("120c0a")

	var body_shape := [Vector2(-13, -4), Vector2(-9, -8), Vector2(2, -8.5), Vector2(8, -6.5), Vector2(10, 0),
			Vector2(8, 6.5), Vector2(2, 8.5), Vector2(-9, 8), Vector2(-13, 4)]
	var head_shape := [Vector2(5, -6.2), Vector2(12.5, -4.8), Vector2(19, -1.4), Vector2(21, 0),
			Vector2(19, 1.4), Vector2(12.5, 4.8), Vector2(5, 6.2)]

	# Tail: a few straight segments with sharp bends (sways a little), tapering to a point.
	# While moving, a wave travels down the tail (bigger swing towards the tip); at rest it keeps
	# only a slight curve.
	var rest := [Vector2(-12, 0), Vector2(-21, 1.8), Vector2(-26, -2.2), Vector2(-35, -1.6), Vector2(-40, -3.8)]
	var tail_pts: Array = []
	for i in rest.size():
		var t := float(i) / float(rest.size() - 1)
		var swing := sin(_phase * 2.2 - float(i) * 1.1) * (1.0 + 5.0 * t) * _walk
		var p: Vector2 = rest[i]
		tail_pts.append(Vector2(p.x + absf(swing) * -0.15, p.y * (1.0 - _walk * 0.6) + swing))
	var tail := _pts(s, tail_pts)

	# Angular ground shadow, offset down-right in world space (so it doesn't spin with the rat).
	var off := Vector2(2.0, 3.0).rotated(-_facing.angle())
	var sh := MapData.shadow_color(0.3)
	var sb := _pts(s, body_shape)
	var shd := _pts(s, head_shape)
	for i in sb.size():
		sb[i] += off * s * 1.5
	for i in shd.size():
		shd[i] += off * s * 1.5
	draw_colored_polygon(sb, sh)
	draw_colored_polygon(shd, sh)

	for i in tail.size() - 1:
		var w := lerpf(2.8, 1.0, float(i) / float(tail.size() - 2)) * maxf(s, 0.6)
		draw_line(tail[i], tail[i + 1], deep, w)
		draw_circle(tail[i + 1], w * 0.45, deep)  # fills the gap at each bend

	# Paws: small pink diamonds peeking out under the body, stepping while it walks.
	var step := sin(_phase) * 1.6
	for sy in [-1.0, 1.0]:
		for fx in [7.0, -8.0]:
			var c := Vector2(fx + step * sy * (1.0 if fx > 0.0 else -1.0), 8.6 * sy)
			draw_colored_polygon(_pts(s, [c + Vector2(-1.6, 0), c + Vector2(0, -1.2), c + Vector2(1.6, 0), c + Vector2(0, 1.2)]), pink_dark)

	# Body facets: base, lit back panel (left), shaded flank (right), dark rump wedge.
	draw_colored_polygon(_pts(s, body_shape), body)
	draw_colored_polygon(_pts(s, [Vector2(-9, -8), Vector2(2, -8.5), Vector2(7, -5.5), Vector2(-1, -2.5), Vector2(-11, -3.5)]), hi)
	draw_colored_polygon(_pts(s, [Vector2(-13, 4), Vector2(-9, 8), Vector2(2, 8.5), Vector2(8, 6.5), Vector2(10, 0),
			Vector2(3, 3), Vector2(-6, 4.2)]), shade)
	draw_colored_polygon(_pts(s, [Vector2(-13, -4), Vector2(-10, 0), Vector2(-13, 4)]), deep)
	# Crease on the back (the little zig-zag fold in the fur).
	draw_polyline(_pts(s, [Vector2(-5.5, -6.8), Vector2(-2, -4.8), Vector2(-3.6, -4.0), Vector2(0, -1.8)]), deep, maxf(1.4 * s, 1.0))

	# Head: wedge with a lit top facet and a shaded lower facet, darker band where it meets the body.
	draw_colored_polygon(_pts(s, head_shape), body)
	draw_colored_polygon(_pts(s, [Vector2(5, -6.2), Vector2(12.5, -4.8), Vector2(21, 0), Vector2(10, -0.6)]), hi)
	draw_colored_polygon(_pts(s, [Vector2(5, 6.2), Vector2(12.5, 4.8), Vector2(19, 1.4), Vector2(21, 0), Vector2(11, 1.2)]), shade)
	draw_colored_polygon(_pts(s, [Vector2(5, -6.2), Vector2(7.5, -5.4), Vector2(7.5, 5.4), Vector2(5, 6.2), Vector2(3.8, 0)]), deep)

	# Ears: dark rim with a pink inside, on both sides of the head.
	for sy in [-1.0, 1.0]:
		var ec: Vector2 = Vector2(7.5, 6.4 * sy)
		var rim: Array = []
		var inner: Array = []
		for p in [Vector2(-2.6, -0.8), Vector2(-1.2, 2.8), Vector2(2.2, 3.2), Vector2(3.2, 0.2), Vector2(0.8, -1.8)]:
			var q := Vector2(p.x, p.y * sy)
			rim.append(ec + q)
			inner.append(ec + Vector2(0.6, 0.4 * sy) + q * 0.58)
		draw_colored_polygon(_pts(s, rim), deep)
		draw_colored_polygon(_pts(s, inner), pink)

	# Eyes: small slanted black shards; hostile rats get a red glint.
	for sy in [-1.0, 1.0]:
		var c := Vector2(14.2, 2.5 * sy)
		draw_colored_polygon(_pts(s, [c + Vector2(-1.4, -0.3 * sy), c + Vector2(0.4, -1.1 * sy),
				c + Vector2(1.5, 0.2 * sy), c + Vector2(-0.4, 0.9 * sy)]), eye)
		if disposition == "hostile":
			draw_circle(c * s + Vector2(0.2, -0.2 * sy) * s, 0.45 * s, Color(1.0, 0.25, 0.2))

	# Nose: pink tip.
	draw_colored_polygon(_pts(s, [Vector2(19.2, -1.3), Vector2(22.2, 0), Vector2(19.2, 1.3), Vector2(18.4, 0)]), pink)


## Low-poly copperhead (flat-shaded facets like the rat): a ribbon body that slithers, a lit upper
## half and a shaded lower half, dark angular blotches along the back, and a pointed wedge head.
## Drawn in design units facing +x, scaled by `s`. Light comes from -y, like the rat.
func _draw_snake(s: float, body: Color, _dark: Color) -> void:
	var hi := body.lightened(0.14)
	var shade := body.darkened(0.2)
	var blotch := body.darkened(0.55)
	var eye := Color(1.0, 0.25, 0.2) if disposition == "hostile" else Color("1a0f0a")
	const N := 26

	# Spine: head at +x, a wave travelling back along the body; the tail swings the most.
	var spine: Array = []
	var width: Array = []
	for i in N:
		var t := float(i) / float(N - 1)
		spine.append(Vector2(15.0 - t * 40.0, sin(_phase * 1.3 - t * 8.0) * 5.0 * (0.35 + t * 0.65)))
		var w := lerpf(2.7, 3.7, sin(t * PI * 0.8)) * (1.0 - smoothstep(0.72, 1.0, t) * 0.92)
		width.append(w)
	var dirs: Array = []  # forward-pointing unit tangent per point
	for i in N:
		var a: Vector2 = spine[maxi(i - 1, 0)]
		var b: Vector2 = spine[mini(i + 1, N - 1)]
		dirs.append((a - b).normalized())

	# Body facets: each segment has a lit half (towards -y) and a shaded half.
	for i in N - 1:
		var p0: Vector2 = spine[i]
		var p1: Vector2 = spine[i + 1]
		var n0: Vector2 = (dirs[i] as Vector2).orthogonal()
		var n1: Vector2 = (dirs[i + 1] as Vector2).orthogonal()
		var w0: float = width[i]
		var w1: float = width[i + 1]
		var tint := hi if i % 2 == 0 else hi.darkened(0.06)
		draw_colored_polygon(_pts(s, [p0, p0 + n0 * w0, p1 + n1 * w1, p1]), tint)
		draw_colored_polygon(_pts(s, [p0, p1, p1 - n1 * w1, p0 - n0 * w0]), shade if i % 2 == 0 else shade.darkened(0.06))

	# Dark blotches: irregular six-sided patches across the back, every third segment.
	for i in range(3, N - 3, 3):
		var p: Vector2 = spine[i]
		var d: Vector2 = dirs[i]
		var n := d.orthogonal()
		var w: float = width[i]
		var j := 0.25 * float((i * 7) % 5 - 2)  # fixed per-blotch jitter so they differ
		draw_colored_polygon(_pts(s, [p - d * (1.9 + j) + n * w * 0.55, p - d * 0.2 + n * w * 0.98,
				p + d * (1.8 - j) + n * w * 0.6, p + d * (1.6 + j) - n * w * 0.6,
				p + d * 0.1 - n * w * 0.98, p - d * (1.8 - j) - n * w * 0.55]), blotch)

	# Head: a wedge with a lit top facet, wider than the neck, ending in a blunt snout.
	var hp: Vector2 = spine[0]
	var f: Vector2 = dirs[0]
	var hn := f.orthogonal()
	var head := [hp - f * 1.5 + hn * 2.7, hp + f * 2.2 + hn * 3.6, hp + f * 6.4 + hn * 1.6, hp + f * 7.4,
			hp + f * 6.4 - hn * 1.6, hp + f * 2.2 - hn * 3.6, hp - f * 1.5 - hn * 2.7]
	draw_colored_polygon(_pts(s, head), shade)
	draw_colored_polygon(_pts(s, [head[0], head[1], head[2], head[3], hp + f * 3.0]), hi)
	draw_colored_polygon(_pts(s, [hp - f * 0.6 + hn * 1.2, hp + f * 1.8 + hn * 1.8, hp + f * 3.4, hp + f * 1.8 - hn * 1.8,
			hp - f * 0.6 - hn * 1.2]), body.darkened(0.12))  # crown scale
	for side in [-1.0, 1.0]:
		var ec: Vector2 = hp + f * 2.9 + hn * 2.3 * side
		draw_colored_polygon(_pts(s, [ec - f * 0.8, ec + hn * 0.6 * side, ec + f * 0.9, ec - hn * 0.5 * side]), eye)
	var tip := hp + f * 7.4  # forked tongue
	var tongue_end := tip + f * 4.0
	draw_line(tip * s, tongue_end * s, Color("c0392b"), 1.0)
	draw_line(tongue_end * s, (tongue_end + f * 1.5 + hn * 1.1) * s, Color("c0392b"), 1.0)
	draw_line(tongue_end * s, (tongue_end + f * 1.5 - hn * 1.1) * s, Color("c0392b"), 1.0)
