class_name MapRenderer
extends Node2D

const SplinterWall := preload("res://scripts/splinter_wall_node.gd")
const BarnWall := preload("res://scripts/barn_wall_node.gd")
const EdgeWall := preload("res://scripts/edge_wall_node.gd")
const StoneBrickWall := preload("res://scripts/stone_brick_wall_node.gd")
## Builds the visual (and optionally physical) scene for a map Dictionary.
## Layers: terrain polygons -> walls -> props -> lights, plus a CanvasModulate for ambient light.

var data: Dictionary = {}
var physics_enabled := false
var lighting_enabled := true

var _terrain := Node2D.new()
var _walls := Node2D.new()
var _props := Node2D.new()
var _npcs := Node2D.new()
var _animals := Node2D.new()
var _openings := Node2D.new()
var _lights := Node2D.new()
var _roofs := Node2D.new()
var _prop_nodes: Array = []    # PropNode per data["props"] entry
var _prop_lights := {}          # prop index -> its PointLight2D (torches, lanterns...)
var _light_nodes: Array = []   # PointLight2D per data["lights"] entry
var _poly_nodes: Array = []    # terrain node per data["polygons"] entry (null if < 3 points)
var _roof_items: Array = []  # [{node: Node2D, pts: PackedVector2Array, mats: Array[ShaderMaterial], alpha: float}]
var roofs_visible := true
var _mod := CanvasModulate.new()
var _flicker: Array = []
var _time := 0.0
var _canopies: Array = []

# ---- levels (basement 0, ground floor 1, second floor 2; see MapData.level_shown) ----
## The level everything is seen from. Static so characters and doors can ask without a reference.
static var active_level := 1
var current_level := 1
## Editor: draw every level at once (the other levels dimmed).
var show_all_levels := false
var _last_lifted_upper := ""  # play-test: last _lifted_upper_key() (buildings looked into from below)
## Play-test: the second floor's solid floor polygons, joined into groups where they touch or
## overlap ([{polys: [PackedVector2Array], cents: [Vector2]}]), built lazily after the terrain.
var _floor_groups: Array = []
var _floor_groups_ok := false
var _lifted_floors: Array = []  # the groups the player is standing under (not drawn)
var _lifted_floor_key := ""
var _stairs := Node2D.new()
var _lv: Array = []  # [{n: Node, kind: String, level: int, c: Vector2, body: bool, layer: int}]
var _bg_node: Node2D     # the theme's background
var _dirt_node: Node2D   # the basement's background
var _wall_level := 1     # level / centre of the wall being built (see _build_walls)
var _wall_centre := Vector2.ZERO
var _wall_indoor := false  # the wall being built belongs to a building (see _is_building_wall)
var _ent_t := 0.0
const OTHER_LEVEL_DIM := 0.35

const CANOPY_FADE_ALPHA := 0.4
const CHARACTER_OCCLUDER_LAYER := 2  # light occluder layer used by the player and NPCs
const WINDOW_OCCLUDER_LAYER := 4  # light occluder layer of intact window glass (passes half the light, see _add_light)
var _lights_split := false  # lights were built as half-strength pairs because the map has windows

static var _light_tex: Texture2D
static var _water_shader: Shader

## Terrain types drawn with the animated water shader.
const WATER_TYPES := ["water", "oasis", "icy_water", "bog", "ocean", "lagoon", "sewer"]

## Water types drawn with the rough-sea shader (whitecaps) instead of the calm caustic one.
const ROUGH_WATER_TYPES := ["ocean"]

static var _ocean_shader: Shader


## Churning sea: warped, tileable fractal noise gives dark troughs and white foam streaks.
static func ocean_shader() -> Shader:
	if _ocean_shader == null:
		_ocean_shader = Shader.new()
		_ocean_shader.code = """
shader_type canvas_item;

float hash21(vec2 p, float per) {
	p = mod(p, per);
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i, per), hash21(i + vec2(1.0, 0.0), per), f.x),
			mix(hash21(i + vec2(0.0, 1.0), per), hash21(i + vec2(1.0, 1.0), per), f.x), f.y);
}

float fbm(vec2 p, float per) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p, per);
		p *= 2.0;
		per *= 2.0;
		a *= 0.5;
	}
	return s;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * 0.05;
	vec2 p = uv * 4.0;
	vec2 q = vec2(fbm(p + vec2(t, 0.0), 4.0), fbm(p + vec2(0.0, -t) + 3.7, 4.0));
	float n = fbm(p + 2.2 * (q - 0.5) + vec2(t * 0.5), 4.0);
	vec4 c = texture(TEXTURE, uv);
	// dark troughs and lighter swells
	c.rgb *= 0.65 + 0.8 * n;
	// foam: thin bright crests where the warped noise peaks, plus fine spray
	float crest = smoothstep(0.58, 0.72, n);
	float spray = smoothstep(0.62, 0.9, fbm(p * 3.0 + 4.0 * q + vec2(-t, t), 12.0));
	vec3 foam = vec3(0.88, 0.96, 1.0);
	c.rgb = mix(c.rgb, foam, clamp(crest * 0.7 + spray * 0.5 * crest, 0.0, 0.9));
	COLOR = c;
}
"""
	return _ocean_shader


## Ripples the texture and adds drifting light glints. Texture UVs are in 0..1 per tile.
static func water_shader() -> Shader:
	if _water_shader == null:
		_water_shader = Shader.new()
		_water_shader.code = """
shader_type canvas_item;

// Tileable caustic web: bright wobbly light lines over deeper water (pool-surface look).
float caustic(vec2 uv, float t) {
	const float TAU_C = 6.28318530718;
	vec2 p = fract(uv) * TAU_C - 250.0;
	vec2 i = p;
	float c = 1.0;
	float inten = 0.012;
	for (int n = 0; n < 5; n++) {
		float tt = t * (1.0 - 3.5 / float(n + 1));
		i = p + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
		c += 1.0 / length(vec2(p.x / (sin(i.x + tt) / inten), p.y / (cos(i.y + tt) / inten)));
	}
	c /= 5.0;
	c = 1.17 - pow(c, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 1.0);
}

void fragment() {
	vec2 uv = UV;
	// slow wobble of the base texture
	uv += 0.004 * vec2(sin(uv.y * 40.0 + TIME * 0.2), cos(uv.x * 36.0 + TIME * 0.17));
	vec4 c = texture(TEXTURE, uv);
	float t = TIME * 0.06 + 23.0;
	float k = caustic(uv, t);
	float soft = caustic(uv * 1.0 + 0.02, t * 0.8);
	c.rgb *= 0.88 + 0.08 * sin(TIME * 0.6 + uv.x * 12.0);
	// pale cyan glow around lines plus sharp bright cores
	c.rgb += vec3(0.25, 0.55, 0.75) * soft * 0.35;
	c.rgb = mix(c.rgb, vec3(0.8, 0.95, 1.0), clamp(k * 0.85, 0.0, 1.0));
	COLOR = c;
}
"""
	return _water_shader


## The map being played (set while it is in the tree), so shots and targeting can ask about floors.
static var _instance: MapRenderer


## Play-test: true when a floor polygon lies between `a` and `b` (nodes with a `level`, on
## different levels). See MapData.floor_between. False in the editor or when either has no level.
static func floor_blocks(a: Node, b: Node) -> bool:
	if _instance == null or not is_instance_valid(_instance) or not _instance.physics_enabled:
		return false
	if not (a is Node2D) or not (b is Node2D) or not ("level" in a) or not ("level" in b):
		return false
	return MapData.floor_between(_instance.data, int(a.get("level")), (a as Node2D).global_position,
			int(b.get("level")), (b as Node2D).global_position)


## Like floor_blocks, for a shooter that is no longer a node (a shot already in flight).
static func floor_blocks_at(level_a: int, pa: Vector2, b: Node) -> bool:
	if _instance == null or not is_instance_valid(_instance) or not _instance.physics_enabled:
		return false
	if not (b is Node2D) or not ("level" in b):
		return false
	return MapData.floor_between(_instance.data, level_a, pa, int(b.get("level")), (b as Node2D).global_position)


func _enter_tree() -> void:
	_instance = self


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


func _init() -> void:
	add_to_group("map_renderer")  # the player and NPCs ask it where water is
	_terrain.name = "Terrain"
	_terrain.z_index = -4  # leaves room for props tucked behind walls (z -1)
	_walls.name = "Walls"
	_props.name = "Props"
	_npcs.name = "Npcs"
	_animals.name = "Animals"
	_openings.name = "Openings"
	_lights.name = "Lights"
	add_child(_mod)
	add_child(_terrain)
	add_child(_walls)
	add_child(_openings)
	add_child(_props)
	add_child(_npcs)
	add_child(_animals)
	add_child(_lights)
	_stairs.name = "Stairs"
	add_child(_stairs)
	_roofs.name = "Roofs"
	_roofs.z_index = ROOF_Z
	add_child(_roofs)


## Small round shadow caster for the player and NPCs. Only lights with "NPC Shadow" on
## (shadow_item_cull_mask includes CHARACTER_OCCLUDER_LAYER) are blocked by it.
static func character_occluder() -> LightOccluder2D:
	var pts := PackedVector2Array()
	for i in 12:
		pts.append(Vector2.RIGHT.rotated(TAU * float(i) / 12.0) * 7.0)
	var occ := OccluderPolygon2D.new()
	occ.polygon = pts
	var lo := LightOccluder2D.new()
	lo.occluder = occ
	lo.occluder_light_mask = CHARACTER_OCCLUDER_LAYER
	return lo


