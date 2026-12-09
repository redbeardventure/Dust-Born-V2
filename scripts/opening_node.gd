class_name OpeningNode
extends Node2D
## A door or window set into a wall. The node sits on the wall's centre line and is rotated to
## follow the wall (local +x runs along the wall).
## Door: solid and blocks light while closed; can be opened or kicked open (swings away from the user).
## Window: blocks movement, lets you see through it and passes 50% of the light until the glass is
## shot out (then 100%).

const SWING := 1.6  # radians a door leaf swings when opened (~92 degrees)

var kind := "door"
var batwing := false  # door style: two half-width leaves, hinged at either side of the doorway
var flip := false  # door: hinged at the right-hand end instead of the left (mirrors the leaf)
## The roof over this door / window is off (set each frame by MapRenderer): the opening is plain
## to see, so its flag isn't needed.
var roof_open := false
## A ground-floor opening with the second floor drawn over it (set each frame by MapRenderer): the
## opening itself isn't drawn, only its flag, which stays up even for an open door.
var under_floor := false:
	set(v):
		if v != under_floor:
			under_floor = v
			queue_redraw()
			if _badge != null:
				_badge.queue_redraw()
var width := 48.0
var thick := 12.0
var physics := false  # build collision (play-test only)
var level := 1  # MapData level this opening is on; only the player's level blocks and can be clicked
var _door_body: StaticBody2D

var locked := false  # door: needs a key (or a dynamite blast) before it opens
var destroyed := false  # door: blown off its hinges by dynamite (stays open, no leaf)
var is_open := false
var _ever_opened := false  # play-test: opened at least once (no more orange border)
const UNOPENED_COLOR := Color(1.0, 0.55, 0.1, 0.95)
var broken := false   # window whose glass has been shot out (shots and sight pass; walking is still blocked)
const SHARD_LIFE := 0.8
var _shards: Array = []  # flying glass: {p, v, r, s} in local space
var _shard_time := 0.0
var _angle := 0.0     # current leaf angle around the hinge
var _target := 0.0
var _vel := 0.0
var _kicked := false
var _flash := 0.0     # brief impact flash after a kick
var _shape: CollisionShape2D
var _occluder: LightOccluder2D
## Window with iron bars and no glass: shots and sight pass between the bars, walking is blocked,
## the bars themselves block light, and it can't be shot out.
var barred := false
var bars_destroyed := false  # blown out by dynamite: the frame is left empty (light passes fully)
var _bar_occluders: Array = []
const BAR_COUNT := 5
const BAR_W := 3.0
var _glass_occluder: LightOccluder2D  # window: dims light by 50% until the glass is shot out
var _leaf_body: StaticBody2D  # the swung-open door leaf; solid only while the door is open
var _leaf_shape: CollisionShape2D
var _leaf_body2: StaticBody2D  # batwing only: the right-hand leaf
var _leaf_shape2: CollisionShape2D
var _badge: Node2D            # clickable marker drawn above the roof, just outside the building
var _badge_side := 0.0        # -1 / +1: which side of the wall is outside the roof (0 = no roof, no badge)

const BADGE_OFFSET := 24.0  # px from the wall face to the badge centre
const BADGE_RADIUS := 11.0
const BADGE_SHOW_DIST := 160.0  # px: the badge only appears when the player is this close
const BADGE_Z := 19         # above the roofs (18)


