class_name PropNode
extends Node2D
## Draws a single prop procedurally (top-down). Position/scale/rotation come from the node transform.

var kind: String = "tree"
var seed_v: int = 0

# ---- play-test only (set up by MapRenderer.rebuild_props via make_interactive) ----
## Loot inside (key in MapData.NPC_LOOT). Barrels drop it when shot apart, crates when opened.
var loot := "none"
var hp := 0
var opened := false
var stump := false  # a destroyed cactus leaves a low stump (no collision)
## Crates and chests can be locked: a key from the map opens them (see unlock()).
var locked := false
## Opened container that held water: the inside is drawn full of water.
var water_inside := false
var _hit_flash := 0.0

## Burning-village props that redraw every frame (flickering flames).
const ANIMATED_FIRES := ["building_fire", "small_fire", "burning_barrel", "burnt_tree"]
const BARREL_HP := 30
const CRATE_HP := 50
const CACTUS_HP := 40

## Sent when shot apart, so a player targeting it drops the target at once.
signal defeated(node: Node)

# ---- weapon pickup ("weapon" prop; the gun is in `loot`) ----
const WEAPON_BOX := 34.0  # px the gun picture is drawn in
const RING_RADIUS := 22.0  # selection ring around the gun
var _pickup_live := false  # play-test: pulses in size and can be picked up
var _away_live := false  # play-test: an Away Point that saves the player's respawn spot
const AWAY_RADIUS := 32.0  # px: a 2 tile wide circle (Weapons.TILE = 32)
var level := 1  # MapData level this prop is on
var xp_amount := 0  # "xp" prop in the editor: the amount shown on the box (0 = draw nothing, as in play-test)
var knocked := false  # a bottle lying on its side instead of standing
var off_level := false  # hidden from the player's level (set by MapRenderer): can't be targeted or picked up
var _t := 0.0
var _smoke_t := 0.0  # drives the drifting smoke animation


const PICKUP_GLOW_STYLE := "gold"  # ProjectileFx style drawn around a gun lying on the ground
const PICKUP_GLOW_R := 11.0        # radius (px) of that glow
const PICKUP_GLOW_ALPHA := 0.25    # glow strength (1 = full)
var _glow: Node2D


## Play-test only: the gun floats (eases smaller and back) inside a moving glow (the Gold Cyclone
## orb look). It is taken with the Pickup button / E when the player stands next to it.
func make_pickup() -> void:
	_pickup_live = true
	add_to_group("weapon_pickups")
	# The glow lives on a child drawn behind the gun, additive and unshaded so it also shines at night.
	_glow = Node2D.new()
	_glow.show_behind_parent = true
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_glow.material = mat
	_glow.modulate = Color(1, 1, 1, PICKUP_GLOW_ALPHA)
	_glow.draw.connect(func() -> void:
		var pulse := 1.0 + 0.03 * sin(_t * 2.0)
		ProjectileFx.draw(_glow, PICKUP_GLOW_STYLE, Vector2.ZERO, PICKUP_GLOW_R * pulse, _t))
	add_child(_glow)


## Play-test only: a key the player can pick up with the Pickup button / E when close.
func make_key_pickup() -> void:
	_pickup_live = true  # drives the gentle bob (see _tick_pickup)
	add_to_group("key_pickups")


## A brass key seen from above, bobbing in play-test; a steady ring marks it in the editor.
func _draw_key_pickup() -> void:
	var s := 1.0
	if _pickup_live:
		s = lerpf(0.94, 1.06, 0.5 + 0.5 * cos(_t * 1.6))
	else:
		draw_arc(Vector2.ZERO, RING_RADIUS, 0.0, TAU, 40, Color(0, 0, 0, 0.45), 3.5)
		draw_arc(Vector2.ZERO, RING_RADIUS, 0.0, TAU, 40, Color(1.0, 0.92, 0.55, 0.95), 1.8)
	draw_set_transform(Vector2.ZERO, -rotation, Vector2(s, s))  # stays upright whatever the prop's rotation
	var gold := Color("e0b840")
	var dark := Color("4a3608")
	draw_circle(Vector2(1.5, 2.0), 7.0, Color(0, 0, 0, 0.25))  # shadow
	draw_line(Vector2(-3, 0), Vector2(11, 0), dark, 5.0)  # shaft
	draw_line(Vector2(-3, 0), Vector2(11, 0), gold, 3.0)
	draw_line(Vector2(7, 0), Vector2(7, 4.5), dark, 4.5)  # teeth
	draw_line(Vector2(7, 0), Vector2(7, 4.5), gold, 2.5)
	draw_line(Vector2(11, 0), Vector2(11, 3.5), dark, 4.5)
	draw_line(Vector2(11, 0), Vector2(11, 3.5), gold, 2.5)
	draw_arc(Vector2(-8, 0), 5.5, 0.0, TAU, 20, dark, 4.5)  # bow
	draw_arc(Vector2(-8, 0), 5.5, 0.0, TAU, 20, gold, 2.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Play-test only: a bottle the player can pick up with E when close (see Player.pick_up_nearest).
func make_bottle_pickup() -> void:
	add_to_group("bottles")


## Play-test only: a stick of dynamite the player can pick up with E when close (see Player.pick_up_nearest).
func make_dynamite_pickup() -> void:
	add_to_group("dynamite_pickups")


## Play-test only: an Away Point. Walking into its circle saves the spot as the player's respawn
## point (they come back here when knocked out). Pulses, and shines brighter once it is the active one.
func make_away_point() -> void:
	_away_live = true
	add_to_group("away_points")


func _tick_away_point(delta: float) -> void:
	_t += delta
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p != null and not off_level and level == MapRenderer.active_level and int(p.get("hp")) > 0 \
			and p.global_position.distance_to(global_position) <= AWAY_RADIUS * scale.x:
		if p.has_method("set_respawn_point") and p.call("set_respawn_point", global_position, level):
			if p.has_signal("notice"):
				p.emit_signal("notice", "Away Point saved")
	queue_redraw()


## Light purple circle, two tiles across. A soft glow fades out from the rim, with a thin ring and a
## faint fill inside. Additive-looking colours are used, but it is drawn normally so it works in the editor too.
func _draw_away_point() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 2.0) if _away_live else 0.5
	var r := AWAY_RADIUS
	var lilac := Color("c9a7ff")
	# Outer glow: stacked translucent discs, strongest at the edge of the circle.
	for i in 6:
		var k := float(i) / 5.0
		draw_circle(Vector2.ZERO, r * (1.28 - 0.28 * k), Color(lilac, (0.035 + 0.02 * pulse) * (0.6 + k)))
	# Fill and ring.
	draw_circle(Vector2.ZERO, r, Color(lilac, 0.16 + 0.08 * pulse))
	draw_arc(Vector2.ZERO, r - 1.0, 0.0, TAU, 48, Color("e6d6ff", 0.55 + 0.3 * pulse), 2.0)
	draw_arc(Vector2.ZERO, r * 0.62, 0.0, TAU, 40, Color(lilac, 0.25 + 0.15 * pulse), 1.2)
	draw_circle(Vector2.ZERO, 3.0, Color("f1e7ff", 0.5 + 0.3 * pulse))


func _tick_pickup(delta: float) -> void:
	_t += delta  # animation only: the gun is taken with the Pickup button (see Player.pick_up_nearest)
	if _glow != null:
		_glow.queue_redraw()
	queue_redraw()


func _draw_weapon_pickup() -> void:
	if not Weapons.is_ranged(loot):
		return
	# Seen from above, "floating" reads as the gun drifting toward and away from the camera:
	# it eases between full size (raised) and a bit smaller (lowered) on a smooth cosine curve.
	var rise := 1.0  # 0 = lowest, 1 = highest
	if _pickup_live:
		rise = 0.5 + 0.5 * cos(_t * 1.6)
	var s := lerpf(0.94, 1.0, rise)
	# Editor: a steady ring marks the prop (dark edge under a light line so it shows on any ground).
	# In play-test the moving glow behind the gun takes its place.
	if not _pickup_live:
		draw_arc(Vector2.ZERO, RING_RADIUS, 0.0, TAU, 40, Color(0, 0, 0, 0.45), 3.5)
		draw_arc(Vector2.ZERO, RING_RADIUS, 0.0, TAU, 40, Color(1.0, 0.92, 0.55, 0.95), 1.8)
	# The gun picture stays upright whatever the prop's rotation.
	Weapons.draw_icon_at(self, loot, Vector2.ZERO, WEAPON_BOX * s, -rotation)


## Makes a barrel/crate targetable in play-test (group "containers") and shootable
## (group "breakable": projectiles that hit their collision call take_damage).
func make_interactive(loot_kind: String, is_locked: bool = false) -> void:
	loot = loot_kind
	locked = is_locked and is_openable()
	add_to_group("containers")  # targetable by the player (click / Tab)
	if kind != "trunk":  # trunks are opened, never shot apart
		add_to_group("breakable")
	hp = max_hp()


## Play-test: lets bullets damage this prop (a cactus). It shows wear as it is hit and is shot
## apart when its health runs out. Unlike barrels and crates it is not targetable and holds no loot.
func make_shootable() -> void:
	add_to_group("breakable")
	hp = max_hp()


## Crates, trunks and barrels are opened by hand (E / Open button).
func is_openable() -> bool:
	return kind == "crate" or kind == "trunk" or kind == "barrel"


## Barrels break quicker than the sturdier crates.
func max_hp() -> int:
	if kind == "cactus":
		return CACTUS_HP
	return BARREL_HP if kind == "barrel" else CRATE_HP


func label() -> String:
	return str(MapData.PROPS.get(kind, {}).get("label", kind))


## Footprint radius in world pixels (selection / click size).
func _radius() -> float:
	return float(MapData.PROPS.get(kind, MapData.PROPS["tree"])["radius"]) * scale.x


func hit_test(p: Vector2) -> bool:
	return not off_level and global_position.distance_to(p) < _radius() + 4.0


func _ready() -> void:
	add_to_group("props")


## Defence score (0..1) of this prop as cover, see MapData.prop_defence().
func defence() -> float:
	return MapData.prop_defence(kind)


## Distance from the prop's centre to the edge of its body, going in world direction `dir`.
func edge_distance(dir: Vector2) -> float:
	var rect: Vector2 = MapData.PROPS.get(kind, {}).get("rect", Vector2.ZERO)
	if rect != Vector2.ZERO:
		var l := dir.rotated(-rotation)
		var h := rect * 0.5 * scale.x
		var tx := h.x / absf(l.x) if absf(l.x) > 0.001 else INF
		var ty := h.y / absf(l.y) if absf(l.y) > 0.001 else INF
		return minf(tx, ty)
	return MapData.prop_body_radius(kind) * scale.x


## Where someone coming from `from` should stand to use this prop: just outside it, on their side.
func approach_point(from: Vector2, gap: float = 18.0) -> Vector2:
	var d := from - global_position
	if d.length() < 0.5:
		d = Vector2.DOWN
	return global_position + d.normalized() * (_radius() + gap)


## Crates: lifts the lid and drops the loot (once). Returns the loot kind found ("none" = empty).
func open_container(from: Vector2) -> String:
	if not is_openable() or opened or locked:
		return "none"
	opened = true
	var found := loot
	if found == "water":
		water_inside = true  # shown filling the open container; nothing to pick up
		loot = "none"
	elif found != "none":
		var p := get_tree().get_first_node_in_group("player")
		if p != null and p.has_method("collect_loot"):
			p.call("collect_loot", found)  # picked up automatically
		else:
			LootDrop.spawn(get_tree().current_scene, found, approach_point(from, 4.0))
		loot = "none"
	queue_redraw()
	return found


## Water filling the inside of an opened crate / chest.
func _draw_water_fill(r: Rect2) -> void:
	if not water_inside:
		return
	var w := r.grow(-1.5)
	draw_rect(w, Color(0.2, 0.5, 0.68, 0.95))
	draw_rect(Rect2(w.position, Vector2(w.size.x, w.size.y * 0.4)), Color(0.4, 0.72, 0.86, 0.5))  # lit surface
	draw_arc(w.get_center() + Vector2(-2, -1), 3.5, 0.2, 2.6, 8, Color(1, 1, 1, 0.5), 1.0)  # ripple glint


func unlock() -> void:
	locked = false
	queue_redraw()


## Small brass padlock drawn on the front of a locked crate / chest.
func _draw_padlock() -> void:
	var c := Vector2.ZERO
	draw_arc(c + Vector2(0, -2.5), 3.6, PI, TAU, 10, Color("2b2b30"), 1.8)
	draw_rect(Rect2(c + Vector2(-4.5, -2.5), Vector2(9, 7.5)), Color("d9a82e"))
	draw_rect(Rect2(c + Vector2(-4.5, -2.5), Vector2(9, 7.5)), Color("5c4410"), false, 1.0)
	draw_circle(c + Vector2(0, 1), 1.1, Color("2a1c06"))


func take_damage(amount: int, _from: Node) -> void:  # _from: the shooter (chips fly away from it)
	if not is_in_group("breakable") or hp <= 0:
		return
	hp = maxi(hp - amount, 0)
	_hit_flash = 0.15
	if kind == "cactus" and hp > 0:
		# Pieces of the cactus break off and fly away from the shooter.
		var away := Vector2.ZERO
		if _from is Node2D:
			away = (global_position - (_from as Node2D).global_position).normalized()
		PropBurst.spawn(get_tree().current_scene, global_position, scale.x, "cactus", true, away)
	if hp == 0:
		_break_apart()
	queue_redraw()


## Barrel destroyed: burst effect, loot left behind, collision gone (path-finding updated).
func _break_apart() -> void:
	remove_from_group("containers")
	remove_from_group("breakable")
	var scene := get_tree().current_scene
	PropBurst.spawn(scene, global_position, scale.x, "cactus" if kind == "cactus" else "barrel")
	var p := get_tree().get_first_node_in_group("player")
	if loot == "water" or water_inside:
		WaterPuddle.spawn(get_parent(), position, scale.x)  # spills and pools where the barrel stood
	elif Weapons.is_ranged(loot) and p != null and p.has_method("collect_loot"):
		# A gun found inside goes straight into the inventory, like opening a crate.
		p.call("collect_loot", loot)
		if p.has_signal("notice"):
			p.emit_signal("notice", "Picked up: %s" % Weapons.label(loot))
	elif loot != "none":
		LootDrop.spawn(scene, loot, global_position)
	if kind == "cactus":
		# A low stump is left behind: drop the collision and light occluder so it can be walked over.
		stump = true
		for ch in get_children():
			if ch is CollisionObject2D or ch is LightOccluder2D:
				remove_child(ch)
				ch.queue_free()
	if p != null and p.has_method("refresh_nav"):
		var r := _radius() + 24.0
		p.call("refresh_nav", Rect2(global_position - Vector2(r, r), Vector2(r, r) * 2.0))
	defeated.emit(self)
	if stump:
		queue_redraw()
	else:
		queue_free()


func _u(v: Vector2) -> Vector2:
	# Keeps light/shadow direction constant in world space even when the prop is rotated.
	return v.rotated(-rotation)


func _blob(r: float, n: int, jitter: float, rng: RandomNumberGenerator, off: Vector2 = Vector2.ZERO) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var rr := r * (1.0 + rng.randf_range(-jitter, jitter))
		pts.append(off + Vector2(cos(a), sin(a)) * rr)
	return pts


func _outline(pts: PackedVector2Array, col: Color, width: float) -> void:
	var ol := PackedVector2Array(pts)
	ol.append(pts[0])
	draw_polyline(ol, col, width)


func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	match kind:
		"tree":
			_draw_canopy(rng, 56.0, 14, Color("35501a"), Color("4d6b1d"), Color("a3b84c"))
		"bush":
			_draw_canopy(rng, 26.0, 7, Color("3d5a1e"), Color("587a22"), Color("a9bf55"))
		"rock":
			_draw_rock(rng)
		"barrel":
			_draw_barrel()
		"crate":
			_draw_crate()
		"table":
			_draw_table()
		"round_table":
			_draw_round_table()
		"chair":
			_draw_chair()
		"bed":
			_draw_bed()
		"bed_red":  # pulled well up, tidy grey pillow
			_draw_bed({"blanket": Color("a83232"), "pillow": Color("b9bcc2"), "top": -15.0, "fold": 10.0, "creases": 3, "slant": 8.0})
		"bed_blue":  # lower blanket, wider cream pillow turned slightly, long creases
			_draw_bed({"blanket": Color("3e5f9a"), "pillow": Color("d6d2c4"), "top": -9.0, "fold": 7.0, "creases": 4, "slant": -6.0, "pillow_w": 32.0, "pillow_h": 17.0, "pillow_tilt": 0.06})
		"bed_brown":  # thick folded band, small darker pillow, few creases
			_draw_bed({"blanket": Color("7a5230"), "pillow": Color("a89f8c"), "top": -12.0, "fold": 12.0, "creases": 2, "slant": 10.0, "pillow_w": 28.0, "pillow_h": 20.0, "pillow_tilt": -0.05})
		"fireplace_wall":
			_draw_fireplace_wall(rng)
		"desk_empty":
			_draw_desk(false)
		"desk_papers":
			_draw_desk(true)
		"barrel_fallen":
			_draw_barrel_fallen()
		"beer_tap":
			_draw_beer_tap()
		"bench_wood":
			_draw_bench_wood()
		"water_trough":
			_draw_water_trough()
		"bottle_cabinet":
			_draw_bottle_cabinet(rng)
		"crate_slat":
			_draw_crate_slat(false, rng)
		"crate_slat_open":
			_draw_crate_slat(true, rng)
		"book_shelf":
			_draw_book_shelf(rng)
		"table_clear":
			_draw_table_top(Vector2(80, 44))
		"table_small":
			_draw_table_top(Vector2(44, 44))
		"end_table":
			_draw_end_table()
		"candle":
			_draw_candle()
		"bottle":
			_draw_bottle()
		"dynamite":
			_draw_dynamite_prop()
		"cup":
			_draw_cup()
		"plate":
			_draw_plate()
		"chair_small":
			_draw_chair_small()
		"chair_comfy_red":
			_draw_chair_comfy(Color("9a2424"), Color("b73636"), Color("5e1212"))
		"chair_comfy_black":
			_draw_chair_comfy(Color("2c2c32"), Color("45454d"), Color("131316"))
		"stool":
			_draw_stool(false)
		"stool_padded":
			_draw_stool(true)
		"oven":
			_draw_oven()
		"well":
			_draw_well(rng)
		"torch":
			_draw_torch()
		"bench":
			_draw_bench()
		"window":
			_draw_window()
		"locomotive":
			_draw_locomotive()
		"coal_car":
			_draw_coal_car(rng)
		"smoke":
			_draw_smoke(rng)
		"wisp_smoke":
			_draw_wisp_smoke(rng)
		"chimney_smoke":
			_draw_chimney_smoke(rng)
		"cactus":
			if stump:
				_draw_cactus_stump(rng)
			else:
				_draw_cactus(rng)
		"palm":
			_draw_palm(rng)
		"pillar":
			_draw_pillar()
		"broken_pillar":
			_draw_broken_pillar(rng)
		"rubble":
			_draw_rubble(rng)
		"pine":
			_draw_pine(rng)
		"snowdrift":
			_draw_snowdrift(rng)
		"campfire":
			_draw_campfire(rng)
		"boulder_tan":  # one big faceted boulder
			_draw_tan_rock(Vector2.ZERO, 36.0, 7, 1.0, rng)
		"boulder_tan_slab":  # long flat slab
			_draw_tan_rock(Vector2.ZERO, 26.0, 6, 1.6, rng)
		"boulder_tan_cluster":  # a medium rock with two small ones
			_draw_tan_rock(Vector2(16, 14), 11.0, 5, 1.1, rng)
			_draw_tan_rock(Vector2(-22, 12), 9.0, 5, 1.0, rng)
			_draw_tan_rock(Vector2(0, -4), 22.0, 6, 1.15, rng)
		"boulder_tan_water":  # big boulder standing in water
			_draw_water_ring(Vector2.ZERO, 32.0, 1.0, rng)
			_draw_tan_rock(Vector2.ZERO, 32.0, 7, 1.0, rng)
		"boulder_tan_water_slab":  # long slab in water
			_draw_water_ring(Vector2.ZERO, 24.0, 1.6, rng)
			_draw_tan_rock(Vector2.ZERO, 24.0, 6, 1.6, rng)
		"boulder_tan_water_cluster":  # a medium rock and two small ones in water (foam rings drawn first so they merge)
			_draw_water_ring(Vector2(0, -4), 20.0, 1.15, rng)
			_draw_water_ring(Vector2(18, 16), 10.0, 1.1, rng)
			_draw_water_ring(Vector2(-22, 14), 8.0, 1.0, rng)
			_draw_tan_rock(Vector2(18, 16), 10.0, 5, 1.1, rng)
			_draw_tan_rock(Vector2(-22, 14), 8.0, 5, 1.0, rng)
			_draw_tan_rock(Vector2(0, -4), 20.0, 6, 1.15, rng)
		"xp":
			_draw_xp_marker()
		"grave_headstone":  # marker only, centred on the prop
			_draw_grave_marker("headstone", rng, 0.0)
		"grave_cross_stone":
			_draw_grave_marker("cross_stone", rng, 0.0)
		"grave_cross_wood":
			_draw_grave_marker("cross_wood", rng, 0.0)
		"grave_fresh":
			_draw_grave_mound(rng)
		"grave_hole":
			_draw_grave_hole(rng)
		"chimney_stone":
			_draw_chimney_stone(rng)
		"chimney_metal":
			_draw_chimney_metal()
		"stump":
			_draw_stump()
		"fireplace":
			_draw_fireplace(rng)
		"stall":
			_draw_stall()
		"fountain":
			_draw_fountain()
		"lamppost":
			_draw_lamppost()
		"cart":
			_draw_cart()
		"haybale":
			_draw_haybale(rng)
		"hay_pile":
			_draw_hay_pile(rng)
		"dead_tree":
			_draw_dead_tree(rng)
		"reeds":
			_draw_reeds(rng)
		"lilypad":
			_draw_lilypad(rng)
		"mushroom":
			_draw_mushroom(rng)
		"wagon_wheel":
			_draw_wagon_wheel()
		"wagon_hitch":
			_draw_wagon_hitch()
		"wagon_seat":
			_draw_wagon_seat()
		"trunk":
			_draw_trunk()
		"bedroll":
			_draw_bedroll(rng)
		"sacks":
			_draw_sacks(rng)
		"wagon_lantern":
			_draw_wagon_lantern()
		"building_fire":
			_draw_building_fire(rng)
		"small_fire":
			_draw_small_fire(rng)
		"charred_beams":
			_draw_charred_beams(rng)
		"burnt_tree":
			_draw_burnt_tree(rng)
		"burning_barrel":
			_draw_burning_barrel()
		"weapon":
			_draw_weapon_pickup()
		"key":
			_draw_key_pickup()
		"away_point":
			_draw_away_point()
	if locked and not opened:
		_draw_padlock()