static func light_texture() -> Texture2D:
	if _light_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(0.4, 0.4, 0.4, 0.4), Color(0, 0, 0, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = 256
		t.height = 256
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		_light_tex = t
	return _light_tex


func build(d: Dictionary) -> void:
	data = d
	active_level = current_level
	rebuild_all()


func rebuild_all() -> void:
	rebuild_terrain()
	rebuild_openings()  # also rebuilds the walls, which are cut around openings
	rebuild_props()
	rebuild_npcs()
	rebuild_animals()
	rebuild_roofs()
	rebuild_stairs()
	refresh_ambient()
	_apply_levels()


func set_lighting(on: bool) -> void:
	lighting_enabled = on
	refresh_ambient()
	_apply_levels()


# ---------------------------------------------------------------- levels

## Switches the level the map is seen from (stairs in play-test, the level buttons in the editor).
## Other levels' walls and props stop blocking, and what the new level can't see is hidden.
func set_level(l: int) -> void:
	current_level = clampi(l, MapData.LEVEL_BASEMENT, MapData.LEVEL_UPPER)
	active_level = current_level
	if current_level == MapData.LEVEL_UPPER:
		# Up the stairs: the second floor is shown again. Seen from below later on, it is drawn
		# over its building once more until the player goes back into that ground floor.
		for item in _roof_items:
			if int(item["level"]) == MapData.LEVEL_UPPER:
				item.erase("entered_below")
				item["looking_in"] = false
	_apply_levels()


## Editor: show every level at once, the ones you are not on dimmed.
func set_show_all_levels(on: bool) -> void:
	show_all_levels = on
	_apply_levels()


## Is something on `level` at world point `p` visible from the current level?
func level_shown(level: int, p: Vector2) -> bool:
	if show_all_levels:
		return true
	if not physics_enabled:
		return level == current_level  # editor: only the level being edited ("Show all levels" for the rest)
	return MapData.level_shown(data, current_level, level, p)


## Play-test only: while the player is on the ground floor the whole second floor is drawn too
## (indoors as well), except in a building whose ground floor the player is in or peeking into
## right now. The editor keeps showing only the level being edited (or every level with "Show all
## levels"). Characters, lights and pickups upstairs indoors stay out of reach from below (see
## level_shown); only their floors, walls and props are drawn.
func _upper_drawn_from_ground(level: int, p: Vector2) -> bool:
	if not physics_enabled or show_all_levels:
		return false
	if current_level != MapData.LEVEL_GROUND or level != MapData.LEVEL_UPPER:
		return false
	return not _in_looked_in_upper_roof(p)


## True when `p` lies under a second-floor roof whose ground floor the player is looking into.
func _in_looked_in_upper_roof(p: Vector2) -> bool:
	for item in _roof_items:
		if int(item["level"]) == MapData.LEVEL_UPPER and bool(item.get("looking_in", false)) \
				and _in_outline(p, item["pts"]):
			return true
	return false


## Which second-floor buildings the player is looking into, as a key: when it changes the second
## floor is redrawn.
func _lifted_upper_key() -> String:
	var key := ""
	for i in _roof_items.size():
		var item: Dictionary = _roof_items[i]
		if int(item["level"]) == MapData.LEVEL_UPPER and bool(item.get("looking_in", false)):
			key += "%d," % i
	return key


## Play-test: leaves a loose knocked-over bottle on the ground (a thrown one that didn't break).
## It is not part of the map data, so it is gone when the props are rebuilt. `rot` points its neck.
func drop_bottle(pos: Vector2, rot: float, on_level: int) -> PropNode:
	var node := PropNode.new()
	node.kind = "bottle"
	node.knocked = true
	node.level = on_level
	node.position = pos
	node.rotation = rot
	node.make_bottle_pickup()
	_props.add_child(node)
	_reg(node, "prop", on_level, pos)
	return node


## Remembers `n` (a node built from data on `level` around `c`) so _apply_levels can show / hide it.
func _reg(n: Node, kind: String, level: int, c: Vector2, indoor: bool = false) -> void:
	_lv.append({"n": n, "kind": kind, "level": level, "c": c, "body": false, "layer": 0, "indoor": indoor})


## Like _reg for a collision body: it only blocks while its level is the current one.
func _reg_body(b: CollisionObject2D, kind: String, level: int) -> void:
	_lv.append({"n": b, "kind": kind, "level": level, "c": Vector2.ZERO, "body": true, "layer": b.collision_layer})


func _purge(kind: String) -> void:
	_lv = _lv.filter(func(e: Dictionary) -> bool: return e["kind"] != kind)


func _lv_of(o: Dictionary) -> int:
	return MapData.level_of(o)


## Applies the current level to everything built from the map: visibility, collision, the
## basement's dirt floor, roofs, characters and stairs.
func _apply_levels() -> void:
	if data.is_empty():
		return
	var alive: Array = []
	var dim_others := show_all_levels and not physics_enabled
	for e in _lv:
		var n = e["n"]
		if not is_instance_valid(n):
			continue
		alive.append(e)
		var lvl: int = e["level"]
		if e["body"]:
			(n as CollisionObject2D).collision_layer = int(e["layer"]) if lvl == current_level else 0
			continue
		var shown := level_shown(lvl, e["c"])  # seen and reachable (targeting, pickups) from here
		if e["indoor"] and lvl != current_level and not show_all_levels:
			shown = false  # a building's walls on another level never show through
		# Drawn: what is shown, plus (play-test, on the ground floor) the whole second floor.
		var drawn := shown or _upper_drawn_from_ground(lvl, e["c"])
		if drawn and lvl != current_level and _under_lifted_floor(e["c"]):
			drawn = false  # the player is standing under this part of the second floor
		if drawn and lvl != current_level and e.has("links"):
			# A second-floor wall goes with the floors it stands on: hidden when any of them is.
			for lc: Vector2 in e["links"]:
				if not (level_shown(lvl, lc) or _upper_drawn_from_ground(lvl, lc)) or _under_lifted_floor(lc):
					drawn = false
					break
		var kind: String = e["kind"]
		if kind == "light":
			(n as Node2D).visible = shown and lighting_enabled
			continue
		if n is LightOccluder2D:
			# Light shadows only come from the level you are on, so a lower floor's walls never cast
			# shadows across the floor above.
			(n as LightOccluder2D).visible = lvl == current_level or (show_all_levels and not physics_enabled)
			continue
		(n as CanvasItem).visible = drawn
		if kind == "prop":
			for c in (n as Node).get_children():
				if c is LightOccluder2D:
					(c as LightOccluder2D).visible = lvl == current_level or (show_all_levels and not physics_enabled)
		if not physics_enabled:  # editor: always set the dimming, so turning "show all" off restores full colour
			(n as CanvasItem).modulate.a = OTHER_LEVEL_DIM if (show_all_levels and lvl != current_level) else 1.0
		if kind == "prop" and "off_level" in n:
			n.set("off_level", not shown)
		elif kind == "opening":
			(n as OpeningNode).set_level_active(lvl == current_level)
	_lv = alive
	# Background: the theme's ground above the basement, plain dirt in it.
	if _bg_node != null and is_instance_valid(_bg_node):
		_bg_node.visible = current_level != MapData.LEVEL_BASEMENT
	if _dirt_node != null and is_instance_valid(_dirt_node):
		_dirt_node.visible = current_level == MapData.LEVEL_BASEMENT
	for item in _roof_items:
		var lvl: int = item["level"]
		# Play-test: a second-floor roof also covers its building when seen from the ground floor
		# (see update_roof_fade for when it lifts).
		var from_below := physics_enabled and lvl == MapData.LEVEL_UPPER and current_level == MapData.LEVEL_GROUND
		# From the second floor, the roofs of single-storey buildings stay in view (a ground-floor roof
		# under a second-floor building is hidden: that building's upper floor is drawn there instead).
		var from_above := physics_enabled and lvl == MapData.LEVEL_GROUND and current_level == MapData.LEVEL_UPPER \
				and not _under_upper_roof(item)
		var show_roof := show_all_levels or lvl == current_level or from_below or from_above
		item["hidden"] = not show_roof
		(item["node"] as Node2D).visible = show_roof
		if not physics_enabled:  # editor roofs are slightly see-through (EDITOR_ROOF_ALPHA)
			(item["node"] as Node2D).modulate.a = EDITOR_ROOF_ALPHA * (OTHER_LEVEL_DIM if dim_others and lvl != current_level else 1.0)
	for s in _stairs.get_children():
		var st := s as StairsNode
		if st != null:
			st.visible = show_all_levels or st.serves(current_level)
			# Just above the floor polygons of the level being viewed (terrain sits at z -4), so the
			# stairwell covers that level's floors but stays under its props, walls and characters.
			var floor_lvl := maxi(st.level, st.to_level) if show_all_levels else current_level
			st.z_index = -4 + LEVEL_TERRAIN_Z[floor_lvl] + 1
			st.refresh()
	_update_characters()


## Play-test, each frame: while the player on the ground floor stands under a second-floor floor
## (with or without a roof over it), that floor and everything on it stop being drawn, coming back
## once they walk out from under it.
func update_floor_lift(pos: Vector2) -> void:
	if not physics_enabled or data.is_empty():
		return
	if not _floor_groups_ok:
		_build_floor_groups()
	var lifted: Array = []
	var key := ""
	if current_level == MapData.LEVEL_GROUND and not show_all_levels:
		for i in _floor_groups.size():
			var g: Dictionary = _floor_groups[i]
			var was := _lifted_floors.has(g)
			for poly: PackedVector2Array in g["polys"]:
				# Lifts only once the player is properly under it (WALL_BUFFER inside the edge, so
				# standing against an outside wall doesn't count); stays lifted up to the edge.
				var under := _in_outline(pos, poly) if was else \
						(Geometry2D.is_point_in_polygon(pos, poly) and MapData.dist_to_path(pos, poly, true) >= WALL_BUFFER)
				if under:
					lifted.append(g)
					key += "%d," % i
					break
	if key != _lifted_floor_key:
		_lifted_floor_key = key
		_lifted_floors = lifted
		_apply_levels()


## Joins the second floor's solid floor polygons into groups (touching or overlapping = one floor).
func _build_floor_groups() -> void:
	_floor_groups_ok = true
	_floor_groups.clear()
	var polys: Array = []
	for p in data.get("polygons", []):
		if _lv_of(p) != MapData.LEVEL_UPPER:
			continue
		var pts: PackedVector2Array = p["points"]
		var tdef: Dictionary = MapData.TERRAIN.get(str(p["type"]), {})
		if pts.size() < 3 or tdef.is_empty() or (tdef["a"] as Color).a < 0.99:
			continue  # overlays (shadow, moss...) aren't floors
		polys.append(pts)
	var n := polys.size()
	var parent := PackedInt32Array()
	for i in n:
		parent.append(i)
	for i in n:
		for j in range(i + 1, n):
			if _polys_touch(polys[i], polys[j]):
				var a := i
				while parent[a] != a:
					a = parent[a]
				var b := j
				while parent[b] != b:
					b = parent[b]
				if a != b:
					parent[b] = a
	var by_root := {}
	for i in n:
		var r := i
		while parent[r] != r:
			r = parent[r]
		if not by_root.has(r):
			by_root[r] = {"polys": [], "cents": []}
		by_root[r]["polys"].append(polys[i])
		by_root[r]["cents"].append(MapData.centroid(polys[i]))
	_floor_groups = by_root.values()


static func _polys_touch(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for g: PackedVector2Array in Geometry2D.offset_polygon(a, 3.0):
		if not Geometry2D.intersect_polygons(g, b).is_empty():
			return true
	return false


## True when `p` (something on the second floor) is part of a floor the player is standing under.
func _under_lifted_floor(p: Vector2) -> bool:
	for g: Dictionary in _lifted_floors:
		for c: Vector2 in g["cents"]:
			if p.distance_to(c) < 0.5:
				return true  # the floor polygon itself (its centre may lie outside a concave shape)
		for poly: PackedVector2Array in g["polys"]:
			if _in_outline(p, poly):
				return true
	return false


## Play-test: the player's eyes, set each frame by update_vision (none = everyone counts as seen).
var _viewer: Node2D = null
## What blocks the player's sight: walls, closed doors and tall props (layer 1). Low props
## (crates, barrels), fences and water don't; windows and see-through furniture are skipped.
const VISION_MASK := 1
## Px either side of a character's centre also tested, so someone half round a corner still shows.
const VISION_SIDE := 8.0


## Play-test, each frame: NPCs and animals are only drawn (and can only be picked) while the player
## has a clear line of sight to them.
func update_vision(viewer: Node2D) -> void:
	if not physics_enabled:
		return
	_viewer = viewer
	_update_characters()


## True when the player can see `npc`: nothing solid between the player and its centre or either
## side of it. Characters on another floor follow the level rules instead (level_shown, floors).
func _player_sees(npc: NpcNode) -> bool:
	if not physics_enabled or _viewer == null or not is_instance_valid(_viewer):
		return true
	if npc.level != current_level:
		return true
	var from := _viewer.global_position
	var to := npc.global_position
	if from.distance_to(to) < 1.0:
		return true
	var side := (to - from).normalized().orthogonal() * VISION_SIDE
	var space := get_world_2d().direct_space_state
	var skip: Array[RID] = []
	if _viewer is CollisionObject2D:
		skip.append((_viewer as CollisionObject2D).get_rid())
	for p: Vector2 in [to, to + side, to - side]:
		if _sight_clear(space, from, p, skip):
			return true
	return false


## Nothing that blocks the player's sight between `from` and `to` (see VISION_MASK).
func _sight_clear(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2, skip: Array[RID]) -> bool:
	var ex: Array[RID] = skip.duplicate()
	var q := PhysicsRayQueryParameters2D.create(from, to, VISION_MASK)
	for i in 12:
		q.exclude = ex
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return true
		var col := hit["collider"] as Object
		var op: OpeningNode = null
		if col is Node:
			op = (col as Node).get_parent() as OpeningNode
		if col.has_meta("see_through") or (op != null and op.kind == "window"):
			ex.append(hit["rid"])  # glass, tables, chairs: looked straight through
			continue
		return false
	return true


## NPCs and animals: hidden (and out of the fight) when their level can't be seen from here.
func _update_characters() -> void:
	for parent in [_npcs, _animals]:
		for c in (parent as Node2D).get_children():
			var npc := c as NpcNode
			if npc == null or npc.is_queued_for_deletion():
				continue
			var shown := level_shown(npc.level, npc.global_position)
			npc.off_level = not shown
			var seen := _player_sees(npc)
			npc.unseen = not seen
			# Not drawn while their floor is lifted off over the player's head, or out of sight.
			npc.visible = shown and seen and not (npc.level != current_level and _under_lifted_floor(npc.global_position))
			if not physics_enabled:
				npc.modulate.a = OTHER_LEVEL_DIM if (show_all_levels and npc.level != current_level) else 1.0


## Stairs: one StairsNode per entry in data["stairs"].
func rebuild_stairs() -> void:
	_clear(_stairs)
	for s in data.get("stairs", []):
		var node := StairsNode.new()
		node.level = MapData.level_of(s)
		node.to_level = clampi(int(s.get("to", MapData.LEVEL_UPPER)), MapData.LEVEL_BASEMENT, MapData.LEVEL_UPPER)
		node.width = float(s.get("width", 56.0))
		node.thick = float(s.get("depth", 80.0))
		node.physics = physics_enabled
		node.position = s["pos"]
		node.rotation = float(s.get("rot", 0.0))
		_stairs.add_child(node)
	_apply_levels()


## The stairs in play-test that serve the current level (for the game to test the player against).
func stairs_here() -> Array:
	var out: Array = []
	for s in _stairs.get_children():
		var st := s as StairsNode
		if st != null and st.serves(current_level):
			out.append(st)
	return out


func refresh_ambient() -> void:
	var amb: Color = data.get("ambient", Color.WHITE)
	_mod.color = amb if lighting_enabled else Color.WHITE


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


# ---------------------------------------------------------------- terrain

func rebuild_terrain() -> void:
	_floor_groups_ok = false
	_lifted_floors.clear()
	_lifted_floor_key = ""
	_clear(_terrain)
	_purge("terrain")
	var size: Vector2 = data["size"]
	var bg := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	_bg_node = _make_poly(str(data["background"]), bg, true)
	_bg_node.z_index = -6  # under every level's polygons
	_terrain.add_child(_bg_node)
	# The basement floor: plain dirt instead of the scene theme's ground (swapped in by _apply_levels).
	_dirt_node = _make_poly(MapData.BASEMENT_BACKGROUND, bg, true)
	_dirt_node.visible = false
	_dirt_node.z_index = -6
	_terrain.add_child(_dirt_node)
	_poly_nodes.clear()
	_under_holders.clear()  # freed with the rest of the terrain; _build_walls recreates them
	for p in data["polygons"]:
		var pts: PackedVector2Array = p["points"]
		if pts.size() >= 3:
			var n := _make_poly(p["type"], pts, false, float(p.get("rot", 0.0)), bool(p.get("fray", true)))
			n.z_index = LEVEL_TERRAIN_Z[_lv_of(p)]
			_terrain.add_child(n)
			_poly_nodes.append(n)
			_reg(n, "terrain", _lv_of(p), MapData.centroid(pts))
		else:
			_poly_nodes.append(null)
	if physics_enabled:
		_build_water_blockers()
	if _walls.get_child_count() > 0:
		_build_walls()  # walls drawn under a polygon live in the terrain layer
	_apply_levels()


## Water terrain nobody can walk on (player or NPCs). Sewer water is drawn as water but stays walkable.
const UNWALKABLE_WATER := ["water", "icy_water", "lagoon", "oasis", "ocean", "bog"]

## How far (pixels) the player may wade into water from the shore. 0 = water is not walkable at all.
const WADE_DEPTH := 0.0


## Solid collision over the deep part of each water polygon (the polygon shrunk by WADE_DEPTH).
## Solid terrain drawn later on top (ice, wood bridges, stone...) is cut out so it stays walkable.
func _build_water_blockers() -> void:
	_water_areas.clear()
	# Water belongs to the ground floor: the basement and second floor are dry (and drawn over it).
	var polys: Array = []
	for pg in data["polygons"]:
		if _lv_of(pg) == MapData.LEVEL_GROUND:
			polys.append(pg)
	for i in polys.size():
		var p: Dictionary = polys[i]
		if not UNWALKABLE_WATER.has(p["type"]) or p["points"].size() < 3:
			continue
		# Always run the outline through offset_polygon: hand-drawn / organic water outlines often
		# cross themselves, and a self-intersecting CollisionPolygon2D fails to decompose and ends
		# up with no collision at all. The offset returns clean, simple polygons.
		var pieces: Array = Geometry2D.offset_polygon(p["points"], -maxf(WADE_DEPTH, 1.0), Geometry2D.JOIN_ROUND)
		_add_water_body(_cut_ground(pieces, polys, i + 1, true))
	# Water as the map's background (e.g. an ocean with islands): block the whole map except
	# the ground polygons drawn on top of it.
	if UNWALKABLE_WATER.has(str(data["background"])):
		var size: Vector2 = data["size"]
		var all := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
		_add_water_body(_cut_ground([all], polys, 0, false))


## Removes the walkable terrain drawn from index `from` on from `pieces`, so bridges and the like
## stay walkable. Any opaque, walkable terrain drawn over the water counts as ground; overlays
## (shadow, moss, blood: translucent) never do. `solid_only` (water polygons) additionally lets
## walkable water types like bog count; for map-background water they don't.
func _cut_ground(pieces: Array, polys: Array, from: int, solid_only: bool) -> Array:
	for j in range(from, polys.size()):
		var t: String = polys[j]["type"]
		var tdef: Dictionary = MapData.TERRAIN.get(t, {})
		if UNWALKABLE_WATER.has(t) or tdef.is_empty() or polys[j]["points"].size() < 3:
			continue
		if (tdef["a"] as Color).a < 0.99:
			continue  # overlays (moss, blood, shadow) don't make ground
		if not solid_only and WATER_TYPES.has(t):
			continue
		pieces = _subtract_solid(pieces, polys[j]["points"])
	return pieces


## Blocked-water areas as plain polygons, with their bounding boxes: [{pts, box}].
## Movement checks these directly (see is_water_at), so water blocks walking even if a
## collision polygon fails to build.
var _water_areas: Array = []


## True when world point `p` is on water nobody can walk on.
func is_water_at(p: Vector2) -> bool:
	if current_level != MapData.LEVEL_GROUND:
		return false  # water is only on the ground floor
	for w in _water_areas:
		if (w["box"] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, w["pts"]):
			return true
	return false


## True when a circle of `radius` at `p` touches blocked water (centre plus 8 points on the rim).
func circle_in_water(p: Vector2, radius: float) -> bool:
	if _water_areas.is_empty():
		return false
	if is_water_at(p):
		return true
	for i in 8:
		var a := TAU * float(i) / 8.0
		if is_water_at(p + Vector2(cos(a), sin(a)) * radius):
			return true
	return false


func _add_water_body(pieces: Array) -> void:
	for piece in pieces:
		if piece.size() >= 3:
			var box := Rect2(piece[0], Vector2.ZERO)
			for v in piece:
				box = box.expand(v)
			_water_areas.append({"pts": piece, "box": box})
	var body := StaticBody2D.new()
	body.collision_layer = 2  # layer 2 = water: blocks walking, not projectiles or line of sight
	for piece in pieces:
		if piece.size() < 3:
			continue
		# Build convex shapes ourselves: CollisionPolygon2D silently ends up with no collision when
		# its own decomposition fails (common after clipping bridges out of a lake). Fall back to
		# plain triangles, which always work.
		var parts: Array = Geometry2D.decompose_polygon_in_convex(piece)
		if parts.is_empty():
			var tri := Geometry2D.triangulate_polygon(piece)
			for k in range(0, tri.size() - 2, 3):
				parts.append(PackedVector2Array([piece[tri[k]], piece[tri[k + 1]], piece[tri[k + 2]]]))
		for part in parts:
			if part.size() < 3:
				continue
			var shape := ConvexPolygonShape2D.new()
			shape.points = part
			var cs := CollisionShape2D.new()
			cs.shape = shape
			body.add_child(cs)
	_terrain.add_child(body)
	_reg_body(body, "terrain", MapData.LEVEL_GROUND)


static func _signed_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		a += pts[i].cross(pts[(i + 1) % pts.size()])
	return a * 0.5


## Subtracts `sub` from every polygon in `pieces`. Results never contain holes: when the cut
## leaves one, the shape is split along a vertical line through the hole so every piece is solid.
static func _subtract_solid(pieces: Array, sub: PackedVector2Array) -> Array:
	var out: Array = []
	for piece in pieces:
		var res: Array = Geometry2D.clip_polygons(piece, sub)
		# Outer shapes and holes come back with opposite windings, but not necessarily the input's
		# winding. The largest result is always an outer shape, so take the outer winding from it.
		var ref := 0.0
		var biggest := 0.0
		for r in res:
			var ar := _signed_area(r)
			if absf(ar) > biggest:
				biggest = absf(ar)
				ref = signf(ar)
		var outers: Array = []
		var holes: Array = []
		for r in res:
			if signf(_signed_area(r)) == ref:
				outers.append(r)
			else:
				holes.append(r)
		for h in holes:
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for v in h:
				lo = lo.min(v)
				hi = hi.max(v)
			var cx := (lo.x + hi.x) * 0.5
			var big := 100000.0
			var left := PackedVector2Array([Vector2(-big, -big), Vector2(cx, -big), Vector2(cx, big), Vector2(-big, big)])
			var right := PackedVector2Array([Vector2(cx, -big), Vector2(big, -big), Vector2(big, big), Vector2(cx, big)])
			var split: Array = []
			for o in outers:
				for half in [left, right]:
					# Halves of a solid shape have no holes, so every part is kept.
					for part in Geometry2D.intersect_polygons(o, half):
						if absf(_signed_area(part)) > 0.5:
							split.append_array(Geometry2D.clip_polygons(part, h))
			outers = split
		out.append_array(outers)
	return out


const DEPTH_STEPS := 32
const DEPTH_ALPHA := 0.045
const DEPTH_COLOR := Color(0.01, 0.05, 0.16)


## Water depth: stacked, progressively smaller copies of the shape, each tinted dark.
## Every ring adds a little darkness, so the water gets deeper toward the centre. The step
## size follows the shape's width so even large lakes reach full depth in the middle.
func _add_depth_rings(holder: Node2D, pts: PackedVector2Array) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in pts:
		lo = lo.min(v)
		hi = hi.max(v)
	var span := minf(hi.x - lo.x, hi.y - lo.y)
	var step := clampf(span * 0.5 / float(DEPTH_STEPS), 3.0, 40.0)
	for i in range(1, DEPTH_STEPS + 1):
		var pieces: Array = Geometry2D.offset_polygon(pts, -step * float(i), Geometry2D.JOIN_ROUND)
		if pieces.is_empty():
			break
		for piece in pieces:
			if piece.size() < 3 or _signed_area(piece) * _signed_area(pts) < 0.0:
				continue
			var ring := Polygon2D.new()
			ring.polygon = piece
			ring.color = Color(DEPTH_COLOR, DEPTH_ALPHA)
			holder.add_child(ring)


## Wood plank floors: the boards run parallel to the room's shortest walls. The room's long axis
## comes from the polygon's tightest bounding rectangle, so
## rooms whose walls don't quite match still get the best-fit direction. Other terrain is unchanged.
static func _plank_uv(type: String, pts: PackedVector2Array) -> PackedVector2Array:
	var def: Dictionary = MapData.TERRAIN.get(type, {})
	if not def.has("plank_w") or pts.size() < 3:
		return pts
	var across := _long_axis(pts)  # the long side; boards run at right angles to it
	var along := Vector2(-across.y, across.x)  # the short side's direction: where the boards point
	var k := float(def.get("uv_scale", 1.0))  # > 1 draws the boards smaller (3 = a third of the size)
	var uv := PackedVector2Array()
	for p in pts:
		# The texture's boards run down its y axis when "vertical", along x otherwise.
		if bool(def.get("vertical", false)):
			uv.append(Vector2(p.dot(across), p.dot(along)) * k)
		else:
			uv.append(Vector2(p.dot(along), p.dot(across)) * k)
	return uv


## Carpets: the pattern is anchored to the polygon (a medallion sits on its centre) and turned by
## `rot` radians, so rotating the rug turns its pattern with it.
static func _carpet_uv(type: String, pts: PackedVector2Array, rot: float) -> PackedVector2Array:
	var c := MapData.centroid(pts)
	var half := float((MapData.TERRAIN[type].get("carpet", {}) as Dictionary).get("cell", 0)) * 0.5
	var uv := PackedVector2Array()
	for p in pts:
		uv.append((p - c).rotated(-rot) + Vector2(half, half))
	return uv


## Frayed carpet edge: a worn, darker rim just inside the outline and a fringe of loose threads
## sticking out past it. Threads are random but seeded from the shape, so they don't change on rebuild.
func _add_carpet_fray(holder: Node2D, type: String, pts: PackedVector2Array) -> void:
	var def: Dictionary = MapData.TERRAIN[type]
	var thread: Color = (def.get("carpet", {}) as Dictionary).get("trim", (def["b"] as Color).lightened(0.35))
	var worn: Color = (def["a"] as Color).darkened(0.5)
	worn.a = 0.45
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pts)
	var seg := PackedVector2Array()
	var cols := PackedColorArray()
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var elen := a.distance_to(b)
		if elen < 1.0:
			continue
		var t := (b - a) / elen
		var out_n := Vector2(t.y, -t.x)
		if Geometry2D.is_point_in_polygon((a + b) * 0.5 + out_n * 2.0, pts):
			out_n = -out_n  # point away from the rug
		var d := 0.0
		while d < elen and seg.size() < 12000:
			var base := a + t * d
			var ang := rng.randf_range(-0.6, 0.6)
			var dir := out_n.rotated(ang)
			var l := rng.randf_range(1.5, 4.0)
			seg.append(base - out_n)  # starts a hair inside, so there's no gap at the edge
			seg.append(base + dir * l)
			var col := thread.darkened(rng.randf_range(0.0, 0.35)) if rng.randf() < 0.7 else thread.lightened(rng.randf_range(0.0, 0.2))
			col.a = rng.randf_range(0.7, 1.0)
			cols.append(col)
			d += rng.randf_range(1.6, 3.2)
	var fray := Node2D.new()
	holder.add_child(fray)
	fray.draw.connect(func() -> void:
		var ring := pts.duplicate()
		ring.append(pts[0])
		fray.draw_polyline(ring, worn, 2.5)  # worn rim
		if seg.size() >= 2:
			fray.draw_multiline_colors(seg, cols, 1.0))
	fray.queue_redraw()


func _make_poly(type: String, pts: PackedVector2Array, is_background := false, rot := 0.0, fray := true) -> Node2D:
	var holder := Node2D.new()
	var poly := Polygon2D.new()
	poly.polygon = pts
	var is_rug := not is_background and MapData.is_carpet(type)
	if is_rug:
		poly.uv = _carpet_uv(type, pts, rot)
	else:
		poly.uv = _plank_uv(type, pts) if not is_background else pts
	poly.texture = MapData.get_texture(type)
	poly.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	if WATER_TYPES.has(type):
		var mat := ShaderMaterial.new()
		mat.shader = ocean_shader() if ROUGH_WATER_TYPES.has(type) else water_shader()
		poly.material = mat
		if not is_background:
			_add_water_edge(holder, poly, type, pts)
	holder.add_child(poly)
	if is_rug and fray:
		_add_carpet_fray(holder, type, pts)
	if WATER_TYPES.has(type) and not is_background:
		_add_depth_rings(holder, pts)
	var def: Dictionary = MapData.TERRAIN.get(type, MapData.TERRAIN["grass"])
	var oc: Color = def["outline"]
	if oc.a > 0.0:
		var line := Line2D.new()
		line.points = pts
		line.closed = true
		line.width = 3.0
		line.default_color = oc
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		holder.add_child(line)
	return holder


## Shoreline colours per water type: bank (outside), pebbles, shallow band and foam (inside).
const WATER_EDGE := {
	"water": {"bank": Color("7a6a4c"), "pebble_a": Color("8d8a80"), "pebble_b": Color("b8b2a2"), "shallow": Color("7fd0dc"), "foam": Color("eafcff")},
	"oasis": {"bank": Color("c9a46a"), "pebble_a": Color("b08a5a"), "pebble_b": Color("dcc294"), "shallow": Color("86dcc8"), "foam": Color("f0fff8")},
	"icy_water": {"bank": Color("b8cfdc"), "pebble_a": Color("8a96a0"), "pebble_b": Color("dfeaf2"), "shallow": Color("9fd2ea"), "foam": Color("ffffff")},
	"bog": {"bank": Color("4e3f2b"), "pebble_a": Color("5a5040"), "pebble_b": Color("7a6e58"), "shallow": Color("66783e"), "foam": Color("9aa860")},
	"ocean": {"bank": Color("6f6c66"), "pebble_a": Color("5f5d58"), "pebble_b": Color("9a968d"), "shallow": Color("5fc4e0"), "foam": Color("ffffff")},
	"lagoon": {"bank": Color("e0c58a"), "pebble_a": Color("c9a468"), "pebble_b": Color("f0e0b0"), "shallow": Color("8ff0e0"), "foam": Color("f4fffc")},
	"sewer": {"bank": Color("5a5650"), "pebble_a": Color("46433e"), "pebble_b": Color("6e6a62"), "shallow": Color("6f8a52"), "foam": Color("b0bf78")},
}


## Builds the shoreline: a bank strip with pebbles under the water, and a lighter shallow band
## plus a foam line clipped to the inside of the water polygon.
func _add_water_edge(holder: Node2D, poly: Polygon2D, type: String, pts: PackedVector2Array) -> void:
	var e: Dictionary = WATER_EDGE[type]
	# Bank: lines centred on the edge, drawn under the water so only the outer half shows.
	holder.add_child(_edge_line(pts, 34.0, MapData.shadow_color(0.22)))
	holder.add_child(_edge_line(pts, 28.0, e["bank"]))
	holder.add_child(_edge_line(pts, 14.0, Color(e["bank"]).lightened(0.15)))
	# Pebbles scattered just outside the edge (seeded from the shape so they don't change on rebuild).
	var pebbles := Node2D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pts)
	var stones: Array = []
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var seg := b - a
		var length := seg.length()
		if length < 1.0:
			continue
		var nrm := seg.orthogonal().normalized()
		if Geometry2D.is_point_in_polygon(a + seg * 0.5 + nrm * 4.0, pts):
			nrm = -nrm
		var count := int(length / 9.0)
		for k in count:
			var p := a + seg * rng.randf() + nrm * rng.randf_range(3.0, 13.0)
			stones.append([p, rng.randf_range(1.6, 3.6), Color(e["pebble_a"]).lerp(e["pebble_b"], rng.randf())])
	pebbles.draw.connect(func() -> void:
		for s in stones:
			pebbles.draw_circle(s[0] + Vector2(0.8, 1.0), s[1], MapData.shadow_color(0.3))
			pebbles.draw_circle(s[0], s[1], s[2])
			pebbles.draw_circle(s[0] - Vector2(0.5, 0.6), s[1] * 0.45, Color(s[2]).lightened(0.25)))
	holder.add_child(pebbles)
	# Inside the water: shallow band and foam, clipped to the polygon.
	poly.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var shallow: Color = e["shallow"]
	poly.add_child(_edge_line(pts, 46.0, Color(shallow, 0.25)))
	poly.add_child(_edge_line(pts, 26.0, Color(shallow, 0.45)))
	poly.add_child(_edge_line(pts, 9.0, Color(e["foam"], 0.55)))
	poly.add_child(_edge_line(pts, 3.5, Color(e["foam"], 0.85)))


