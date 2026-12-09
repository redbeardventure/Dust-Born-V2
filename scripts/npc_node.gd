class_name NpcNode
extends Node2D
## A non-player character drawn procedurally (top-down). When `animate` is on (play-test),
## it wanders to random points inside its patrol area.
## Combat (play-test only): hostile NPCs with a ranged weapon (see weapons.gd) shoot at the player
## when they can see them and are in range. Any NPC that is shot turns hostile; at 0 hp it dies.

const HeadArt := preload("res://scripts/head_art.gd")
const SPEED := 55.0
const FRIENDLY_COL := Color("4caf5a")
const HOSTILE_COL := Color("c93a3a")
const MAX_HP := 40
const SIGHT_MASK := 1  # walls, props and closed doors block line of sight; water does not
const ANIMAL_MASK := 16  # physics layer of living animals' solid bodies: they block walking, not sight or shots
const NO_ANIMALS_MASK := 0xFFFFFFEF  # "everything but animals", for static queries (path grid, path smoothing)
const FOV_DEGREES := 120.0  # hostile NPCs only notice the player inside this arc in front of them
const REACTION := 0.6  # seconds between first seeing the player and the first shot

signal defeated(npc: NpcNode)

var npc_name := "NPC"
var weapon := "none"
var disposition := "friendly"
var loot := "none"  # key in MapData.NPC_LOOT, dropped on death
var head := -1  # index into head_art.gd, -1 = no hat/hair
var projectile_fx := MapData.DEFAULT_NPC_FX  # ProjectileFx style id of this NPC's shots ("" = normal bullet)
## Wanted outlaw (hostile NPCs only). Shown with a red flag; killing every bounty wins the play-test.
var bounty := false
var patrol := PackedVector2Array()
var animate := false
## MapData level this character is on, and whether it is hidden from the player's level (set by
## MapRenderer). A hidden character can't see, hear, be targeted or be hit.
var level := 1
var off_level := false
## Play-test: outside the player's line of sight (set by MapRenderer). Not drawn and can't be
## picked or targeted by the player, but it still sees, hears and acts as normal.
var unseen := false
var hp := MAX_HP
var max_hp := MAX_HP  # set from the map (the editor's Health field)
var move_tiles := MapData.DEFAULT_NPC_SPEED  # "Speed": tiles it can move in one action (editor field)
var actions_per_turn := 1  # actions (shoot / bite / move) in each of its combat turns
var xp := 0  # XP the player earns for killing this NPC / animal (the editor's XP field)

## Guard: stands still (no patrol) and keeps looking in `guard_dir` (degrees, 0 = east/right,
## 90 = south/down) until it is engaged; afterwards it turns back to that direction.
var guard := false
## Map editor: draw the guard's view marker (only while the NPC is selected).
var show_guard_marker := false
## Call for help (editor toggle, default off): only NPCs with this on yell for help in a fight.
var call_help := false
var guard_dir := 90.0

## Has noticed the player (saw them, or was shot at / hit). Un-alerted NPCs can be sneaked up on:
## see Combat.start_player_initiated().
var alerted := false

const TURN_SPEED := 8.0  # radians/s the body swings toward where it wants to look
var _facing := Vector2.DOWN  # where the body points now (drawn); turns smoothly toward _aim
var _aim := Vector2.DOWN     # where the NPC wants to look / walk / shoot


## True once the body points (nearly) where it wants to go: characters turn first, then move.
func _facing_ready() -> bool:
	return absf(angle_difference(_facing.angle(), _aim.angle())) < 0.2


## Seconds the body still needs to turn to face `_aim`.
func _turn_secs() -> float:
	return absf(angle_difference(_facing.angle(), _aim.angle())) / TURN_SPEED


## Combat-turn walk: waits for the turn to finish, then slides to `to_pos` over `secs`.
## Returns the total seconds (turn + walk).
func _tween_move(to_pos: Vector2, secs: float) -> float:
	var wait := _turn_secs()
	var tw := create_tween()
	if wait > 0.0:
		tw.tween_interval(wait)
	tw.tween_property(self, "position", to_pos, secs)
	return wait + secs
var _target := Vector2.ZERO
var _wait := 0.0
var _rng := RandomNumberGenerator.new()
var _cooldown := 0.0
var _engaged := false  # currently aiming at the player (stops wandering)
var _hurt_flash := 0.0
const DAZE_TIME := 2.0
var _dazed := 0.0  # seconds left stunned: cannot move or shoot (e.g. after a door is kicked in)
var _daze_t := 0.0  # animates the stars


## Stuns this NPC for `seconds`: it stands still and holds fire until the time is up.
func daze(seconds: float = DAZE_TIME) -> void:
	_dazed = maxf(_dazed, seconds)
	_engaged = false
	queue_redraw()
var _ammo := -1  # shots left in the magazine; -1 = not loaded yet (filled on first shot)
var _reloading := 0.0  # seconds of reload left, for the "reloading" indicator


