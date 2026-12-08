class_name Projectile
extends Node2D
## A shot fired by the player or an NPC. Flies in a straight line until it hits a wall, a closed door,
## a solid prop or a character (group "combatants"), or runs out of range.
## Characters it can hit must have `take_damage(amount: int, from: Node)`.

const HIT_RADIUS := 10.0
const WORLD_MASK := 1  # walls, props, doors. Water blockers are on layer 2 so shots fly over water.
## Low props (crates, barrels, tables...) are on layer 4: they block walking but shots fly over them,
## unless one is the shooter's locked target.
const LOW_MASK := 8

var kind := "bullet"  # bullet | pellet
var velocity := Vector2.ZERO
var damage := 10
var max_range := 500.0
var shooter: Node = null
var shooter_level := -1  # level the shooter stood on when firing (-1 = unknown)
var origin := Vector2.ZERO  # where the shot was fired from
var mod_ids: Array = []  # weapon mods fitted when this was fired (see weapon_mods.gd)
var fx := ""  # ProjectileFx style id ("" = the normal glowing bullet)
const FX_RADIUS := 5.0

const WEED_RADIUS := 18.0  # doubled from 9

var _travelled := 0.0


## Fires one shot of `weapon` (a key in Weapons.RANGED) into `parent`: a single projectile,
## or `pellets` projectiles fanned out within the spread (shotgun).
## The multipliers adjust one shot (e.g. the Aimed Shot combat card: no spread, more damage and reach).
static func fire(parent: Node, weapon: String, from: Vector2, dir: Vector2, by: Node,
		spread_mul: float = 1.0, damage_mul: float = 1.0, range_mul: float = 1.0) -> void:
	var w: Dictionary = Weapons.RANGED[weapon]
	# Gunshots are loud: hostile NPCs within hearing range join the fight (see Combat.on_shot_heard).
	if parent != null and parent.is_inside_tree():
		parent.get_tree().call_group("combat", "on_shot_heard", from, by)
		parent.get_tree().call_group("npcs", "on_gunshot", from, by)  # fleeing animals (AnimalNode)
	# Weapon upgrades the player bought with XP (only the player has an `upgrades` property).
	if is_instance_valid(by) and "upgrades" in by:
		var ups: Dictionary = by.get("upgrades")
		damage_mul *= WeaponUpgrades.damage_mul(ups, weapon)
		spread_mul *= WeaponUpgrades.spread_mul(ups, weapon)
		range_mul *= WeaponUpgrades.range_mul(ups, weapon)
	if is_instance_valid(by) and by.has_method("card_damage_mul"):
		damage_mul *= float(by.call("card_damage_mul", weapon))  # hand cards (see hand_cards.gd)
	# Mods fitted in the weapon's mod boxes (see weapon_mods.gd).
	var mod_ids: Array = []
	if is_instance_valid(by) and "mods" in by:
		mod_ids = WeaponMods.active(by.get("mods"), weapon)
	range_mul *= WeaponMods.range_mul(mod_ids)
	# Dust Bowl (revolver): every 3rd-5th shot is a slow, rolling tumbleweed with double damage.
	var weed := weapon == "pistol" and mod_ids.has("dust_bowl") and is_instance_valid(by) and WeaponMods.weed_due(by)
	var volley := 2 if mod_ids.has("double") and not weed else 1
	var spread: float = float(w["spread"]) * spread_mul
	var speed: float = WeaponMods.WEED_SPEED if weed else float(w["speed"])
	if weed:
		damage_mul *= WeaponMods.WEED_DAMAGE_MUL
	for shot_no in volley:
		# Double Bullet: the second shot leaves slightly to the side of the first.
		var fan := 0.0 if volley == 1 else (-WeaponMods.DOUBLE_SPREAD if shot_no == 0 else WeaponMods.DOUBLE_SPREAD)
		for i in int(w.get("pellets", 1)):
			var p := Projectile.new()
			p.kind = "tumbleweed" if weed else w["shot"]
			p.mod_ids = mod_ids
			if by is Player and not weed:
				p.fx = Player.projectile_fx  # chosen on the weapon screen
			elif not weed and is_instance_valid(by) and by is NpcNode:
				p.fx = (by as NpcNode).projectile_fx  # chosen per NPC in the map editor
			# Pellets also vary a little in speed so the pattern spreads out along its path.
			var v := speed * (randf_range(0.9, 1.1) if p.kind == "pellet" else 1.0)
			p.velocity = dir.normalized().rotated(fan + randf_range(-spread, spread)) * v
			p.damage = roundi(float(w["damage"]) * damage_mul)
			p.max_range = float(w["range"]) * range_mul * (randf_range(0.85, 1.0) if p.kind == "pellet" else 1.0)
			p.shooter = by
			p.shooter_level = int(by.get("level")) if is_instance_valid(by) and "level" in by else -1
			p.origin = from
			p.position = from + dir.normalized() * 14.0
			p.rotation = p.velocity.angle()
			p.z_index = 15
			parent.add_child(p)