func _edge_line(pts: PackedVector2Array, width: float, col: Color) -> Line2D:
	var line := Line2D.new()
	line.points = pts
	line.closed = true
	line.width = width
	line.default_color = col
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	return line


# ---------------------------------------------------------------- walls

func rebuild_walls() -> void:
	_build_walls()
	_restack_props()  # which props sit behind a wall depends on where the walls are


## Props that sit north of a wall they overlap are tucked under it (draw order -1), while props
## south of the wall, or clear of it, draw over it. Terrain sits at -4, so these stay above the ground.
const BEHIND_Z := -1
## Draw-order step between levels for props (level 0 sits 2 below ground level, level 2 sits 2 above).
const LEVEL_Z_STEP := 4
## Draw order of a level's terrain polygons, relative to the terrain layer (z -4): level 0 sits
## under the ground floor's props and walls, level 2 over all of the ground floor's (shadows included).
const LEVEL_TERRAIN_Z := [-2, 0, 6]


## Draw order of a wall / prop / character on `level` (the ground floor is 0).
static func level_z(level: int) -> int:
	return (level - MapData.LEVEL_GROUND) * LEVEL_Z_STEP



func _restack_props() -> void:
	for i in _prop_nodes.size():
		_restack_prop(_prop_nodes[i])


func _restack_prop(node: PropNode) -> void:
	if not is_instance_valid(node) or node.z_index >= 5:
		return  # canopies keep their own draw order
	# Props layer by level: the second floor draws over the ground floor, which draws over the basement.
	node.z_index = (BEHIND_Z if _behind_wall(node) else 0) + level_z(node.level)