func _draw_canopy(rng: RandomNumberGenerator, r: float, clumps: int, base_col: Color, dark: Color, light: Color) -> void:
	draw_colored_polygon(_blob(r * 1.02, 20, 0.04, rng, _u(Vector2(r * 0.2, r * 0.25))), MapData.shadow_color(0.28))
	var base := _blob(r, 22, 0.08, rng)
	draw_colored_polygon(base, base_col)
	for i in clumps:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.2, 0.75) * r
		var cr := rng.randf_range(0.22, 0.38) * r
		var c := Vector2(cos(a), sin(a)) * d
		var col := dark.lerp(light, rng.randf())
		draw_colored_polygon(_blob(cr, 9, 0.15, rng, c), col.darkened(0.3))
		draw_colored_polygon(_blob(cr * 0.8, 9, 0.15, rng, c + _u(Vector2(-cr * 0.12, -cr * 0.18))), col)
	_outline(base, Color(0.08, 0.12, 0.04, 0.8), 2.0)


func _draw_rock(rng: RandomNumberGenerator) -> void:
	var r := 34.0
	draw_colored_polygon(_blob(r * 1.05, 9, 0.1, rng, _u(Vector2(8, 10))), MapData.shadow_color(0.3))
	var base := _blob(r, 9, 0.18, rng)
	draw_colored_polygon(base, Color("6f7370"))
	draw_colored_polygon(_blob(r * 0.72, 9, 0.18, rng, _u(Vector2(-5, -6))), Color("a2a8a2"))
	draw_colored_polygon(_blob(r * 0.4, 7, 0.2, rng, _u(Vector2(-9, -10))), Color("c5cbc4"))
	_outline(base, Color(0.1, 0.11, 0.1, 0.85), 2.0)
	for i in 3:
		var a := rng.randf() * TAU
		var p1 := Vector2(cos(a), sin(a)) * rng.randf_range(2.0, 10.0)
		var p2 := p1 + Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14))
		draw_line(p1, p2, Color(0.15, 0.17, 0.15, 0.7), 1.5)


## One faceted tan sandstone boulder at `c` (radius `r`, `sides` corners, `stretch` widens it along
## local x). Dark base for the shaded sides, a flat lit top facet toward the upper-left, a bright
## edge highlight and a few cracks.
func _draw_tan_rock(c: Vector2, r: float, sides: int, stretch: float, rng: RandomNumberGenerator) -> void:
	var base := PackedVector2Array()
	var a0 := rng.randf() * TAU
	for i in sides:
		var a := a0 + TAU * float(i) / float(sides) + rng.randf_range(-0.25, 0.25)
		var rr := r * rng.randf_range(0.82, 1.08)
		base.append(c + Vector2(cos(a) * rr * stretch, sin(a) * rr))
	var sh := PackedVector2Array()
	for p in base:
		sh.append(p + _u(Vector2(r * 0.22, r * 0.3)))
	draw_colored_polygon(sh, MapData.shadow_color(0.35))
	draw_colored_polygon(base, Color("5e3a22"))
	# Mid facet and lit top facet, pulled toward the upper-left.
	var lit_c := c + _u(Vector2(-r * 0.2, -r * 0.25))
	var mid := PackedVector2Array()
	var top := PackedVector2Array()
	for p in base:
		mid.append(p.lerp(lit_c, 0.18))
		top.append(p.lerp(lit_c, rng.randf_range(0.38, 0.5)))
	draw_colored_polygon(mid, Color("93603b"))
	draw_colored_polygon(top, Color("c28a58"))
	# Facet ridges from the top facet's corners out to the rim.
	for i in sides:
		if rng.randf() < 0.6:
			draw_line(top[i], mid[i], Color(0.3, 0.17, 0.09, 0.7), 1.2)
	# Highlight along the upper-left edges of the top facet.
	for i in sides:
		var p1 := top[i]
		var p2 := top[(i + 1) % sides]
		var nrm := (p2 - p1).orthogonal().normalized()
		if nrm.dot(_u(Vector2(1, 1)).normalized()) > 0.3:  # edge faces the light
			draw_line(p1, p2, Color("e2b27e"), 1.6)
	# Cracks across the top.
	for i in rng.randi_range(1, 2):
		var s := lit_c + Vector2(rng.randf_range(-r, r), rng.randf_range(-r, r)) * 0.25
		var e := s + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() * r * rng.randf_range(0.3, 0.6)
		var m := s.lerp(e, 0.5) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		draw_polyline(PackedVector2Array([s, m, e]), Color(0.28, 0.15, 0.07, 0.8), 1.3)
	_outline(base, Color(0.12, 0.06, 0.03, 0.9), 2.0)


## Water lapping round a rock at `c` (rock radius `r`, `stretch` along local x): faint ripple rings
## further out, a ragged white foam band hugging the rock, a pale wet rim and a few foam flecks.
## Drawn before the rock itself.
func _draw_water_ring(c: Vector2, r: float, stretch: float, rng: RandomNumberGenerator) -> void:
	var ripple_col := Color(0.78, 0.96, 0.92, 0.35)
	for k in 2:
		var rp := _ring_pts(c, r * (1.6 + 0.35 * k), stretch, 0.08, 18, rng)
		rp.append(rp[0])
		draw_polyline(rp, Color(ripple_col, ripple_col.a * (1.0 - 0.45 * k)), 1.5 - 0.4 * k)
	draw_colored_polygon(_ring_pts(c, r * 1.32, stretch, 0.1, 16, rng), Color(0.93, 0.98, 0.96, 0.9))
	draw_colored_polygon(_ring_pts(c, r * 1.14, stretch, 0.06, 14, rng), Color(0.5, 0.78, 0.72, 0.95))
	for i in rng.randi_range(4, 7):
		var a := rng.randf() * TAU
		var d := r * rng.randf_range(1.35, 1.6)
		draw_circle(c + Vector2(cos(a) * d * stretch, sin(a) * d), rng.randf_range(0.8, 1.8), Color(0.93, 0.98, 0.96, 0.8))


## Irregular closed loop of `n` points round `c`: radius `r` (times `stretch` along x), each point
## pushed in or out by up to `jitter` of the radius.
func _ring_pts(c: Vector2, r: float, stretch: float, jitter: float, n: int, rng: RandomNumberGenerator) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var rr := r * (1.0 + rng.randf_range(-jitter, jitter))
		pts.append(c + Vector2(cos(a) * rr * stretch, sin(a) * rr))
	return pts


## Editor view of the XP prop: the blue XP box (as XpDrop draws it) with its amount above it.
## In play-test xp_amount is 0 and an XpDrop is placed instead, so nothing is drawn here.
func _draw_xp_marker() -> void:
	if xp_amount <= 0:
		return
	var s := 6.0
	for i in 3:
		var g := s + 3.0 + float(i) * 2.5
		draw_rect(Rect2(-Vector2(g, g), Vector2(g, g) * 2.0), Color(XpDrop.GLOW, 0.12 - 0.03 * i))
	draw_rect(Rect2(-Vector2(s, s), Vector2(s, s) * 2.0), XpDrop.BOX)
	draw_rect(Rect2(-Vector2(s, s), Vector2(s * 2.0, s * 0.7)), XpDrop.BOX_LIGHT)
	draw_rect(Rect2(-Vector2(1.2, s), Vector2(2.4, s * 2.0)), XpDrop.BOX_LIGHT)
	draw_rect(Rect2(-Vector2(s, s), Vector2(s, s) * 2.0), XpDrop.BOX_DARK, false, 1.2)
	# Amount label, kept upright and unscaled whatever the prop's rotation / scale.
	draw_set_transform(Vector2.ZERO, -rotation, Vector2.ONE / maxf(scale.x, 0.01))
	var font := ThemeDB.fallback_font
	var text := "%d XP" % xp_amount
	var fs := 12
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(font, Vector2(-w * 0.5, -12), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.85))
	draw_string(font, Vector2(-w * 0.5, -12), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, XpDrop.BOX_LIGHT)
	draw_set_transform(Vector2.ZERO)


# ---------------------------------------------------------------- graves
# Graves run along local Y with the head (marker) toward -Y. Rotate the prop to turn them.

## A raw, freshly dug heap of dark earth and clods over a grave.
func _draw_grave_mound(rng: RandomNumberGenerator) -> void:
	var c := Vector2(0, 6)
	var base := _ring_pts(c, 26.0, 0.52, 0.06, 18, rng)
	var sh := PackedVector2Array()
	for p in base:
		sh.append(p + _u(Vector2(3, 4)))
	draw_colored_polygon(sh, MapData.shadow_color(0.3))
	draw_colored_polygon(base, Color("3e2818"))
	draw_colored_polygon(_ring_pts(c + _u(Vector2(-1.5, -2)), 22.0, 0.5, 0.08, 16, rng), Color("5c3d24"))
	draw_colored_polygon(_ring_pts(c + _u(Vector2(-3, -4)), 15.0, 0.45, 0.12, 12, rng), Color("7a5534"))
	# Clods and loose stones.
	for i in 16:
		var p := c + Vector2(rng.randf_range(-10, 10), rng.randf_range(-22, 22))
		var rr := rng.randf_range(1.2, 2.8)
		draw_circle(p + _u(Vector2(0.8, 1.0)), rr, Color(0.12, 0.07, 0.04, 0.8))
		draw_circle(p, rr, Color("6e4b2e").lightened(rng.randf_range(0.0, 0.25)))
	_outline(base, Color(0.1, 0.06, 0.03, 0.85), 1.5)


## Grave marker seen straight from above: "headstone" (an upright slab on a plinth), "cross_stone"
## or "cross_wood". From overhead these are mostly thin rectangles; their height shows in the long
## drop shadow. Centred on (0, `y`), the slab's face points toward +Y (the grave).
func _draw_grave_marker(style: String, rng: RandomNumberGenerator, y: float) -> void:
	var tilt := rng.randf_range(-0.12, 0.12) if style == "cross_wood" else rng.randf_range(-0.04, 0.04)
	draw_set_transform(Vector2(0, y), tilt, Vector2.ONE)
	var shadow_off := _u(Vector2(7, 10)).rotated(-tilt)
	var edge := Color(0.12, 0.12, 0.12, 0.95)
	var face := Color("8f8d86")
	var hi := Color("bdbbb2")
	var rects: Array = []  # Rect2s that make up the marker's top, lowest first
	if style == "headstone":
		rects = [Rect2(-14, -5, 28, 10), Rect2(-12, -3, 24, 6)]  # plinth, slab
	elif style == "cross_stone":
		rects = [Rect2(-10, -2.5, 20, 5), Rect2(-3, -3, 6, 6)]  # arms, top of the upright
	else:
		face = Color("7a5534")
		hi = Color("a07850")
		edge = Color(0.12, 0.07, 0.03, 0.95)
		rects = [Rect2(-9, -2, 18, 4), Rect2(-2.2, -2.2, 4.4, 4.4)]
	# Long shadow: the outline swept from the foot out to the tip, so it reads as something tall.
	for k in 5:
		var o := shadow_off * (float(k) / 4.0)
		for r: Rect2 in rects:
			draw_rect(Rect2(r.position + o, r.size), MapData.shadow_color(0.09))
	for r: Rect2 in rects:
		draw_rect(r.grow(1.0), edge)
	if style == "headstone":
		var plinth: Rect2 = rects[0]
		var slab: Rect2 = rects[1]
		draw_rect(plinth, Color("6c6a64"))
		draw_rect(slab.grow(1.0), edge)
		draw_rect(slab, face)
		# Rounded top: lit toward the back (-Y), shaded toward the front.
		draw_rect(Rect2(slab.position, Vector2(slab.size.x, 2.0)), hi)
		draw_rect(Rect2(slab.position + Vector2(0, slab.size.y - 1.5), Vector2(slab.size.x, 1.5)), face.darkened(0.25))
		for i in 4:  # moss / weathering
			draw_circle(Vector2(rng.randf_range(-10, 10), rng.randf_range(-2, 2)), rng.randf_range(0.5, 1.0), Color(0.4, 0.45, 0.3, 0.6))
	else:
		var arms: Rect2 = rects[0]
		var post: Rect2 = rects[1]
		draw_rect(arms, face)
		draw_rect(Rect2(arms.position, Vector2(arms.size.x, 1.2)), hi)
		draw_rect(post.grow(0.6), edge)
		draw_rect(post, face.lightened(0.12))  # the upright's top is the highest point
		draw_rect(Rect2(post.position, Vector2(post.size.x, 1.2)), hi)
		if style == "cross_wood":
			draw_line(Vector2(arms.position.x + 1.5, 0.6), Vector2(post.position.x - 1.0, 0.6), Color(0.3, 0.18, 0.08, 0.6), 0.8)  # grain
			draw_circle(Vector2.ZERO, 0.9, Color(0.15, 0.15, 0.17))  # nail
	draw_set_transform(Vector2.ZERO)


## An open, empty grave: a dark pit with straight-cut walls and the dug-out earth heaped beside it.
func _draw_grave_hole(rng: RandomNumberGenerator) -> void:
	var pit := Rect2(-12, -24, 24, 50)
	# Spoil heap along the +X side.
	var heap_c := Vector2(24, 2)
	var heap := _ring_pts(heap_c, 24.0, 0.48, 0.12, 16, rng)
	var hs := PackedVector2Array()
	for p in heap:
		hs.append(p + _u(Vector2(3, 4)))
	draw_colored_polygon(hs, MapData.shadow_color(0.3))
	draw_colored_polygon(heap, Color("3e2818"))
	draw_colored_polygon(_ring_pts(heap_c + _u(Vector2(-2, -2)), 19.0, 0.44, 0.12, 14, rng), Color("5c3d24"))
	draw_colored_polygon(_ring_pts(heap_c + _u(Vector2(-3, -4)), 12.0, 0.42, 0.15, 10, rng), Color("7a5534"))
	for i in 10:
		var p := heap_c + Vector2(rng.randf_range(-8, 8), rng.randf_range(-18, 18))
		draw_circle(p, rng.randf_range(1.0, 2.4), Color("6e4b2e").lightened(rng.randf_range(0.0, 0.25)))
	_outline(heap, Color(0.1, 0.06, 0.03, 0.85), 1.5)
	# Trampled, scuffed earth round the pit.
	draw_rect(pit.grow(4.0), Color("4a3320"))
	for i in 10:
		draw_circle(Vector2(rng.randf_range(pit.position.x - 4, pit.end.x + 4), rng.randf_range(pit.position.y - 4, pit.end.y + 4)),
				rng.randf_range(0.8, 1.8), Color("6a4a2c"))
	# The pit: near walls lit, far walls in shadow, a black floor.
	draw_rect(pit, Color("140d07"))
	draw_colored_polygon(PackedVector2Array([pit.position, Vector2(pit.end.x, pit.position.y),
			Vector2(pit.end.x - 5, pit.position.y + 6), pit.position + Vector2(5, 6)]), Color("3a2716"))  # head wall
	draw_colored_polygon(PackedVector2Array([pit.position, pit.position + Vector2(5, 6),
			Vector2(pit.position.x + 5, pit.end.y - 6), Vector2(pit.position.x, pit.end.y)]), Color("2c1d10"))  # left wall
	draw_rect(Rect2(pit.position + Vector2(5, 6), pit.size - Vector2(10, 12)), Color("0b0704"))
	draw_rect(pit, Color(0.08, 0.05, 0.02, 0.95), false, 1.5)
	draw_rect(pit.grow(4.0), Color(0.1, 0.06, 0.03, 0.6), false, 1.0)


func _draw_barrel() -> void:
	draw_circle(_u(Vector2(3, 4)), 14.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 14.0, Color("5a3a1e"))
	draw_circle(Vector2.ZERO, 11.0, Color("7a5530"))
	draw_arc(Vector2.ZERO, 12.5, 0.0, TAU, 24, Color("2d2d2d"), 1.5)
	draw_arc(Vector2.ZERO, 7.0, 0.0, TAU, 20, Color(0.2, 0.12, 0.05, 0.8), 1.5)
	draw_line(Vector2(-10, 0), Vector2(10, 0), Color(0.25, 0.15, 0.07, 0.6), 1.0)
	if opened:
		# Lid off: dark empty inside (or full of water).
		draw_circle(Vector2.ZERO, 10.0, Color("2a1a0c"))
		if water_inside:
			draw_circle(Vector2.ZERO, 8.5, Color(0.2, 0.5, 0.68, 0.95))
			draw_arc(Vector2(-2, -1), 3.5, 0.2, 2.6, 8, Color(1, 1, 1, 0.5), 1.0)
		draw_arc(Vector2.ZERO, 10.0, 0.0, TAU, 20, Color("1a1008"), 1.5)
	if hp > 0 and hp < max_hp():  # splintered once hit
		var dmg := 1.0 - float(hp) / BARREL_HP
		for i in int(ceil(dmg * 4.0)):
			var a := 0.7 + i * 1.6
			draw_line(Vector2(cos(a), sin(a)) * 4.0, Vector2(cos(a + 0.3), sin(a + 0.3)) * 12.0, Color(0.15, 0.08, 0.03, 0.9), 1.2)
	if _hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 14.0, Color(1, 0.9, 0.6, _hit_flash * 3.0))