func _ready() -> void:
	z_index = MapRenderer.level_z(level)  # draws with the props of its level
	_rng.randomize()
	_target = position
	_post = position
	_wait = _rng.randf_range(0.2, 1.5)
	if guard:
		_wait = 0.0
		_facing = guard_vec()
		_aim = _facing
	add_child(MapRenderer.character_occluder())  # casts shadows from lights that have "NPC Shadow" on
	set_process(animate)
	set_physics_process(animate)
	if animate:
		add_to_group("combatants")
		add_to_group("npcs")  # targetable by the player
		if bounty:
			add_to_group("bounty")  # game_view watches this group for the win


func _process(delta: float) -> void:
	if show_fov and disposition == "hostile" and hp > 0:
		queue_redraw()  # the cone is re-cut against walls and props every frame
	if _facing != _aim:
		var diff := angle_difference(_facing.angle(), _aim.angle())
		var max_turn := TURN_SPEED * delta
		_facing = _aim if absf(diff) <= max_turn else _facing.rotated(signf(diff) * max_turn)
		queue_redraw()
	if _hurt_flash > 0.0:
		_hurt_flash = maxf(_hurt_flash - delta, 0.0)
		queue_redraw()
	var pull_before := _gun_pull
	_gun_pull = move_toward(_gun_pull, gun_pull_for(_facing), GUN_PULL_SPEED * delta)
	if _gun_pull != pull_before:
		queue_redraw()
	if _dazed > 0.0:
		_dazed = maxf(_dazed - delta, 0.0)
		_daze_t += delta
		queue_redraw()
		return  # stunned: no wandering
	if level != MapRenderer.active_level:
		return  # on another floor: stays where it is until the player comes to its level
	if guard:
		# Never wanders. Holds its post direction unless it is fighting the player (engaged in
		# real time, or alerted in a turn-based fight) or still looking at a shot that just missed.
		if _wait > 0.0:
			_wait -= delta
		elif not _engaged and not _returning and not (combat_mode and alerted):
			_aim = guard_vec()
		return
	if combat_mode or _engaged or _returning or patrol.size() < 3:
		return
	if _wait > 0.0:
		_wait -= delta
		return
	var to := _target - position
	if to.length() < 3.0:
		_target = _random_patrol_point()
		_wait = _rng.randf_range(0.6, 2.5)
		return
	_aim = to.normalized()
	if not _facing_ready():
		return  # turn on the spot first
	var step := _aim * minf(SPEED * delta, to.length())
	if _water_at(global_position + _aim * 12.0 + step):
		# Water ahead: stop and pick another spot instead of wading in.
		_target = _random_patrol_point()
		_wait = _rng.randf_range(0.3, 1.0)
		return
	if _animal_ahead(_aim, step.length()):
		_wait = _rng.randf_range(0.3, 0.8)  # an animal is in the way: pause, then try again
		return
	position += step
	queue_redraw()


## True when `p` (world position) is on water NPCs can't walk on (the water collision layer).
func _water_at(p: Vector2) -> bool:
	for r in get_tree().get_nodes_in_group("map_renderer"):
		if r.has_method("is_water_at") and r.is_water_at(p):
			return true  # checks the water polygons directly, even if a collision shape failed
	var q := PhysicsPointQueryParameters2D.new()
	q.position = p
	q.collision_mask = 2
	q.collide_with_bodies = true
	return not get_world_2d().direct_space_state.intersect_point(q, 1).is_empty()


## The weapon stays out of sight until the NPC has an active target: it is chasing / shooting at
## someone (real time), or has noticed the player in a fight or been hit (`alerted`). The map
## editor always shows it, so you can see what each NPC carries.
func weapon_drawn() -> bool:
	return not animate or _engaged or alerted or _turn_marker


var _weapon_was_drawn := false


const PUSH_SPEED := 120.0   # px/s a bullet shoves a character at first (about 12 px in all)
const PUSH_DECAY := 600.0   # px/s^2 the shove slows by
var _bullet_push := Vector2.ZERO


## A bullet hit: shove this character a little along the shot's direction (see Projectile).
func knockback(dir: Vector2) -> void:
	if hp > 0 and dir != Vector2.ZERO:
		_bullet_push = dir.normalized() * PUSH_SPEED


## Slides the character along the shove, stopping at walls and solid props (layers 1 and 4).
func _tick_push(delta: float) -> void:
	if _bullet_push == Vector2.ZERO:
		return
	var step := _bullet_push * delta
	var q := PhysicsRayQueryParameters2D.create(global_position, global_position + step + _bullet_push.normalized() * 6.0,
			SIGHT_MASK | Projectile.LOW_MASK)
	if get_world_2d().direct_space_state.intersect_ray(q).is_empty():
		global_position += step
		queue_redraw()
	else:
		_bullet_push = Vector2.ZERO
	_bullet_push = _bullet_push.move_toward(Vector2.ZERO, PUSH_DECAY * delta)