func _physics_process(delta: float) -> void:
	var a := global_position
	var b := a + velocity * delta

	# Walls and other solid world geometry. Character bodies are excluded and handled below.
	var space := get_world_2d().direct_space_state
	var q := PhysicsRayQueryParameters2D.create(a, b, WORLD_MASK | LOW_MASK)
	var exclude: Array[RID] = []
	for n in get_tree().get_nodes_in_group("combatants"):
		if n is CollisionObject2D:
			exclude.append(n.get_rid())
	q.exclude = exclude
	var wall := space.intersect_ray(q)
	# Fly over low props, except the one the shooter is aiming at.
	var aimed_at = shooter.get("target") if is_instance_valid(shooter) else null
	while not wall.is_empty():
		var col := wall.get("collider") as CollisionObject2D
		if col == null or (col.collision_layer & LOW_MASK) == 0 or (aimed_at != null and col.get_parent() == aimed_at):
			break
		exclude.append(wall["rid"])
		q.exclude = exclude
		wall = space.intersect_ray(q)
	var end: Vector2 = wall["position"] if not wall.is_empty() else b

	# Nearest character along the segment that ends at the wall (if any).
	var best: Object = null  # untyped use: take_damage() is a script method
	var best_d := INF
	for n in get_tree().get_nodes_in_group("combatants"):
		if n == shooter or not (n is Node2D) or not n.has_method("take_damage"):
			continue
		if "off_level" in n and n.get("off_level"):
			continue  # on a floor that can't be seen from here: shots pass over / under it
		if shooter_level >= 0 and "level" in n and int(n.get("level")) != shooter_level \
				and MapRenderer.floor_blocks_at(shooter_level, origin, n):
			continue  # a floor polygon is between shooter and this character: the shot can't reach it
		var c: Vector2 = n.global_position
		var hit := Geometry2D.get_closest_point_to_segment(c, a, end)
		if hit.distance_to(c) <= HIT_RADIUS:
			var d := a.distance_to(hit)
			if d < best_d:
				best_d = d
				best = n
	if best != null:
		if "last_hit_dir" in best:
			best.set("last_hit_dir", velocity.normalized())  # lets a killed NPC fall the way the shot was going
		best.call("take_damage", damage, shooter if is_instance_valid(shooter) else null)
		if fx != "":
			ProjectileFx.burst(get_parent(), Geometry2D.get_closest_point_to_segment(best.global_position, a, end), fx)
		if best.has_method("knockback"):
			best.call("knockback", velocity.normalized())  # a small shove back
		if not mod_ids.is_empty():
			WeaponMods.on_hit(best, shooter, damage, mod_ids)  # fire / ice
		queue_free()
		return
	if not wall.is_empty():
		if fx != "":
			ProjectileFx.burst(get_parent(), end, fx)
		# Breakable props (barrels): the collision body is a child of the prop node.
		var col: Object = wall.get("collider")
		var owner_node: Node = (col as Node).get_parent() if col is Node else null
		if owner_node != null and owner_node.is_in_group("breakable"):
			owner_node.call("take_damage", damage, shooter if is_instance_valid(shooter) else null)
		elif owner_node is OpeningNode:
			(owner_node as OpeningNode).shoot_out(velocity.normalized())  # windows shatter
		queue_free()
		return

	global_position = b
	_travelled += velocity.length() * delta
	if _travelled >= max_range:
		queue_free()


func _process(delta: float) -> void:
	if fx != "":
		queue_redraw()  # the orb animates
	if kind == "tumbleweed":
		rotation += (velocity.length() / WEED_RADIUS) * delta * signf(velocity.x if velocity.x != 0.0 else 1.0)  # rolls without slipping