func _ready() -> void:
	var t := _t()
	var half := Vector2(width, t) * 0.5
	if kind == "door":
		var occ := OccluderPolygon2D.new()
		occ.polygon = PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)])
		_occluder = LightOccluder2D.new()
		_occluder.occluder = occ
		add_child(_occluder)
	elif kind == "window" and barred:
		# Open frame with iron bars: each bar is a thin occluder on layer 1, so it blocks light
		# completely (walls block both halves of the split lights) and light passes between the bars.
		_glass_occluder = null
		for i in BAR_COUNT:
			var bx := _bar_x(i)
			var bocc := OccluderPolygon2D.new()
			bocc.polygon = PackedVector2Array([Vector2(bx - BAR_W * 0.5, -half.y), Vector2(bx + BAR_W * 0.5, -half.y), Vector2(bx + BAR_W * 0.5, half.y), Vector2(bx - BAR_W * 0.5, half.y)])
			var blo := LightOccluder2D.new()
			blo.occluder = bocc
			add_child(blo)
			_bar_occluders.append(blo)
		if physics:
			add_to_group("barred_windows")  # dynamite blasts look for these (see ThrownDynamite)
	elif kind == "window" and not broken:
		# Intact glass: a full occluder on its own layer. MapRenderer builds every light as two
		# half-strength lights, only one of which this occluder blocks, so 50% of the light gets
		# through. Shooting the glass out removes it (100%).
		var gocc := OccluderPolygon2D.new()
		gocc.polygon = PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)])
		_glass_occluder = LightOccluder2D.new()
		_glass_occluder.occluder = gocc
		_glass_occluder.occluder_light_mask = MapRenderer.WINDOW_OCCLUDER_LAYER
		add_child(_glass_occluder)
	if physics:
		add_to_group("openings")  # clickable in play-test (player walks up to it)
		var body := StaticBody2D.new()
		_door_body = body
		_shape = CollisionShape2D.new()
		# A line along the wall's centre, exactly like the wall pieces either side of the gap, so
		# walking along the wall face passes the door / window with no step or lip.
		var rs := SegmentShape2D.new()
		rs.a = Vector2(-width * 0.5 - 0.5, 0)
		rs.b = Vector2(width * 0.5 + 0.5, 0)
		_shape.shape = rs
		body.add_child(_shape)
		add_child(body)
		if barred:
			# Like a shot-out window: blocks walking only (low layer), NPCs and shots see past the bars.
			body.collision_layer = Projectile.LOW_MASK
			body.set_meta("see_through", true)
			body.set_meta("fence", true)
		if kind == "door" and locked:
			add_to_group("locked_doors")  # dynamite blasts look for these (see ThrownDynamite)
		if kind == "door":
			# The open leaf stands across the doorway's side, so it blocks walking (layer 1, like walls).
			var leaf_len := _leaf_len()
			var hs := _hinge_sign()
			_leaf_body = StaticBody2D.new()
			_leaf_body.position = Vector2(hs * (-width * 0.5 + 1.0), 0)  # hinge
			_leaf_shape = CollisionShape2D.new()
			var ls := RectangleShape2D.new()
			ls.size = Vector2(leaf_len, t * 0.76)
			_leaf_shape.shape = ls
			_leaf_shape.position = Vector2(hs * leaf_len * 0.5, 0)
			_leaf_shape.disabled = true
			_leaf_body.add_child(_leaf_shape)
			add_child(_leaf_body)
			if batwing:
				_leaf_body2 = StaticBody2D.new()
				_leaf_body2.position = Vector2(width * 0.5 - 1.0, 0)  # right-hand hinge
				_leaf_shape2 = CollisionShape2D.new()
				var ls2 := RectangleShape2D.new()
				ls2.size = Vector2(leaf_len, t * 0.76)
				_leaf_shape2.shape = ls2
				_leaf_shape2.position = Vector2(-leaf_len * 0.5, 0)
				_leaf_shape2.disabled = true
				_leaf_body2.add_child(_leaf_shape2)
				add_child(_leaf_body2)
		_badge = Node2D.new()
		_badge.z_as_relative = false  # always just above the roofs, whatever level the opening is on
		_badge.z_index = BADGE_Z
		_badge.visible = false
		_badge.draw.connect(_draw_badge)
		add_child(_badge)
	set_process(false)


func _t() -> float:
	return maxf(thick, 4.0)


## +1 = hinge at the left end (local -x), -1 = flipped to the right end. Batwings have both.
func _hinge_sign() -> float:
	return -1.0 if flip and not batwing else 1.0