func _behind_wall(node: PropNode) -> bool:
	var def: Dictionary = MapData.PROPS.get(node.kind, MapData.PROPS["tree"])
	var r := float(def["radius"]) * node.scale.x
	for w in data["walls"]:
		if str(w.get("style", "wall")) == "rail" or _lv_of(w) != node.level:
			continue
		var pts: PackedVector2Array = w["points"]
		if pts.size() < 2:
			continue
		var near := _nearest_on_path(node.position, pts, bool(w["closed"]))
		if near.distance_to(node.position) < r + float(w["width"]) * 0.5 and near.y - node.position.y > 2.0:
			return true  # touching the wall, and the wall is further down the screen (in front)
	return false


static func _nearest_on_path(p: Vector2, pts: PackedVector2Array, closed: bool) -> Vector2:
	var best := pts[0]
	var best_d := INF
	var n := pts.size()
	for i in (n if closed else n - 1):
		var c := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % n])
		var d := c.distance_to(p)
		if d < best_d:
			best_d = d
			best = c
	return best


## Where the wall being built draws: _walls (above all terrain), or a holder inside _terrain
## placed right below the polygon the wall sits under, so walls and polygons share one draw order.
var _wall_target: Node2D
var _under_holders: Array = []


## Holder for the visuals of a wall that sits below polygon `under`; null when it is above them all.
func _terrain_holder(under: int) -> Node2D:
	for k in range(under, _poly_nodes.size()):
		var pn: Node2D = _poly_nodes[k]
		if pn != null and is_instance_valid(pn):
			var holder := Node2D.new()
			holder.z_index = pn.z_index  # shares the polygon's layer
			_terrain.add_child(holder)
			_terrain.move_child(holder, pn.get_index())
			_under_holders.append(holder)
			return holder
	return null


func _build_walls() -> void:
	_clear(_walls)
	_purge("wall")
	for h in _under_holders:
		if is_instance_valid(h):
			h.get_parent().remove_child(h)
			h.queue_free()
	_under_holders.clear()
	var openings: Array = data.get("openings", [])
	for w in data["walls"]:
		var pts: PackedVector2Array = w["points"]
		if pts.size() < 2:
			continue
		var first_entry := _lv.size()
		_build_wall(w, pts, openings)
		# Second-floor walls follow the floors they stand on: hidden whenever one of those is.
		var links := _wall_floor_links(w, pts)
		if not links.is_empty():
			for i in range(first_entry, _lv.size()):
				_lv[i]["links"] = links
	_apply_levels()


## Centres of the second-floor floor polygons that wall `w` stands on or runs along.
func _wall_floor_links(w: Dictionary, pts: PackedVector2Array) -> Array:
	var out: Array = []
	if _lv_of(w) != MapData.LEVEL_UPPER:
		return out
	var closed: bool = w["closed"]
	var reach := float(w["width"]) * 0.5 + 8.0
	for p in data["polygons"]:
		if _lv_of(p) != MapData.LEVEL_UPPER:
			continue
		var fpts: PackedVector2Array = p["points"]
		var tdef: Dictionary = MapData.TERRAIN.get(str(p["type"]), {})
		if fpts.size() < 3 or tdef.is_empty() or (tdef["a"] as Color).a < 0.99:
			continue  # overlays (shadow, moss...) aren't floors
		var touches := false
		for q in pts:
			if Geometry2D.is_point_in_polygon(q, fpts) or MapData.dist_to_path(q, fpts, true) < reach:
				touches = true
				break
		if not touches:
			for q in fpts:
				if MapData.dist_to_path(q, pts, closed) < reach:
					touches = true
					break
		if touches:
			out.append(MapData.centroid(fpts))
	return out


func _build_wall(w: Dictionary, pts: PackedVector2Array, openings: Array) -> void:
	_wall_target = _walls
	_wall_level = _lv_of(w)
	_wall_centre = MapData.centroid(pts)
	_wall_indoor = _is_building_wall(w)
	if w.has("under") and _poly_nodes.size() == data["polygons"].size():
		var holder := _terrain_holder(MapData.wall_under(data, w))
		if holder != null:
			_wall_target = holder
	var closed: bool = w["closed"]
	var width: float = w["width"]
	var style: String = w.get("style", "wall")
	if style == "rail":
		# Tracks are decoration only: no light occluder, no collision.
		var rn := RailNode.new()
		rn.points = pts
		rn.closed = closed
		rn.width = width
		_wall_target.add_child(rn)
		_wall_layer(rn)
		_reg(rn, "wall", _wall_level, _wall_centre)
		return
	if style == "cliff":
		_add_cliff_piece(pts, closed, width, bool(w.get("flip", false)))
		return
	if style == "edge":
		_add_edge_piece(pts, closed, bool(w.get("flip", false)), bool(w.get("blocker", false)))
		return
	# Doors and windows cut a gap in the wall they sit on (same level only).
	var cuts: Array = []
	for o in openings:
		if _lv_of(o) == _wall_level and MapData.dist_to_path(o["pos"], pts, closed) < OPENING_SNAP:
			cuts.append(o)
	if cuts.is_empty():
		_add_wall_piece(pts, closed, width, style)
		return
	var path := PackedVector2Array(pts)
	if closed:
		path.append(pts[0])
	var pieces: Array = [path]
	for o in cuts:
		pieces = _cut_pieces(pieces, o["pos"], float(o["width"]) * 0.5)
	for pc in pieces:
		_add_wall_piece(pc, false, width, style, true)


## Walls drawn above all terrain take their level's layer (walls under a polygon share its layer).
func _wall_layer(node: CanvasItem) -> void:
	if _wall_target == _walls:
		node.z_index = level_z(_wall_level)


## A solid wall that is part of a building: a closed room outline, or any wall with a point inside
## or against a roof of its level. Fences and rails are outdoor features and don't count.
func _is_building_wall(w: Dictionary) -> bool:
	var style := str(w.get("style", "wall"))
	if MapData.is_fence(style) or style == "rail" or style == "edge" or style == "cliff":
		return false
	if bool(w.get("closed", false)):
		return true
	var lvl := _lv_of(w)
	var pts: PackedVector2Array = w["points"]
	for r in data.get("roofs", []):
		if _lv_of(r) != lvl or r["points"].size() < 3:
			continue
		for p in pts:
			if Geometry2D.is_point_in_polygon(p, r["points"]) or MapData.dist_to_path(p, r["points"], true) < 24.0:
				return true
	return false


## How close (px) an opening must be to a wall's centre line to cut it.
const OPENING_SNAP := 6.0


static func _path_length(pts: PackedVector2Array) -> float:
	var l := 0.0
	for i in pts.size() - 1:
		l += pts[i].distance_to(pts[i + 1])
	return l


## Removes the stretch of every open path in `pieces` that lies within `hw` of `center` along the wall.
static func _cut_pieces(pieces: Array, center: Vector2, hw: float) -> Array:
	var out: Array = []
	for pc in pieces:
		var pts: PackedVector2Array = pc
		var best_i := -1
		var best_d := OPENING_SNAP
		for i in pts.size() - 1:
			var d := center.distance_to(Geometry2D.get_closest_point_to_segment(center, pts[i], pts[i + 1]))
			if d < best_d:
				best_d = d
				best_i = i
		if best_i < 0:
			out.append(pts)
			continue
		var a := pts[best_i]
		var seg := pts[best_i + 1] - a
		var seg_len := seg.length()
		if seg_len < 0.01:
			out.append(pts)
			continue
		var dir := seg / seg_len
		var t := clampf((center - a).dot(dir), 0.0, seg_len)
		var first := PackedVector2Array()
		for k in range(0, best_i + 1):
			first.append(pts[k])
		first.append(a + dir * maxf(t - hw, 0.0))
		var second := PackedVector2Array([a + dir * minf(t + hw, seg_len)])
		for k in range(best_i + 1, pts.size()):
			second.append(pts[k])
		if _path_length(first) > 1.0:
			out.append(first)
		if _path_length(second) > 1.0:
			out.append(second)
	return out


## Draws one wall (or one piece of a cut wall) with its shadow, light occluder and collision.
## `flat_ends` squares off the ends (used where a door/window gap was cut) so the wall stops exactly at the frame.
func _add_wall_piece(pts: PackedVector2Array, closed: bool, width: float, style: String, flat_ends: bool = false) -> void:
	if MapData.is_fence(style):
		_add_fence_piece(pts, closed, width, style)
		return
	var edge := Color(0.12, 0.1, 0.09)
	var col_body := Color(0.52, 0.49, 0.44)
	var hi := Color(0.7, 0.67, 0.6)
	if style == "hull":
		edge = Color(0.05, 0.05, 0.06)
		col_body = Color(0.24, 0.26, 0.31)
		hi = Color(0.38, 0.41, 0.48)
	elif style == "basic":  # thin plain brown partition, square ends, no posts
		edge = Color(0.17, 0.1, 0.05)
		col_body = Color(0.45, 0.3, 0.17)
		hi = Color(0.45, 0.3, 0.17)
		flat_ends = true
	elif style == "wagon":  # wooden side boards of a wagon bed
		edge = Color(0.1, 0.06, 0.03)
		col_body = Color(0.42, 0.27, 0.15)
		hi = Color(0.58, 0.4, 0.23)
	var visuals: Array = []
	if style == "splintered":  # rough-cut uneven boards (draws its own shadow)
		var sw := SplinterWall.new()
		sw.points = pts
		sw.closed = closed
		sw.width = width
		visuals.append(sw)
	elif style == "barn":  # thin red vertical boards (draws its own shadow)
		var bw := BarnWall.new()
		bw.points = pts
		bw.closed = closed
		bw.width = width
		visuals.append(bw)
	elif style == "stone_brick" or style == "sandstone_brick":  # even gray blocks in staggered rows (draws its own shadow)
		var sb := StoneBrickWall.new()
		sb.points = pts
		sb.closed = closed
		sb.width = width
		sb.flat_ends = flat_ends
		sb.sandstone = style == "sandstone_brick"
		visuals.append(sb)
	else:
		visuals = [_wall_line(pts, closed, width + 8.0, MapData.shadow_color(0.28), Vector2(5, 7), flat_ends),
				_wall_line(pts, closed, width + 5.0, edge, Vector2.ZERO, flat_ends),
				_wall_line(pts, closed, width, col_body, Vector2.ZERO, flat_ends),
				_wall_line(pts, closed, width * 0.4, hi, Vector2.ZERO, flat_ends)]
	for line in visuals:
		_wall_target.add_child(line)
		_wall_layer(line)
		_reg(line, "wall", _wall_level, _wall_centre, _wall_indoor)
	var path := PackedVector2Array(pts)
	if closed:
		path.append(pts[0])
	var occ := OccluderPolygon2D.new()
	occ.closed = false
	occ.polygon = path
	var lo := LightOccluder2D.new()
	lo.occluder = occ
	_walls.add_child(lo)
	_reg(lo, "wall", _wall_level, _wall_centre, _wall_indoor)
	if physics_enabled:
		var body := StaticBody2D.new()
		for i in path.size() - 1:
			var cs := CollisionShape2D.new()
			var seg := SegmentShape2D.new()
			seg.a = path[i]
			seg.b = path[i + 1]
			cs.shape = seg
			body.add_child(cs)
		_walls.add_child(body)
		_reg_body(body, "wall", _wall_level)


## A one-way edge. In play it is only collision: each segment is a one-way shape that stops
## movement along its local +Y and lets the player through the other way (no drawing, no light
## occluder). In the editor it is drawn as a purple arrowed line instead.
func _add_edge_piece(pts: PackedVector2Array, closed: bool, flip: bool, blocker: bool = false) -> void:
	if not physics_enabled:
		var en := EdgeWall.new()
		en.points = pts
		en.closed = closed
		en.flip = flip
		en.blocker = blocker
		_wall_target.add_child(en)
		_wall_layer(en)
		_reg(en, "wall", _wall_level, _wall_centre)
		return
	var path := PackedVector2Array(pts)
	if closed:
		path.append(pts[0])
	for i in path.size() - 1:
		var a := path[i]
		var seg := path[i + 1] - a
		if seg.length() < 0.5:
			continue
		var body := StaticBody2D.new()
		body.position = a
		# The segment runs along local +X, so local +Y is the blocked side. Rotating by PI
		# swaps the sides for a flipped edge (and flips +X too, so the segment points back).
		body.rotation = seg.angle() + (PI if flip else 0.0)
		body.collision_layer = Projectile.LOW_MASK  # blocks walking only: shots and sight pass, like fences
		body.set_meta("see_through", true)
		var cs := CollisionShape2D.new()
		var shape := SegmentShape2D.new()
		if flip:
			shape.a = Vector2(-seg.length(), 0.0)
			shape.b = Vector2.ZERO
		else:
			shape.a = Vector2.ZERO
			shape.b = Vector2(seg.length(), 0.0)
		cs.shape = shape
		cs.one_way_collision = not blocker  # a blocker stops everyone from both sides
		cs.one_way_collision_margin = 4.0
		body.add_child(cs)
		_walls.add_child(body)
		_reg_body(body, "wall", _wall_level)


## A cliff edge: drawn by CliffEdgeNode (no light occluder). In play-test the lip blocks walking
## (not shots or sight), like a fence, so nobody steps off the edge.
func _add_cliff_piece(pts: PackedVector2Array, closed: bool, width: float, flip: bool) -> void:
	var cn := CliffEdgeNode.new()
	cn.points = pts
	cn.closed = closed
	cn.width = width
	cn.flip = flip
	_wall_target.add_child(cn)
	_wall_layer(cn)
	_reg(cn, "wall", _wall_level, _wall_centre)
	if physics_enabled:
		var path := PackedVector2Array(pts)
		if closed:
			path.append(pts[0])
		var body := StaticBody2D.new()
		body.collision_layer = Projectile.LOW_MASK
		body.set_meta("see_through", true)
		for i in path.size() - 1:
			if path[i].distance_to(path[i + 1]) < 0.5:
				continue
			var cs := CollisionShape2D.new()
			var seg := SegmentShape2D.new()
			seg.a = path[i]
			seg.b = path[i + 1]
			cs.shape = seg
			body.add_child(cs)
		_walls.add_child(body)
		_reg_body(body, "wall", _wall_level)