func _physics_process(delta: float) -> void:
	_tick_push(delta)
	var drawn := weapon_drawn()
	if drawn != _weapon_was_drawn:
		_weapon_was_drawn = drawn
		queue_redraw()  # holster / draw the weapon
	_cooldown = maxf(_cooldown - delta, 0.0)
	if _reloading > 0.0:
		_reloading = maxf(_reloading - delta, 0.0)
		queue_redraw()
	if combat_mode:
		_engaged = false
		return  # turn-based: Combat decides when this NPC acts
	if _dazed > 0.0:
		_engaged = false
		return  # stunned: no shooting
	var foe := _visible_foe()
	if foe == null:
		# Out of range or out of sight: chase the player (leaving the patrol area if need be), or
		# walk back to the patrol area once they got away. (Never on another floor: only this
		# level's walls are solid, so it would walk through them.)
		if level != MapRenderer.active_level or not _update_hunt(delta):
			_engaged = false
		return
	_returning = false
	_lost_t = 0.0
	if not _engaged:
		_engaged = true
		_cooldown = maxf(_cooldown, REACTION)
	_aim = (foe.global_position - global_position).normalized()
	queue_redraw()
	if _cooldown <= 0.0:
		var w: Dictionary = Weapons.RANGED[weapon]
		if _ammo < 0:
			_ammo = int(w["mag"])
		_cooldown = float(w["cooldown"]) * _rng.randf_range(1.0, 1.4)
		Projectile.fire(get_tree().current_scene, weapon, _shot_from(_aim), _aim, self,
				Weapons.spread_mul_at(weapon, global_position.distance_to(foe.global_position)))
		_ammo -= 1
		if _ammo <= 0:
			# Empty: the reload replaces the normal wait before the next shot.
			_ammo = int(w["mag"])
			_cooldown = float(w["reload"]) * _rng.randf_range(1.0, 1.3)
			_reloading = _cooldown


# ---------------------------------------------------------------- real-time chase (no turn-based fight)

const CHASE_SPEED := 75.0     # px/s while chasing the player
const LOSE_TIME := 5.0        # the player out of sight this long: gives up
const LOSE_RANGE_MUL := 2.5   # the player farther than weapon range x this: gives up
const NAV_REFRESH := 0.5      # seconds between re-planning the route

var _returning := false       # walking back to the patrol area / post after losing the player
var _lost_t := 0.0            # seconds the engaged player has been out of sight
var _nav := PackedVector2Array()  # current route (world points)
var _nav_goal := Vector2.ZERO
var _nav_t := 0.0
var _home_goal := Vector2.ZERO    # world point it walks back to
var _post := Vector2.ZERO         # where it was placed (guards and NPCs without a patrol go back here)


## One frame of chasing (or walking home). Returns true while still engaged with the player.
func _update_hunt(delta: float) -> bool:
	if _returning:
		if _walk_route(_home_goal, SPEED, delta):
			_returning = false
			_nav.clear()
			_target = position  # pick a fresh patrol point
			_wait = _rng.randf_range(0.5, 1.5)
			if guard:
				_aim = guard_vec()
		return false
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if not _engaged or disposition != "hostile" or not Weapons.is_ranged(weapon) \
			or not is_instance_valid(player) or int(player.get("hp")) <= 0:
		return false
	var dist := global_position.distance_to(player.global_position)
	_lost_t = 0.0 if _line_clear(global_position, player) else _lost_t + delta
	if _lost_t >= LOSE_TIME or dist > float(Weapons.RANGED[weapon]["range"]) * LOSE_RANGE_MUL:
		_give_up()
		return false
	_walk_route(player.global_position, CHASE_SPEED * (0.5 if chilled() else 1.0), delta)
	return true


## The player got away: stop chasing and head back to the patrol area (or its post).
func _give_up() -> void:
	_engaged = false
	alerted = false
	_returning = true
	_nav.clear()
	var parent := get_parent() as Node2D
	var local := _random_patrol_point() if patrol.size() >= 3 and not guard else _post
	_home_goal = parent.to_global(local) if parent != null else local


## Walks toward `goal` along a planned route at `speed`. Returns true once it has arrived.
func _walk_route(goal: Vector2, speed: float, delta: float) -> bool:
	_nav_t -= delta
	if _nav_t <= 0.0 or _nav.is_empty() or _nav_goal.distance_to(goal) > 24.0:
		_nav_t = NAV_REFRESH
		_nav_goal = goal
		var player := get_tree().get_first_node_in_group("player")
		_nav = PackedVector2Array()
		if player != null and player.has_method("nav_path"):
			_nav = player.call("nav_path", global_position, goal)
		if _nav.is_empty():
			_nav = PackedVector2Array([goal])  # no grid / no route: head straight for it
	while not _nav.is_empty() and global_position.distance_to(_nav[0]) < 4.0:
		_nav.remove_at(0)
	if _nav.is_empty():
		return true  # reached the end of the route
	var to := _nav[0] - global_position
	var dir := to.normalized()
	_aim = dir  # faces where it walks
	if not _facing_ready():
		return false  # turn on the spot first
	var step_len := minf(speed * delta, to.length())
	# An animal in the way: sidestep around it, or wait if boxed in.
	for turn in [0.0, 0.7, -0.7]:
		var d := dir.rotated(turn)
		if not _animal_ahead(d, step_len):
			global_position += d * step_len
			queue_redraw()
			break
	return false