## A barrel lying on its side along X, with a brass tap in the +X end. Rotate it to face the room.
func _draw_beer_tap() -> void:
	var brass := Color("c9a227")
	var brass_dark := Color("7a6112")
	var half_len := 17.0
	var ends := 9.5
	var mid := 12.5
	var steps := 12
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in steps + 1:
		var x := -half_len + 2.0 * half_len * float(i) / float(steps)
		var h := ends + (mid - ends) * cos(x / half_len * PI * 0.5)
		top.append(Vector2(x, -h))
		bottom.append(Vector2(x, h))
	var outline := PackedVector2Array(top)
	for i in range(steps, -1, -1):
		outline.append(bottom[i])
	var shadow := PackedVector2Array()
	for p in outline:
		shadow.append(p + _u(Vector2(3, 4)))
	draw_colored_polygon(shadow, MapData.shadow_color(0.3))
	# Tap sticking out of the end, drawn first so the barrel overlaps its root.
	draw_rect(Rect2(half_len - 2.0, -2.0, 9.0, 4.0), brass)
	draw_rect(Rect2(half_len - 2.0, -2.0, 9.0, 4.0), brass_dark, false, 1.0)
	draw_rect(Rect2(half_len + 5.0, -3.5, 2.5, 7.0), brass_dark)  # spout lip
	draw_line(Vector2(half_len + 2.0, 0.0), Vector2(half_len + 0.5, -6.5), Color("3a2412"), 2.0)  # handle
	draw_circle(Vector2(half_len + 0.3, -7.0), 1.6, Color("5a3a1e"))
	# Barrel body: staves following the bulge, a highlight and a dark lower edge.
	draw_colored_polygon(outline, Color("8a5a2e"))
	for r in [-0.66, -0.33, 0.0, 0.33, 0.66]:
		var pts := PackedVector2Array()
		for i in steps + 1:
			pts.append(Vector2(top[i].x, bottom[i].y * r))
		draw_polyline(pts, Color("5a3a1c"), 1.0)
	var hl := PackedVector2Array()
	for i in steps + 1:
		hl.append(Vector2(top[i].x, bottom[i].y * -0.5))
	draw_polyline(hl, Color(1, 0.85, 0.6, 0.18), 2.5)
	draw_polyline(bottom, Color(0.1, 0.05, 0.02, 0.35), 2.5)
	# Iron hoops near each end, then the outline and the tapped end.
	for hx in [-10.0, 10.0]:
		var h := ends + (mid - ends) * cos(hx / half_len * PI * 0.5)
		draw_line(Vector2(hx, -h), Vector2(hx, h), Color("2d2d2d"), 1.8)
	var closed := PackedVector2Array(outline)
	closed.append(outline[0])
	draw_polyline(closed, Color("2b1a0b"), 1.5)
	draw_line(Vector2(half_len, -ends + 1.0), Vector2(half_len, ends - 1.0), Color("3a2410"), 2.0)
	draw_circle(Vector2(half_len - 0.5, 0.0), 1.6, brass)  # tap root
	if _hit_flash > 0.0:
		draw_colored_polygon(outline, Color(1, 0.9, 0.6, _hit_flash * 3.0))