## A fence: drawn by FenceNode (one look per style). It blocks walking but not sight or shots:
## it sits on the low collision layer, so projectiles fly over it like they do over low props,
## and it has no light occluder.
func _add_fence_piece(pts: PackedVector2Array, closed: bool, width: float, style: String) -> void:
	var fn := FenceNode.new()
	fn.points = pts
	fn.closed = closed
	fn.width = width
	fn.variant = style
	_wall_target.add_child(fn)
	_wall_layer(fn)
	_reg(fn, "wall", _wall_level, _wall_centre)
	if physics_enabled:
		var path := PackedVector2Array(pts)
		if closed:
			path.append(pts[0])
		var body := StaticBody2D.new()
		body.collision_layer = Projectile.LOW_MASK
		body.set_meta("fence", true)  # the held gun is drawn over fences, not pulled back (player.gd)
		body.set_meta("see_through", true)  # NPCs see straight past fences
		for i in path.size() - 1:
			var cs := CollisionShape2D.new()
			var seg := SegmentShape2D.new()
			seg.a = path[i]
			seg.b = path[i + 1]
			cs.shape = seg
			body.add_child(cs)
		_walls.add_child(body)
		_reg_body(body, "wall", _wall_level)


func _wall_line(pts: PackedVector2Array, closed: bool, width: float, col: Color, off: Vector2, flat_ends: bool = false) -> Line2D:
	var line := Line2D.new()
	line.points = pts
	line.closed = closed
	line.width = width
	line.default_color = col
	line.position = off
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	var cap := Line2D.LINE_CAP_NONE if flat_ends else Line2D.LINE_CAP_ROUND
	line.begin_cap_mode = cap
	line.end_cap_mode = cap
	return line


# ---------------------------------------------------------------- props

func rebuild_props() -> void:
	_clear(_props)
	_purge("prop")
	_canopies.clear()
	_prop_nodes.clear()
	for pr in data["props"]:
		var def: Dictionary = MapData.PROPS.get(pr["type"], MapData.PROPS["tree"])
		var sc: float = pr["scale"]
		var node := PropNode.new()
		node.level = _lv_of(pr)
		node.kind = pr["type"]
		node.seed_v = pr["seed"]
		node.position = pr["pos"]
		node.rotation = pr["rot"]
		node.scale = Vector2(sc, sc)
		node.self_modulate.a = float(pr.get("opacity", 1.0))  # separate from modulate, which the canopy fade uses
		if physics_enabled and MapData.LOOT_PROPS.has(pr["type"]):
			node.make_interactive(str(pr.get("loot", "none")), bool(pr.get("locked", false)))  # selectable; barrels can be shot
		if physics_enabled and MapData.SHOOTABLE_PROPS.has(pr["type"]):
			node.make_shootable()  # bullets damage it and it shows the wear
		if pr["type"] == MapData.WEAPON_PROP:
			node.loot = str(pr.get("loot", "pistol"))  # the gun shown (editor and game)
			if physics_enabled:
				node.make_pickup()
		node.knocked = bool(pr.get("knocked", false))
		if physics_enabled and pr["type"] == "away_point":
			node.make_away_point()  # stepping in saves the respawn spot
		if physics_enabled and pr["type"] == "key":
			node.make_key_pickup()  # E / Pickup puts it on the player's key ring
		if physics_enabled and pr["type"] == "bottle":
			node.make_bottle_pickup()  # E picks it up and puts it in the inventory
		if physics_enabled and pr["type"] == "dynamite":
			node.make_dynamite_pickup()  # E picks it up: one more stick to throw
		if pr["type"] == MapData.XP_PROP:
			var xp_amt := maxi(int(pr.get("xp", MapData.XP_PROP_DEFAULT)), 1)
			if physics_enabled:
				# Play-test: a real XP box the player collects by walking up to it. The prop node
				# stays (so prop indices still line up) but draws nothing.
				XpDrop.spawn_resting(_props, pr["pos"], xp_amt)
			else:
				node.xp_amount = xp_amt  # editor: shows the box with its amount
		if def.get("fade", false):
			# Canopies and smoke draw above the player and fade when covering them.
			var is_smoke: bool = MapData.SMOKE_PROPS.has(pr["type"])
			node.z_index = SMOKE_Z if is_smoke else 10 + level_z(node.level)  # smoke covers everything, roofs and markers included
			if is_smoke:
				# Like the roofs: point lights don't touch it, the ambient colour still tints it.
				var sm := CanvasItemMaterial.new()
				sm.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
				node.material = sm
			_canopies.append(node)
		if def.get("roof_top", false):
			node.z_index = ROOF_Z + 1  # sits on top of the roof layer (chimney tops)
		_props.add_child(node)
		_prop_nodes.append(node)
		_reg(node, "prop", node.level, pr["pos"])
		var solid: float = def["solid"]
		var rect: Vector2 = def.get("rect", Vector2.ZERO)
		var occ_pts := PackedVector2Array()
		var rect_off: Vector2 = def.get("rect_offset", Vector2.ZERO)  # footprint centre, when not the prop's centre
		if rect != Vector2.ZERO:
			var h := rect * 0.5
			occ_pts = PackedVector2Array([Vector2(-h.x, -h.y) + rect_off, Vector2(h.x, -h.y) + rect_off, Vector2(h.x, h.y) + rect_off, Vector2(-h.x, h.y) + rect_off])
		elif solid > 0.0:
			for i in 8:
				var a := TAU * float(i) / 8.0
				occ_pts.append(Vector2(cos(a), sin(a)) * solid * 0.9)
		if occ_pts.size() > 0:
			if not def.get("no_shadow", false) and not def.get("low", false):  # low props (stumps, crates) don't block light
				var occ := OccluderPolygon2D.new()
				occ.polygon = occ_pts
				var lo := LightOccluder2D.new()
				lo.occluder = occ
				node.add_child(lo)
			if physics_enabled:
				var body := StaticBody2D.new()
				var cs := CollisionShape2D.new()
				if rect != Vector2.ZERO:
					var rs := RectangleShape2D.new()
					rs.size = rect
					cs.shape = rs
					cs.position = rect_off
				else:
					var circ := CircleShape2D.new()
					circ.radius = solid
					cs.shape = circ
				body.add_child(cs)
				if def.get("low", false):
					# Low cover (crates, barrels...): blocks walking but not sight or shots.
					body.collision_layer = Projectile.LOW_MASK
				if def.get("see_through", false):
					body.set_meta("see_through", true)  # tables, chairs: NPCs see straight past them
				node.add_child(body)
				_reg_body(body, "prop", node.level)
	_restack_props()
	rebuild_lights()
	_apply_levels()


# ---------------------------------------------------------------- doors and windows

## Rebuilds the door/window nodes and the walls (walls are cut open where an opening sits).
func rebuild_openings() -> void:
	rebuild_walls()
	_clear(_openings)
	_purge("opening")
	for o in data.get("openings", []):
		var node := OpeningNode.new()
		node.level = _lv_of(o)
		var okind := str(o["kind"])
		node.batwing = okind == "batwing"
		node.flip = bool(o.get("flip", false))
		node.locked = bool(o.get("locked", false)) and okind == "door"
		node.barred = okind == "barred_window"
		node.kind = "door" if node.batwing else ("window" if node.barred else okind)  # a batwing is a door with two leaves; a barred window is a window with bars
		node.width = float(o["width"])
		node.thick = float(o["thick"])
		node.physics = physics_enabled
		node.position = o["pos"]
		node.rotation = float(o["rot"])
		# Sit exactly on the wall's centre line, along its direction and as thick as the wall, so the
		# frame never sticks out of (or falls short of) the wall faces.
		var fit := _fit_to_wall(o)
		if not fit.is_empty():
			node.position = fit["pos"]
			node.rotation = fit["rot"]
			node.thick = fit["thick"]
		node.z_index = level_z(node.level)  # with its level's walls, above that level's floors
		_openings.add_child(node)
		var on_building := false  # doors and windows sit on a building's edge, which point-in-roof can miss
		for r in data.get("roofs", []):
			if _lv_of(r) == node.level and r["points"].size() >= 3 and (Geometry2D.is_point_in_polygon(o["pos"], r["points"]) or MapData.dist_to_path(o["pos"], r["points"], true) < 24.0):
				on_building = true
				break
		_reg(node, "opening", node.level, o["pos"], on_building)
	if _has_windows() != _lights_split:
		rebuild_lights()  # first / last window added: lights switch between single and paired
	_apply_levels()


## The wall (same level, same rule as the gap cut in _build_walls) that opening `o` sits on:
## {pos, rot, thick} with pos on the wall's centre line, rot along the segment (keeping the
## opening's facing) and thick = the wall's width. Empty when no wall is close enough.
func _fit_to_wall(o: Dictionary) -> Dictionary:
	var pos: Vector2 = o["pos"]
	var lvl := _lv_of(o)
	var best := {}
	var best_d := OPENING_SNAP
	for w in data["walls"]:
		var style := str(w.get("style", "wall"))
		if style == "rail" or style == "edge" or style == "cliff" or _lv_of(w) != lvl:
			continue
		var pts: PackedVector2Array = w["points"]
		var segs := pts.size() if bool(w["closed"]) else pts.size() - 1
		for i in segs:
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			if a.distance_to(b) < 0.01:
				continue
			var c := Geometry2D.get_closest_point_to_segment(pos, a, b)
			var d := pos.distance_to(c)
			if d < best_d:
				best_d = d
				var ang := (b - a).angle()
				var stored := float(o["rot"])
				if cos(ang - stored) < 0.0:
					ang += PI  # keep the side the opening faces
				best = {"pos": c, "rot": ang, "thick": float(w["width"])}
	return best


## Closest door to `pos` that is within its own reach, or null.
func nearest_door(pos: Vector2, reach: float = 36.0) -> OpeningNode:
	var best: OpeningNode = null
	var best_d := INF
	for n in _openings.get_children():
		var op := n as OpeningNode
		if op == null or op.kind != "door" or op.level != current_level:
			continue
		var d := op.position.distance_to(pos)
		if d < op.width * 0.5 + reach and d < best_d:
			best_d = d
			best = op
	return best


## Closest shot-out (non-barred) window to `pos` that is within its own reach, or null.
func nearest_broken_window(pos: Vector2, reach: float = 36.0) -> OpeningNode:
	var best: OpeningNode = null
	var best_d := INF
	for n in _openings.get_children():
		var op := n as OpeningNode
		if op == null or op.kind != "window" or not op.is_climbable() or op.level != current_level:
			continue
		var d := op.position.distance_to(pos)
		if d < op.width * 0.5 + reach and d < best_d:
			best_d = d
			best = op
	return best


# ---------------------------------------------------------------- npcs

## NPCs only wander when physics_enabled is on (play-test); in the editor they stand still.
func rebuild_npcs() -> void:
	_clear(_npcs)
	for n in data.get("npcs", []):
		var node := NpcNode.new()
		node.npc_name = str(n["name"])
		node.weapon = str(n["weapon"])
		node.disposition = str(n["disposition"])
		node.loot = str(n.get("loot", "none"))
		node.patrol = n["patrol"]
		node.head = int(n.get("head", -1))
		node.projectile_fx = str(n.get("fx", MapData.DEFAULT_NPC_FX))
		node.bounty = bool(n.get("bounty", false))
		node.call_help = bool(n.get("call_help", false))
		node.guard = bool(n.get("guard", false))
		node.guard_dir = float(n.get("guard_dir", 90.0))
		node.max_hp = maxi(int(n.get("hp", NpcNode.MAX_HP)), 1)
		node.hp = node.max_hp
		node.xp = maxi(int(n.get("xp", MapData.DEFAULT_NPC_XP)), 0)
		node.actions_per_turn = clampi(int(n.get("actions", 1)), 1, MapData.MAX_ACTIONS)
		node.move_tiles = clampi(int(n.get("speed", MapData.DEFAULT_NPC_SPEED)), 0, MapData.MAX_SPEED)
		node.animate = physics_enabled
		node.level = _lv_of(n)
		node.position = n["pos"]
		node.show_guard_marker = _npcs.get_child_count() == editor_sel_npc
		_npcs.add_child(node)
	_apply_levels()


## Map editor: index of the selected NPC (-1 = none). Only that NPC shows its guard view marker.
var editor_sel_npc := -1


func set_editor_sel_npc(i: int) -> void:
	if i == editor_sel_npc:
		return
	editor_sel_npc = i
	for k in _npcs.get_child_count():
		var node := _npcs.get_child(k) as NpcNode
		if node != null:
			node.show_guard_marker = k == i
			node.queue_redraw()


# ---------------------------------------------------------------- animals

## Animals only wander and attack when physics_enabled is on (play-test); in the editor they stand still.
func rebuild_animals() -> void:
	_clear(_animals)
	for a in data.get("animals", []):
		var node := AnimalNode.new()
		node.species = str(a["species"])
		node.npc_name = str(MapData.ANIMALS.get(node.species, MapData.ANIMALS[MapData.ANIMAL_DEFAULT])["label"])
		node.disposition = str(a["disposition"])
		node.max_hp = maxi(int(a["hp"]), 1)
		node.hp = node.max_hp
		node.xp = maxi(int(a.get("xp", 0)), 0)
		node.actions_per_turn = clampi(int(a.get("actions", 1)), 1, MapData.MAX_ACTIONS)
		node.move_tiles = clampi(int(a.get("speed", MapData.ANIMALS.get(node.species, MapData.ANIMALS[MapData.ANIMAL_DEFAULT])["move"])), 0, MapData.MAX_SPEED)
		node.dmg_min = int(a["dmg_min"])
		node.dmg_max = int(a["dmg_max"])
		node.aggro_tiles = float(a["aggro"])
		node.color_key = str(a.get("color", MapData.animal_color_default(str(a["species"]))))
		node.patrol = a.get("patrol", PackedVector2Array())
		node.stay = bool(a.get("stay", false))
		node.saddled = bool(a.get("saddle", false))
		node.size_scale = float(a.get("scale", 1.0))
		node.start_facing = deg_to_rad(float(a.get("facing", 0.0)))
		node.has_start_facing = a.has("facing")
		node.animate = physics_enabled
		node.level = _lv_of(a)
		node.position = a["pos"]
		_animals.add_child(node)
	_apply_levels()