## Length of one door leaf: the whole doorway for a normal door, a bit under half for a batwing pair.
func _leaf_len() -> float:
	return width * 0.5 - 1.5 if batwing else width - 2.0


## Only openings on the player's level are solid. Called by the map renderer when the level changes.
func set_level_active(on: bool) -> void:
	var layer := 1 if on else 0
	for b in [_door_body, _leaf_body, _leaf_body2]:
		if b != null:
			(b as StaticBody2D).collision_layer = layer
	if (broken or barred) and _door_body != null:
		_door_body.collision_layer = Projectile.LOW_MASK if on else 0  # shot-out window: blocks walking only
	if _badge != null and not on:
		_badge.visible = false


## Called by the map renderer once it knows which side of the wall is outside the roof:
## shows a clickable badge on that side, sticking out past the roof edge.
func set_outside(side: float) -> void:
	if _badge == null or side == 0.0 or _badge_side == side:
		return
	_badge_side = side
	_badge.position = Vector2(0, side * (_t() * 0.5 + BADGE_OFFSET))
	_badge.rotation = -rotation  # keep the icon upright whatever way the wall runs
	_badge.visible = false  # shown by update_badge() once the player is close
	_badge.queue_redraw()


## True once a roof has given this opening its badge side.
func has_badge_side() -> bool:
	return _badge_side != 0.0


## Shows the badge only while the player is within BADGE_SHOW_DIST of this door/window.
func update_badge(player_pos: Vector2, player_level: int = -1) -> void:
	if _badge == null or _badge_side == 0.0:
		return
	if player_level < 0:
		player_level = MapRenderer.active_level
	# Only doors / windows on the player's own floor get a flag (and only while they can be seen).
	if level != player_level or level != MapRenderer.active_level or not is_visible_in_tree() or roof_open:
		_badge.visible = false
		return
	var near := global_position.distance_to(player_pos) <= BADGE_SHOW_DIST and (under_floor or not (kind == "door" and is_open))
	if near != _badge.visible:
		_badge.visible = near


func _badge_hit(p: Vector2) -> bool:
	return _badge_side != 0.0 and _badge.visible and level == MapRenderer.active_level \
			and to_local(p).distance_to(_badge.position) < BADGE_RADIUS + 5.0


## True when a click at `p` (world space) lands on this door/window or its badge (with a little slack).
func hit_test(p: Vector2) -> bool:
	if level != MapRenderer.active_level or not visible:
		return false  # on another level, or hidden from this one
	if _badge_hit(p):
		return true
	var l := to_local(p)
	return absf(l.x) < width * 0.5 + 4.0 and absf(l.y) < _t() * 0.5 + 8.0


func _draw_badge() -> void:
	var edge := Color(0.1, 0.07, 0.04, 0.95)
	var wall_pt := _badge.to_local(global_position)  # a stem back to the opening itself
	_badge.draw_line(Vector2.ZERO, wall_pt, Color(edge, 0.8), 3.0)
	_badge.draw_line(Vector2.ZERO, wall_pt, Color(1.0, 0.9, 0.55, 0.9), 1.5)
	var r := BADGE_RADIUS
	var fill := Color("2e2418")
	var ring := Color(0.35, 0.9, 1.0) if kind == "window" else Color("e8c860")
	_badge.draw_circle(Vector2(1.5, 2.0), r, Color(0, 0, 0, 0.35))
	_badge.draw_circle(Vector2.ZERO, r, fill)
	_badge.draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, ring, 2.0)
	if kind == "window":
		var pane := Rect2(-5.5, -5.5, 11.0, 11.0)
		_badge.draw_rect(pane, Color(0.62, 0.84, 0.95, 0.55))
		_badge.draw_rect(pane, ring, false, 1.5)
		_badge.draw_line(Vector2(0, -5.5), Vector2(0, 5.5), ring, 1.2)
		_badge.draw_line(Vector2(-5.5, 0), Vector2(5.5, 0), ring, 1.2)
	elif is_open:
		# Open door: frame with the leaf swung aside.
		_badge.draw_rect(Rect2(-5.0, -6.5, 10.0, 13.0), Color(0.05, 0.04, 0.03))
		_badge.draw_rect(Rect2(-5.0, -6.5, 10.0, 13.0), ring, false, 1.5)
		_badge.draw_colored_polygon(PackedVector2Array([Vector2(-5, -6.5), Vector2(0, -4.5), Vector2(0, 8.5), Vector2(-5, 6.5)]), Color("9a6c42"))
	else:
		_badge.draw_rect(Rect2(-5.0, -6.5, 10.0, 13.0), Color("7a5230"))
		_badge.draw_rect(Rect2(-5.0, -6.5, 10.0, 13.0), ring, false, 1.5)
		_badge.draw_circle(Vector2(2.2, 0.5), 1.3, Color("d8b04a"))