## True when a living animal's body is within `dist` (+ a margin) of this character along `dir`.
func _animal_ahead(dir: Vector2, dist: float) -> bool:
	var q := PhysicsRayQueryParameters2D.create(global_position, global_position + dir * (dist + 12.0), ANIMAL_MASK)
	return not get_world_2d().direct_space_state.intersect_ray(q).is_empty()


# ---------------------------------------------------------------- turn-based combat (see combat.gd)

## True while a turn-based fight is on: NPCs stop wandering and shooting on their own and only
## act when Combat calls take_combat_turn().
static var combat_mode := false
const COMBAT_MOVE := 140.0   # pixels an NPC can walk in one combat turn
const COMBAT_WALK_SPEED := 90.0  # px/s while walking during a combat turn (lower = slower)
const PUNCH_RANGE := 34.0
const PUNCH_DAMAGE := 6

## Pixels this NPC can move in one action (its Speed in tiles).
func move_px() -> float:
	return float(move_tiles) * Weapons.TILE * (0.5 if chilled() else 1.0)


## True while an Ice Bullet's chill is on this NPC / animal (it moves at half speed).
func chilled() -> bool:
	return Time.get_ticks_msec() < int(get_meta("chill_until", 0))


## Seconds the walk of the last combat turn takes (Combat waits for it).
var combat_walk_time := 0.0

var _turn_marker := false


## Debug (F3 in play-test): draw each hostile NPC's field of view.
static var show_fov := true

## `foe` is inside this NPC's field-of-view arc (centred on where it faces). Distance is not checked.
func in_view_arc(foe: Node2D) -> bool:
	var to := foe.global_position - global_position
	if to.length() < 0.5:
		return true
	return absf(_facing.angle_to(to)) <= deg_to_rad(FOV_DEGREES) * 0.5


## Hearing: a gunshot inside this circle (any direction, through walls) alerts the NPC.
const HEARING_RANGE := 9 * Weapons.TILE
## Yelling for help carries twice as far as hearing: hostiles inside this circle join the fight.
const YELL_RANGE := HEARING_RANGE * 2.0
## Has yelled for help in this fight already (once per fight; reset when combat ends).
var yelled := false

func hears(p: Vector2) -> bool:
	return hp > 0 and not off_level and global_position.distance_to(p) <= HEARING_RANGE


## Starts turning to face `p` (e.g. toward where a shot came from).
func look_toward(p: Vector2) -> void:
	var to := p - global_position
	if to.length() > 0.5:
		_aim = to.normalized()


## The direction the body currently points.
func facing_dir() -> Vector2:
	return _facing


## World point `p` lies inside this NPC's view arc and within `max_dist` (walls are ignored, so this
## is the cautious answer used to plan a sneak route).
func arc_covers(p: Vector2, max_dist: float) -> bool:
	var to := p - global_position
	if to.length() > max_dist:
		return false
	if to.length() < 0.5:
		return true
	return absf(_facing.angle_to(to)) <= deg_to_rad(FOV_DEGREES) * 0.5


## Like can_see, but the player must also be inside the NPC's view arc. This is what makes a
## hostile NPC start (or join) a fight on its own.
func can_spot(foe: Node2D, max_dist: float) -> bool:
	return is_instance_valid(foe) and in_view_arc(foe) and can_see(foe, max_dist)


## What blocks this NPC's view. Low props (crates, barrels...) hide the player until this NPC
## knows it is in a fight: combat is on AND it has noticed the player (alerted). A player-started
## fight used only to sneak around doesn't count, so the props keep hiding you from unaware NPCs.
func sight_mask() -> int:
	return SIGHT_MASK if combat_mode and alerted else SIGHT_MASK | Projectile.LOW_MASK


## `foe` is within `max_dist` and nothing solid (walls, props, closed doors) is in between.
## `over_low` = look over low props even outside combat (the player starting a fight from cover).
func can_see(foe: Node2D, max_dist: float, over_low := false) -> bool:
	if off_level or hp <= 0 or not is_instance_valid(foe) or global_position.distance_to(foe.global_position) > max_dist:
		return false
	if MapRenderer.floor_blocks(self, foe):
		return false  # a floor is in between: no shooting through it
	var hit := _sight_ray(global_position, foe.global_position, SIGHT_MASK if over_low else sight_mask())
	return hit.is_empty() or hit["collider"] == foe


## A line-of-sight ray that passes through see-through props (tables, chairs: PropNode bodies
## tagged "see_through"), so they never hide anyone even though they block walking.
func _sight_ray(from: Vector2, to: Vector2, mask: int, exclude: Array[RID] = []) -> Dictionary:
	var skip: Array[RID] = []
	skip.append_array(exclude)
	var q := PhysicsRayQueryParameters2D.create(from, to, mask)
	var space := get_world_2d().direct_space_state
	for i in 12:
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty() or not (hit["collider"] as Object).has_meta("see_through"):
			return hit
		skip.append(hit["rid"])
	return {}