# ---------------------------------------------------------------- lights

func rebuild_lights() -> void:
	_clear(_lights)
	_purge("light")
	_flicker.clear()
	_light_nodes.clear()
	_prop_lights.clear()
	_lights_split = _has_windows()
	for l in data["lights"]:
		var ln := _add_light(l["pos"], l["radius"], l["color"], l["energy"], l["flicker"], bool(l.get("npc_shadow", false)))
		_light_nodes.append(ln)
		_reg(ln, "light", _lv_of(l), l["pos"])
	var props: Array = data["props"]
	for i in props.size():
		var pr: Dictionary = props[i]
		var lt := MapData.prop_light(pr)
		if not lt.is_empty():
			var pl := _add_light(pr["pos"], lt["radius"], lt["color"], lt["energy"], lt["flicker"], bool(lt["npc_shadow"]))
			_prop_lights[i] = pl
			_reg(pl, "light", _lv_of(pr), pr["pos"])
	_apply_levels()


# ---------------------------------------------------------------- quick updates (editor)
# Moving or rotating objects only changes positions, so these update the existing nodes
# instead of rebuilding a whole layer (which redraws every prop / polygon on the map).
# Each falls back to a full rebuild if the node lists are out of step with the data.

func update_prop(i: int) -> void:
	if i < 0 or i >= _prop_nodes.size() or _prop_nodes.size() != data["props"].size():
		rebuild_props()
		return
	var pr: Dictionary = data["props"][i]
	var node: PropNode = _prop_nodes[i]
	var sc: float = pr["scale"]
	node.position = pr["pos"]
	node.rotation = pr["rot"]
	node.scale = Vector2(sc, sc)
	node.self_modulate.a = float(pr.get("opacity", 1.0))
	_restack_prop(node)
	node.queue_redraw()  # the shadow direction depends on the rotation
	if _prop_lights.has(i):
		var l: PointLight2D = _prop_lights[i]
		l.position = pr["pos"]
		var lt := MapData.prop_light(pr)
		if not lt.is_empty():
			l.texture_scale = float(lt["radius"]) / 128.0
			for c in l.get_children():
				if c is PointLight2D:
					(c as PointLight2D).texture_scale = l.texture_scale


func update_light(i: int) -> void:
	if i < 0 or i >= _light_nodes.size() or _light_nodes.size() != data["lights"].size():
		rebuild_lights()
		return
	var l: PointLight2D = _light_nodes[i]
	l.position = data["lights"][i]["pos"]


func update_npc(i: int) -> void:
	if i < 0 or i >= _npcs.get_child_count() or _npcs.get_child_count() != data["npcs"].size():
		rebuild_npcs()
		return
	var node: NpcNode = _npcs.get_child(i) as NpcNode
	if node == null or node.is_queued_for_deletion():
		rebuild_npcs()
		return
	node.position = data["npcs"][i]["pos"]
	node.patrol = data["npcs"][i]["patrol"]
	node.queue_redraw()


func update_animal(i: int) -> void:
	if i < 0 or i >= _animals.get_child_count() or _animals.get_child_count() != data["animals"].size():
		rebuild_animals()
		return
	var node := _animals.get_child(i) as AnimalNode
	if node == null or node.is_queued_for_deletion():
		rebuild_animals()
		return
	node.position = data["animals"][i]["pos"]
	node.patrol = data["animals"][i].get("patrol", PackedVector2Array())
	node.queue_redraw()


## Replaces just one terrain polygon's node (editor only; play-test water collision needs the full build).
func update_polygon(i: int) -> void:
	if physics_enabled or i < 0 or i >= _poly_nodes.size() or _poly_nodes.size() != data["polygons"].size():
		rebuild_terrain()
		return
	var p: Dictionary = data["polygons"][i]
	var pts: PackedVector2Array = p["points"]
	var old: Node2D = _poly_nodes[i]
	if old == null or pts.size() < 3:
		rebuild_terrain()
		return
	var n := _make_poly(p["type"], pts, false, float(p.get("rot", 0.0)), bool(p.get("fray", true)))
	n.z_index = LEVEL_TERRAIN_Z[_lv_of(p)]
	_terrain.add_child(n)
	_terrain.move_child(n, old.get_index())
	_terrain.remove_child(old)
	for e in _lv:
		if e["n"] == old:  # the level bookkeeping follows the new node
			e["n"] = n
			e["c"] = MapData.centroid(pts)
			e["level"] = _lv_of(p)
			break
	old.queue_free()
	_poly_nodes[i] = n
	_apply_levels()


func _add_light(pos: Vector2, radius: float, color: Color, energy: float, flicker: bool, npc_shadow := false) -> PointLight2D:
	var base_mask := 1 | (CHARACTER_OCCLUDER_LAYER if npc_shadow else 0)
	# With windows on the map each light is two half-strength lights: one that intact window glass
	# blocks, and a twin (child, so it follows position / level / visibility) that it doesn't.
	# Through glass only the twin arrives, so windows pass 50% of the light. Broken windows have no
	# occluder, so both arrive (100%). Walls (layer 1) block both.
	var split := _has_windows()
	var l := _make_light(pos, radius, color, energy * 0.5 if split else energy, base_mask | (WINDOW_OCCLUDER_LAYER if split else 0))
	_lights.add_child(l)
	var phase := randf() * TAU
	if flicker:
		_flicker.append([l, energy * 0.5 if split else energy, phase])
	if split:
		var twin := _make_light(Vector2.ZERO, radius, color, energy * 0.5, base_mask)
		l.add_child(twin)
		if flicker:
			_flicker.append([twin, energy * 0.5, phase])
	return l


func _make_light(pos: Vector2, radius: float, color: Color, energy: float, cull_mask: int) -> PointLight2D:
	var l := PointLight2D.new()
	# Walls and props occlude on layer 1; the player and NPCs occlude on layer 2 (CHARACTER_OCCLUDER_LAYER);
	# intact window glass on layer 4 (WINDOW_OCCLUDER_LAYER).
	l.shadow_item_cull_mask = cull_mask
	l.texture = light_texture()
	l.texture_scale = radius / 128.0
	l.position = pos
	l.color = color
	l.energy = energy
	l.shadow_enabled = true
	l.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	l.visible = lighting_enabled
	return l


func _has_windows() -> bool:
	for o in data.get("openings", []):
		if str(o.get("kind", "")) == "window":
			return true
	return false


# ---------------------------------------------------------------- roofs

## Roofs draw above props, characters and projectiles (but below the on-map markers).
const ROOF_Z := 18

## Smoke draws above everything else on the map (roofs, markers, effects).
const SMOKE_Z := 30
## Up to this many windows / open doors can be seen through at once, per roof.
const MAX_VIEW_CONES := 8
## Farthest a viewer can see into a building through an opening (px).
const MAX_VIEW_DIST := 900.0
## Roofs are slightly see-through in the editor so the floor plan stays readable.
const EDITOR_ROOF_ALPHA := 0.88

static var _roof_shader: Shader


## Roof shader: ordinary textured polygon, except pixels inside a "view cone" are discarded.
## A cone starts at the viewer and passes through an opening (e1..e2); everything beyond the
## opening inside the cone is cut away, so you can see the inside of the building through it.
static func roof_shader() -> Shader:
	if _roof_shader == null:
		_roof_shader = Shader.new()
		_roof_shader.code = """
shader_type canvas_item;
render_mode unshaded;  // point lights don't touch roofs; the ambient CanvasModulate still tints them
uniform vec2 viewer = vec2(0.0);
uniform int cone_count = 0;
uniform vec2 edge_a[8];
uniform vec2 edge_b[8];

varying vec2 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 v = wpos - viewer;
	for (int i = 0; i < 8; i++) {
		if (i >= cone_count) {
			break;
		}
		vec2 da = edge_a[i] - viewer;
		vec2 db = edge_b[i] - viewer;
		float ca = da.x * v.y - da.y * v.x;
		float cb = db.x * v.y - db.y * v.x;
		vec2 mid = (edge_a[i] + edge_b[i]) * 0.5;
		bool between = ca * cb <= 0.0;
		bool beyond = dot(wpos - mid, mid - viewer) > 0.0;
		if (between && beyond) {
			discard;
		}
	}
}
"""
	return _roof_shader


func _roof_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = roof_shader()
	return m


## Max roof outline vertices the shaded shader handles (extra vertices are ignored).
const ROOF_MAX_SEGS := 64

static var _roof_shaded_shader: Shader


## Shaded roof: every pixel finds its nearest roof edge. That edge's slope direction picks the
## light/dark facet (so a rectangle becomes a hip roof and a square a pyramid), the spot where
## the nearest edge changes becomes a ridge / hip / valley line, and the texture rows are turned
## to run parallel to the eave. "Round" roofs (wagon canvas, train cars) shade smoothly instead.
static func roof_shaded_shader() -> Shader:
	if _roof_shaded_shader == null:
		_roof_shaded_shader = Shader.new()
		_roof_shaded_shader.code = """
shader_type canvas_item;
render_mode unshaded;  // point lights don't touch roofs; the ambient CanvasModulate still tints them
uniform vec2 viewer = vec2(0.0);
uniform int cone_count = 0;
uniform vec2 edge_a[8];
uniform vec2 edge_b[8];

uniform int seg_count = 0;
uniform vec2 seg_a[64];
uniform vec2 seg_b[64];
uniform float orient = 1.0;
uniform float max_d = 40.0;
uniform float round_roof = 0.0;
uniform vec2 long_axis = vec2(1.0, 0.0);  // unit vector along the roof's longer side (round roofs)
uniform vec2 axis_range = vec2(0.0, 1.0); // roof extent along long_axis
uniform vec2 short_range = vec2(0.0, 1.0); // roof extent across the short side (round roofs)
uniform float rib_count = 0.0;            // evenly spaced support ribs across the roof (2 = at 1/3 and 2/3)
uniform float single_pitch = 0.0;         // 1 = one slope only (shed roof), running down along pitch_axis
uniform vec2 pitch_axis = vec2(0.0, 1.0); // downhill direction of a single-pitched roof
uniform vec2 pitch_range = vec2(0.0, 1.0); // roof extent along pitch_axis (x = high edge, y = eave)
uniform vec2 light_dir = vec2(-0.55, -0.83);

varying vec2 wpos;
varying vec4 vcol;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	vcol = COLOR;  // includes the node's modulate (used for fading)
}

void fragment() {
	vec2 v = wpos - viewer;
	for (int i = 0; i < 8; i++) {
		if (i >= cone_count) {
			break;
		}
		vec2 da = edge_a[i] - viewer;
		vec2 db = edge_b[i] - viewer;
		float ca = da.x * v.y - da.y * v.x;
		float cb = db.x * v.y - db.y * v.x;
		vec2 mid = (edge_a[i] + edge_b[i]) * 0.5;
		if (ca * cb <= 0.0 && dot(wpos - mid, mid - viewer) > 0.0) {
			discard;
		}
	}
	float d1 = 1e9;
	float d2 = 1e9;
	vec2 n1 = vec2(0.0);
	vec2 t1 = vec2(1.0, 0.0);
	for (int i = 0; i < 64; i++) {
		if (i >= seg_count) {
			break;
		}
		vec2 a = seg_a[i];
		vec2 ab = seg_b[i] - a;
		float l2 = max(dot(ab, ab), 0.0001);
		float h = clamp(dot(wpos - a, ab) / l2, 0.0, 1.0);
		float d = length(wpos - a - ab * h);
		vec2 t = ab * inversesqrt(l2);
		vec2 n = vec2(t.y, -t.x) * orient;
		if (d < d1) {
			if (dot(n, n1) < 0.98) {
				d2 = d1;
			}
			d1 = d;
			n1 = n;
			t1 = t;
		} else if (d < d2 && dot(n, n1) < 0.98) {
			d2 = d;
		}
	}
	vec2 q = vec2(dot(wpos, t1), dot(wpos, n1));
	if (single_pitch > 0.5) {
		// Ridge down the middle, parallel to the long side: the texture rows run along the eaves,
		// mirrored on each side of the ridge.
		float mid = (pitch_range.x + pitch_range.y) * 0.5;
		q = vec2(dot(wpos, vec2(pitch_axis.y, -pitch_axis.x)), abs(dot(wpos, pitch_axis) - mid));
	}
	if (round_roof > 0.5) {
		// Curved roofs (wagon canvas, train cars): the ribs / boards always run across the roof,
		// parallel to its shorter side, whichever edge is nearest (also round the curved ends).
		q = vec2(dot(wpos, long_axis), dot(wpos, vec2(-long_axis.y, long_axis.x)));
	}
	vec4 tex = texture(TEXTURE, q * TEXTURE_PIXEL_SIZE);
	float lit = dot(n1, normalize(light_dir));
	vec3 col;
	if (round_roof > 0.5) {
		// Barrel / curved roof: surface tilts away from the crown, so shading eases off toward the middle.
		// The arch spans the short side only, so shading depends just on the position across the
		// roof (c = -1 at one long eave, 0 at the crown, +1 at the other). Nothing changes along
		// the length, so the short ends stay smooth with no angled hip facets.
		vec2 short_axis = vec2(-long_axis.y, long_axis.x);
		float slen = max(short_range.y - short_range.x, 1.0);
		float c = clamp((dot(wpos, short_axis) - short_range.x) / slen * 2.0 - 1.0, -1.0, 1.0);
		float side = dot(short_axis, normalize(light_dir));
		col = tex.rgb * (1.0 + 0.45 * side * c);
		col *= mix(0.78, 1.0, sqrt(max(1.0 - c * c, 0.0)));
		if (rib_count > 0.5) {
			// Support hoops: shaded lines across the roof (parallel to the short side) at 1/3, 2/3...
			float len = max(axis_range.y - axis_range.x, 1.0);
			float t = (dot(wpos, long_axis) - axis_range.x) / len;
			for (int k = 1; k <= 6; k++) {
				if (float(k) > rib_count) {
					break;
				}
				float dd = abs(t - float(k) / (rib_count + 1.0)) * len;
				col *= 1.0 - 0.18 * (1.0 - smoothstep(1.5, 5.0, dd));  // soft shade either side
				col *= 1.0 - 0.32 * (1.0 - smoothstep(0.8, 1.8, dd));  // the line itself
			}
		}
	} else if (single_pitch > 0.5) {
		float half_w = max((pitch_range.y - pitch_range.x) * 0.5, 0.5);
		float s = dot(wpos, pitch_axis) - (pitch_range.x + pitch_range.y) * 0.5;  // 0 on the ridge
		float side = s < 0.0 ? -1.0 : 1.0;
		col = tex.rgb * (1.0 + 0.34 * side * dot(pitch_axis, normalize(light_dir)));
		// pitch_axis points right (or down when the ridge is horizontal), so side > 0 is the right slope.
		col *= side > 0.0 ? 0.72 : 1.0;
		col = mix(col * 0.6, col, smoothstep(0.0, 2.5, abs(s)));  // dark ridge line down the centre
		col *= mix(0.84, 1.0, smoothstep(0.0, 16.0, half_w - abs(s)));  // shadow under both eaves
	} else {
		col = tex.rgb * (1.0 + 0.34 * lit);
		float ridge = 1.0 - smoothstep(0.0, 2.2, d2 - d1);
		col = mix(col, col * 0.6, ridge * 0.85);
		col *= mix(0.84, 1.0, smoothstep(0.0, 16.0, d1));
	}
	COLOR = vec4(col, tex.a) * vcol;
}
"""
	return _roof_shaded_shader