## Where someone coming from `from` should stand to use this opening: in front of its middle,
## on the same side of the wall as they are, `gap` px clear of the wall face.
func approach_point(from: Vector2, gap: float = 20.0) -> Vector2:
	var side := signf(to_local(from).y)
	if side == 0.0:
		side = 1.0
	return to_global(Vector2(0, side * (_t() * 0.5 + gap)))


## True when `p` (world space) is standing in the doorway, so the door must not close on it.
func blocks_point(p: Vector2) -> bool:
	var l := to_local(p)
	return absf(l.x) < width * 0.5 + 12.0 and absf(l.y) < _t() * 0.5 + 16.0


## Opens a closed door. It swings away from `from` (the opener's position).
func open(from: Vector2, kicked: bool = false) -> void:
	if kind != "door" or is_open or locked:
		return
	is_open = true
	_ever_opened = true  # drops the orange "unopened" border for good
	_kicked = kicked
	var side := signf(to_local(from).y)
	if side == 0.0:
		side = 1.0
	_target = -side * SWING * (1.2 if kicked else 1.0)
	if kicked:
		_vel = _target * 6.0  # the kick gives the leaf a hard shove
		_flash = 0.25
	_set_solid(false)
	set_process(true)


## A key was used: the door is no longer locked (it still has to be opened).
func unlock() -> void:
	if not locked:
		return
	locked = false
	remove_from_group("locked_doors")
	if _badge != null:
		_badge.queue_redraw()
	queue_redraw()


## A dynamite blast hit this locked door: it is torn off its hinges and the doorway is left open.
func blast_open(away: Vector2 = Vector2.ZERO) -> void:
	if kind != "door" or destroyed:
		return
	destroyed = true
	locked = false
	remove_from_group("locked_doors")
	is_open = true
	_ever_opened = true
	_angle = 0.0
	_target = 0.0
	_vel = 0.0
	if _shape != null:
		_shape.set_deferred("disabled", true)
	for s in [_leaf_shape, _leaf_shape2]:
		if s != null:
			(s as CollisionShape2D).set_deferred("disabled", true)
	if _occluder != null:
		_occluder.visible = false
	var local_dir := away.rotated(-global_rotation).normalized() if away != Vector2.ZERO else Vector2.ZERO
	_shards.clear()
	for i in 24:  # splinters of wood
		var pos := Vector2(randf_range(-width * 0.45, width * 0.45), randf_range(-_t() * 0.4, _t() * 0.4))
		var vel := Vector2(randf_range(-50.0, 50.0), randf_range(-50.0, 50.0)) + local_dir * randf_range(60.0, 180.0)
		_shards.append({"p": pos, "v": vel, "r": randf() * TAU, "s": randf_range(1.5, 3.5)})
	_shard_time = SHARD_LIFE
	if _badge != null:
		_badge.queue_redraw()
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("refresh_nav"):
		var r := width + 24.0
		p.call("refresh_nav", Rect2(global_position - Vector2(r, r), Vector2(r, r) * 2.0))
	set_process(true)
	queue_redraw()