func _draw_crate() -> void:
	draw_rect(Rect2(Vector2(-16, -16) + _u(Vector2(3, 4)), Vector2(32, 32)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-16, -16, 32, 32), Color("7a5530"))
	draw_rect(Rect2(-16, -16, 32, 32), Color("2b1a0b"), false, 2.0)
	if _hit_flash > 0.0:
		draw_rect(Rect2(-16, -16, 32, 32), Color(1, 0.9, 0.6, _hit_flash * 3.0))
	if hp > 0 and hp < max_hp():  # split boards once hit
		var dmg := 1.0 - float(hp) / max_hp()
		for i in int(ceil(dmg * 4.0)):
			var y := -10.0 + i * 6.5
			draw_line(Vector2(-14, y), Vector2(-2 + i * 3, y + 4), Color(0.12, 0.07, 0.02, 0.9), 1.2)
	if opened:
		# Lid off: dark empty inside, lid propped against one side.
		draw_rect(Rect2(-13, -13, 26, 26), Color("2a1a0c"))
		_draw_water_fill(Rect2(-13, -13, 26, 26))
		draw_rect(Rect2(-13, -13, 26, 26), Color("1a1008"), false, 1.5)
		draw_set_transform(Vector2(13, -20), 0.35, Vector2.ONE)
		draw_rect(Rect2(-14, -4, 28, 8), Color("8a6034"))
		draw_rect(Rect2(-14, -4, 28, 8), Color("2b1a0b"), false, 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	draw_rect(Rect2(-11, -11, 22, 22), Color("5e4023"), false, 2.0)
	draw_line(Vector2(-11, -11), Vector2(11, 11), Color("5e4023"), 2.0)
	draw_line(Vector2(11, -11), Vector2(-11, 11), Color("5e4023"), 2.0)


## Bookshelf from above, back (-Y) against the wall: a dark wooden frame with a shelf full of
## books standing in a row (their tops show as colored slabs of varying height), a few leaning.
func _draw_book_shelf(rng: RandomNumberGenerator) -> void:
	var edge := Color("2b1a0b")
	var r := Rect2(-44, -11, 88, 22)
	draw_rect(Rect2(r.position + _u(Vector2(4, 5)), r.size), MapData.shadow_color(0.3))
	draw_rect(r, Color("4d321a"))
	draw_rect(Rect2(-41, -8, 82, 16), Color("2e1c0c"))  # shelf interior
	draw_rect(Rect2(-41, 5, 82, 3), Color("6a4526"))  # front lip
	var cols := [Color("7a2a2a"), Color("2f4a6e"), Color("3f5f33"), Color("8a6a2c"), Color("5a3a6a"), Color("6a4526"), Color("a8a08a")]
	var x := -39.0
	while x < 37.0:
		var w := rng.randf_range(3.0, 5.5)
		if x + w > 39.0:
			break
		var h := rng.randf_range(9.0, 13.0)
		var col: Color = cols[rng.randi() % cols.size()]
		var lean := rng.randf() < 0.15
		if lean:
			draw_set_transform(Vector2(x + w * 0.5, -7.0 + h * 0.5), rng.randf_range(-0.2, 0.2), Vector2.ONE)
		else:
			draw_set_transform(Vector2(x + w * 0.5, -7.0 + h * 0.5), 0.0, Vector2.ONE)
		var b := Rect2(-w * 0.5, -h * 0.5, w, h)
		draw_rect(b, col)
		draw_rect(Rect2(b.position.x, b.position.y, w, 1.5), col.lightened(0.3))  # lit top edge
		draw_rect(b, col.darkened(0.6), false, 0.7)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		x += w + rng.randf_range(0.0, 0.8)
	draw_rect(r, edge, false, 2.0)
	for px in [-44.0, 0.0, 44.0]:  # side and middle uprights
		draw_rect(Rect2(px - 2.0, -11, 4, 22), Color("4d321a"))
		draw_rect(Rect2(px - 2.0, -11, 4, 22), edge, false, 1.0)


## Decorative slatted crate from above. Closed: lid planks with two iron straps and nails.
## Open: lid off, straw and bottle tops showing inside, the lid planks leaning against one side.
func _draw_crate_slat(open: bool, rng: RandomNumberGenerator) -> void:
	var edge := Color("2b1a0b")
	var r := Rect2(-16, -16, 32, 32)
	draw_rect(Rect2(r.position + _u(Vector2(3, 4)), r.size), MapData.shadow_color(0.3))
	draw_rect(r, Color("6a4526"))
	if not open:
		for i in 4:  # lid planks, alternating tone
			var p := Rect2(-16, -16 + float(i) * 8.0, 32, 8)
			draw_rect(p, Color("86602f") if i % 2 == 0 else Color("77532a"))
			draw_line(p.position, p.position + Vector2(32, 0), Color("3b2410"), 1.0)
			draw_line(p.position + Vector2(3, 3), p.position + Vector2(12 + float(i) * 3.0, 3), Color(0.2, 0.1, 0.03, 0.35), 0.8)  # grain
		for x in [-10.0, 10.0]:  # iron straps with nails
			draw_rect(Rect2(x - 2.0, -16, 4, 32), Color("3a3a40"))
			for y in [-11.0, 0.0, 11.0]:
				draw_circle(Vector2(x, y), 0.9, Color("a0a0a8"))
		draw_rect(r, edge, false, 2.0)
		return
	draw_rect(r, edge, false, 2.0)
	var inner := Rect2(-13, -13, 26, 26)
	draw_rect(inner, Color("2a1a0c"))
	draw_rect(inner, Color("b89a52"))  # straw packing
	for i in 7:
		var a := Vector2(rng.randf_range(-12, 12), rng.randf_range(-12, 12))
		draw_line(a, a + Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5)), Color("8c7236"), 1.0)
	var glass := [Color("2f6b3c"), Color("5a3416"), Color("3a5a78")]
	var k := 0
	for gx in [-7.0, 7.0]:
		for gy in [-7.0, 7.0]:
			var c := Vector2(gx, gy) + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			var col: Color = glass[k % glass.size()]
			k += 1
			draw_circle(c + _u(Vector2(1, 1.4)), 4.4, MapData.shadow_color(0.35))
			draw_circle(c, 4.4, col)
			draw_circle(c, 4.4, col.darkened(0.6), false, 1.0)
			draw_circle(c, 2.0, col.darkened(0.5))
			draw_circle(c + Vector2(-1.4, -1.4), 0.8, Color(1, 1, 1, 0.5))
	draw_rect(Rect2(-13, -13, 26, 5), Color(0, 0, 0, 0.25))  # inner shadow under the back rim
	draw_rect(inner, Color("1a1008"), false, 1.2)
	draw_set_transform(Vector2(12, -21), 0.3, Vector2.ONE)  # lid propped on the back edge
	draw_rect(Rect2(-14, -4, 28, 8), Color("86602f"))
	draw_line(Vector2(-14, 0), Vector2(14, 0), Color("3b2410"), 1.0)
	draw_rect(Rect2(-14, -4, 28, 8), edge, false, 1.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Plank-top furniture in the hand-painted tavern style: warm boards running along the long side,
## grain streaks and knots, dark seams, a bevelled darker rim, light on the top edge and shade on
## the bottom, and nailed cross battens near the ends of long tops. `r` is the top in local space.
func _draw_wood_top(r: Rect2, battens: bool = true) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v ^ 0x5eed
	var rim := Color("4a2a12")
	var edge := Color("1e1006")
	var base := Color("a2652f")
	draw_rect(Rect2(r.position + _u(Vector2(5, 7)), r.size), MapData.shadow_color(0.32))
	draw_rect(r, rim)
	var top := r.grow(-3.0)
	var along_x := top.size.x >= top.size.y  # boards run along the long side
	var across := top.size.y if along_x else top.size.x
	var length := top.size.x if along_x else top.size.y
	var n := maxi(int(round(across / 9.0)), 2)
	var pw := across / float(n)
	for i in n:
		var tone := base.lightened(rng.randf_range(-0.06, 0.1)).darkened(rng.randf_range(0.0, 0.12))
		var pr := Rect2(top.position + Vector2(0, pw * i), Vector2(length, pw)) if along_x \
				else Rect2(top.position + Vector2(pw * i, 0), Vector2(pw, length))
		draw_rect(pr, tone)
		# Grain: thin darker streaks along the board, broken into lengths.
		for g in 3:
			var off := rng.randf_range(0.2, 0.8) * pw
			var s0 := rng.randf_range(0.0, 0.3) * length
			var s1 := s0 + rng.randf_range(0.4, 0.7) * length
			var gc := Color(tone.darkened(0.28), 0.7)
			if along_x:
				draw_line(Vector2(top.position.x + s0, pr.position.y + off), Vector2(top.position.x + minf(s1, length), pr.position.y + off + rng.randf_range(-0.8, 0.8)), gc, 0.8)
			else:
				draw_line(Vector2(pr.position.x + off, top.position.y + s0), Vector2(pr.position.x + off + rng.randf_range(-0.8, 0.8), top.position.y + minf(s1, length)), gc, 0.8)
		# The odd knot.
		if rng.randf() < 0.35:
			var k := rng.randf_range(0.15, 0.85) * length
			var kp := Vector2(top.position.x + k, pr.get_center().y) if along_x else Vector2(pr.get_center().x, top.position.y + k)
			draw_circle(kp, 1.8, tone.darkened(0.4))
			draw_arc(kp, 3.0, 0.0, TAU, 10, Color(tone.darkened(0.3), 0.6), 0.7)
		# Light along the board's upper edge, a dark seam below it.
		if along_x:
			draw_line(pr.position + Vector2(0, 0.6), pr.position + Vector2(length, 0.6), Color(1.0, 0.8, 0.55, 0.22), 1.0)
			if i > 0:
				draw_line(pr.position, pr.position + Vector2(length, 0), Color("3a200c"), 1.2)
		else:
			draw_line(pr.position + Vector2(0.6, 0), pr.position + Vector2(0.6, length), Color(1.0, 0.8, 0.55, 0.22), 1.0)
			if i > 0:
				draw_line(pr.position, pr.position + Vector2(0, length), Color("3a200c"), 1.2)
	# Cross battens with nail heads near both ends of a long top.
	if battens and length >= 56.0:
		for f in [0.14, 0.86]:
			var bw := 4.0
			var c: float = length * float(f)
			var br := Rect2(Vector2(top.position.x + c - bw * 0.5, top.position.y), Vector2(bw, top.size.y)) if along_x \
					else Rect2(Vector2(top.position.x, top.position.y + c - bw * 0.5), Vector2(top.size.x, bw))
			draw_rect(br, Color("6e4220"))
			draw_rect(br, Color("3a200c"), false, 0.8)
			for i in n:
				var np := Vector2(br.get_center().x, top.position.y + pw * (i + 0.5)) if along_x \
						else Vector2(top.position.x + pw * (i + 0.5), br.get_center().y)
				draw_circle(np, 0.9, Color("2a2622"))
	# Bevelled rim: light on the top and left, shade on the bottom and right, then the outline.
	draw_line(r.position + Vector2(1.5, 1.5), Vector2(r.end.x - 1.5, r.position.y + 1.5), Color(0.95, 0.7, 0.42, 0.45), 1.5)
	draw_line(r.position + Vector2(1.5, 1.5), Vector2(r.position.x + 1.5, r.end.y - 1.5), Color(0.95, 0.7, 0.42, 0.3), 1.5)
	draw_line(Vector2(r.position.x + 1.5, r.end.y - 1.5), r.end - Vector2(1.5, 1.5), Color(0, 0, 0, 0.35), 2.0)
	draw_line(Vector2(r.end.x - 1.5, r.position.y + 1.5), r.end - Vector2(1.5, 1.5), Color(0, 0, 0, 0.3), 2.0)
	draw_rect(top, Color(0, 0, 0, 0.25), false, 1.0)
	draw_rect(r, edge, false, 2.0)


func _draw_table() -> void:
	_draw_wood_top(Rect2(-40, -22, 80, 44))
	for x in [-26.0, -8.0, 10.0, 26.0]:
		draw_circle(Vector2(x, -8.0), 5.0, Color("d9d2c0"))
		draw_circle(Vector2(x + 2.0, 9.0), 4.0, Color("b8453a"))


func _draw_round_table() -> void:
	# Same tavern plank top as the square tables, cut to a circle: boards as chords of the disc.
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v ^ 0x5eed
	draw_circle(_u(Vector2(5, 7)), 36.0, MapData.shadow_color(0.32))
	draw_circle(Vector2.ZERO, 36.0, Color("4a2a12"))  # rim
	var rad := 33.0
	var boards := 7
	var bw := rad * 2.0 / float(boards)
	for i in boards:
		var y0 := -rad + bw * float(i)
		var y1 := y0 + bw
		var tone := Color("a2652f").lightened(rng.randf_range(-0.06, 0.1)).darkened(rng.randf_range(0.0, 0.12))
		var strip := PackedVector2Array()
		for k in 9:  # left arc edge, top to bottom
			var y := lerpf(y0, y1, float(k) / 8.0)
			strip.append(Vector2(-sqrt(maxf(rad * rad - y * y, 0.0)), y))
		for k in range(8, -1, -1):  # right arc edge, bottom to top
			var y := lerpf(y0, y1, float(k) / 8.0)
			strip.append(Vector2(sqrt(maxf(rad * rad - y * y, 0.0)), y))
		draw_colored_polygon(strip, tone)
		var ym := (y0 + y1) * 0.5
		var half := sqrt(maxf(rad * rad - ym * ym, 0.0))
		for g in 2:  # grain
			var gy := lerpf(y0, y1, rng.randf_range(0.25, 0.75))
			draw_line(Vector2(-half * rng.randf_range(0.5, 0.9), gy), Vector2(half * rng.randf_range(0.3, 0.9), gy), Color(tone.darkened(0.28), 0.7), 0.8)
		if i > 0:
			var hw := sqrt(maxf(rad * rad - y0 * y0, 0.0))
			draw_line(Vector2(-hw, y0), Vector2(hw, y0), Color("3a200c"), 1.2)  # seam
	draw_arc(Vector2.ZERO, 34.5, PI * 1.0, PI * 1.5, 16, Color(0.95, 0.7, 0.42, 0.45), 1.5)  # rim light, top left
	draw_arc(Vector2.ZERO, 34.5, 0.0, PI * 0.5, 16, Color(0, 0, 0, 0.35), 2.0)  # rim shade, bottom right
	draw_arc(Vector2.ZERO, 36.0, 0.0, TAU, 40, Color("1e1006"), 2.0)
	# A poker hand (two fanned cards) in front of each of four seats, facing the middle.
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.4
		var spot := Vector2(cos(a), sin(a)) * 22.0
		for k in 2:
			var fan := (float(k) - 0.5) * 0.45
			draw_set_transform(spot, a + PI * 0.5 + fan, Vector2.ONE)
			var card := Rect2(-4.0, -5.5, 8.0, 11.0)
			draw_rect(Rect2(card.position + Vector2(0.8, 1.2), card.size), Color(0, 0, 0, 0.25))
			draw_rect(card, Color("f2ecdc"))
			draw_rect(card, Color("2b1a0b"), false, 1.0)
			var pip := Color("b8302a") if (i + k) % 2 == 0 else Color("1c1c1e")
			draw_circle(Vector2(0, -0.5), 1.6, pip)
			draw_circle(Vector2(-2.4, -3.8), 0.8, pip)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Cash heaped in the middle: a few green notes with a band, and some coins.
	for j in 3:
		draw_set_transform(Vector2(float(j) * 0.8, float(j) * -0.8), -0.5 + float(j) * 0.55, Vector2.ONE)
		var note := Rect2(-8.0, -4.0, 16.0, 8.0)
		draw_rect(note, Color("5f9a5a") if j % 2 == 0 else Color("4f8a50"))
		draw_rect(note, Color("1f3a20"), false, 1.0)
		draw_rect(Rect2(-1.5, -4.0, 3.0, 8.0), Color("d8d2a0", 0.8))  # paper band
		draw_circle(Vector2.ZERO, 1.4, Color("1f3a20", 0.7))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for cp in [Vector2(7, 5), Vector2(9.5, 3), Vector2(-8, 6)]:
		draw_circle(cp, 2.4, Color("d8b04a"))
		draw_arc(cp, 2.4, 0.0, TAU, 10, Color("6a4a10"), 0.8)


## Top-down wooden chair: square seat with plank lines, backrest along the -Y edge.
func _draw_chair() -> void:
	draw_rect(Rect2(Vector2(-11, -11) + _u(Vector2(3, 4)), Vector2(22, 22)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-10, -7, 20, 17), Color("8a6034"))
	for y in [-2.0, 3.0]:
		draw_line(Vector2(-10, y), Vector2(10, y), Color("5e4023"), 1.0)
	draw_rect(Rect2(-10, -7, 20, 17), Color("2b1a0b"), false, 1.5)
	# Backrest: a darker rail with a post at each corner.
	draw_rect(Rect2(-11, -11, 22, 5), Color("5e4023"))
	draw_rect(Rect2(-11, -11, 22, 5), Color("2b1a0b"), false, 1.5)
	draw_circle(Vector2(-9, -8.5), 1.8, Color("2b1a0b"))
	draw_circle(Vector2(9, -8.5), 1.8, Color("2b1a0b"))


## Upholstered armchair from above, backrest toward -Y: a thick padded back, two rolled arms and
## a cushioned seat, in the given fabric colors (main, lighter highlight, dark shade/outline).
func _draw_chair_comfy(main: Color, light: Color, dark: Color) -> void:
	draw_rect(Rect2(Vector2(-15, -15) + _u(Vector2(3, 4)), Vector2(30, 30)), MapData.shadow_color(0.3))
	# Body (arms and back share one block), then the parts on top.
	draw_rect(Rect2(-15, -15, 30, 30), main)
	draw_rect(Rect2(-15, -15, 30, 30), dark, false, 1.8)
	# Backrest: thick padded band along the back edge with a button-tufted look.
	draw_rect(Rect2(-14, -14, 28, 9), light.darkened(0.1))
	draw_rect(Rect2(-14, -14, 28, 9), dark, false, 1.2)
	for x in [-7.0, 0.0, 7.0]:
		draw_circle(Vector2(x, -9.5), 1.0, dark)
	# Arms: rolled sides, a highlight along each.
	for sx in [-1.0, 1.0]:
		var ax: float = -14.0 if sx < 0.0 else 9.0
		draw_rect(Rect2(ax, -5, 5, 19), main.darkened(0.12))
		draw_rect(Rect2(ax, -5, 5, 19), dark, false, 1.2)
		draw_line(Vector2(ax + 2.5, -3), Vector2(ax + 2.5, 12), Color(1, 1, 1, 0.12), 1.0)
	# Seat cushion between the arms.
	draw_rect(Rect2(-8.5, -4, 17, 17), light)
	draw_rect(Rect2(-8.5, -4, 17, 17), dark, false, 1.2)
	draw_line(Vector2(-6, -1), Vector2(6, -1), Color(1, 1, 1, 0.18), 1.5)


## Rectangular cast-iron oven from above, long side along X: a dark body with a grey top plate,
## a round lid and a damper, a door handle on the front (+Y), and a chimney pipe leaving the
## back (-Y) long side.
func _draw_oven() -> void:
	var edge := Color("14161a")
	var body := Rect2(-28, -17, 56, 34)
	draw_rect(Rect2(body.position + _u(Vector2(3, 4)), body.size), MapData.shadow_color(0.3))
	# Chimney pipe out of the back: drawn first so the body overlaps its base.
	draw_rect(Rect2(Vector2(-17, -36) + _u(Vector2(3, 4)), Vector2(10, 20)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-17, -36, 10, 20), Color("3a3f46"))
	draw_rect(Rect2(-17, -36, 3, 20), Color("5a6169"))  # lit side of the pipe
	draw_rect(Rect2(-17, -36, 10, 20), edge, false, 1.2)
	draw_rect(Rect2(-18.5, -26, 13, 3), Color("2c3036"))  # joint collar
	draw_rect(Rect2(-18.5, -26, 13, 3), edge, false, 1.0)
	draw_rect(Rect2(-18.5, -38, 13, 3), Color("2c3036"))  # flange where it meets the wall
	draw_rect(Rect2(-18.5, -38, 13, 3), edge, false, 1.0)
	# Body and top plate.
	draw_rect(body, Color("2c3036"))
	draw_rect(body.grow(-2.5), Color("4b5159"))
	draw_rect(Rect2(-25.5, -14.5, 51, 3), Color(1, 1, 1, 0.07))  # highlight along the back
	draw_rect(body.grow(-5.0), Color("33383e"), false, 1.2)  # plate groove
	# Round lid over the firebox (left, under the pipe) and a damper plate to the right.
	draw_circle(Vector2(-12, -1), 9.0, Color("575e67"))
	draw_circle(Vector2(-12, -1), 9.0, edge, false, 1.2)
	draw_circle(Vector2(-12, -1), 3.0, Color("2e3237"))
	draw_circle(Vector2(-12, -1), 3.0, edge, false, 1.0)
	draw_circle(Vector2(10, -1), 6.0, Color("3a3f46"))
	draw_circle(Vector2(10, -1), 6.0, edge, false, 1.2)
	draw_circle(Vector2(10, -1), 2.4, Color("1d2025"))
	# Door handle on the front edge and corner rivets.
	draw_rect(Rect2(-6, 11, 12, 3), Color("8b8f95"))
	draw_rect(Rect2(-6, 11, 12, 3), edge, false, 1.0)
	for p in [Vector2(-22, -11), Vector2(22, -11), Vector2(-22, 11), Vector2(22, 11)]:
		draw_circle(p, 1.2, Color("20242a"))
	draw_rect(body, edge, false, 1.8)


## Tavern fireplace against a wall (back toward -Y): a chimney breast of fitted stones, an open
## firebox with burning logs and glowing coals, and a half-round flagstone hearth in front of it.
func _draw_fireplace_wall(rng: RandomNumberGenerator) -> void:
	var t := Time.get_ticks_msec() / 1000.0 + float(seed_v) * 1.7
	var pulse := 1.0 + 0.08 * sin(t * 9.0) + 0.05 * sin(t * 17.0)
	var mortar := Color("2a2622")
	var edge := Color("141210")
	# Firelight spilling onto the floor in front.
	draw_circle(Vector2(0, 6), 46.0 * pulse, Color(1.0, 0.5, 0.15, 0.06))
	# Hearth apron: half-round flagstones in front of the firebox.
	var apron := PackedVector2Array()
	for i in 17:
		var a := PI * float(i) / 16.0
		apron.append(Vector2(cos(a) * 36.0, -4.0 + sin(a) * 26.0))
	draw_colored_polygon(apron, mortar)
	for i in 6:
		var a0 := PI * float(i) / 6.0
		var a1 := PI * float(i + 1) / 6.0
		var stone := PackedVector2Array()
		for k in 4:
			var a := lerpf(a0, a1, float(k) / 3.0)
			stone.append(Vector2(cos(a) * 34.0, -4.0 + sin(a) * 24.0))
		for k in range(3, -1, -1):
			var a := lerpf(a0, a1, float(k) / 3.0)
			stone.append(Vector2(cos(a) * 14.0, -4.0 + sin(a) * 9.0))
		var shade := Color("6e6a62").darkened(rng.randf() * 0.25)
		draw_colored_polygon(_shrink(stone, 1.2), shade)
	draw_polyline(apron, edge, 1.5)
	# Chimney breast: a stone block against the wall.
	var body := Rect2(-42, -37, 84, 34)
	draw_rect(Rect2(body.position + _u(Vector2(5, 7)), body.size), MapData.shadow_color(0.35))
	draw_rect(body, mortar)
	# Courses of stones, offset row to row.
	var rows := 3
	for r in rows:
		var y0 := body.position.y + 1.5 + float(r) * (body.size.y - 3.0) / float(rows)
		var hgt := (body.size.y - 3.0) / float(rows) - 1.5
		var x := body.position.x + 1.5 - (7.0 if r % 2 == 1 else 0.0)
		while x < body.end.x - 1.5:
			var wdt := rng.randf_range(11.0, 18.0)
			var x0 := maxf(x, body.position.x + 1.5)
			var x1 := minf(x + wdt, body.end.x - 1.5)
			if x1 - x0 > 2.0:
				draw_rect(Rect2(x0, y0, x1 - x0, hgt), Color("7c776e").darkened(rng.randf() * 0.3))
			x += wdt + 1.5
	draw_rect(body, edge, false, 2.0)
	# Firebox: a dark recess in the front of the breast, open toward +Y.
	var box := Rect2(-24, -24, 48, 22)
	draw_rect(box, Color("17110c"))
	draw_rect(Rect2(box.position.x, box.position.y, box.size.x, 4), Color("0c0906"))  # soot at the back
	draw_rect(box, edge, false, 1.5)
	# Mantel lintel across the top of the opening.
	draw_rect(Rect2(-28, -27, 56, 4), Color("5a3b1e"))
	# Andiron logs, coals and flames.
	draw_set_transform(Vector2(0, -11), 0.18, Vector2.ONE)
	draw_rect(Rect2(-15, -2.5, 30, 5), Color("4a2e16"))
	draw_set_transform(Vector2(0, -9), -0.22, Vector2.ONE)
	draw_rect(Rect2(-14, -2.5, 28, 5), Color("3e2612"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in 7:
		var cp := Vector2(rng.randf_range(-16.0, 16.0), rng.randf_range(-16.0, -5.0))
		draw_circle(cp, rng.randf_range(1.5, 3.0), Color(1.0, 0.4 + 0.2 * sin(t * 6.0 + float(i)), 0.1, 0.9))
	_draw_flames(Vector2(0, -11), 9.0, 6, t, float(seed_v))


## Polygon pulled toward its centre by `by` px (a mortar gap between neighbouring stones).
func _shrink(pts: PackedVector2Array, by: float) -> PackedVector2Array:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(pts.size())
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + (c - p).normalized() * by)
	return out


## Bed, head (pillow) toward -Y.
## `v` tweaks the variant: blanket / pillow colors, how far the blanket is pulled up (top, px),
## the folded band height (fold), crease count and slant, and the pillow's size and sideways tilt.
func _draw_bed(v: Dictionary = {}) -> void:
	var blanket: Color = v.get("blanket", Color("7a8fb0"))
	var pillow: Color = v.get("pillow", Color("b9bcc2"))
	var top: float = v.get("top", -13.0)
	var fold: float = v.get("fold", 9.0)
	var creases: int = v.get("creases", 3)
	var slant: float = v.get("slant", 8.0)
	var pw: float = v.get("pillow_w", 30.0)
	var ph: float = v.get("pillow_h", 19.0)
	var ptilt: float = v.get("pillow_tilt", 0.0)
	var edge := Color("2b1a0b")
	var dark := blanket.darkened(0.3)
	draw_rect(Rect2(Vector2(-23, -43) + _u(Vector2(5, 7)), Vector2(46, 86)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-23, -43, 46, 86), Color("6a4526"))  # wooden frame
	draw_rect(Rect2(-23, -43, 46, 86), edge, false, 2.0)
	draw_rect(Rect2(-21, -41, 42, 82), Color("4d321a"), false, 1.0)  # inner frame line
	draw_rect(Rect2(-19, -37, 38, 76), Color("cfc6b0"))  # sheet / mattress
	# Blanket covering most of the bed, with a turned-down band toward the pillow.
	draw_rect(Rect2(-19, top, 38, 39.0 - top), blanket)
	draw_rect(Rect2(-19, top, 38, fold), blanket.lightened(0.22))  # folded-over top edge
	draw_line(Vector2(-19, top + fold), Vector2(19, top + fold), dark, 1.0)
	# Soft creases running diagonally down the blanket.
	var gap := 38.0 / float(creases + 1)
	for i in creases:
		var x0 := -19.0 + gap * float(i + 1) - slant * 0.5
		draw_line(Vector2(x0, top + fold + 4.0), Vector2(x0 + slant, 36), Color(dark, 0.45), 1.0)
		draw_line(Vector2(x0 + 2.0, top + fold + 4.0), Vector2(x0 + 2.0 + slant, 36), Color(1, 1, 1, 0.06), 1.0)
	draw_rect(Rect2(-19, top, 38, 39.0 - top), dark, false, 1.2)
	# Pillow at the head with a shaded lower edge, optionally slightly turned.
	draw_set_transform(Vector2(0, -25.5), ptilt, Vector2.ONE)
	var pr := Rect2(-pw * 0.5, -ph * 0.5, pw, ph)
	draw_rect(pr, pillow)
	draw_rect(Rect2(pr.position.x, pr.end.y - 6.0, pw, 6.0), pillow.darkened(0.14))
	draw_rect(Rect2(pr.position.x + 2.0, pr.position.y + 2.0, pw - 4.0, 3.0), Color(1, 1, 1, 0.25))
	draw_rect(pr, pillow.darkened(0.5), false, 1.2)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_rect(Rect2(-23, -43, 46, 5), Color("4d321a"))  # headboard


func _draw_desk(papers: bool) -> void:
	_draw_wood_top(Rect2(-36, -18, 72, 36), false)
	# Inset writing panel with a gold-trimmed border, as on the desks in the tavern plans.
	draw_rect(Rect2(-28, -12, 56, 20), Color(0.18, 0.1, 0.04, 0.35))
	draw_rect(Rect2(-28, -12, 56, 20), Color(0.85, 0.65, 0.3, 0.45), false, 1.0)
	for x in [-12.0, 12.0]:  # drawer fronts along the +Y side
		draw_rect(Rect2(x - 9.0, 10.0, 18, 5), Color("5a3418"))
		draw_rect(Rect2(x - 9.0, 10.0, 18, 5), Color("2a1608"), false, 0.8)
		draw_circle(Vector2(x, 12.5), 1.2, Color("d8b04a"))
	if papers:
		for i in 4:
			draw_set_transform(Vector2(-18.0 + float(i) * 9.0, -2.0 + float(i % 2) * 5.0 - 4.0), -0.35 + float(i) * 0.25, Vector2.ONE)
			var sheet := Rect2(-7, -9, 14, 18)
			draw_rect(Rect2(sheet.position + Vector2(0.8, 1.2), sheet.size), Color(0, 0, 0, 0.25))
			draw_rect(sheet, Color("f2ecdc"))
			draw_rect(sheet, Color("8a8472"), false, 0.8)
			for l in 3:
				draw_line(Vector2(-4, -5.0 + float(l) * 4.0), Vector2(4, -5.0 + float(l) * 4.0), Color("5a5a66"), 0.8)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_circle(Vector2(26, -8), 3.2, Color("1c1c24"))  # ink pot
		draw_arc(Vector2(26, -8), 3.2, 0.0, TAU, 10, Color("6a6a74"), 0.8)
		draw_line(Vector2(22, -2), Vector2(32, 4), Color("e8e0cc"), 1.6)  # quill


## A barrel lying on its side (along X): staves, hoops and an open end with spilled liquid.
func _draw_barrel_fallen() -> void:
	var edge := Color("2b1a0b")
	var half_len := 17.0
	var ends := 9.5  # half-height at the ends
	var mid := 12.5  # half-height at the belly
	# Half-height at x: bulges toward the middle like a real cask.
	var hh := func(x: float) -> float:
		return ends + (mid - ends) * cos(x / half_len * PI * 0.5)
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	var shadow := PackedVector2Array()
	var steps := 12
	for i in steps + 1:
		var x := -half_len + 2.0 * half_len * float(i) / float(steps)
		var h: float = hh.call(x)
		top.append(Vector2(x, -h))
		bottom.append(Vector2(x, h))
	var outline := PackedVector2Array(top)
	for i in range(steps, -1, -1):
		outline.append(bottom[i])
	for p in outline:
		shadow.append(p + _u(Vector2(3, 4)))
	draw_colored_polygon(shadow, MapData.shadow_color(0.3))
	draw_colored_polygon(outline, Color("8a5a2e"))
	# Staves: curved lines following the bulge, with the middle ones lighter for a rounded look.
	var rows := [-0.66, -0.33, 0.0, 0.33, 0.66]
	for r in rows:
		var pts := PackedVector2Array()
		for i in steps + 1:
			var x := -half_len + 2.0 * half_len * float(i) / float(steps)
			var h: float = hh.call(x)
			pts.append(Vector2(x, h * r))
		draw_polyline(pts, Color("5a3a1c"), 1.0)
	var hl := PackedVector2Array()
	for i in steps + 1:
		var x := -half_len + 2.0 * half_len * float(i) / float(steps)
		var h: float = hh.call(x)
		hl.append(Vector2(x, h * -0.5))
	draw_polyline(hl, Color(1, 0.85, 0.6, 0.18), 2.5)
	# Dark lower edge for depth.
	draw_polyline(bottom, Color(0.1, 0.05, 0.02, 0.35), 2.5)
	# Darker end caps, built from the outline points so they stay inside the barrel.
	for cap in [[0, 2], [steps - 2, steps]]:
		var poly := PackedVector2Array()
		for i in range(cap[0], cap[1] + 1):
			poly.append(top[i])
		for i in range(cap[1], cap[0] - 1, -1):
			poly.append(bottom[i])
		draw_colored_polygon(poly, Color(0.12, 0.06, 0.02, 0.3))
	for x in [-13.0, -5.5, 5.5, 13.0]:  # iron hoops
		var h: float = hh.call(x)
		draw_line(Vector2(x, -h), Vector2(x, h), Color("2e2e34"), 2.2)
		draw_line(Vector2(x + 0.9, -h + 1.0), Vector2(x + 0.9, h - 1.0), Color(1, 1, 1, 0.12), 0.8)
	draw_polyline(outline + PackedVector2Array([outline[0]]), edge, 1.6)



func _draw_bench_wood() -> void:
	var edge := Color("2b1a0b")
	draw_rect(Rect2(Vector2(-32, -10) + _u(Vector2(4, 5)), Vector2(64, 20)), MapData.shadow_color(0.3))
	for i in 3:  # three planks along the length
		var y := -10.0 + float(i) * 6.67
		draw_rect(Rect2(-32, y, 64, 6.67), Color("8a6034") if i % 2 == 0 else Color("7d5731"))
	draw_rect(Rect2(-32, -10, 64, 20), edge, false, 2.0)
	for x in [-26.0, 26.0]:  # legs seen as dark ends
		draw_rect(Rect2(x - 2.0, -10, 4, 20), Color("4d321a"))


## Wooden bottle rack seen from above, back (-Y) against the wall: a dark plank top with end posts,
## a front rail, and a row of green, brown and clear bottles standing on it.
func _draw_bottle_cabinet(rng: RandomNumberGenerator) -> void:
	var edge := Color("2b1a0b")
	var r := Rect2(-40, -12, 80, 24)
	draw_rect(Rect2(r.position + _u(Vector2(4, 5)), r.size), MapData.shadow_color(0.3))
	draw_rect(r, Color("5a3a1e"))
	draw_rect(Rect2(-38, -10, 76, 11), Color("3b2410"))  # back shelf in shadow
	draw_rect(Rect2(-38, 1, 76, 9), Color("6e4a28"))  # lit front shelf
	draw_line(Vector2(-38, 1), Vector2(38, 1), Color("2b1a0b"), 1.0)
	draw_rect(r, edge, false, 2.0)
	for x in [-40.0, 40.0]:  # end posts
		draw_rect(Rect2(x - 3.0, -12, 6, 24), Color("4d321a"))
		draw_rect(Rect2(x - 3.0, -12, 6, 24), edge, false, 1.2)
	var glass := [Color("2f6b3c"), Color("5a3416"), Color("3a5a78"), Color("b8c8c0"), Color("2f6b3c"), Color("5a3416")]
	# Bottles lie on their side with the neck pointing out to the front (+Y), like a wine rack.
	var n := 7
	for i in n:
		var x := -31.0 + float(i) * (62.0 / float(n - 1))
		var col: Color = glass[(i + rng.randi() % 2) % glass.size()]
		var b := Vector2(x, rng.randf_range(-0.8, 0.8))  # base centre of the bottle body
		var edge_c := col.darkened(0.6)
		var body := Rect2(b.x - 3.4, -9.0, 6.8, 13.0)
		draw_rect(Rect2(body.position + _u(Vector2(1.2, 1.6)), body.size), MapData.shadow_color(0.35))
		draw_rect(body, col)
		draw_circle(Vector2(b.x, -9.0), 3.4, col)  # rounded base
		draw_rect(Rect2(b.x - 1.5, 4.0, 3.0, 5.0), col.darkened(0.15))  # neck
		draw_rect(Rect2(b.x - 1.8, 8.5, 3.6, 1.8), Color("c9a24a") if i % 3 != 1 else col.lightened(0.3))  # cork / foil
		draw_rect(Rect2(b.x - 3.4, -3.0, 6.8, 5.0), Color("d8cfae"), true)  # paper label
		draw_rect(Rect2(b.x - 3.4, -3.0, 6.8, 5.0), edge_c, false, 0.7)
		draw_line(Vector2(b.x - 2.0, -8.0), Vector2(b.x - 2.0, 3.0), Color(1, 1, 1, 0.35), 1.0)  # glint
		draw_line(Vector2(b.x - 3.4, -9.0), Vector2(b.x - 3.4, 4.0), edge_c, 0.8)
		draw_line(Vector2(b.x + 3.4, -9.0), Vector2(b.x + 3.4, 4.0), edge_c, 0.8)


func _draw_water_trough() -> void:
	var edge := Color("2b1a0b")
	draw_rect(Rect2(Vector2(-38, -14) + _u(Vector2(5, 6)), Vector2(76, 28)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-38, -14, 76, 28), Color("6a4526"))
	draw_rect(Rect2(-38, -14, 76, 28), edge, false, 2.5)
	draw_rect(Rect2(-33, -9, 66, 18), Color("3f7f9c"))  # water
	draw_rect(Rect2(-33, -9, 66, 6), Color("2c6482"))  # inner shadow
	draw_line(Vector2(-24, 2), Vector2(-12, 2), Color(1, 1, 1, 0.45), 1.2)
	draw_line(Vector2(6, -2), Vector2(20, -2), Color(1, 1, 1, 0.45), 1.2)
	draw_rect(Rect2(-33, -9, 66, 18), edge, false, 1.2)


## Small end table from above: a plain square dark-wood top with a bevelled rim and an inset panel.
func _draw_end_table() -> void:
	var edge := Color("1e1006")
	var r := Rect2(-14, -14, 28, 28)
	draw_rect(Rect2(r.position + _u(Vector2(4, 6)), r.size), MapData.shadow_color(0.32))
	draw_rect(r, Color("3e220f"))
	var top := r.grow(-2.5)
	draw_rect(top, Color("7a4825"))
	var panel := top.grow(-2.5)
	draw_rect(panel, Color("8c5629"))
	draw_rect(panel, Color(0.2, 0.1, 0.04, 0.55), false, 0.8)
	# Faint grain.
	for gy in [-6.0, -2.0, 2.0, 6.0]:
		draw_line(Vector2(-8, gy), Vector2(8, gy + 0.6), Color(0.35, 0.18, 0.07, 0.45), 0.8)
	# Bevel: light on the top and left, shade on the bottom and right, then the outline.
	draw_line(r.position + Vector2(1.2, 1.2), Vector2(r.end.x - 1.2, r.position.y + 1.2), Color(0.95, 0.7, 0.42, 0.4), 1.2)
	draw_line(r.position + Vector2(1.2, 1.2), Vector2(r.position.x + 1.2, r.end.y - 1.2), Color(0.95, 0.7, 0.42, 0.28), 1.2)
	draw_line(Vector2(r.position.x + 1.2, r.end.y - 1.2), r.end - Vector2(1.2, 1.2), Color(0, 0, 0, 0.35), 1.6)
	draw_line(Vector2(r.end.x - 1.2, r.position.y + 1.2), r.end - Vector2(1.2, 1.2), Color(0, 0, 0, 0.3), 1.6)
	draw_rect(r, edge, false, 1.6)


## A bare table top (no tableware) of the given size.
func _draw_table_top(size: Vector2) -> void:
	_draw_wood_top(Rect2(-size * 0.5, size))


func _draw_bottle() -> void:
	if knocked:
		_draw_bottle_on_side()
		return
	draw_circle(_u(Vector2(1.5, 2)), 5.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 5.0, Color("2f6b3c"))
	draw_circle(Vector2.ZERO, 5.0, Color("12301a"), false, 1.0)
	draw_circle(Vector2.ZERO, 2.4, Color("0f2416"))  # the neck seen from above
	draw_circle(Vector2.ZERO, 1.4, Color("8fd0a0"))
	draw_circle(Vector2(-1.8, -1.8), 1.0, Color(1, 1, 1, 0.5))
	if is_in_group("bottles"):
		draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 20, Color(1.0, 0.92, 0.55, 0.7), 1.0)  # can be picked up (play-test)


## A bottle knocked over: lying on its side with the neck pointing along the prop's +x (rotate the
## prop to turn it), the mouth open and a little glass glint along the body.
func _draw_bottle_on_side() -> void:
	var glass := Color("2f6b3c")
	var edge := Color("12301a")
	# Shadow under the bottle.
	var sh := _u(Vector2(1.5, 2.0))  # shadow offset stays down-right in world space
	draw_circle(Vector2(-5.5, 0) + sh, 4.2, MapData.shadow_color(0.3))
	draw_rect(Rect2(Vector2(-5.5, -4.0) + sh, Vector2(14, 8)), MapData.shadow_color(0.3))
	# Body: a rounded barrel (two end caps and a rectangle), then the narrower neck.
	draw_circle(Vector2(-5.5, 0), 4.2, glass)
	draw_rect(Rect2(-5.5, -4.2, 8.5, 8.4), glass)
	draw_rect(Rect2(3.0, -2.0, 5.5, 4.0), glass)
	draw_line(Vector2(-5.5, -4.2), Vector2(3.0, -4.2), edge, 1.0)
	draw_line(Vector2(-5.5, 4.2), Vector2(3.0, 4.2), edge, 1.0)
	draw_arc(Vector2(-5.5, 0), 4.2, PI * 0.5, PI * 1.5, 10, edge, 1.0)
	draw_line(Vector2(3.0, -4.2), Vector2(3.0, -2.0), edge, 1.0)
	draw_line(Vector2(3.0, 4.2), Vector2(3.0, 2.0), edge, 1.0)
	draw_line(Vector2(3.0, -2.0), Vector2(8.5, -2.0), edge, 1.0)
	draw_line(Vector2(3.0, 2.0), Vector2(8.5, 2.0), edge, 1.0)
	# Open mouth, label band and a glint.
	draw_circle(Vector2(8.5, 0), 2.0, Color("0f2416"))
	draw_circle(Vector2(8.5, 0), 1.0, Color("8fd0a0"))
	draw_rect(Rect2(-3.0, -4.2, 3.0, 8.4), Color("d9d2c0"))
	draw_line(Vector2(-3.0, -4.2), Vector2(-3.0, 4.2), edge, 0.8)
	draw_line(Vector2(0.0, -4.2), Vector2(0.0, 4.2), edge, 0.8)
	draw_line(Vector2(-8.0, -2.4), Vector2(-4.0, -3.2), Color(1, 1, 1, 0.5), 1.0)
	if is_in_group("bottles"):
		draw_arc(Vector2(1.0, 0), 11.0, 0.0, TAU, 24, Color(1.0, 0.92, 0.55, 0.7), 1.0)  # can be picked up (play-test)


## A stick of dynamite lying on the ground (the prop's +x points along it): red with a paper band
## and a fuse. Rotate the prop to turn it.
func _draw_dynamite_prop() -> void:
	var sh := _u(Vector2(1.5, 2.0))
	draw_line(Vector2(-6.5, 0) + sh, Vector2(6.5, 0) + sh, MapData.shadow_color(0.3), 6.0)
	draw_line(Vector2(-6.5, 0), Vector2(6.5, 0), Color("7a1c10"), 6.0)
	draw_line(Vector2(-6.0, 0), Vector2(6.0, 0), Color("b8321f"), 4.4)
	draw_line(Vector2(-6.0, -1.4), Vector2(6.0, -1.4), Color(1, 1, 1, 0.18), 1.2)  # glint
	draw_line(Vector2(-1.2, 0), Vector2(1.2, 0), Color("d8c08a"), 6.0)  # paper band
	draw_line(Vector2(6.5, 0), Vector2(9.5, -1.5), Color("5a4a2a"), 1.2)  # fuse
	draw_circle(Vector2(9.5, -1.5), 1.1, Color("2a1c06"))
	if is_in_group("dynamite_pickups"):
		draw_arc(Vector2.ZERO, 11.0, 0.0, TAU, 24, Color(1.0, 0.92, 0.55, 0.7), 1.0)  # can be picked up (play-test)


func _draw_cup() -> void:
	draw_circle(_u(Vector2(1.5, 2)), 5.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 5.0, Color("d9d2c0"))
	draw_circle(Vector2.ZERO, 5.0, Color("5a5446"), false, 1.0)
	draw_circle(Vector2.ZERO, 3.4, Color("4a2a14"))  # drink
	draw_arc(Vector2(6.5, 0), 2.4, -PI * 0.5, PI * 0.5, 8, Color("d9d2c0"), 1.6)  # handle


## A lit candle from above: a cream wax stick with a melted top, a dark wick and a small flame.
## Decoration only (the flame is drawn, it does not light the map).
func _draw_candle() -> void:
	draw_circle(_u(Vector2(1.2, 1.6)), 3.4, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 3.4, Color("e8dcb8"))
	draw_circle(Vector2.ZERO, 3.4, Color("6a5c3a"), false, 0.8)
	draw_circle(Vector2(-0.6, -0.6), 2.2, Color("f6eed2"))  # melted, lighter top
	draw_circle(Vector2.ZERO, 1.4, Color("d2c498"))  # wax pool round the wick
	draw_circle(Vector2.ZERO, 0.6, Color("2a2018"))  # wick
	draw_circle(Vector2(0, -0.2), 1.5, Color(1.0, 0.75, 0.25, 0.9))  # flame seen from above
	draw_circle(Vector2(0, -0.2), 0.7, Color(1.0, 0.95, 0.7))


func _draw_plate() -> void:
	draw_circle(_u(Vector2(2, 2.5)), 8.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 8.0, Color("eee8d8"))
	draw_circle(Vector2.ZERO, 8.0, Color("6a6454"), false, 1.0)
	draw_circle(Vector2.ZERO, 5.2, Color("d8d0bc"), false, 1.0)


## Small chair from above, backrest toward -Y: a rounded seat (lighter worn leather on a dark
## wooden frame) with a thick curved backrest bowing out along the back edge.
func _draw_chair_small() -> void:
	var edge := Color("1e1006")
	var frame := Color("4a2a12")
	var wood := Color("6e4220")
	# Shadow of the whole chair.
	draw_rect(Rect2(Vector2(-8.5, -6.5) + _u(Vector2(3, 4)), Vector2(17, 15)), MapData.shadow_color(0.3))
	# Seat: dark frame, then the worn leather pad with a soft highlight.
	draw_rect(Rect2(-8.5, -6.5, 17, 15), frame)
	draw_rect(Rect2(-6.5, -4.5, 13, 11), Color("7a6a3e"))
	draw_rect(Rect2(-6.5, -4.5, 13, 4), Color("8f7e4c"))
	draw_rect(Rect2(-6.5, -4.5, 13, 11), Color(0, 0, 0, 0.3), false, 1.0)
	draw_rect(Rect2(-8.5, -6.5, 17, 15), edge, false, 1.5)
	# Backrest: a curved band bowing out past the back edge of the seat.
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in 11:
		var t := float(i) / 10.0
		var x := lerpf(-10.0, 10.0, t)
		var bow := 3.0 * (1.0 - pow(2.0 * t - 1.0, 2.0))  # 0 at the ends, 3 px in the middle
		outer.append(Vector2(x, -8.0 - bow))
		inner.append(Vector2(x * 0.9, -4.5 - bow * 0.6))
	var band := PackedVector2Array(outer)
	for i in range(inner.size() - 1, -1, -1):
		band.append(inner[i])
	draw_colored_polygon(band, wood)
	draw_polyline(outer, Color(0.95, 0.7, 0.42, 0.4), 1.0)  # light along the top of the rail
	band.append(band[0])
	draw_polyline(band, edge, 1.3)
	# Posts at the two back corners.
	draw_circle(Vector2(-9.0, -7.0), 1.8, frame)
	draw_circle(Vector2(9.0, -7.0), 1.8, frame)


## Round stool from above. Plain: a wooden seat of a few boards with a dark rim and rim light.
## Padded: a tufted leather cushion with brass studs round a thin wooden rim.
func _draw_stool(padded: bool) -> void:
	var r := 11.0
	var edge := Color("1e1006")
	draw_circle(_u(Vector2(3, 4)), r, MapData.shadow_color(0.32))
	draw_circle(Vector2.ZERO, r, Color("4a2a12"))  # rim
	if padded:
		var leather := Color("6e3a22")
		draw_circle(Vector2.ZERO, r - 2.0, leather)
		draw_circle(Vector2(-1.5, -1.5), r - 4.5, leather.lightened(0.12))  # domed highlight
		draw_circle(Vector2(-2.5, -2.5), 2.5, Color(1.0, 0.85, 0.65, 0.18))
		for i in 4:  # tufting buttons
			var a := TAU * float(i) / 4.0 + PI * 0.25
			draw_circle(Vector2(cos(a), sin(a)) * 4.0, 0.9, leather.darkened(0.4))
		for i in 12:  # brass studs round the edge
			var a := TAU * float(i) / 12.0
			draw_circle(Vector2(cos(a), sin(a)) * (r - 2.0), 0.8, Color("d8b04a"))
	else:
		var rad := r - 1.8
		var base := Color("a2652f")
		for i in 3:  # three boards across the seat
			var y0 := -rad + rad * 2.0 / 3.0 * float(i)
			var y1 := y0 + rad * 2.0 / 3.0
			var tone := base.lightened(0.05 * float(i % 2)).darkened(0.06 * float(i))
			var strip := PackedVector2Array()
			for k in 7:
				var y := lerpf(y0, y1, float(k) / 6.0)
				strip.append(Vector2(-sqrt(maxf(rad * rad - y * y, 0.0)), y))
			for k in range(6, -1, -1):
				var y := lerpf(y0, y1, float(k) / 6.0)
				strip.append(Vector2(sqrt(maxf(rad * rad - y * y, 0.0)), y))
			draw_colored_polygon(strip, tone)
			if i > 0:
				var hw := sqrt(maxf(rad * rad - y0 * y0, 0.0))
				draw_line(Vector2(-hw, y0), Vector2(hw, y0), Color("3a200c"), 1.0)
		draw_arc(Vector2.ZERO, r - 1.0, PI, PI * 1.5, 10, Color(0.95, 0.7, 0.42, 0.45), 1.2)  # rim light
		draw_arc(Vector2.ZERO, r - 1.0, 0.0, PI * 0.5, 10, Color(0, 0, 0, 0.35), 1.5)  # rim shade
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, edge, 1.5)