## Close quarters: px the held weapon is drawn back along the facing so it stops short of the
## player standing right in front of it (eased toward gun_pull_for() each frame).
var _gun_pull := 0.0
const GUN_PULL_SPEED := 160.0
const GUN_BASE := 2.0  # the weapon starts this far in front of the body centre (see _draw)
const PLAYER_BODY_R := 11.0


## How far the weapon must come back (along `dir`) so its tip stays just in front of the player
## instead of poking over or past them. 0 when the player isn't that close in front.
func gun_pull_for(dir: Vector2) -> float:
	if not animate or weapon == "none" or hp <= 0 or dir.length() < 0.5:
		return 0.0
	var foe := get_tree().get_first_node_in_group("player") as Node2D
	if foe == null:
		return 0.0
	dir = dir.normalized()
	var reach := GUN_BASE + Weapons.length(weapon)
	var to := foe.global_position - global_position - dir.orthogonal() * 9.0  # weapon hand side
	var along := to.dot(dir)
	if along <= 0.0 or absf(to.cross(dir)) > PLAYER_BODY_R + 4.0:
		return 0.0
	return clampf(reach - (along - minf(PLAYER_BODY_R, Projectile.HIT_RADIUS - 2.0)), 0.0, reach - 3.0)


## Where this NPC's shot along `dir` starts: from the body, moved back as far as the weapon is
## drawn back, so a player pressed up against it isn't skipped by a shot spawning past them
## (Projectile.fire places the shot 14 px ahead of `from`).
func _shot_from(dir: Vector2) -> Vector2:
	return global_position - dir.normalized() * gun_pull_for(dir)


## Turns to face `pos` straight away (used when the player shoots at this NPC, hit or miss).
func face_toward(pos: Vector2) -> void:
	var to := pos - global_position
	if hp <= 0 or to.length() < 0.5:
		return
	_aim = to.normalized()
	_wait = maxf(_wait, SHOT_AT_PAUSE)  # stop wandering for a moment so it keeps looking at you
	queue_redraw()


const SHOT_AT_PAUSE := 1.5  # seconds a wandering NPC stands facing the player after being shot at


const FOV_RAYS := 60  # rays cast to draw the debug view cone (more = smoother shadow edges)


func guard_vec() -> Vector2:
	return Vector2.from_angle(deg_to_rad(guard_dir))


## Map editor only: the direction a guard keeps watching, as a short view-cone wedge with an
## arrow, and a "GUARD" tag, so it reads at a glance while building the map.
func _draw_guard_marker() -> void:
	const R := 70.0
	var half := deg_to_rad(FOV_DEGREES) * 0.5
	var a0 := deg_to_rad(guard_dir)
	var wedge := PackedVector2Array([Vector2.ZERO])
	for k in 17:
		wedge.append(Vector2.from_angle(a0 - half + 2.0 * half * float(k) / 16.0) * R)
	draw_colored_polygon(wedge, Color(1.0, 0.75, 0.2, 0.16))
	wedge.append(Vector2.ZERO)
	draw_polyline(wedge, Color(1.0, 0.75, 0.2, 0.7), 1.5)
	var dir := guard_vec()
	var tip := dir * (R + 14.0)
	draw_line(dir * 12.0, tip, Color(1.0, 0.8, 0.25), 3.0)
	draw_colored_polygon(PackedVector2Array([tip + dir * 8.0, tip + dir.orthogonal() * 6.0, tip - dir.orthogonal() * 6.0]),
			Color(1.0, 0.8, 0.25))
	draw_string(ThemeDB.fallback_font, Vector2(-60, 28), "GUARD", HORIZONTAL_ALIGNMENT_CENTER, 120, 10, Color(1.0, 0.8, 0.25))