func close() -> void:
	if kind != "door" or not is_open or destroyed:
		return
	is_open = false
	_kicked = false
	_target = 0.0
	_set_solid(true)
	set_process(true)


## True for a window nobody is stopping you climbing through: glass shot out, or bars blown out.
func is_climbable() -> bool:
	return kind == "window" and ((broken and not barred) or (barred and bars_destroyed))


## A bullet hit this opening. Only windows react: the glass is shot out.
func shoot_out(hit_dir: Vector2 = Vector2.ZERO) -> void:
	if kind != "window" or broken or barred:
		return  # barred windows have no glass to shoot out
	broken = true
	_shards.clear()
	var local_dir := hit_dir.rotated(-global_rotation) if hit_dir != Vector2.ZERO else Vector2.ZERO
	for i in 22:
		var pos := Vector2(randf_range(-width * 0.45, width * 0.45), randf_range(-_t() * 0.4, _t() * 0.4))
		var vel := Vector2(randf_range(-40.0, 40.0), randf_range(-40.0, 40.0)) + local_dir * randf_range(40.0, 120.0)
		_shards.append({"p": pos, "v": vel, "r": randf() * TAU, "s": randf_range(1.5, 3.5)})
	_shard_time = SHARD_LIFE
	if _glass_occluder != null:  # all the light gets through now
		_glass_occluder.queue_free()
		_glass_occluder = null
	# The glass is gone: shots and sight now pass through, but the frame still blocks walking. The
	# body moves to the low layer (like crates and fences), which stops movement but not projectiles.
	if _door_body != null:
		_door_body.set_deferred("collision_layer", Projectile.LOW_MASK if level == MapRenderer.active_level else 0)
		_door_body.set_meta("see_through", true)  # NPCs see straight through the empty frame
		_door_body.set_meta("fence", true)  # the held gun reaches over the sill instead of pulling back
	if _badge != null:
		_badge.queue_redraw()
	var p := get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("refresh_nav"):
		var r := width + 24.0
		p.call("refresh_nav", Rect2(global_position - Vector2(r, r), Vector2(r, r) * 2.0))
	set_process(true)
	queue_redraw()


## A dynamite blast hit this opening. Only barred windows react: the bars are torn out, flying off
## away from the blast. The empty frame still blocks walking, but all the light gets through.
func blast_out(away: Vector2 = Vector2.ZERO) -> void:
	if not barred or bars_destroyed:
		return
	bars_destroyed = true
	remove_from_group("barred_windows")
	for o in _bar_occluders:
		if is_instance_valid(o):
			(o as Node).queue_free()
	_bar_occluders.clear()
	_shards.clear()
	var local_dir := away.rotated(-global_rotation).normalized() if away != Vector2.ZERO else Vector2.ZERO
	for i in BAR_COUNT:
		for k in 4:  # a few iron chunks per bar
			var pos := Vector2(_bar_x(i), randf_range(-_t() * 0.4, _t() * 0.4))
			var vel := Vector2(randf_range(-50.0, 50.0), randf_range(-50.0, 50.0)) + local_dir * randf_range(60.0, 180.0)
			_shards.append({"p": pos, "v": vel, "r": randf() * TAU, "s": randf_range(1.5, 3.0)})
	_shard_time = SHARD_LIFE
	if _badge != null:
		_badge.queue_redraw()
	set_process(true)
	queue_redraw()


func _set_solid(solid: bool) -> void:
	if _shape != null:
		_shape.set_deferred("disabled", not solid)
	if _leaf_body != null:
		# The open leaf blocks at its final resting angle, so path-finding sees it straight away.
		_leaf_body.rotation = clampf(_target, -SWING, SWING) * _hinge_sign()  # mirrored hinge swings the same way
		_leaf_shape.set_deferred("disabled", solid)
	if _leaf_body2 != null:
		_leaf_body2.rotation = -clampf(_target, -SWING, SWING)  # mirrored: swings the same way as the left leaf
		_leaf_shape2.set_deferred("disabled", solid)
	if _badge != null:
		_badge.queue_redraw()
	if _occluder != null:
		_occluder.visible = solid