func _draw_well(rng: RandomNumberGenerator) -> void:
	draw_circle(_u(Vector2(5, 7)), 36.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 36.0, Color("6c6a63"))
	for i in 14:
		var a := TAU * float(i) / 14.0
		var c := Vector2(cos(a), sin(a)) * 29.0
		draw_colored_polygon(_blob(7.5, 7, 0.2, rng, c), Color("8f8c83").darkened(rng.randf() * 0.25))
	draw_arc(Vector2.ZERO, 36.0, 0.0, TAU, 32, Color(0.1, 0.1, 0.09, 0.9), 2.0)
	draw_circle(Vector2.ZERO, 21.0, Color("1a2a30"))
	draw_circle(Vector2.ZERO, 17.0, Color("2f6672"))
	draw_arc(Vector2(-4, -4), 8.0, 3.5, 5.0, 8, Color(1, 1, 1, 0.35), 2.0)


func _draw_torch() -> void:
	draw_circle(Vector2.ZERO, 22.0, Color(1.0, 0.55, 0.2, 0.10))
	draw_circle(Vector2.ZERO, 14.0, Color(1.0, 0.6, 0.2, 0.18))
	draw_circle(Vector2.ZERO, 8.0, Color(1.0, 0.7, 0.25, 0.4))
	draw_circle(Vector2.ZERO, 6.0, Color("3a2a1a"))
	draw_circle(Vector2.ZERO, 3.5, Color("ffd36b"))


# ---------------------------------------------------------------- train theme

func _draw_bench() -> void:
	draw_rect(Rect2(Vector2(-35, -14) + _u(Vector2(3, 4)), Vector2(70, 28)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-35, -14, 70, 28), Color("5e4023"))
	draw_rect(Rect2(-32, -9, 64, 20), Color("b3342f"))
	draw_rect(Rect2(-32, -9, 64, 20), Color("4d1210"), false, 1.5)
	draw_line(Vector2(-32, 1), Vector2(32, 1), Color(0.3, 0.07, 0.06, 0.7), 1.0)
	draw_rect(Rect2(-35, -14, 70, 28), Color("1d1209"), false, 2.0)


func _draw_window() -> void:
	draw_rect(Rect2(-22, -6, 44, 12), Color("1a2b30"))
	draw_rect(Rect2(-20, -4.5, 40, 9), Color("7fd0d6"))
	draw_rect(Rect2(-20, -4.5, 40, 3.5), Color("b6eef0"))
	draw_line(Vector2(0, -6), Vector2(0, 6), Color("1a2b30"), 1.5)


func _draw_locomotive() -> void:
	# Top-down, front (smokestack) points to -Y, cab at +Y. Footprint 150 x 430.
	var sh := _u(Vector2(8, 10))
	draw_rect(Rect2(Vector2(-64, -170) + sh, Vector2(128, 262)), MapData.shadow_color(0.3))
	draw_rect(Rect2(Vector2(-75, 88) + sh, Vector2(150, 127)), MapData.shadow_color(0.3))
	# side rods and running board
	draw_rect(Rect2(-64, -170, 128, 260), Color("23252b"))
	for sx in [-1.0, 1.0]:
		draw_line(Vector2(sx * 60.0, -150), Vector2(sx * 60.0, 70), Color("5f6670"), 5.0)
		for wy in [-110.0, -60.0, -10.0, 40.0]:
			draw_circle(Vector2(sx * 62.0, wy), 9.0, Color("15171b"))
			draw_circle(Vector2(sx * 62.0, wy), 5.0, Color("8a919a"))
	# cow catcher
	draw_colored_polygon(PackedVector2Array([Vector2(-48, -170), Vector2(48, -170), Vector2(0, -215)]), Color("2a2c33"))
	draw_polyline(PackedVector2Array([Vector2(-48, -170), Vector2(0, -215), Vector2(48, -170)]), Color("0e0f12"), 2.5)
	# boiler
	draw_rect(Rect2(-48, -170, 96, 262), Color("a9253a"))
	draw_rect(Rect2(-34, -170, 22, 262), Color("cf4457"))
	draw_rect(Rect2(26, -170, 22, 262), Color("7d1828"))
	draw_rect(Rect2(-48, -170, 96, 262), Color("2a0710"), false, 3.0)
	for by in [-130.0, -60.0, 10.0, 70.0]:
		draw_rect(Rect2(-49, by, 98, 8), Color("d9a82e"))
		draw_rect(Rect2(-49, by, 98, 8), Color("5c4410"), false, 1.0)
	# front cap, chimney, dome, whistle
	draw_circle(Vector2(0, -170), 48.0, Color("a9253a"))
	draw_arc(Vector2(0, -170), 48.0, PI, TAU, 24, Color("2a0710"), 3.0)
	draw_circle(Vector2(0, -168), 26.0, Color("2a2c33"))
	draw_circle(Vector2(0, -168), 16.0, Color("0b0b0d"))
	draw_circle(Vector2(0, -85), 20.0, Color("d9a82e"))
	draw_circle(Vector2(0, -85), 13.0, Color("a57d17"))
	draw_circle(Vector2(0, -40), 8.0, Color("d9a82e"))
	draw_circle(Vector2(-6, -92), 4.0, Color("f2d27a"))
	# cab
	draw_rect(Rect2(-75, 88, 150, 127), Color("8a1f2c"))
	draw_rect(Rect2(-75, 88, 150, 127), Color("1c050a"), false, 3.0)
	draw_rect(Rect2(-66, 98, 132, 107), Color("3b3f4a"))
	for ry in 7:
		var yy := 98.0 + ry * 15.3
		draw_line(Vector2(-66, yy), Vector2(66, yy), Color("23262d"), 1.5)
	draw_rect(Rect2(-66, 98, 132, 107), Color("15171b"), false, 2.0)
	draw_rect(Rect2(-12, 205, 24, 10), Color("2a2c33"))