## Debug view cone (F3). Each ray is cast with the same mask as can_see, so the red area is what
## the NPC can actually see; past the first thing in the way the ray carries on in grey (blocked).
## Amber shadows behind crates and barrels show until the NPC is alerted in a fight (see
## sight_mask): then it looks over them and the cone reaches past them again.
func _draw_fov() -> void:
	# The hearing circle (HEARING_RANGE) is no longer drawn; it only matters for gunshot alerts.
	var half := deg_to_rad(FOV_DEGREES) * 0.5
	var a0 := _facing.angle()
	var reach := Combat.JOIN_RANGE
	var exclude: Array[RID] = []
	for n in get_tree().get_nodes_in_group("combatants"):
		if n is CollisionObject2D:
			exclude.append((n as CollisionObject2D).get_rid())
	var mask := sight_mask()
	var seen := PackedVector2Array()  # local end of each ray where the view stops
	var full := PackedVector2Array()  # local end of each ray at full reach
	var by: Array = []                # what stopped each ray: "" (nothing), "wall" or "low"
	for k in FOV_RAYS + 1:
		var a := a0 - half + 2.0 * half * float(k) / float(FOV_RAYS)
		var dir := Vector2(cos(a), sin(a))
		var hit := _sight_ray(global_position, global_position + dir * reach, mask, exclude)
		if hit.is_empty():
			seen.append(dir * reach)
			by.append("")
		else:
			seen.append((hit["position"] as Vector2) - global_position)
			var col := hit.get("collider") as CollisionObject2D
			by.append("low" if col != null and (col.collision_layer & Projectile.LOW_MASK) != 0 else "wall")
		full.append(dir * reach)

	# Visible: a fan of thin triangles (one big polygon can fail to triangulate with jagged edges).
	var vis_col := Color(1.0, 0.2, 0.2, 0.12)
	for k in FOV_RAYS:
		_tri(Vector2.ZERO, seen[k], seen[k + 1], vis_col)
	# Nothing is drawn for the blocked part of the view (behind walls / props) or for the full
	# reach: only the open red area and a faint edge.
	var edge_col := Color(1.0, 0.3, 0.3, 0.3)
	draw_line(Vector2.ZERO, seen[0], edge_col, 1.5)
	draw_line(Vector2.ZERO, seen[FOV_RAYS], edge_col, 1.5)
	draw_polyline(seen, edge_col, 1.5)


## Draws a filled triangle, skipping slivers with no area (they make the renderer log errors).
func _tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	if absf((b - a).cross(c - a)) < 0.5:
		return
	draw_colored_polygon(PackedVector2Array([a, b, c]), col)


## Ring shown under the NPC whose turn it is.
func set_turn_marker(on: bool) -> void:
	_turn_marker = on
	queue_redraw()


## One combat turn: shoot if armed with a clear shot in range (reload when empty), punch when
## unarmed and adjacent, otherwise walk up to COMBAT_MOVE closer (stopping at walls).
func take_combat_turn(foe: Node2D) -> void:
	if hp <= 0 or not is_instance_valid(foe):
		return
	var to := foe.global_position - global_position
	if to.length() > 0.5:
		_aim = to.normalized()
	queue_redraw()
	var other_floor := level != MapRenderer.active_level  # can shoot across floors, but not walk or punch
	if Weapons.is_ranged(weapon):
		var w: Dictionary = Weapons.RANGED[weapon]
		if _ammo < 0:
			_ammo = int(w["mag"])
		if can_see(foe, float(w["range"])):
			if _ammo <= 0:
				_ammo = int(w["mag"])  # spends the turn reloading
				_reloading = 0.8
				return
			Projectile.fire(get_tree().current_scene, weapon, _shot_from(_aim), _aim, self,
					Weapons.spread_mul_at(weapon, to.length()))
			_ammo -= 1
			return
	elif to.length() <= PUNCH_RANGE and foe.has_method("take_damage") and not other_floor:
		foe.call("take_damage", PUNCH_DAMAGE, self)
		return
	if other_floor:
		return
	# Armed, but a wall hides the player: it still knows where they are, so it moves to where it
	# can see them (it fires on a later turn).
	if Weapons.is_ranged(weapon) and not _line_clear(global_position, foe):
		_walk_to_sight(foe)
		return
	# Close in, stopping a little short of the foe and of any wall in the way. Armed NPCs stop as
	# soon as the foe is inside their weapon's range; if they are in range but a wall blocks the
	# shot, they keep closing in to get a clear line.
	var stop_at := 28.0
	if Weapons.is_ranged(weapon):
		var reach := float(Weapons.RANGED[weapon]["range"]) * 0.9
		if to.length() > reach:
			stop_at = reach
	var step := minf(move_px(), to.length() - stop_at)
	if step <= 4.0:
		return
	var dest := global_position + _aim * step
	var q := PhysicsRayQueryParameters2D.create(global_position, dest + _aim * 12.0, SIGHT_MASK | 2 | Projectile.LOW_MASK | ANIMAL_MASK)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		dest = (hit["position"] as Vector2) - _aim * 14.0
	if dest.distance_to(global_position) > 2.0:
		combat_walk_time = _tween_move(dest, dest.distance_to(global_position) / COMBAT_WALK_SPEED)


## Nothing solid (walls, props, closed doors) between `from` and `foe`.
func _line_clear(from: Vector2, foe: Node2D) -> bool:
	var q := PhysicsRayQueryParameters2D.create(from, foe.global_position, SIGHT_MASK)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit["collider"] == foe