func _ready() -> void:
	if kind == "tumbleweed":
		var lit := CanvasItemMaterial.new()
		lit.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = lit
		return
	# Glowing look: additive blending and unshaded, so shots stay bright on dark (night) maps
	# instead of being dimmed by the ambient darkness.
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	# Bullets also light the ground they pass over. Pellets skip this (7 per shot would be costly).
	if kind == "bullet":
		var glow := PointLight2D.new()
		glow.texture = MapRenderer.light_texture()
		glow.texture_scale = 0.3
		glow.color = ProjectileFx.glow_color(fx) if fx != "" else WeaponMods.tint(Color(1.0, 0.8, 0.45), mod_ids)
		glow.energy = 0.9
		add_child(glow)


## Drawn in local space: +x is the direction of travel. Layers: soft halo, long fading tracer, bright core.
func _draw() -> void:
	if kind == "tumbleweed":
		_draw_tumbleweed()
		return
	if fx != "":
		# Fading trail in the style's colour, then the orb itself.
		var gc := ProjectileFx.glow_color(fx)
		draw_polyline_colors(PackedVector2Array([Vector2(-34, 0), Vector2.ZERO]),
				PackedColorArray([Color(gc.r, gc.g, gc.b, 0.0), Color(gc.r, gc.g, gc.b, 0.5)]), FX_RADIUS * 1.2)
		ProjectileFx.draw(self, fx, Vector2.ZERO, FX_RADIUS, Time.get_ticks_msec() / 1000.0)
		return
	var pellet := kind == "pellet"
	var tail := 14.0 if pellet else 26.0
	var w := 2.5 if pellet else 3.5
	var core := 2.2 if pellet else 3.0
	# Halo (fire / ice mods recolour the orange palette)
	draw_circle(Vector2.ZERO, core * 3.0, WeaponMods.tint(Color(1.0, 0.6, 0.2, 0.12), mod_ids))
	draw_circle(Vector2.ZERO, core * 1.8, WeaponMods.tint(Color(1.0, 0.75, 0.3, 0.25), mod_ids))
	# Tracer: wide faint streak plus a thinner bright one, both fading toward the tail
	var streak := PackedVector2Array([Vector2(-tail, 0), Vector2(0, 0)])
	var fade := PackedColorArray([WeaponMods.tint(Color(1.0, 0.55, 0.15, 0.0), mod_ids), WeaponMods.tint(Color(1.0, 0.7, 0.25, 0.55), mod_ids)])
	draw_polyline_colors(streak, fade, w * 2.0)
	draw_polyline_colors(PackedVector2Array([Vector2(-tail * 0.7, 0), Vector2(0, 0)]),
			PackedColorArray([WeaponMods.tint(Color(1.0, 0.85, 0.5, 0.0), mod_ids), WeaponMods.tint(Color(1.0, 0.95, 0.75, 0.95), mod_ids)]), w)
	# Core
	draw_circle(Vector2.ZERO, core, WeaponMods.tint(Color(1.0, 0.97, 0.85), mod_ids))


## Dust Bowl's tumbleweed: a tangle of dry brown twigs (the node itself spins, see _process).
func _draw_tumbleweed() -> void:
	# Reference look: a tan ball, faint lighter/darker curved strands swirling inside it,
	# and dark brown strands wrapped around the rim with a few poking out.
	var r := WEED_RADIUS
	var base := Color(0.7, 0.54, 0.3)
	var faint := Color(0.6, 0.45, 0.24, 0.6)
	var dark := Color(0.47, 0.32, 0.1)
	draw_circle(Vector2.ZERO, r, base)
	# Inner swirl: arcs of shrinking radius, each offset and rotated so they spiral inward.
	for i in 9:
		var f := float(i) / 9.0
		var rr := r * (0.95 - f * 0.8)
		var start := f * 5.3 + 0.4
		draw_arc(Vector2(r * 0.06 * f, -r * 0.05 * f), rr, start, start + 2.4 + f, 14, faint if i % 2 == 0 else dark, maxf(1.0, r * 0.07))
	# Rim strands: long dark arcs hugging the edge, slightly off-centre so they look tangled.
	for i in 7:
		var a0 := float(i) * 0.9 + 0.2
		var off := Vector2.from_angle(a0) * r * 0.05
		draw_arc(off, r * (0.97 + 0.03 * float(i % 3)), a0, a0 + 1.3, 12, dark, maxf(1.2, r * 0.09))
	# Loose strands sticking out past the rim.
	for i in 11:
		var a := float(i) / 11.0 * TAU + 0.35 * float(i % 3)
		var d := Vector2.from_angle(a)
		var len_out := r * (0.18 + 0.12 * float(i % 4))
		draw_line(d * (r * 0.9), d.rotated(0.25) * (r + len_out), dark, maxf(1.0, r * 0.06))