func _draw_coal_car(rng: RandomNumberGenerator) -> void:
	draw_rect(Rect2(Vector2(-95, -95) + _u(Vector2(7, 9)), Vector2(190, 190)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-95, -95, 190, 190), Color("9e2433"))
	draw_rect(Rect2(-95, -95, 190, 190), Color("1c050a"), false, 3.0)
	draw_rect(Rect2(-76, -76, 152, 152), Color("1f1d22"))
	draw_rect(Rect2(-76, -76, 152, 152), Color("0b0a0c"), false, 2.5)
	for i in 34:
		var p := Vector2(rng.randf_range(-68, 68), rng.randf_range(-68, 68))
		var r := rng.randf_range(5.0, 11.0)
		draw_colored_polygon(_blob(r, 7, 0.25, rng, p), Color("34323a").lerp(Color("5b5963"), rng.randf()))
		draw_colored_polygon(_blob(r * 0.45, 5, 0.2, rng, p + _u(Vector2(-2, -3))), Color("8a8893"))
	# coupling bar
	draw_rect(Rect2(-8, -110, 16, 16), Color("23252b"))


func _draw_smoke(rng: RandomNumberGenerator) -> void:
	var r := 90.0
	for i in 16:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.0, 0.62) * r
		var cr := rng.randf_range(0.28, 0.48) * r
		# Animation: each puff slowly circles the cloud centre, swells and shrinks, and bobs a little.
		# Speeds come from the puff index so the random layout from the seed is unchanged.
		var spin := (0.10 + 0.05 * float(i % 4)) * (1.0 if i % 2 == 0 else -1.0)
		var phase := float(i) * 1.7
		a += _smoke_t * spin
		d *= 1.0 + 0.18 * sin(_smoke_t * 0.7 + phase)
		cr *= 1.0 + 0.10 * sin(_smoke_t * 0.9 + phase * 1.3)
		var c := Vector2(cos(a), sin(a)) * d + Vector2(sin(_smoke_t * 0.5 + phase), cos(_smoke_t * 0.4 + phase)) * 4.0
		var g := rng.randf_range(0.34, 0.56)
		draw_colored_polygon(_blob(cr, 12, 0.14, rng, c), Color(g * 0.7, g * 0.7, g * 0.74, 0.9))
		draw_colored_polygon(_blob(cr * 0.75, 12, 0.14, rng, c + _u(Vector2(-cr * 0.12, -cr * 0.15))), Color(g, g, g * 1.04, 0.9))


## Thin, translucent smoke: a few tapering ribbons that sway in S-curves and slowly drift.
## Each ribbon is drawn as three stacked layers (wide and faint to narrow and brighter) with a
## fine rim line, which gives the soft, see-through edges of curling smoke.
func _draw_wisp_smoke(rng: RandomNumberGenerator) -> void:
	var half := 100.0
	var steps := 28
	for i in 5:
		# Random look per ribbon (always drawn, so the seeded layout is stable).
		var y_off := rng.randf_range(-34.0, 34.0)
		var amp := rng.randf_range(14.0, 30.0)
		var freq := rng.randf_range(0.7, 1.4)
		var phase := rng.randf() * TAU
		var tilt := rng.randf_range(-0.4, 0.4)
		var width := rng.randf_range(5.0, 11.0)
		var alpha := rng.randf_range(0.12, 0.2)
		var tone := rng.randf_range(0.86, 0.97)
		var speed := rng.randf_range(0.25, 0.5) * (1.0 if i % 2 == 0 else -1.0)
		var t := _smoke_t * speed

		var centres := PackedVector2Array()
		var widths := PackedFloat32Array()
		for k in steps + 1:
			var u := float(k) / float(steps)
			var y := y_off + amp * sin(u * TAU * freq + phase + t) + amp * 0.4 * sin(u * TAU * 2.3 - t * 1.4 + phase * 2.0)
			centres.append(Vector2(lerpf(-half, half, u), y).rotated(tilt))
			var taper := pow(sin(PI * u), 0.9)
			widths.append(maxf(width * taper * (1.0 + 0.25 * sin(_smoke_t * 0.6 + phase + u * 5.0)), 0.4))

		for layer in 3:
			var wk: float = [1.0, 0.6, 0.28][layer]
			var ak: float = [0.55, 0.8, 1.0][layer]
			var top := PackedVector2Array()
			var bottom := PackedVector2Array()
			var cols := PackedColorArray()
			for k in steps + 1:
				var prev := centres[maxi(k - 1, 0)]
				var next := centres[mini(k + 1, steps)]
				var normal := (next - prev).normalized().orthogonal()
				var w: float = widths[k] * wk
				top.append(centres[k] + normal * w)
				bottom.append(centres[k] - normal * w)
				var fade := sin(PI * float(k) / float(steps))  # both ends fade to nothing
				cols.append(Color(tone, tone, tone + 0.03, alpha * ak * fade))
			if layer == 0:  # fine bright rim along both edges
				var rim := PackedColorArray()
				for c in cols:
					rim.append(Color(1.0, 1.0, 1.0, c.a * 0.9))
				draw_polyline_colors(top, rim, 1.2, true)
				draw_polyline_colors(bottom, rim, 1.2, true)
			# Closed outline: down one edge, back along the other (colours mirror the fade).
			var outline := top.duplicate()
			var outline_cols := cols.duplicate()
			for k in range(steps, -1, -1):
				outline.append(bottom[k])
				outline_cols.append(cols[k])
			draw_polygon(outline, outline_cols)


## A thin trail of warm grey smoke rising from a chimney (the prop's origin is the chimney top).
## Small puffs leave the origin, climb while swelling, sway sideways, lean with the wind and fade
## out. Several puffs at different ages make a continuous, curling column.
func _draw_chimney_smoke(rng: RandomNumberGenerator) -> void:
	var puffs := 12
	var height := 190.0
	for i in puffs:
		# Random look per puff (always drawn, so the seeded layout is stable).
		var sway_amp := rng.randf_range(6.0, 16.0)
		var sway_freq := rng.randf_range(1.6, 3.0)
		var phase := rng.randf() * TAU
		var size := rng.randf_range(0.8, 1.2)
		var tone := rng.randf_range(0.80, 0.92)
		var life := fposmod(_smoke_t * 0.1 + float(i) / float(puffs), 1.0)  # 0 = just left the chimney
		var rise := pow(life, 0.9)
		var c := Vector2(
				sway_amp * rise * sin(life * TAU * sway_freq + phase) + 34.0 * rise * rise,
				-height * rise)
		var r := lerpf(5.0, 26.0, pow(life, 0.7)) * size
		var fade := smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.55, 1.0, life))
		var warm := Color(tone, tone * 0.95, tone * 0.84)
		draw_colored_polygon(_blob(r, 10, 0.2, rng, c), Color(warm, 0.16 * fade))
		draw_colored_polygon(_blob(r * 0.62, 9, 0.2, rng, c + Vector2(-r * 0.08, -r * 0.1)), Color(warm.lightened(0.1), 0.24 * fade))


# ---------------------------------------------------------------- desert theme

func _draw_cactus(rng: RandomNumberGenerator) -> void:
	var base_col := Color("2f5a22")
	var dark := Color("3e7a2e")
	var light := Color("8fc255")
	var outline := Color(0.06, 0.14, 0.05, 0.85)
	# Shadow
	draw_colored_polygon(_blob(15.0, 14, 0.06, rng, _u(Vector2(5, 6))), MapData.shadow_color(0.28))
	# Arms: layered blobs (dark base, mid tone, offset highlight), like the tree clumps
	var arms: Array = []
	for sx in [-1.0, 1.0]:
		arms.append(Vector2(sx * 17.0, rng.randf_range(-7.0, 7.0)))
	for arm_v in arms:
		var arm: Vector2 = arm_v
		var mid: Vector2 = arm * 0.5
		for c in [Vector2.ZERO, mid, arm]:
			draw_colored_polygon(_blob(7.0, 9, 0.1, rng, c), base_col)
		_outline(_blob(7.0, 9, 0.0, rng, arm), outline, 1.5)
		for c in [mid, arm]:
			var col := dark.lerp(light, rng.randf_range(0.0, 0.5))
			draw_colored_polygon(_blob(5.2, 9, 0.12, rng, c), col.darkened(0.25))
			draw_colored_polygon(_blob(4.0, 9, 0.12, rng, c + _u(Vector2(-1.2, -1.8))), col)
	# Body
	var body := _blob(13.0, 16, 0.07, rng)
	draw_colored_polygon(body, base_col)
	for i in 5:
		var a := rng.randf() * TAU
		var c := Vector2(cos(a), sin(a)) * rng.randf_range(2.0, 7.0)
		var cr := rng.randf_range(3.5, 6.0)
		var col := dark.lerp(light, rng.randf())
		draw_colored_polygon(_blob(cr, 8, 0.15, rng, c), col.darkened(0.25))
		draw_colored_polygon(_blob(cr * 0.78, 8, 0.15, rng, c + _u(Vector2(-cr * 0.12, -cr * 0.18))), col)
	# Ribs and spines
	for i in 8:
		var a := TAU * float(i) / 8.0
		draw_line(Vector2(cos(a), sin(a)) * 4.0, Vector2(cos(a), sin(a)) * 11.5, Color(0.1, 0.22, 0.08, 0.55), 1.0)
	draw_circle(Vector2.ZERO, 2.5, Color("f08aa8"))
	_outline(body, outline, 2.0)
	_draw_cactus_damage()


## What is left of a destroyed cactus: a short, ragged green stump with a pale torn top.
func _draw_cactus_stump(rng: RandomNumberGenerator) -> void:
	draw_colored_polygon(_blob(9.0, 10, 0.1, rng, _u(Vector2(2, 3))), MapData.shadow_color(0.25))
	var body := _blob(8.0, 12, 0.18, rng)
	draw_colored_polygon(body, Color("2f5a22"))
	draw_colored_polygon(_blob(6.0, 10, 0.2, rng, _u(Vector2(-0.6, -0.8))), Color("3e7a2e"))
	_outline(body, Color(0.06, 0.14, 0.05, 0.85), 1.5)
	# Torn top: pale flesh with a darker core and a few spines.
	draw_colored_polygon(_blob(4.6, 8, 0.25, rng), Color(0.72, 0.85, 0.5))
	draw_colored_polygon(_blob(2.2, 7, 0.3, rng), Color(0.5, 0.68, 0.32))
	for i in 6:
		var a := TAU * float(i) / 6.0 + rng.randf() * 0.4
		draw_line(Vector2.from_angle(a) * 5.0, Vector2.from_angle(a) * 7.5, Color(0.1, 0.22, 0.08, 0.7), 1.0)


## Wear shown once a cactus has been shot: it yellows and wilts as its health drops, torn patches
## where pieces broke off appear (a few more with every hit), and it flashes when struck.
## Uses its own random generator so the cactus itself is drawn exactly as before.
func _draw_cactus_damage() -> void:
	var dmg := 0.0
	if hp > 0 and hp < max_hp():
		dmg = 1.0 - float(hp) / float(max_hp())
	if dmg > 0.0:
		var wr := RandomNumberGenerator.new()
		wr.seed = seed_v + 7919
		# Wilting: a sickly yellow-brown wash over the plant.
		draw_circle(Vector2.ZERO, 14.0, Color(0.72, 0.62, 0.2, 0.35 * dmg))
		for arm_x in [-17.0, 17.0]:
			draw_circle(Vector2(arm_x, 0.0), 7.0, Color(0.72, 0.62, 0.2, 0.3 * dmg))
		for i in int(ceil(dmg * 7.0)):
			var spot := Vector2.ZERO
			if wr.randf() < 0.65:
				spot = Vector2.from_angle(wr.randf() * TAU) * wr.randf_range(1.0, 10.0)
			else:
				spot = Vector2(signf(wr.randf() - 0.5) * wr.randf_range(8.0, 19.0), wr.randf_range(-3.0, 3.0))
			# A chunk has broken off: a jagged torn patch of pale flesh with a darker edge, no hole.
			var r := wr.randf_range(2.0, 3.4)
			var patch := PackedVector2Array()
			for k in 6:
				patch.append(spot + Vector2.from_angle(TAU * float(k) / 6.0 + wr.randf()) * r * wr.randf_range(0.6, 1.2))
			draw_colored_polygon(patch, Color(0.72, 0.85, 0.5, 0.95))
			var edge := PackedVector2Array(patch)
			edge.append(patch[0])
			draw_polyline(edge, Color(0.15, 0.3, 0.1, 0.8), 1.0)
	if _hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 15.0, Color(1, 0.95, 0.6, _hit_flash * 3.0))
		for arm_x in [-17.0, 17.0]:
			draw_circle(Vector2(arm_x, 0.0), 8.0, Color(1, 0.95, 0.6, _hit_flash * 3.0))


func _draw_palm(rng: RandomNumberGenerator) -> void:
	draw_colored_polygon(_blob(46.0, 16, 0.1, rng, _u(Vector2(12, 16))), MapData.shadow_color(0.25))
	var n := 9
	var off := rng.randf() * TAU
	for i in n:
		var a := off + TAU * float(i) / float(n)
		var dir := Vector2(cos(a), sin(a))
		var side := dir.orthogonal()
		var len := rng.randf_range(54.0, 64.0)
		var tip := dir * len
		var pts := PackedVector2Array([Vector2.ZERO, dir * len * 0.4 + side * 13.0, tip, dir * len * 0.4 - side * 13.0])
		draw_colored_polygon(pts, Color("3f7a2a").lerp(Color("6aa33c"), rng.randf()))
		draw_line(Vector2.ZERO, tip, Color("2a5a1c"), 1.5)
	draw_circle(Vector2.ZERO, 9.0, Color("6a4a2a"))
	for i in 3:
		draw_circle(Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5)), 3.5, Color("8a5a2a"))


func _draw_pillar() -> void:
	draw_rect(Rect2(Vector2(-24, -24) + _u(Vector2(5, 7)), Vector2(48, 48)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-24, -24, 48, 48), Color("b2a07c"))
	draw_rect(Rect2(-24, -24, 48, 48), Color("3d3320"), false, 2.0)
	draw_circle(Vector2.ZERO, 19.0, Color("cdbc98"))
	draw_circle(_u(Vector2(-4, -5)), 11.0, Color("e0d2b0"))
	draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, Color("3d3320"), 1.5)
	for i in 8:
		var a := TAU * float(i) / 8.0
		draw_line(Vector2(cos(a), sin(a)) * 12.0, Vector2(cos(a), sin(a)) * 19.0, Color(0.3, 0.25, 0.15, 0.6), 1.0)


func _draw_broken_pillar(rng: RandomNumberGenerator) -> void:
	draw_rect(Rect2(Vector2(-22, -22) + _u(Vector2(4, 6)), Vector2(44, 44)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-22, -22, 44, 44), Color("a08e6a"))
	draw_rect(Rect2(-22, -22, 44, 44), Color("3d3320"), false, 2.0)
	var stump := PackedVector2Array()
	for i in 12:
		var a := TAU * float(i) / 12.0
		stump.append(Vector2(cos(a), sin(a)) * (16.0 + rng.randf_range(-3.0, 3.0)))
	draw_colored_polygon(stump, Color("cdbc98"))
	draw_colored_polygon(_blob(8.0, 8, 0.2, rng, _u(Vector2(-3, -4))), Color("e0d2b0"))
	_outline(stump, Color("3d3320"), 1.5)
	for i in 3:
		var c := Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
		draw_colored_polygon(_blob(rng.randf_range(4.0, 8.0), 6, 0.3, rng, c), Color("bba98a"))


func _draw_rubble(rng: RandomNumberGenerator) -> void:
	for i in 9:
		var a := rng.randf() * TAU
		var c := Vector2(cos(a), sin(a)) * rng.randf_range(0.0, 20.0)
		var r := rng.randf_range(5.0, 11.0)
		draw_colored_polygon(_blob(r, 6, 0.3, rng, c + _u(Vector2(2, 3))), MapData.shadow_color(0.25))
		var blob := _blob(r, 6, 0.3, rng, c)
		draw_colored_polygon(blob, Color("a8967a").lerp(Color("d0c0a0"), rng.randf()))
		_outline(blob, Color(0.25, 0.2, 0.12, 0.7), 1.0)


# ---------------------------------------------------------------- snow theme

func _draw_pine(rng: RandomNumberGenerator) -> void:
	draw_colored_polygon(_blob(50.0, 16, 0.05, rng, _u(Vector2(10, 14))), Color(0.1, 0.15, 0.25, 0.28))
	var layers := [[52.0, Color("1f4a32")], [40.0, Color("2a6040")], [27.0, Color("367a4e")], [14.0, Color("46935e")]]
	var off := rng.randf() * TAU
	for l in layers:
		var r: float = l[0]
		var pts := PackedVector2Array()
		for i in 20:
			var a := off + TAU * float(i) / 20.0
			pts.append(Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.6))
		draw_colored_polygon(pts, l[1])
		# snow on the upper-left of each tier
		var sn := PackedVector2Array()
		for i in 20:
			var a2 := off + TAU * float(i) / 20.0
			var rr := (r if i % 2 == 0 else r * 0.6) * 0.8
			sn.append(Vector2(cos(a2), sin(a2)) * rr + _u(Vector2(-r * 0.1, -r * 0.12)))
		draw_colored_polygon(sn, Color(0.93, 0.96, 1.0, 0.55))
		_outline(pts, Color(0.05, 0.12, 0.08, 0.7), 1.0)
	draw_circle(Vector2.ZERO, 4.0, Color("f4f8ff"))


func _draw_snowdrift(rng: RandomNumberGenerator) -> void:
	draw_colored_polygon(_blob(34.0, 14, 0.15, rng, _u(Vector2(5, 7))), Color(0.45, 0.55, 0.75, 0.35))
	var base := _blob(32.0, 14, 0.15, rng)
	draw_colored_polygon(base, Color("e6eef8"))
	draw_colored_polygon(_blob(22.0, 12, 0.15, rng, _u(Vector2(-4, -5))), Color("f8fbff"))
	_outline(base, Color(0.55, 0.65, 0.8, 0.7), 1.5)