## Walks (up to COMBAT_MOVE) to the nearest spot with a clear shot at `foe` inside weapon range.
## When no such spot is in reach this turn, it closes in as far as it can instead.
func _walk_to_sight(foe: Node2D) -> void:
	var space := get_world_2d().direct_space_state
	var reach := float(Weapons.RANGED[weapon]["range"]) * 0.9
	var best := Vector2.ZERO
	var best_cost := INF
	var closer := Vector2.ZERO
	var closer_d := global_position.distance_to(foe.global_position) - 8.0
	for i in 24:
		var dir := Vector2.RIGHT.rotated(TAU * float(i) / 24.0)
		for f in [0.25, 0.5, 0.75, 1.0]:
			var dist: float = move_px() * float(f)
			var cand := global_position + dir * dist
			var q := PhysicsRayQueryParameters2D.create(global_position, cand + dir * 12.0, SIGHT_MASK | 2 | Projectile.LOW_MASK | ANIMAL_MASK)
			if not space.intersect_ray(q).is_empty() or _water_at(cand):
				break  # blocked this way; farther points along it are too
			var d := cand.distance_to(foe.global_position)
			if d <= reach and _line_clear(cand, foe) and dist < best_cost:
				best_cost = dist
				best = cand
			if d < closer_d:
				closer_d = d
				closer = cand
	var dest := best if best_cost < INF else closer
	if dest == Vector2.ZERO or dest.distance_to(global_position) < 4.0:
		return
	_aim = (dest - global_position).normalized()
	combat_walk_time = _tween_move(position + (dest - global_position), dest.distance_to(global_position) / COMBAT_WALK_SPEED)


const IDLE_STEP := 50.0  # px an unaware NPC strolls during one combat turn
var _scan_sign := 1.0    # which way an NPC without a patrol keeps looking around

## Combat turn of an NPC that hasn't noticed the player: carries on with what it was doing, a little
## at a time. A patrolling NPC walks on toward its patrol point; one that stands still keeps turning
## the way it was looking. Returns how many seconds the movement takes.
func idle_step() -> float:
	if hp <= 0:
		return 0.0
	if level != MapRenderer.active_level:
		return 0.0  # the other floor's walls aren't solid from here: stay put
	if guard:
		_aim = guard_vec()  # a guard holds its post and its direction
		return 0.3
	if patrol.size() >= 3:
		if (_target - position).length() < 3.0:
			_target = _random_patrol_point()
		var to := _target - position
		var dir := to.normalized()
		var dist := minf(IDLE_STEP, to.length())
		var q := PhysicsRayQueryParameters2D.create(global_position, global_position + dir * (dist + 12.0), SIGHT_MASK | 2 | Projectile.LOW_MASK | ANIMAL_MASK)
		var hit := get_world_2d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			dist = minf(dist, global_position.distance_to(hit["position"]) - 14.0)
		if dist > 4.0 and not _water_at(global_position + dir * (dist + 12.0)):
			_aim = dir
			var secs := dist / COMBAT_WALK_SPEED
			return maxf(_tween_move(position + dir * dist, secs), 0.3)
		_target = _random_patrol_point()  # blocked: head for another point next time
	# Standing still (or blocked): keep turning the way it was already looking.
	_aim = _aim.rotated(_scan_sign * deg_to_rad(40.0))
	if randf() < 0.2:
		_scan_sign = -_scan_sign
	return 0.6


## The player, if this NPC is hostile, has a ranged weapon, and the player is in range and in sight.
func _visible_foe() -> Node2D:
	if off_level or disposition != "hostile" or not Weapons.is_ranged(weapon) or hp <= 0:
		return null
	var foe := get_tree().get_first_node_in_group("player") as Node2D
	if foe == null:
		return null
	var reach := float(Weapons.RANGED[weapon]["range"]) * 0.85
	if global_position.distance_to(foe.global_position) > reach:
		return null
	if MapRenderer.floor_blocks(self, foe):
		return null  # a floor is in between
	if not _engaged and not in_view_arc(foe):
		return null  # not noticed yet; once engaged the NPC keeps tracking the player
	var hit := _sight_ray(global_position, foe.global_position, sight_mask())
	if not hit.is_empty() and hit["collider"] != foe:
		return null
	return foe


func take_damage(amount: int, from: Node) -> void:
	if hp <= 0:
		return
	hp = maxi(hp - amount, 0)
	_hurt_flash = 0.25
	alerted = true
	disposition = "hostile"  # shooting someone makes them an opponent
	if is_instance_valid(from) and from is Node2D:
		_aim = ((from as Node2D).global_position - global_position).normalized()
		if from.is_in_group("player") and not combat_mode:
			# Shot by the player: goes after them (real time), even from out of range.
			_engaged = true
			_returning = false
			_lost_t = 0.0
	if hp == 0:
		if is_instance_valid(from) and from.is_in_group("player"):
			if self is AnimalNode:
				var sp: String = (self as AnimalNode).species
				Player.animals_killed[sp] = int(Player.animals_killed.get(sp, 0)) + 1
			else:
				Player.npcs_killed += 1
		_die()
		return
	queue_redraw()


## Direction of the last bullet that hit this NPC (set by Projectile; zero for non-bullet damage).
var last_hit_dir := Vector2.ZERO