func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	if destroyed:
		_shard_time = maxf(_shard_time - delta, 0.0)
		for s in _shards:
			s["p"] += s["v"] * delta
			s["v"] *= maxf(1.0 - 3.0 * delta, 0.0)
		if _shard_time <= 0.0:
			_shards.clear()
			set_process(false)
		queue_redraw()
		return
	if kind == "window":
		_shard_time = maxf(_shard_time - delta, 0.0)
		for s in _shards:
			s["p"] += s["v"] * delta
			s["v"] *= maxf(1.0 - 3.0 * delta, 0.0)
		if _shard_time <= 0.0:
			_shards.clear()
			set_process(false)
		queue_redraw()
		return
	# Spring toward the target: gently damped normally, bouncy after a kick.
	var k := 150.0 if _kicked else 70.0
	var c := 7.0 if _kicked else 15.0
	_vel += ((_target - _angle) * k - _vel * c) * delta
	_angle += _vel * delta
	_flash = maxf(_flash - delta, 0.0)
	if absf(_target - _angle) < 0.002 and absf(_vel) < 0.03 and _flash <= 0.0:
		_angle = _target
		_vel = 0.0
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if under_floor:
		return  # hidden under the second floor; the flag marks it instead
	if kind == "window":
		_draw_window()
	else:
		_draw_door()