func _draw_campfire(rng: RandomNumberGenerator) -> void:
	draw_circle(Vector2.ZERO, 40.0, Color(1.0, 0.5, 0.15, 0.07))
	draw_circle(Vector2.ZERO, 28.0, Color(1.0, 0.55, 0.2, 0.12))
	for i in 9:
		var a := TAU * float(i) / 9.0
		var c := Vector2(cos(a), sin(a)) * 19.0
		draw_colored_polygon(_blob(5.5, 6, 0.25, rng, c), Color("6a6862").lerp(Color("9a9890"), rng.randf()))
	for i in 4:
		var a2 := PI * 0.25 + float(i) * PI * 0.5
		var d := Vector2(cos(a2), sin(a2)) * 13.0
		draw_line(-d, d, Color("4a2e18"), 5.0)
		draw_line(-d, d, Color("6a4524"), 2.5)
	# Animated flames: flickering tongues, pulsing core, rising embers
	var t := Time.get_ticks_msec() / 1000.0 + float(seed_v) * 1.7
	var pulse := 1.0 + 0.1 * sin(t * 9.0) + 0.06 * sin(t * 17.0)
	draw_circle(Vector2.ZERO, 11.0 * pulse, Color("b8300f"))
	for i in 7:
		var a := TAU * float(i) / 7.0 + 0.4 * sin(t * 2.0 + float(i))
		var dir := Vector2(cos(a), sin(a))
		var side := dir.orthogonal()
		var len := (13.0 + 4.0 * sin(t * 7.0 + float(i) * 2.3) + 2.0 * sin(t * 13.0 + float(i))) * pulse
		var pts := PackedVector2Array([dir * 2.0 + side * 4.0, dir * len, dir * 2.0 - side * 4.0])
		draw_colored_polygon(pts, Color("e8501a"))
		var pts2 := PackedVector2Array([dir * 1.5 + side * 2.5, dir * len * 0.65, dir * 1.5 - side * 2.5])
		draw_colored_polygon(pts2, Color("ff9a28"))
	draw_circle(Vector2.ZERO, 6.0 * pulse, Color("ff9a28"))
	draw_circle(Vector2.ZERO, 3.2 * (1.0 + 0.15 * sin(t * 12.0)), Color("ffe27a"))
	for i in 5:
		var ph := fposmod(t * 0.7 + float(i) * 0.2, 1.0)
		var ang := float(i) * 1.9 + t * 0.5
		var p := Vector2(cos(ang), sin(ang)) * (6.0 + ph * 22.0)
		draw_circle(p, 1.4 * (1.0 - ph), Color(1.0, 0.7, 0.2, 1.0 - ph))


func _process(delta: float) -> void:
	if _pickup_live:
		_tick_pickup(delta)
	if _away_live:
		_tick_away_point(delta)
	if kind == "campfire" or kind == "fireplace" or kind == "fireplace_wall" or ANIMATED_FIRES.has(kind):
		queue_redraw()
	if kind == "smoke" or kind == "wisp_smoke" or kind == "chimney_smoke":
		_smoke_t += delta
		queue_redraw()
	if _hit_flash > 0.0:  # barrel hit flash fading out
		_hit_flash = maxf(_hit_flash - delta, 0.0)
		queue_redraw()


## Square stone hearth: a border of fitted stones round a dark pit with glowing coals and flames.
func _draw_fireplace(rng: RandomNumberGenerator) -> void:
	var t := Time.get_ticks_msec() / 1000.0 + float(seed_v) * 1.7
	var pulse := 1.0 + 0.08 * sin(t * 9.0) + 0.05 * sin(t * 17.0)
	# Warm glow spilling onto the floor
	draw_circle(Vector2.ZERO, 46.0, Color(1.0, 0.5, 0.15, 0.06 * pulse))
	draw_circle(Vector2.ZERO, 36.0, Color(1.0, 0.55, 0.2, 0.10 * pulse))
	# Square stone border: 60x60 slab, 4 stones per side along a 12 px wide frame
	var half := 30.0
	draw_rect(Rect2(-half, -half, half * 2.0, half * 2.0), Color("2b2824"))
	var n := 5
	var step := half * 2.0 / float(n)
	for side in 4:
		for i in n:
			var along := -half + step * (float(i) + 0.5)
			var pos := Vector2(along, -half + 6.0)
			pos = pos.rotated(PI * 0.5 * float(side))
			var stone := Color("7c786f").lerp(Color("a39f94"), rng.randf()).darkened(rng.randf() * 0.2)
			var sr := Rect2(pos - Vector2(step, 12.0) * 0.5 + Vector2(0.5, 0.5), Vector2(step, 12.0) - Vector2(1, 1))
			if side % 2 == 1:
				sr = Rect2(pos - Vector2(12.0, step) * 0.5 + Vector2(0.5, 0.5), Vector2(12.0, step) - Vector2(1, 1))
			draw_rect(sr, stone)
			draw_rect(Rect2(sr.position, Vector2(sr.size.x, 1.5)), stone.lightened(0.18))
			draw_rect(sr, Color(0.08, 0.07, 0.06, 0.6), false, 1.0)
	draw_rect(Rect2(-half, -half, half * 2.0, half * 2.0), Color(0.08, 0.07, 0.06, 0.9), false, 1.5)
	# Ash pit and coals
	draw_rect(Rect2(-18, -18, 36, 36), Color("15110e"))
	draw_rect(Rect2(-16, -16, 32, 32), Color("3a1a0e"))
	draw_rect(Rect2(Vector2(-12, -12) * pulse, Vector2(24, 24) * pulse), Color("b8300f"))
	# Logs
	for i in 3:
		var a2 := float(i) * PI / 3.0 + 0.5
		var d := Vector2(cos(a2), sin(a2)) * 10.0
		draw_line(-d, d, Color("3a2412"), 4.5)
		draw_line(-d, d, Color("5c3c1e"), 2.2)
	# Flames
	for i in 6:
		var a3 := TAU * float(i) / 6.0 + 0.4 * sin(t * 2.0 + float(i))
		var dir := Vector2(cos(a3), sin(a3))
		var side := dir.orthogonal()
		var len := (11.0 + 3.5 * sin(t * 7.0 + float(i) * 2.3) + 2.0 * sin(t * 13.0 + float(i))) * pulse
		draw_colored_polygon(PackedVector2Array([dir * 2.0 + side * 3.6, dir * len, dir * 2.0 - side * 3.6]), Color("e8501a"))
		draw_colored_polygon(PackedVector2Array([dir * 1.5 + side * 2.2, dir * len * 0.65, dir * 1.5 - side * 2.2]), Color("ff9a28"))
	draw_circle(Vector2.ZERO, 5.5 * pulse, Color("ff9a28"))
	draw_circle(Vector2.ZERO, 3.0 * (1.0 + 0.15 * sin(t * 12.0)), Color("ffe27a"))
	# Rising sparks
	for i in 4:
		var ph := fposmod(t * 0.7 + float(i) * 0.25, 1.0)
		var ang := float(i) * 2.1 + t * 0.5
		draw_circle(Vector2(cos(ang), sin(ang)) * (5.0 + ph * 18.0), 1.3 * (1.0 - ph), Color(1.0, 0.7, 0.2, 1.0 - ph))


## Square stone chimney top seen from above: a ring of rough blocks round a black flue.
func _draw_chimney_stone(rng: RandomNumberGenerator) -> void:
	var h := 22.0  # half width
	draw_rect(Rect2(Vector2(-h, -h) + _u(Vector2(3, 4)), Vector2(h, h) * 2.0), MapData.shadow_color(0.3))
	draw_rect(Rect2(-h, -h, h * 2.0, h * 2.0), Color("6e6b64"))
	# Blocks: 4 per side along the outer ring (ring is 8px thick).
	var step := h * 2.0 / 4.0
	for i in 4:
		for side in 4:
			var a := Vector2(-h + i * step, -h)
			var sz := Vector2(step, 8.0)
			var r := Rect2(a, sz)
			match side:
				1: r = Rect2(Vector2(h - 8.0, -h + i * step), Vector2(8.0, step))
				2: r = Rect2(Vector2(-h + i * step, h - 8.0), sz)
				3: r = Rect2(Vector2(-h, -h + i * step), Vector2(8.0, step))
			var t := rng.randf_range(-0.1, 0.1)
			draw_rect(r.grow(-0.5), Color("8f8b82").lightened(t) if t > 0.0 else Color("8f8b82").darkened(-t))
			draw_rect(r, Color(0.15, 0.13, 0.12, 0.8), false, 1.0)
	# Black flue.
	var f := h - 8.0
	draw_rect(Rect2(-f, -f, f * 2.0, f * 2.0), Color.BLACK)
	draw_rect(Rect2(-f, -f, f * 2.0, f * 2.0), Color(0.1, 0.09, 0.08), false, 1.0)
	draw_rect(Rect2(-h, -h, h * 2.0, h * 2.0), Color(0.12, 0.1, 0.09, 0.9), false, 1.5)


## Round metal chimney pipe seen from above: a steel rim and cap ring round a black opening.
func _draw_chimney_metal() -> void:
	draw_circle(_u(Vector2(3, 4)), 14.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 14.0, Color("5d646c"))
	draw_circle(Vector2.ZERO, 12.0, Color("8d949c"))
	draw_arc(Vector2.ZERO, 10.5, PI * 0.9, PI * 1.6, 12, Color("c3c9cf"), 1.5)  # highlight, upper-left
	draw_circle(Vector2.ZERO, 8.0, Color("4a5058"))
	draw_circle(Vector2.ZERO, 7.0, Color.BLACK)
	draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 24, Color(0.1, 0.11, 0.12, 0.95), 1.5)


func _draw_stump() -> void:
	# No drop shadow: a stump sits flush with the ground.
	draw_circle(Vector2.ZERO, 15.0, Color("4e3420"))
	draw_circle(Vector2.ZERO, 12.0, Color("a07a4a"))
	draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 16, Color("6e4e2a"), 1.0)
	draw_arc(Vector2.ZERO, 4.0, 0.0, TAU, 12, Color("6e4e2a"), 1.0)
	draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 20, Color(0.12, 0.08, 0.04, 0.8), 1.5)


# ---------------------------------------------------------------- town theme

func _draw_stall() -> void:
	var w := 96.0
	var h := 64.0
	draw_rect(Rect2(Vector2(-w * 0.5, -h * 0.5) + _u(Vector2(6, 8)), Vector2(w, h)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h), Color("6a4a2a"))
	# striped awning
	var stripes := 8
	var sw := w / float(stripes)
	for i in stripes:
		var col := Color("c23b3b") if i % 2 == 0 else Color("f1e9d8")
		draw_rect(Rect2(-w * 0.5 + i * sw, -h * 0.5, sw, h - 8.0), col)
		draw_circle(Vector2(-w * 0.5 + i * sw + sw * 0.5, h * 0.5 - 8.0), sw * 0.5, col)
	draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h - 8.0), Color(0.15, 0.08, 0.05, 0.8), false, 2.0)
	draw_line(Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), Color(0, 0, 0, 0.18), 1.0)


func _draw_fountain() -> void:
	draw_circle(_u(Vector2(6, 8)), 50.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 50.0, Color("8a867c"))
	draw_circle(Vector2.ZERO, 43.0, Color("b0aa9c"))
	draw_circle(Vector2.ZERO, 37.0, Color("3f8ea0"))
	draw_circle(Vector2.ZERO, 30.0, Color("58a8b8"))
	draw_arc(Vector2.ZERO, 22.0, 0.3, 2.0, 12, Color(1, 1, 1, 0.35), 2.0)
	draw_arc(Vector2.ZERO, 30.0, 3.5, 5.2, 12, Color(1, 1, 1, 0.3), 2.0)
	draw_arc(Vector2.ZERO, 50.0, 0.0, TAU, 32, Color(0.12, 0.11, 0.1, 0.9), 2.0)
	draw_arc(Vector2.ZERO, 37.0, 0.0, TAU, 28, Color(0.12, 0.11, 0.1, 0.7), 1.5)
	draw_circle(Vector2.ZERO, 11.0, Color("9e9a90"))
	draw_circle(_u(Vector2(-2, -3)), 6.0, Color("c8c3b6"))
	draw_circle(Vector2.ZERO, 3.0, Color("d8f4f8"))


func _draw_lamppost() -> void:
	draw_circle(Vector2.ZERO, 30.0, Color(1.0, 0.8, 0.4, 0.08))
	draw_circle(Vector2.ZERO, 18.0, Color(1.0, 0.8, 0.4, 0.16))
	draw_circle(_u(Vector2(2, 3)), 7.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 7.0, Color("23252b"))
	draw_circle(Vector2.ZERO, 5.0, Color("ffd98a"))
	draw_circle(Vector2.ZERO, 2.5, Color("fff4c8"))
	draw_arc(Vector2.ZERO, 7.0, 0.0, TAU, 14, Color("0e0f12"), 1.5)


func _draw_cart() -> void:
	var w := 84.0
	var h := 52.0
	draw_rect(Rect2(Vector2(-w * 0.5, -h * 0.5) + _u(Vector2(5, 7)), Vector2(w, h)), MapData.shadow_color(0.3))
	# wheels
	for sy in [-1.0, 1.0]:
		draw_rect(Rect2(-14, sy * (h * 0.5) - 5.0, 28, 10), Color("2a1c10"))
	# handles
	draw_line(Vector2(-w * 0.5, -10), Vector2(-w * 0.5 - 22, -14), Color("5e4023"), 4.0)
	draw_line(Vector2(-w * 0.5, 10), Vector2(-w * 0.5 - 22, 14), Color("5e4023"), 4.0)
	draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h), Color("7a5530"))
	for i in 5:
		draw_line(Vector2(-w * 0.5, -h * 0.5 + i * h / 5.0), Vector2(w * 0.5, -h * 0.5 + i * h / 5.0), Color("4a3018"), 1.0)
	draw_rect(Rect2(-w * 0.5, -h * 0.5, w, h), Color("1d1209"), false, 2.5)
	draw_rect(Rect2(-w * 0.5 + 6, -h * 0.5 + 6, w - 12, h - 12), Color("d6b45a"))
	for i in 6:
		draw_circle(Vector2(-26 + i * 10.0, -8 + (i % 2) * 14.0), 5.5, Color("c9a23e"))
	draw_rect(Rect2(-w * 0.5 + 6, -h * 0.5 + 6, w - 12, h - 12), Color("6a4e14"), false, 1.0)


func _draw_haybale(rng: RandomNumberGenerator) -> void:
	draw_rect(Rect2(Vector2(-22, -15) + _u(Vector2(4, 5)), Vector2(44, 30)), MapData.shadow_color(0.3))
	var tones := [Color("e6c860"), Color("c9a23e"), Color("a8862a"), Color("f0d986"), Color("8f6f22")]
	draw_rect(Rect2(-22, -15, 44, 30), Color("d6b44a"))
	# Packed straw runs along the bale: light and dark bands, then many short strands on top.
	for r in 6:
		var y0 := -15.0 + r * 5.0
		draw_rect(Rect2(-22, y0, 44, 5), Color(0.55, 0.4, 0.1, 0.10 + 0.12 * float(r % 2)))
	for i in 90:
		var x := rng.randf_range(-21, 21)
		var y := rng.randf_range(-14, 14)
		var len := rng.randf_range(4.0, 11.0)
		var tilt := rng.randf_range(-0.12, 0.12)
		var col: Color = tones[rng.randi() % tones.size()]
		col.a = rng.randf_range(0.55, 0.95)
		draw_line(Vector2(x, y), Vector2(clampf(x + len, -22, 22), clampf(y + len * tilt, -15, 15)), col, rng.randf_range(0.7, 1.3))
	# Binding twine, with a little shadow on each side so the strings sit in the straw.
	for x in [-11.0, 11.0]:
		draw_line(Vector2(x - 1.5, -15), Vector2(x - 1.5, 15), Color(0.35, 0.22, 0.05, 0.35), 1.0)
		draw_line(Vector2(x, -15), Vector2(x, 15), Color("6a4a1c"), 2.0)
		draw_line(Vector2(x + 1.0, -15), Vector2(x + 1.0, 15), Color("b08a4a"), 0.8)
	# Soft shading on the long edges for a rounded look.
	draw_rect(Rect2(-22, -15, 44, 4), Color(1.0, 0.95, 0.7, 0.16))
	draw_rect(Rect2(-22, 11, 44, 4), Color(0.25, 0.15, 0.0, 0.2))
	draw_rect(Rect2(-22, -15, 44, 30), Color("5a4010"), false, 2.0)
	# Loose stalks poking out of the sides.
	for i in 9:
		var side := -1.0 if i % 2 == 0 else 1.0
		var py := rng.randf_range(-13, 13)
		var tip := Vector2(side * (22.0 + rng.randf_range(2.0, 5.0)), py + rng.randf_range(-3, 3))
		draw_line(Vector2(side * 21.0, py), tip, tones[rng.randi() % tones.size()], 1.0)


## A loose heap of straw: ragged blob with many criss-crossing strands and a few stray ones.
func _draw_hay_pile(rng: RandomNumberGenerator) -> void:
	var tones := [Color("e6c860"), Color("d6b44a"), Color("c9a23e"), Color("a8862a"), Color("f0d986"), Color("8f6f22")]
	var n := 16
	var outline := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var r := rng.randf_range(17.0, 26.0)
		outline.append(Vector2(cos(a) * r * 1.1, sin(a) * r * 0.9))
	var shadow := PackedVector2Array()
	for p in outline:
		shadow.append(p + _u(Vector2(4, 5)))
	draw_colored_polygon(shadow, MapData.shadow_color(0.28))
	draw_colored_polygon(outline, Color("a8862a"))
	# Inner, lighter heap so it reads as mounded.
	var inner := PackedVector2Array()
	for p in outline:
		inner.append(p * 0.72)
	draw_colored_polygon(inner, Color("c9a23e"))
	for i in 140:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * 21.0
		var c := Vector2(cos(a) * d * 1.05, sin(a) * d * 0.85)
		var ang := rng.randf() * TAU
		var v := Vector2(cos(ang), sin(ang)) * rng.randf_range(4.0, 10.0)
		var col: Color = tones[rng.randi() % tones.size()]
		col.a = rng.randf_range(0.6, 1.0)
		draw_line(c - v * 0.5, c + v * 0.5, col, rng.randf_range(0.8, 1.4))
	# Light on the upper-left of the heap, shade on the lower-right.
	draw_circle(Vector2(-6, -6), 9.0, Color(1.0, 0.95, 0.7, 0.12))
	draw_circle(Vector2(8, 8), 10.0, Color(0.25, 0.15, 0.0, 0.1))
	for i in 12:  # strays lying around the edge
		var a := rng.randf() * TAU
		var base := Vector2(cos(a) * 25.0, sin(a) * 21.0)
		var ang := rng.randf() * TAU
		draw_line(base, base + Vector2(cos(ang), sin(ang)) * rng.randf_range(4.0, 9.0), tones[rng.randi() % tones.size()], 1.0)


# ---------------------------------------------------------------- covered wagon theme
# Parts are drawn with the wagon's length along local y; the hitch end of a wagon is -y.