## Single-pitched roof: one ridge down the centre, parallel to the roof's longest side, with a
## slope either side of it. Rotate the roof to turn the ridge.
func _roof_single_material(pts: PackedVector2Array) -> ShaderMaterial:
	var m := _roof_shaded_material(pts, false)
	var axis := _long_axis(pts)
	var down := Vector2(-axis.y, axis.x)
	if down.y < -0.001 or (absf(down.y) <= 0.001 and down.x < 0.0):
		down = -down
	var lo := INF
	var hi := -INF
	for p in pts:
		lo = minf(lo, p.dot(down))
		hi = maxf(hi, p.dot(down))
	m.set_shader_parameter("single_pitch", 1.0)
	m.set_shader_parameter("pitch_axis", down)
	m.set_shader_parameter("pitch_range", Vector2(lo, hi))
	return m


func _roof_shaded_material(pts: PackedVector2Array, round_roof: bool, ribs: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = roof_shaded_shader()
	var n := pts.size()
	var area := 0.0
	for i in n:
		area += pts[i].cross(pts[(i + 1) % n])
	var sa := PackedVector2Array()
	var sb := PackedVector2Array()
	for i in mini(n, ROOF_MAX_SEGS):
		sa.append(pts[i])
		sb.append(pts[(i + 1) % n])
	var count := sa.size()
	while sa.size() < ROOF_MAX_SEGS:
		sa.append(Vector2.ZERO)
		sb.append(Vector2.ZERO)
	# Deepest point inside (coarse grid search): how far the roof rises from eave to crown.
	var bb := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		bb = bb.expand(p)
	var best := 8.0
	for gx in 14:
		for gy in 14:
			var p := bb.position + Vector2((gx + 0.5) / 14.0 * bb.size.x, (gy + 0.5) / 14.0 * bb.size.y)
			if Geometry2D.is_point_in_polygon(p, pts):
				best = maxf(best, MapData.dist_to_path(p, pts, true))
	m.set_shader_parameter("seg_a", sa)
	m.set_shader_parameter("seg_b", sb)
	m.set_shader_parameter("seg_count", count)
	m.set_shader_parameter("orient", 1.0 if area >= 0.0 else -1.0)
	m.set_shader_parameter("max_d", best)
	m.set_shader_parameter("round_roof", 1.0 if round_roof else 0.0)
	var axis := _long_axis(pts)
	var lo := INF
	var hi := -INF
	for p in pts:
		lo = minf(lo, p.dot(axis))
		hi = maxf(hi, p.dot(axis))
	var short_axis := Vector2(-axis.y, axis.x)
	var slo := INF
	var shi := -INF
	for p in pts:
		slo = minf(slo, p.dot(short_axis))
		shi = maxf(shi, p.dot(short_axis))
	m.set_shader_parameter("short_range", Vector2(slo, shi))
	m.set_shader_parameter("long_axis", axis)
	m.set_shader_parameter("axis_range", Vector2(lo, hi))
	m.set_shader_parameter("rib_count", float(ribs))
	return m


## Direction of the roof's longer side: the smallest bounding rectangle aligned to one of the
## outline's edges is found, and its longer dimension is returned as a unit vector.
static func _long_axis(pts: PackedVector2Array) -> Vector2:
	var best_area := INF
	var axis := Vector2.RIGHT
	for i in pts.size():
		var d := pts[(i + 1) % pts.size()] - pts[i]
		if d.length() < 0.001:
			continue
		d = d.normalized()
		var perp := Vector2(-d.y, d.x)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in pts:
			var u := Vector2(p.dot(d), p.dot(perp))
			lo = Vector2(minf(lo.x, u.x), minf(lo.y, u.y))
			hi = Vector2(maxf(hi.x, u.x), maxf(hi.y, u.y))
		var w := hi.x - lo.x
		var h := hi.y - lo.y
		if w * h < best_area - 0.01:
			best_area = w * h
			axis = d if w >= h else perp
	return axis


func rebuild_roofs() -> void:
	_clear(_roofs)
	for old in _roof_items:
		old.erase("group")  # break the group's reference cycle so the old items are freed
	_roof_items.clear()
	_roofs.visible = roofs_visible
	for r in data.get("roofs", []):
		var pts: PackedVector2Array = r["points"]
		if pts.size() < 3:
			continue
		var type := str(r["type"])
		var def: Dictionary = MapData.ROOFS.get(type, MapData.ROOFS["roof_shingle"])
		var holder := Node2D.new()
		var mats: Array = []
		# Drop shadow cast onto the ground, offset away from the light (top-left).
		var shadow := Polygon2D.new()
		shadow.polygon = pts
		shadow.position = Vector2(9, 12)
		shadow.color = MapData.shadow_color(0.35)
		var sm := _roof_material()
		shadow.material = sm
		mats.append(sm)
		holder.add_child(shadow)
		var poly := Polygon2D.new()
		poly.polygon = pts
		poly.uv = pts
		if def.get("fit", false):
			# Stretch one copy of the texture over the roof's bounding box (e.g. chimney tops).
			var lo := pts[0]
			var hi := pts[0]
			for p in pts:
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
			var span := Vector2(maxf(hi.x - lo.x, 1.0), maxf(hi.y - lo.y, 1.0))
			var fitted := PackedVector2Array()
			for p in pts:
				fitted.append((p - lo) / span * 256.0)
			poly.uv = fitted
		poly.texture = MapData.get_texture(type)
		poly.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		var shape := str(def.get("shape", "hip"))
		var fmt := MapData.roof_format(r)
		# "flat" = plain texture, no pitch shading or ridge lines (e.g. chimney tops). Curved roof
		# types keep their arch. Other roofs follow the roof's format: double / single pitched or plain.
		var pm: ShaderMaterial
		if shape == "flat" or (shape != "round" and fmt == "plain"):
			pm = _roof_material()
		elif shape != "round" and fmt == "single":
			pm = _roof_single_material(pts)
		else:
			pm = _roof_shaded_material(pts, shape == "round", int(def.get("ribs", 0)))
		poly.material = pm
		mats.append(pm)
		holder.add_child(poly)
		var oc: Color = def["outline"]
		var line := Line2D.new()
		line.points = pts
		line.closed = true
		line.width = 3.0
		line.default_color = oc
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		var lm := _roof_material()
		line.material = lm
		mats.append(lm)
		holder.add_child(line)
		holder.modulate.a = 1.0 if physics_enabled else EDITOR_ROOF_ALPHA
		_roofs.add_child(holder)
		_roof_items.append({"node": holder, "pts": pts, "mats": mats, "alpha": 1.0, "level": _lv_of(r), "hidden": false})
	_group_overlapping_roofs()
	_apply_levels()


## Roofs on the same level whose outlines overlap are one building: they share a "group" list so
## doors, windows, entering and fading treat them as a single roof.
func _group_overlapping_roofs() -> void:
	var n := _roof_items.size()
	var parent := PackedInt32Array()
	for i in n:
		parent.append(i)
	for i in n:
		for j in range(i + 1, n):
			if int(_roof_items[i]["level"]) != int(_roof_items[j]["level"]):
				continue
			var a := i
			while parent[a] != a:
				a = parent[a]
			var b := j
			while parent[b] != b:
				b = parent[b]
			if a == b:
				continue
			if not Geometry2D.intersect_polygons(_roof_items[i]["pts"], _roof_items[j]["pts"]).is_empty():
				parent[b] = a
	var groups := {}
	for i in n:
		var root := i
		while parent[root] != root:
			root = parent[root]
		if not groups.has(root):
			groups[root] = []
		groups[root].append(_roof_items[i])
	for g in groups.values():
		if g.size() > 1:
			for item in g:
				item["group"] = g


## Makes every roof in an overlapping group behave as one: shared doors, windows, indoor area and
## opened / entered state. Runs each frame before the roofs update.
func _sync_roof_groups() -> void:
	for item in _roof_items:
		if not item.has("group"):
			continue
		var g: Array = item["group"]
		if not item.has("merged"):
			for m in g:
				if not m.has("doors"):
					_link_roof_openings(m)
				_in_building(m, Vector2.ZERO)  # builds the member's inner area
			var doors: Array = []
			var windows: Array = []
			var inner: Array = []
			var all_pts: Array = []
			for m in g:
				for d in m["doors"]:
					if not doors.has(d):
						doors.append(d)
				for w in m["windows"]:
					if not windows.has(w):
						windows.append(w)
				inner.append_array(m["inner"])
				all_pts.append(m["pts"])
			for m in g:
				m["doors"] = doors
				m["windows"] = windows
				m["inner"] = inner
				m["group_pts"] = all_pts
				m["merged"] = true
		if not item.has("merged_below"):
			var ready := true
			for m in g:
				if not m.has("below_linked"):
					ready = false
					break
			if ready:
				var bd: Array = []
				var bw: Array = []
				for m in g:
					for d in m.get("below_doors", []):
						if not bd.has(d):
							bd.append(d)
					for w in m.get("below_windows", []):
						if not bw.has(w):
							bw.append(w)
				for m in g:
					m["below_doors"] = bd
					m["below_windows"] = bw
					m["merged_below"] = true
		var opened := false
		var entered := false
		for m in g:
			opened = opened or bool(m.get("opened", false))
			entered = entered or bool(m.get("entered_below", false))
		if opened or entered:
			for m in g:
				if opened:
					m["opened"] = true
				if entered:
					m["entered_below"] = true


## Play-test: the player has just taken the stairs `st` and stands at `pos` on the new current
## level. Stairs often end close to a wall, inside the indoor margin that normally keeps a roof
## on, so the building they came up (or down) into is uncovered straight away: its roof lifts
## for good, and seen from the ground floor its second floor stops being drawn.
func note_stairs_arrival(pos: Vector2, st: StairsNode = null) -> void:
	if not physics_enabled:
		return
	var spots: Array = [pos]
	if st != null and is_instance_valid(st):
		spots.append(st.global_position)
	for item in _roof_items:
		var pts: PackedVector2Array = item["pts"]
		var hit := false
		for s: Vector2 in spots:
			if Geometry2D.is_point_in_polygon(s, pts):  # really inside (an outside staircase against a wall doesn't count)
				hit = true
				break
		if not hit:
			continue
		var lvl := int(item["level"])
		if lvl == current_level:
			item["opened"] = true
		elif lvl == MapData.LEVEL_UPPER and current_level == MapData.LEVEL_GROUND:
			item["entered_below"] = true
			item["looking_in"] = true
		else:
			continue
		# Gone at once: the stairs cross-fade covers the switch, so there is no pop.
		item["alpha"] = 0.0
		var node: Node2D = item["node"]
		node.modulate.a = 0.0
		node.visible = false
	_sync_roof_groups()
	# A second floor without a roof, come down under it: lifted straight away as well.
	if current_level == MapData.LEVEL_GROUND:
		if not _floor_groups_ok:
			_build_floor_groups()
		for g: Dictionary in _floor_groups:
			if _lifted_floors.has(g):
				continue
			for poly: PackedVector2Array in g["polys"]:
				if Geometry2D.is_point_in_polygon(pos, poly):
					_lifted_floors.append(g)
					break
		_lifted_floor_key = ""  # recomputed (and kept, as the player is under it) next frame
	_last_lifted_upper = _lifted_upper_key()
	_apply_levels()


func set_roofs_visible(on: bool) -> void:
	roofs_visible = on
	_roofs.visible = on


## Play-test: the whole roof lifts (fades out) when
##  - one of its doors has been opened (it then stays off, even if the door is shut again),
##  - the player is near one of its windows (comes back when they walk away),
##  - the player is inside it. A roof with no doors then stays off for good, like an opened door.
func update_roof_fade(pos: Vector2, delta: float) -> void:
	if _roof_items.is_empty():
		return
	_sync_roof_groups()
	for item in _roof_items:
		_update_roof(item, pos, delta)
	_sync_roof_groups()  # a door opened or a room entered this frame lifts the whole group together
	# From the ground floor the second floor is drawn, except under a lifted second-floor roof.
	if current_level == MapData.LEVEL_GROUND:
		var key := _lifted_upper_key()
		if key != _last_lifted_upper:
			_last_lifted_upper = key
			_apply_levels()
	# Doors and windows of a building whose roof is off are plain to see: their flags go away.
	# An opening still under any visible, covering roof (e.g. a second floor over a ground-floor
	# roof that has lifted) keeps its flag.
	var uncovered := {}
	var still_covered := {}
	for item in _roof_items:
		if item["hidden"]:
			continue
		var lifted := float(item["alpha"]) <= 0.5
		# A lifted second-floor roof only uncovers the ground floor's openings while the player is
		# looking into that building: otherwise the second floor itself is still drawn over them.
		var below_open := lifted and bool(item.get("looking_in", false))
		for key in ["doors", "windows", "below_doors", "below_windows"]:
			var open_here := below_open if key.begins_with("below_") else lifted
			for op in item.get(key, []):
				if is_instance_valid(op):
					if open_here:
						uncovered[op] = true
					else:
						still_covered[op] = true
	# From the ground floor the second floor is drawn over a building's ground-floor doors and
	# windows unless the player is looking into it: those openings aren't drawn, only flagged.
	var under_floor := {}
	if physics_enabled and current_level == MapData.LEVEL_GROUND and not show_all_levels:
		for item in _roof_items:
			if item["hidden"] or int(item["level"]) != MapData.LEVEL_UPPER or bool(item.get("looking_in", false)):
				continue
			for key in ["below_doors", "below_windows"]:
				for op in item.get(key, []):
					if is_instance_valid(op):
						under_floor[op] = true
	for n in _openings.get_children():
		var op := n as OpeningNode
		if op != null:
			op.roof_open = uncovered.has(op) and not still_covered.has(op)
			op.under_floor = under_floor.has(op)


## Outlines of the roofs that are lifted right now (their interiors are in view).
func lifted_roof_outlines() -> Array:
	var out: Array = []
	for item in _roof_items:
		if not item["hidden"] and float(item["alpha"]) < 0.5:
			out.append(item["pts"])
	return out


func _update_roof(item: Dictionary, pos: Vector2, delta: float) -> void:
	if item["hidden"]:
		(item["node"] as Node2D).visible = false  # a building on another level
		return
	var inside := _in_building(item, pos)  # really indoors, not just under the eaves at a door
	if int(item["level"]) == MapData.LEVEL_GROUND and current_level == MapData.LEVEL_UPPER:
		# A single-storey building seen from the second floor: its roof stays as it was left (off if
		# that building has been opened or entered, on otherwise). Nothing up here lifts it.
		_fade_roof(item, not bool(item.get("opened", false)), delta)
		return
	if int(item["level"]) != current_level:
		# A second-floor roof seen from the ground floor: it covers the building while the player
		# is outside, lifts while they peek in (open door / window) or once they have walked in,
		# and stays off for good once that second floor has been visited.
		if not item.has("below_linked"):
			_link_openings_below(item)
		var in_below := inside or _inside_roof_below(item, pos)
		if in_below:
			item["entered_below"] = true  # went into the ground floor: stays off until they go upstairs
		var peeking := _peeking_below(item, pos)
		# Looking at this building's ground floor right now: its second floor isn't drawn over it.
		# Starts only once really inside (or seeing in through an open door / window); after that
		# the full outline keeps it hidden, so walking along an inside wall doesn't bring the
		# second floor back. Standing against an outside wall never counts.
		var was_in := bool(item.get("looking_in", false))
		# Once the player has been inside the ground floor, the second floor stays hidden after they
		# walk back out: only the ground floor shows until they go up the stairs (see set_level).
		item["looking_in"] = in_below or peeking or bool(item.get("entered_below", false)) \
				or (was_in and _under_building_below(item, pos))
		# Whenever the second floor is hidden (looking_in), its roof lifts with it.
		_fade_roof(item, not bool(item["looking_in"]) and not bool(item.get("entered_below", false)) \
				and not bool(item.get("opened", false)), delta)
		return
	if not item.has("doors"):
		_link_roof_openings(item)
	if int(item["level"]) == MapData.LEVEL_UPPER and inside:
		item["opened"] = true  # a second-floor room once entered has been seen: its roof stays off
	# Otherwise both floors work the same: an opened door lifts the roof for good, a nearby window
	# lifts it while the player looks in, and being inside uncovers it.
	var covered := true
	if inside and item["doors"].is_empty():
		item["opened"] = true  # no door to open: entering uncovers it for good
	if inside or item["opened"]:
		covered = false
	else:
		for d in item["doors"]:
			if is_instance_valid(d) and d.is_open:
				item["opened"] = true  # an opened door uncovers the building for good
				covered = false
				break
		if covered:
			for w in item["windows"]:
				if is_instance_valid(w) and _sees_through(w, pos):
					covered = false  # looking in through a window
					break
	# A ground-floor roof touching a second floor that is hidden right now (the player is looking
	# into that building) lifts with it, so it doesn't hang over the view.
	if covered and int(item["level"]) == MapData.LEVEL_GROUND and current_level == MapData.LEVEL_GROUND:
		for up in _upper_touching(item):
			if bool(up.get("looking_in", false)):
				covered = false
				break
	_fade_roof(item, covered, delta)


## The second-floor roofs whose outline overlaps or touches the ground-floor roof `item` (cached).
func _upper_touching(item: Dictionary) -> Array:
	if not item.has("touch_upper"):
		var out: Array = []
		var pts: PackedVector2Array = item["pts"]
		for other in _roof_items:
			if int(other["level"]) != MapData.LEVEL_UPPER:
				continue
			var opts: PackedVector2Array = other["pts"]
			var touch := not Geometry2D.intersect_polygons(pts, opts).is_empty()
			if not touch:
				for v in pts:
					if MapData.dist_to_path(v, opts, true) < OUTLINE_TOLERANCE:
						touch = true
						break
			if not touch:
				for v in opts:
					if MapData.dist_to_path(v, pts, true) < OUTLINE_TOLERANCE:
						touch = true
						break
			if touch:
				out.append(other)
		item["touch_upper"] = out
	return item["touch_upper"]


func _fade_roof(item: Dictionary, covered: bool, delta: float) -> void:
	var a: float = move_toward(float(item["alpha"]), 1.0 if covered else 0.0, delta * 4.0)
	item["alpha"] = a
	var node: Node2D = item["node"]
	node.modulate.a = a
	node.visible = a > 0.01


## A second-floor roof covers the ground floor's doors and windows too (seen from below), so
## they get their clickable badge on the outside of that roof, like doors under their own roof.
## Openings that already have a ground-floor roof keep the side it gave them.
func _link_openings_below(item: Dictionary) -> void:
	item["below_linked"] = true
	var pts: PackedVector2Array = item["pts"]
	# The building's ground-floor outlines: this roof's own, plus any ground-floor roof under it.
	var outlines: Array = [pts]
	var c := MapData.centroid(pts)
	for other in _roof_items:
		if int(other["level"]) == MapData.LEVEL_GROUND and Geometry2D.is_point_in_polygon(c, other["pts"]):
			outlines.append(other["pts"])
	# This building's second-floor floors (solid level-2 polygons overlapping the roof): a floor or
	# balcony can reach past the roof edge, over a ground-floor door further out.
	var floors: Array = []
	for p in data.get("polygons", []):
		if _lv_of(p) != MapData.LEVEL_UPPER:
			continue
		var fpts: PackedVector2Array = p["points"]
		var tdef: Dictionary = MapData.TERRAIN.get(str(p["type"]), {})
		if fpts.size() < 3 or tdef.is_empty() or (tdef["a"] as Color).a < 0.99:
			continue  # overlays (shadow, moss...) aren't floors
		if not Geometry2D.intersect_polygons(fpts, pts).is_empty():
			floors.append(fpts)
	var doors: Array = []
	var windows: Array = []
	for n in _openings.get_children():
		var op := n as OpeningNode
		if op == null or op.level != MapData.LEVEL_GROUND:
			continue
		var on_building := false
		for o in outlines:
			if Geometry2D.is_point_in_polygon(op.position, o) or MapData.dist_to_path(op.position, o, true) < 24.0:
				on_building = true
				break
		if not on_building:
			# Under (or right at the edge of) one of its second-floor floors: the opening's frame and
			# swinging leaves would show along the floor's edge.
			var reach := op.thick * 0.5 + 12.0
			for f in floors:
				if Geometry2D.is_point_in_polygon(op.position, f) or MapData.dist_to_path(op.position, f, true) < reach:
					on_building = true
					break
		if not on_building:
			continue
		if op.kind == "door":
			doors.append(op)
		else:
			windows.append(op)
		if not op.has_badge_side():
			var probe := op.position + Vector2(0, 30).rotated(op.rotation)
			var probe_in := false
			for o in outlines:
				if Geometry2D.is_point_in_polygon(probe, o):
					probe_in = true
					break
			op.set_outside(-1.0 if probe_in else 1.0)
	item["below_doors"] = doors
	item["below_windows"] = windows


## True when the ground-floor roof `item` lies under a second-floor roof (its centre is inside one).
func _under_upper_roof(item: Dictionary) -> bool:
	if not item.has("under_upper"):
		var c := MapData.centroid(item["pts"])
		var under := false
		for other in _roof_items:
			if int(other["level"]) == MapData.LEVEL_UPPER and Geometry2D.is_point_in_polygon(c, other["pts"]):
				under = true
				break
		item["under_upper"] = under
	return bool(item["under_upper"])


## Seen from the ground floor: the player is looking into the building under the second-floor
## roof `item`, through one of its ground-floor windows or an open door close by. The roof comes
## back once they walk away (unlike walking in, which keeps it off).
func _peeking_below(item: Dictionary, p: Vector2) -> bool:
	for w in item.get("below_windows", []):
		if is_instance_valid(w) and _sees_through(w, p):
			return true
	for d in item.get("below_doors", []):
		var door := d as OpeningNode
		if is_instance_valid(door) and door.is_open and _sees_through(door, p):
			return true
	return false


## True when someone at `p` can see in through window / open door `op`: within WINDOW_REVEAL_DIST
## and in front of it. A window needs the player straight in front (within its width plus
## WINDOW_FRONT_SLACK); an open door allows a cone off the wall (~60 degrees either side).
func _sees_through(op: OpeningNode, p: Vector2) -> bool:
	if op.position.distance_to(p) >= WINDOW_REVEAL_DIST:
		return false
	var l := op.to_local(p)  # local x runs along the wall, y straight out of it
	var out := absf(l.y) - op.thick * 0.5
	if out < 2.0:
		return absf(l.x) < op.width * 0.5  # in the opening itself
	if op.kind == "window":
		# A window: only from right in front of it (within its width, plus a little slack).
		return absf(l.x) <= op.width * 0.5 + WINDOW_FRONT_SLACK
	return absf(l.x) <= op.width * 0.5 + out * 1.7


## True when `p` is inside a ground-floor roof that lies under the second-floor roof `item`
## (the building's ground floor, which may be drawn a little bigger or smaller than its top floor).
func _inside_roof_below(item: Dictionary, p: Vector2) -> bool:
	var c := MapData.centroid(item["pts"])
	for other in _roof_items:
		if int(other["level"]) != MapData.LEVEL_GROUND:
			continue
		var opts: PackedVector2Array = other["pts"]
		if Geometry2D.is_point_in_polygon(c, opts) and _in_building(other, p):
			return true
	return false


## True when `p` is anywhere inside the outline of the second-floor roof `item` or of a
## ground-floor roof under it (no indoor margin: right up against the walls counts).
func _under_building_below(item: Dictionary, p: Vector2) -> bool:
	if _in_outline(p, item["pts"]):
		return true
	var c := MapData.centroid(item["pts"])
	for other in _roof_items:
		if int(other["level"]) == MapData.LEVEL_GROUND and Geometry2D.is_point_in_polygon(c, other["pts"]) \
				and _in_outline(p, other["pts"]):
			return true
	return false


## How far (px) outside an outline still counts as on it. Point-in-polygon is unreliable exactly on
## an edge (the right and bottom edges read as outside), which made the second floor flicker into
## view when standing against those walls.
const OUTLINE_TOLERANCE := 12.0

## How far (px) inside a second-floor floor's edge the player must be before it lifts off over
## them. Keeps a player pressed against the outside of a wall from seeing in.
const WALL_BUFFER := 10.0


## `p` is inside the polygon `pts` or right on / against its edge.
func _in_outline(p: Vector2, pts: PackedVector2Array) -> bool:
	return Geometry2D.is_point_in_polygon(p, pts) or MapData.dist_to_path(p, pts, true) < OUTLINE_TOLERANCE


## How far inside a roof's outline the player must be to count as indoors. Roof outlines usually
## overhang the walls, so the spot in front of a closed door can lie under the roof's edge; that
## must not lift the roof (only an open door, a window, or actually walking in does).
const INDOOR_MARGIN := 34.0


## True when `p` is indoors under roof `item`: inside its outline pulled in by INDOOR_MARGIN
## (a small roof that would vanish keeps its own outline).
func _in_building(item: Dictionary, p: Vector2) -> bool:
	if not item.has("inner"):
		var pts: PackedVector2Array = item["pts"]
		var inner: Array = Geometry2D.offset_polygon(pts, -INDOOR_MARGIN, Geometry2D.JOIN_MITER)
		var keep: Array = []
		for piece in inner:
			if (piece as PackedVector2Array).size() >= 3 and _signed_area(piece) * _signed_area(pts) > 0.0:
				keep.append(piece)
		item["inner"] = keep if not keep.is_empty() else [pts]
	for piece in item["inner"]:
		if Geometry2D.is_point_in_polygon(p, piece):
			return true
	return false


## True when `p` is under a roof that is still mostly covering the building (not yet opened,
## entered or looked into), i.e. the inside has not been explored.
func is_unexplored_building(p: Vector2) -> bool:
	for item in _roof_items:
		if item["level"] == current_level and float(item["alpha"]) > 0.5 and Geometry2D.is_point_in_polygon(p, item["pts"]):
			return true
	return false


## How close (px) the player must be to a window for its building's roof to lift.
const WINDOW_REVEAL_DIST := 90.0
## How far (px) past either end of a window the player can stand and still count as in front of it.
const WINDOW_FRONT_SLACK := 8.0


## Finds the doors and windows set into (or inside) a roof's outline, once per roof.
func _link_roof_openings(item: Dictionary) -> void:
	var pts: PackedVector2Array = item["pts"]
	var doors: Array = []
	var windows: Array = []
	for n in _openings.get_children():
		var op := n as OpeningNode
		if op == null or op.level != int(item["level"]):
			continue
		if not (Geometry2D.is_point_in_polygon(op.position, pts) or MapData.dist_to_path(op.position, pts, true) < 24.0):
			continue
		# Which side of the wall is outside the roof? The badge sticks out there, above the roof.
		var probe := op.position + Vector2(0, 30).rotated(op.rotation)
		var probe_inside := Geometry2D.is_point_in_polygon(probe, pts)
		for other in item.get("group", []):  # overlapping roofs: inside any of them is inside
			if Geometry2D.is_point_in_polygon(probe, other["pts"]):
				probe_inside = true
		op.set_outside(-1.0 if probe_inside else 1.0)
		if op.kind == "door":
			doors.append(op)
		else:
			windows.append(op)
	item["doors"] = doors
	item["windows"] = windows
	item["opened"] = item.get("opened", false)  # keep a roof already lifted (e.g. seen from the other floor)


## Fades tree canopies that cover `pos` so the player stays visible underneath.
func update_canopy_fade(pos: Vector2, delta: float) -> void:
	for n in _canopies:
		var node: PropNode = n
		var base: float = MapData.PROPS.get(node.kind, MapData.PROPS["tree"])["radius"]
		var radius := base * node.scale.x * 0.9
		var target := CANOPY_FADE_ALPHA if node.position.distance_to(pos) < radius else 1.0
		node.modulate.a = move_toward(node.modulate.a, target, delta * 4.0)


func _process(delta: float) -> void:
	if physics_enabled:
		_ent_t += delta
		if _ent_t >= 0.2:  # characters walk in and out of buildings: re-check who can be seen
			_ent_t = 0.0
			_update_characters()
	if not lighting_enabled or _flicker.is_empty():
		return
	_time += delta
	for f in _flicker:
		var l: PointLight2D = f[0]
		if is_instance_valid(l):
			l.energy = float(f[1]) * (1.0 + 0.10 * sin(_time * 11.0 + float(f[2])) + 0.06 * sin(_time * 23.0 + float(f[2]) * 2.0))