## Removes the NPC, leaving its loot (if any) on the ground where it fell.
func _die() -> void:
	DustPuff.spawn(get_tree().current_scene, global_position, last_hit_dir)
	remove_from_group("combatants")
	remove_from_group("npcs")
	remove_from_group("bounty")
	if loot != "none":
		LootDrop.spawn(get_tree().current_scene, loot, global_position)
	# XP is dropped as blue boxes; the player collects it by walking close (see xp_drop.gd).
	XpDrop.spawn_split(get_tree().current_scene, global_position, xp)
	defeated.emit(self)
	queue_free()


func _random_patrol_point() -> Vector2:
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


func _draw() -> void:
	var col := HOSTILE_COL if disposition == "hostile" else FRIENDLY_COL
	if _turn_marker:
		draw_circle(Vector2.ZERO, 17.0, Color(1.0, 0.85, 0.25, 0.35))
		draw_arc(Vector2.ZERO, 17.0, 0.0, TAU, 28, Color(1.0, 0.85, 0.25, 0.95), 2.5)
	if show_fov and animate and hp > 0 and disposition == "hostile":
		_draw_fov()
	if guard and not animate and show_guard_marker:
		_draw_guard_marker()
	draw_circle(Vector2(2.5, 3.5), 9.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 8.0, col)
	draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 20, Color("101820"), 2.0)
	# Weapon points the way the NPC is facing.
	# (drawn back by _gun_pull when the player is right in front, so it doesn't poke over them)
	if weapon_drawn():
		Weapons.draw_held(self, weapon, _facing, _facing.orthogonal() * 7.0 + _facing * (GUN_BASE - _gun_pull))
	# Head (hat or hair) over the body, with the face dot peeking out the front.
	if head >= 0 and head < HeadArt.count():
		HeadArt.draw(self, head, Vector2.ZERO, _facing.angle())
		var face := _facing * (HeadArt.front(head) - 0.3)
		draw_circle(face, 2.2, HeadArt.face_color(head))
		draw_arc(face, 2.2, 0.0, TAU, 10, Color(0.12, 0.08, 0.04, 0.9), 1.0)
	else:
		# No hat or hair chosen: a plain brown-haired head.
		draw_circle(Vector2.ZERO, 5.2, Color("5a3a22"))
		draw_arc(Vector2.ZERO, 5.2, 0.0, TAU, 14, Color(0.12, 0.08, 0.04, 0.9), 1.0)
		draw_circle(_facing * 3.8, 2.0, Color("e8c9a0"))
	if _hurt_flash > 0.0:
		draw_circle(Vector2.ZERO, 9.0, Color(1, 1, 1, _hurt_flash * 2.0))
	var font := ThemeDB.fallback_font
	if bounty:
		# Wanted flag: a red pennant with a gold star on a little pole, and a gold name.
		var pole := Vector2(15, 4)
		var top := Vector2(15, -34)
		draw_line(pole, top, Color(0.25, 0.18, 0.1), 2.0)
		var flag := PackedVector2Array([top, top + Vector2(16, 5), top + Vector2(0, 10)])
		draw_colored_polygon(flag, Color(0.85, 0.12, 0.1))
		draw_polyline(flag + PackedVector2Array([flag[0]]), Color(0.3, 0.03, 0.02), 1.0)
		var sc := top + Vector2(5.5, 5.0)
		var star := PackedVector2Array()
		for k in 10:
			var a := -PI * 0.5 + TAU * float(k) / 10.0
			star.append(sc + Vector2(cos(a), sin(a)) * (3.0 if k % 2 == 0 else 1.3))
		draw_colored_polygon(star, Color(1.0, 0.85, 0.25))
		draw_string(font, Vector2(-60, -40), "BOUNTY", HORIZONTAL_ALIGNMENT_CENTER, 120, 10, Color(1.0, 0.8, 0.25))
	draw_string(font, Vector2(-60, -16), npc_name, HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(1.0, 0.85, 0.35) if bounty else Color.WHITE)
	if _dazed > 0.0:
		# Dazed: three yellow stars circling above the head, with a label.
		for k in 3:
			var a := _daze_t * 5.0 + TAU * float(k) / 3.0
			var c := Vector2(cos(a) * 9.0, -26.0 + sin(a) * 3.0)
			var st := PackedVector2Array()
			for j in 10:
				var b := -PI * 0.5 + TAU * float(j) / 10.0
				st.append(c + Vector2(cos(b), sin(b)) * (3.2 if j % 2 == 0 else 1.4))
			draw_colored_polygon(st, Color(1.0, 0.9, 0.2))
		draw_string(font, Vector2(-60, -46), "Dazed", HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(1.0, 0.9, 0.3))
	if _reloading > 0.0:
		draw_string(font, Vector2(-60, 26), "reloading", HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(1, 0.85, 0.4))
	# Health bar once hurt.
	if hp < max_hp:
		var w := 24.0
		draw_rect(Rect2(Vector2(-w * 0.5, -30), Vector2(w, 3)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(Vector2(-w * 0.5, -30), Vector2(w * float(hp) / max_hp, 3)), Color(0.9, 0.25, 0.2))