## Seen from above a wheel is its rim edge-on: a narrow wooden band with an iron tyre,
## spoke ends showing along it and the hub poking out on the outer (+x) side.
func _draw_wagon_wheel() -> void:
	var w := 10.0
	var h := 46.0
	var r := Rect2(-w * 0.5, -h * 0.5, w, h)
	draw_rect(Rect2(r.position + _u(Vector2(3, 4)), r.size), MapData.shadow_color(0.32))
	draw_rect(r, Color("4a3018"))
	for i in 6:  # spoke ends / felloe joints
		var y := -h * 0.5 + 4.0 + i * (h - 8.0) / 5.0
		draw_line(Vector2(-w * 0.5, y), Vector2(w * 0.5, y), Color("2a1a0c"), 1.2)
	draw_rect(Rect2(-w * 0.5 + 2.5, -h * 0.5, w - 5.0, h), Color(0.62, 0.42, 0.24, 0.35))  # worn top of the rim
	draw_rect(r, Color("1b1b1e"), false, 2.0)  # iron tyre
	draw_line(Vector2(-w * 0.5 + 1.0, -h * 0.5 + 3.0), Vector2(-w * 0.5 + 1.0, h * 0.5 - 3.0), Color(0.6, 0.6, 0.64, 0.55), 1.0)
	# Hub and axle cap on the outside.
	draw_rect(Rect2(w * 0.5 - 1.0, -6.0, 6.0, 12.0), Color("5a3c20"))
	draw_rect(Rect2(w * 0.5 - 1.0, -6.0, 6.0, 12.0), Color("1d1209"), false, 1.0)
	draw_circle(Vector2(w * 0.5 + 5.5, 0), 3.2, Color("2b2b30"))
	draw_circle(Vector2(w * 0.5 + 5.0, -0.8), 1.2, Color(0.75, 0.75, 0.8, 0.7))


## Tongue (pole) running forward from the wagon, ending in the doubletree crossbar with two
## singletrees where the team is hitched. The attachment end is +y, the team end is -y.
func _draw_wagon_hitch() -> void:
	var wood := Color("6b4526")
	var wood_hi := Color("8f6338")
	var dark := Color("1d1209")
	var iron := Color("2b2b30")
	var sh := _u(Vector2(3, 4))
	# shadow
	draw_line(Vector2(0, 58) + sh, Vector2(0, -46) + sh, MapData.shadow_color(0.3), 6.0)
	draw_rect(Rect2(Vector2(-36, -50) + sh, Vector2(72, 7)), MapData.shadow_color(0.3))
	# hounds: diagonal braces from the front axle to the tongue
	for sx in [-1.0, 1.0]:
		draw_line(Vector2(sx * 16.0, 58), Vector2(0, 30), dark, 4.0)
		draw_line(Vector2(sx * 16.0, 58), Vector2(0, 30), wood, 2.5)
	# tongue
	draw_line(Vector2(0, 60), Vector2(0, -46), dark, 6.0)
	draw_line(Vector2(0, 60), Vector2(0, -46), wood, 4.0)
	draw_line(Vector2(-0.8, 58), Vector2(-0.8, -44), wood_hi, 1.2)
	# doubletree crossbar
	draw_rect(Rect2(-36, -50, 72, 7), wood)
	draw_rect(Rect2(-36, -50, 72, 7), dark, false, 1.5)
	draw_circle(Vector2(0, -46.5), 3.0, iron)  # pin through the tongue
	# singletrees, chained to the crossbar ends
	for sx in [-1.0, 1.0]:
		var cx: float = sx * 26.0  # sx comes from an untyped array, so the type is given explicitly
		draw_line(Vector2(cx, -50), Vector2(cx, -58), iron, 1.5)
		draw_rect(Rect2(cx - 14.0, -62, 28, 5), wood)
		draw_rect(Rect2(cx - 14.0, -62, 28, 5), dark, false, 1.2)
		for ex in [-14.0, 14.0]:  # trace hooks
			draw_circle(Vector2(cx + ex, -59.5), 2.0, iron)
	# neck yoke ring at the tip of the tongue
	draw_arc(Vector2(0, -46), 5.0, 0.0, TAU, 12, iron, 1.5)


## Driver's bench across the front of the bed, with a footboard.
func _draw_wagon_seat() -> void:
	draw_rect(Rect2(Vector2(-34, -10) + _u(Vector2(2, 3)), Vector2(68, 20)), MapData.shadow_color(0.28))
	draw_rect(Rect2(-34, -10, 68, 6), Color("4a3018"))  # footboard
	draw_rect(Rect2(-30, -4, 60, 12), Color("8f6338"))  # seat plank
	draw_line(Vector2(-30, 2), Vector2(30, 2), Color("5e4023"), 1.0)
	draw_rect(Rect2(-30, 7, 60, 3), Color("3a2614"))  # backrest rail
	draw_rect(Rect2(-30, -4, 60, 14), Color("1d1209"), false, 1.5)
	for sx in [-1.0, 1.0]:
		draw_circle(Vector2(sx * 27.0, 2), 1.4, Color("2b2b30"))  # iron brackets


## Travel trunk: domed wooden chest with iron bands and a brass lock.
func _draw_trunk() -> void:
	draw_rect(Rect2(Vector2(-16, -11) + _u(Vector2(3, 4)), Vector2(32, 22)), MapData.shadow_color(0.3))
	draw_rect(Rect2(-16, -11, 32, 22), Color("6a3f22"))
	draw_rect(Rect2(-16, -11, 32, 9), Color("84522c"))  # lit side of the domed lid
	for x in [-9.0, 9.0]:
		draw_rect(Rect2(x - 1.5, -11, 3, 22), Color("2f2f34"))  # iron straps
	draw_rect(Rect2(-16, -11, 32, 22), Color("1d1209"), false, 1.5)
	if opened:
		# Lid thrown back: dark empty inside, lid flipped up along the top edge.
		draw_rect(Rect2(-13, -8, 26, 17), Color("2a1a0c"))
		_draw_water_fill(Rect2(-13, -8, 26, 17))
		draw_rect(Rect2(-13, -8, 26, 17), Color("1a1008"), false, 1.5)
		draw_rect(Rect2(-16, -19, 32, 8), Color("84522c"))
		draw_rect(Rect2(-16, -19, 32, 8), Color("1d1209"), false, 1.5)
		return
	draw_rect(Rect2(-2.5, 7, 5, 4), Color("d4b050"))  # lock plate
	draw_circle(Vector2(0, 9), 0.9, Color("3a2a10"))


## Rolled-out blanket with a pillow; colour picked from the seed.
func _draw_bedroll(rng: RandomNumberGenerator) -> void:
	var cols := [Color("7a3a30"), Color("3d5f7a"), Color("5c6b3a"), Color("8a6a3a")]
	var c: Color = cols[rng.randi() % cols.size()]
	draw_rect(Rect2(Vector2(-14, -26) + _u(Vector2(2, 3)), Vector2(28, 52)), MapData.shadow_color(0.22))
	draw_rect(Rect2(-14, -26, 28, 52), c)
	draw_rect(Rect2(-14, -6, 28, 32), c.darkened(0.15))  # folded-back top blanket
	for y in [-2.0, 10.0, 22.0]:
		draw_line(Vector2(-14, y), Vector2(14, y), c.lightened(0.2), 1.0)  # woven stripes
	draw_rect(Rect2(-14, -26, 28, 52), c.darkened(0.5), false, 1.2)
	draw_rect(Rect2(-10, -23, 20, 12), Color("e4dcc8"))  # pillow
	draw_rect(Rect2(-10, -23, 20, 12), Color("8a8270"), false, 1.0)


## Two or three tied burlap grain sacks.
func _draw_sacks(rng: RandomNumberGenerator) -> void:
	var n := 2 + rng.randi() % 2
	for i in n:
		var p := Vector2(-7.0 + i * 8.0, rng.randf_range(-5.0, 5.0))
		var r := rng.randf_range(8.0, 10.0)
		draw_circle(p + _u(Vector2(2, 3)), r, MapData.shadow_color(0.25))
		draw_circle(p, r, Color("b39a6a"))
		draw_circle(p + _u(Vector2(-2, -2)), r * 0.55, Color("c9b282"))
		draw_arc(p, r, 0.0, TAU, 16, Color("6e5a36"), 1.2)
		draw_circle(p, 2.2, Color("7a6440"))  # tied neck
		draw_line(p + Vector2(-2.5, -2), p + Vector2(2.5, 2), Color("4a3a20"), 1.0)


## Small hanging lantern; the light itself comes from the prop's light settings.
func _draw_wagon_lantern() -> void:
	draw_circle(Vector2.ZERO, 22.0, Color(1.0, 0.8, 0.45, 0.07))
	draw_circle(Vector2.ZERO, 12.0, Color(1.0, 0.8, 0.45, 0.15))
	draw_circle(_u(Vector2(2, 3)), 6.0, MapData.shadow_color(0.3))
	draw_rect(Rect2(-5, -5, 10, 10), Color("2b2b30"))
	draw_rect(Rect2(-3.5, -3.5, 7, 7), Color("ffd27a"))
	draw_circle(Vector2.ZERO, 1.8, Color("fff4c8"))
	draw_line(Vector2(-5, 0), Vector2(5, 0), Color("2b2b30"), 1.0)
	draw_line(Vector2(0, -5), Vector2(0, 5), Color("2b2b30"), 1.0)
	draw_arc(Vector2(0, -6), 3.0, PI, TAU, 8, Color("2b2b30"), 1.2)  # bail handle


# ---------------------------------------------------------------- swamp theme

func _draw_dead_tree(rng: RandomNumberGenerator) -> void:
	draw_colored_polygon(_blob(40.0, 14, 0.15, rng, _u(Vector2(8, 10))), MapData.shadow_color(0.22))
	var n := 7
	var off := rng.randf() * TAU
	for i in n:
		var a := off + TAU * float(i) / float(n) + rng.randf_range(-0.2, 0.2)
		var dir := Vector2(cos(a), sin(a))
		var len := rng.randf_range(34.0, 48.0)
		var mid := dir * len * 0.55
		var tip := mid + dir.rotated(rng.randf_range(-0.6, 0.6)) * len * 0.45
		draw_line(Vector2.ZERO, mid, Color("3a3028"), 5.0)
		draw_line(mid, tip, Color("3a3028"), 3.0)
		draw_line(mid, mid + dir.rotated(0.8) * len * 0.3, Color("3a3028"), 2.0)
		draw_line(mid, mid + dir.rotated(-0.8) * len * 0.3, Color("3a3028"), 2.0)
		draw_line(Vector2.ZERO, mid, Color("5a4a3c"), 2.0)
		# hanging moss
		draw_circle(tip, 3.0, Color(0.35, 0.5, 0.25, 0.7))
	draw_circle(Vector2.ZERO, 8.0, Color("2e251d"))
	draw_circle(_u(Vector2(-2, -2)), 5.0, Color("4a3c30"))


func _draw_reeds(rng: RandomNumberGenerator) -> void:
	for i in 22:
		var a := rng.randf() * TAU
		var base := Vector2(cos(a), sin(a)) * rng.randf_range(0.0, 14.0)
		var tip := base + Vector2(cos(a), sin(a)) * rng.randf_range(8.0, 16.0) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		draw_line(base, tip, Color("4f6a2a").lerp(Color("8a9a4a"), rng.randf()), 1.8)
		if i % 4 == 0:
			draw_circle(tip, 2.4, Color("6a4a2a"))


func _draw_lilypad(rng: RandomNumberGenerator) -> void:
	for i in 3:
		var c := Vector2(rng.randf_range(-12, 12), rng.randf_range(-12, 12))
		var r := rng.randf_range(8.0, 11.0)
		var gap := rng.randf() * TAU
		var pts := PackedVector2Array([c])
		for k in 15:
			var a := gap + 0.5 + (TAU - 1.0) * float(k) / 14.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, Color("3f7a32").lerp(Color("5a9a3e"), rng.randf()))
		draw_line(c, c + Vector2(cos(gap + 3.0), sin(gap + 3.0)) * r * 0.7, Color("2a5a22"), 1.0)
		if i == 0:
			draw_circle(c, 3.0, Color("f4a8c0"))
			draw_circle(c, 1.4, Color("fff0a8"))


func _draw_mushroom(rng: RandomNumberGenerator) -> void:
	for i in 3:
		var c := Vector2(rng.randf_range(-7, 7), rng.randf_range(-7, 7))
		var r := rng.randf_range(4.5, 7.0)
		draw_circle(c + _u(Vector2(1.5, 2)), r, MapData.shadow_color(0.3))
		draw_circle(c, r, Color("a8342e") if i != 1 else Color("c8a46a"))
		draw_circle(c, r * 0.55, Color("d4524a") if i != 1 else Color("e6c88a"))
		draw_circle(c + Vector2(-r * 0.2, -r * 0.2), r * 0.18, Color("f4f0e0"))


# ---------------------------------------------------------------- burning village theme

## Animated top-down flames: a glowing pool, layered tongues (red, orange, yellow), a hot core and
## rising sparks. `r` is the fire's radius, `tongues` the number of flame tongues round the centre.
func _draw_flames(c: Vector2, r: float, tongues: int, t: float, phase: float) -> void:
	var pulse := 1.0 + 0.09 * sin(t * 9.0 + phase) + 0.05 * sin(t * 17.0 + phase * 2.0)
	draw_circle(c, r * 2.0, Color(1.0, 0.45, 0.12, 0.05 * pulse))
	draw_circle(c, r * 1.5, Color(1.0, 0.5, 0.15, 0.09 * pulse))
	draw_circle(c, r * 1.15, Color(0.75, 0.2, 0.05, 0.85))
	for layer in 3:
		var cols := [Color("d8340e"), Color("ff7a1c"), Color("ffd24a")]
		var k := 1.0 - float(layer) * 0.3  # inner layers are shorter and thinner
		for i in tongues:
			var a := TAU * float(i) / float(tongues) + 0.5 * sin(t * 1.8 + float(i) + phase) + float(layer) * 0.25
			var dir := Vector2(cos(a), sin(a))
			var side := dir.orthogonal()
			var ln := (r * 1.05 + r * 0.22 * sin(t * 7.0 + float(i) * 2.3 + phase) + r * 0.1 * sin(t * 13.0 + float(i))) * pulse * k
			var w := r * 0.3 * k
			draw_colored_polygon(PackedVector2Array([c + dir * r * 0.1 + side * w, c + dir * ln, c + dir * r * 0.1 - side * w]), cols[layer])
	draw_circle(c, r * 0.5 * pulse, Color("ff9a28"))
	draw_circle(c, r * 0.28 * (1.0 + 0.15 * sin(t * 12.0 + phase)), Color("fff0a0"))
	for i in 7:
		var ph := fposmod(t * 0.6 + float(i) * 0.15 + phase, 1.0)
		var ang := float(i) * 2.1 + t * 0.6
		draw_circle(c + Vector2(cos(ang), sin(ang)) * (r * 0.3 + ph * r * 1.6), maxf(r * 0.06, 1.0) * (1.0 - ph), Color(1.0, 0.75, 0.25, 1.0 - ph))


func _fire_time() -> float:
	return Time.get_ticks_msec() / 1000.0 + float(seed_v) * 1.7


## Large blaze for a burning building: scorched ground, collapsed charred timbers and big flames.
## Place it over a "Burning: ..." roof so the fire seems to break through.
func _draw_building_fire(rng: RandomNumberGenerator) -> void:
	var t := _fire_time()
	draw_colored_polygon(_blob(54.0, 16, 0.2, rng), Color(0.05, 0.035, 0.03, 0.85))
	draw_colored_polygon(_blob(40.0, 14, 0.25, rng), Color(0.12, 0.06, 0.03, 0.9))
	for i in 6:  # fallen beams
		var a := rng.randf() * TAU
		var d := Vector2(cos(a), sin(a)) * rng.randf_range(16.0, 36.0)
		var dir := Vector2(cos(a + 1.2), sin(a + 1.2)) * rng.randf_range(12.0, 22.0)
		draw_line(d - dir, d + dir, Color("0e0a07"), 6.0)
		draw_line(d - dir, d + dir, Color("2a1a10"), 3.0)
		draw_line(d - dir * 0.6, d + dir * 0.2, Color(1.0, 0.45, 0.1, 0.55 + 0.25 * sin(t * 6.0 + float(i))), 1.5)
	_draw_flames(Vector2.ZERO, 30.0, 9, t, 0.0)
	for i in 3:  # smaller side flames
		var a2 := rng.randf() * TAU
		_draw_flames(Vector2(cos(a2), sin(a2)) * 30.0, 13.0, 6, t, float(i) * 1.3 + 0.7)


func _draw_small_fire(rng: RandomNumberGenerator) -> void:
	var t := _fire_time()
	draw_colored_polygon(_blob(24.0, 10, 0.25, rng), Color(0.06, 0.04, 0.03, 0.8))
	for i in 5:
		var a := rng.randf() * TAU
		var d := Vector2(cos(a), sin(a)) * rng.randf_range(4.0, 14.0)
		var dir := Vector2(cos(a + 1.0), sin(a + 1.0)) * rng.randf_range(5.0, 10.0)
		draw_line(d - dir, d + dir, Color("1a110a"), 3.5)
	_draw_flames(Vector2.ZERO, 12.0, 6, t, 0.4)


func _draw_charred_beams(rng: RandomNumberGenerator) -> void:
	for i in 5:
		var a := rng.randf_range(-0.5, 0.5) + (PI * 0.5 if i % 2 == 1 else 0.0)
		var c := Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14))
		var h := Vector2(cos(a), sin(a)) * rng.randf_range(16.0, 30.0)
		draw_line(c - h + _u(Vector2(2, 3)), c + h + _u(Vector2(2, 3)), MapData.shadow_color(0.3), 7.0)
		draw_line(c - h, c + h, Color("0c0907"), 7.0)
		draw_line(c - h, c + h, Color("241812"), 4.5)
		draw_line(c - h * 0.9, c + h * 0.9, Color("3a2a20"), 1.2)
		for k in 3:  # cracked, glowing patches
			var p := c + h * rng.randf_range(-0.8, 0.8)
			draw_circle(p, rng.randf_range(0.8, 1.6), Color(1.0, 0.5, 0.12, 0.7))


## Dead tree stripped by fire: black boughs with a few embers still burning at the tips.
func _draw_burnt_tree(rng: RandomNumberGenerator) -> void:
	var t := _fire_time()
	draw_colored_polygon(_blob(34.0, 14, 0.15, rng, _u(Vector2(7, 9))), MapData.shadow_color(0.25))
	draw_colored_polygon(_blob(26.0, 14, 0.2, rng), Color(0.08, 0.07, 0.06, 0.7))  # ash on the ground
	var off := rng.randf() * TAU
	var tips: Array = []
	for i in 7:
		var a := off + TAU * float(i) / 7.0 + rng.randf_range(-0.2, 0.2)
		var dir := Vector2(cos(a), sin(a))
		var len := rng.randf_range(30.0, 44.0)
		var mid := dir * len * 0.55
		var tip := mid + dir.rotated(rng.randf_range(-0.6, 0.6)) * len * 0.45
		draw_line(Vector2.ZERO, mid, Color("0d0a08"), 5.0)
		draw_line(mid, tip, Color("0d0a08"), 3.0)
		draw_line(mid, mid + dir.rotated(0.8) * len * 0.3, Color("0d0a08"), 2.0)
		draw_line(Vector2.ZERO, mid, Color("2a2018"), 2.0)
		tips.append(tip)
	draw_circle(Vector2.ZERO, 5.0, Color("0d0a08"))
	for i in tips.size():
		if i % 3 == 0:  # burning tips
			_draw_flames(tips[i], 4.5, 4, t, float(i))
		else:
			draw_circle(tips[i], 1.6, Color(1.0, 0.5, 0.12, 0.6 + 0.3 * sin(t * 5.0 + float(i))))


func _draw_burning_barrel() -> void:
	var t := _fire_time()
	draw_circle(_u(Vector2(3, 4)), 14.0, MapData.shadow_color(0.3))
	draw_circle(Vector2.ZERO, 14.0, Color("1c120a"))
	draw_circle(Vector2.ZERO, 11.0, Color("3a2514"))
	draw_arc(Vector2.ZERO, 12.5, 0.0, TAU, 24, Color("0c0c0c"), 1.5)
	draw_circle(Vector2.ZERO, 9.0, Color("120a05"))
	_draw_flames(Vector2.ZERO, 9.0, 6, t, 1.1)