func _draw_door() -> void:
	var t := _t()
	var w := width
	var wood := Color("7a5230")
	var wood_hi := Color("9a6c42")
	var edge := Color(0.1, 0.07, 0.04, 0.95)
	if destroyed:
		# Blown off its hinges: bare frame posts, a few wood stubs and the splinters still flying.
		for sx in [-1.0, 1.0]:
			var dpost := Rect2(Vector2(sx * w * 0.5 - 2.5, -t * 0.5), Vector2(5.0, t))
			draw_rect(dpost, Color("3a2818"))
			draw_rect(dpost, edge, false, 1.0)
			draw_rect(Rect2(Vector2(sx * (w * 0.5 - 6.0) - 3.0, -t * 0.3), Vector2(6.0, t * 0.25)), wood)  # hinge-side stub
		var dfade := clampf(_shard_time / SHARD_LIFE, 0.0, 1.0)
		for s in _shards:
			var sz: float = s["s"]
			draw_set_transform(s["p"], s["r"], Vector2.ONE)
			draw_rect(Rect2(-sz, -sz * 0.35, sz * 2.0, sz * 0.7), Color(wood_hi, dfade))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	# Dark backing in the doorway only while the door is shut; once it opens (or starts to swing)
	# the doorway is left empty, so the floor beneath shows through.
	if not is_open and absf(_angle) < 0.01:
		draw_rect(Rect2(-w * 0.5, -t * 0.5, w, t), Color(0.22, 0.16, 0.1))
	if batwing:
		# Two short saloon-style leaves, each hinged at its own side of the doorway.
		var leaf_len := _leaf_len()
		var slat := Color("a07848")
		for sx in [-1.0, 1.0]:
			draw_set_transform(Vector2(sx * (w * 0.5 - 1.0), 0), _angle * -sx, Vector2(-sx, 1.0))
			var bl := Rect2(0, -t * 0.38, leaf_len, t * 0.76)
			draw_rect(Rect2(bl.position + Vector2(1.5, 2.5), bl.size), MapData.shadow_color(0.3))
			draw_rect(bl, slat)
			draw_rect(Rect2(bl.position, Vector2(bl.size.x, bl.size.y * 0.4)), wood_hi)
			for i in range(1, 5):  # louvre slats
				var lx := bl.size.x * float(i) / 5.0
				draw_line(Vector2(lx, bl.position.y), Vector2(lx, bl.end.y), Color(edge, 0.7), 1.2)
			draw_rect(bl, edge, false, 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		# Door leaf, hinged at the left end (or mirrored to the right end when flipped).
		var hs := _hinge_sign()
		draw_set_transform(Vector2(hs * (-w * 0.5 + 1.0), 0), _angle * hs, Vector2(hs, 1.0))
		var leaf := Rect2(0, -t * 0.38, w - 2.0, t * 0.76)
		draw_rect(Rect2(leaf.position + Vector2(1.5, 2.5), leaf.size), MapData.shadow_color(0.3))
		draw_rect(leaf, wood)
		draw_rect(Rect2(leaf.position, Vector2(leaf.size.x, leaf.size.y * 0.4)), wood_hi)
		for i in range(1, 4):
			var x := leaf.size.x * float(i) / 4.0
			draw_line(Vector2(x, leaf.position.y), Vector2(x, leaf.end.y), Color(edge, 0.55), 1.0)
		draw_rect(leaf, edge, false, 1.5)
		draw_circle(Vector2(leaf.size.x - 7.0, 0), 1.8, Color("d8b04a"))  # handle
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Door frame posts at both ends.
	for sx in [-1.0, 1.0]:
		var post := Rect2(Vector2(sx * w * 0.5 - 2.5, -t * 0.5), Vector2(5.0, t))
		draw_rect(post, Color("3a2818"))
		draw_rect(post, edge, false, 1.0)
	if locked and not is_open:
		_draw_door_padlock()
	if physics and not _ever_opened and not is_open:
		# Play-test: a door that hasn't been opened yet gets an orange border.
		var hl := Rect2(-w * 0.5 - 3.0, -t * 0.5 - 3.0, w + 6.0, t + 6.0)
		draw_rect(hl, Color(1.0, 0.55, 0.1, 0.25))
		draw_rect(hl, UNOPENED_COLOR, false, 2.0)
	if _flash > 0.0:  # kick impact
		var a := _flash / 0.25
		for i in 6:
			var ang := TAU * float(i) / 6.0 + 0.3
			draw_line(Vector2(cos(ang), sin(ang)) * 6.0, Vector2(cos(ang), sin(ang)) * (12.0 + 8.0 * (1.0 - a)), Color(1.0, 0.9, 0.5, a), 2.0)


## Brass padlock in the middle of a locked door (upright whatever way the wall runs).
func _draw_door_padlock() -> void:
	draw_set_transform(Vector2.ZERO, -global_rotation, Vector2.ONE)
	draw_arc(Vector2(0, -3.5), 4.5, PI, TAU, 10, Color("2b2b30"), 2.0)
	draw_rect(Rect2(-5.5, -3.5, 11, 9), Color("d9a82e"))
	draw_rect(Rect2(-5.5, -3.5, 11, 9), Color("5c4410"), false, 1.2)
	draw_circle(Vector2(0, 1), 1.3, Color("2a1c06"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## x of bar `i` along the window (local space), evenly spaced.
func _bar_x(i: int) -> float:
	return -width * 0.5 + width * float(i + 1) / float(BAR_COUNT + 1)


func _draw_barred_window() -> void:
	var t := _t()
	var w := width
	var frame := Color("3a3a40")
	var edge := Color(0.05, 0.05, 0.06, 0.95)
	var outer := Rect2(-w * 0.5, -t * 0.5, w, t)
	var inner := outer.grow(-2.5)
	# Dark opening behind the bars (no glass), then the iron frame as four borders.
	draw_rect(inner, Color(0.04, 0.04, 0.05, 0.45))
	draw_rect(Rect2(outer.position, Vector2(outer.size.x, 2.5)), frame)
	draw_rect(Rect2(Vector2(outer.position.x, inner.end.y), Vector2(outer.size.x, 2.5)), frame)
	draw_rect(Rect2(outer.position, Vector2(2.5, outer.size.y)), frame)
	draw_rect(Rect2(Vector2(inner.end.x, outer.position.y), Vector2(2.5, outer.size.y)), frame)
	if bars_destroyed:
		# Bars gone: bent stubs at top and bottom, plus the iron chunks still flying.
		for i in BAR_COUNT:
			var sx := _bar_x(i)
			draw_rect(Rect2(sx - BAR_W * 0.5, outer.position.y, BAR_W, 2.5), Color("55555d"))
			draw_rect(Rect2(sx - BAR_W * 0.5, outer.end.y - 2.5, BAR_W, 2.5), Color("55555d"))
		var fade := clampf(_shard_time / SHARD_LIFE, 0.0, 1.0)
		for s in _shards:
			var sz: float = s["s"]
			draw_set_transform(s["p"], s["r"], Vector2.ONE)
			draw_rect(Rect2(-sz, -sz * 0.4, sz * 2.0, sz * 0.8), Color(0.35, 0.35, 0.4, fade))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_rect(outer, edge, false, 1.5)
		return
	for i in BAR_COUNT:
		var bx := _bar_x(i)
		var bar := Rect2(bx - BAR_W * 0.5, outer.position.y, BAR_W, outer.size.y)
		draw_rect(bar, Color("55555d"))
		draw_rect(Rect2(bar.position, Vector2(1.2, bar.size.y)), Color("8a8a94"))  # lit side
		draw_rect(bar, edge, false, 1.0)
	draw_rect(outer, edge, false, 1.5)


func _draw_window() -> void:
	if barred:
		_draw_barred_window()
		return
	var t := _t()
	var w := width
	var frame := Color("4a3a2c")
	var glass := Color(0.62, 0.84, 0.95, 0.38)
	var edge := Color(0.1, 0.07, 0.04, 0.95)
	var outer := Rect2(-w * 0.5, -t * 0.5, w, t)
	var pane := outer.grow(-2.5)
	# Frame as four borders so the glass area stays see-through.
	draw_rect(Rect2(outer.position, Vector2(outer.size.x, 2.5)), frame)
	draw_rect(Rect2(Vector2(outer.position.x, pane.end.y), Vector2(outer.size.x, 2.5)), frame)
	draw_rect(Rect2(outer.position, Vector2(2.5, outer.size.y)), frame)
	draw_rect(Rect2(Vector2(pane.end.x, outer.position.y), Vector2(2.5, outer.size.y)), frame)
	if broken:
		# Glass gone: only jagged teeth stay in the frame, plus the flying shards.
		var tooth := Color(glass, 0.6)
		for i in 6:
			var x := pane.position.x + pane.size.x * (float(i) + 0.5) / 6.0
			var h := pane.size.y * (0.25 if i % 2 == 0 else 0.4)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 3.0, pane.position.y), Vector2(x + 3.0, pane.position.y), Vector2(x, pane.position.y + h)]), tooth)
		var fade := clampf(_shard_time / SHARD_LIFE, 0.0, 1.0)
		for s in _shards:
			var sz: float = s["s"]
			draw_set_transform(s["p"], s["r"], Vector2.ONE)
			draw_colored_polygon(PackedVector2Array([Vector2(-sz, -sz * 0.5), Vector2(sz, 0), Vector2(-sz * 0.3, sz)]), Color(0.8, 0.93, 1.0, 0.8 * fade))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_rect(outer, edge, false, 1.5)
		return
	draw_rect(pane, glass)
	# Glints and a centre bar.
	draw_line(pane.position + Vector2(pane.size.x * 0.15, pane.size.y), pane.position + Vector2(pane.size.x * 0.35, 0), Color(1, 1, 1, 0.55), 1.2)
	draw_line(pane.position + Vector2(pane.size.x * 0.28, pane.size.y), pane.position + Vector2(pane.size.x * 0.42, 0), Color(1, 1, 1, 0.35), 1.0)
	draw_line(Vector2(0, pane.position.y), Vector2(0, pane.end.y), frame, 2.0)
	draw_rect(outer, edge, false, 1.5)
