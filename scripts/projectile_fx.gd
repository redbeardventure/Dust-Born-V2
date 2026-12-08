class_name ProjectileFx
extends RefCounted
## Magic-orb projectile looks, drawn in code. Each style in STYLES is a mix of building blocks (glow,
## disc / dark core, ring, ragged edge, spikes, orbits, arcs, sparks, lightning bolts, star, splat).
## The player picks one in the weapon screen (debug: every style is open); Projectile draws it in
## flight (draw()) and pops a hit burst where it lands (burst()). "" = the normal bullet.
## To add a style: add an entry to STYLES.

const WHITE := Color(1, 1, 1)

const STYLES := [
	{"id": "prism", "name": "Prism Flare", "core": Color(1, 1, 1), "glow": Color(0.8, 0.85, 1.0), "ring": Color(1.0, 0.8, 0.9), "arcs": 3, "spikes": 4, "sparks": 3},
	{"id": "maw", "name": "Blood Maw", "core": Color(1.0, 0.3, 0.3), "glow": Color(1.0, 0.1, 0.1), "ring": Color(1.0, 0.15, 0.15), "dark": true, "ragged": true},
	{"id": "atom", "name": "Atom", "core": Color(0.9, 1.0, 0.4), "glow": Color(0.6, 1.0, 0.2), "orbits": 3, "sparks": 4},
	{"id": "spirit", "name": "Spirit Burst", "core": Color(1, 1, 1), "glow": Color(0.85, 0.88, 0.95), "sparks": 9},
	{"id": "ember", "name": "Ember Disc", "core": Color(1.0, 0.85, 0.5), "glow": Color(1.0, 0.5, 0.1), "ring": Color(1.0, 0.6, 0.15), "disc": true, "spikes": 4},
	{"id": "nova", "name": "Nova Star", "core": Color(1, 1, 1), "glow": Color(0.5, 0.6, 1.0), "ring": Color(0.4, 0.65, 1.0), "spikes": 12, "sparks": 6},
	{"id": "shard", "name": "Starshard", "core": Color(1, 1, 1), "glow": Color(0.35, 0.45, 1.0), "ring": Color(0.6, 0.5, 1.0), "spikes": 6, "arcs": 3},
	{"id": "slash", "name": "Crimson Slash", "core": Color(1, 0.9, 0.9), "glow": Color(1.0, 0.15, 0.15), "ring": Color(1.0, 0.7, 0.7), "arcs": 3, "sparks": 6},
	{"id": "void", "name": "Void Orb", "core": Color(0.85, 0.55, 1.0), "glow": Color(0.65, 0.2, 0.9), "ring": Color(0.9, 0.3, 1.0), "disc": true, "arcs": 2, "sparks": 5},
	{"id": "azure", "name": "Azure Orb", "core": Color(0.7, 0.95, 1.0), "glow": Color(0.2, 0.5, 1.0), "ring": Color(0.25, 0.6, 1.0), "disc": true, "sparks": 3},
	{"id": "magma", "name": "Magma Ring", "core": Color(1.0, 0.7, 0.2), "glow": Color(1.0, 0.4, 0.1), "ring": Color(1.0, 0.55, 0.1), "dark": true, "ragged": true},
	{"id": "charm", "name": "Star Charm", "core": Color(1.0, 0.8, 0.3), "glow": Color(1.0, 0.65, 0.3), "ring": Color(1.0, 0.85, 0.75), "disc": true, "star": true},
	{"id": "toxic", "name": "Toxic Splat", "core": Color(0.5, 1.0, 0.4), "glow": Color(0.15, 0.8, 0.2), "splat": true, "sparks": 8},
	{"id": "storm", "name": "Storm Ball", "core": Color(1, 1, 1), "glow": Color(0.6, 0.8, 1.0), "ring": Color(0.9, 0.95, 1.0), "disc": true, "bolts": 5},
	{"id": "sun", "name": "Sun", "core": Color(1.0, 0.97, 0.7), "glow": Color(1.0, 0.7, 0.2), "ring": Color(1.0, 0.92, 0.55), "disc": true, "ragged": true},
	{"id": "gold", "name": "Gold Cyclone", "core": Color(1.0, 1.0, 0.65), "glow": Color(1.0, 0.9, 0.2), "arcs": 4, "sparks": 3},
	{"id": "jade", "name": "Jade Cyclone", "core": Color(0.9, 1.0, 0.9), "glow": Color(0.3, 1.0, 0.45), "ring": Color(0.7, 1.0, 0.8), "arcs": 4, "orbits": 2, "sparks": 6},
	{"id": "rose", "name": "Rose Flash", "core": Color(1, 0.95, 0.95), "glow": Color(1.0, 0.35, 0.5), "ring": Color(1.0, 0.5, 0.6), "arcs": 2, "sparks": 4},
	{"id": "frost", "name": "Frost Orb", "core": Color(0.85, 1.0, 1.0), "glow": Color(0.3, 0.9, 1.0), "ring": Color(0.7, 1.0, 1.0), "disc": true, "arcs": 3},
	{"id": "vortex", "name": "Amethyst Vortex", "core": Color(0.9, 0.6, 1.0), "glow": Color(0.6, 0.25, 1.0), "ring": Color(0.9, 0.55, 1.0), "dark": true, "arcs": 3, "spikes": 4},
]


## The style entry for `id` ({} for "" or an unknown id).
static func style(id: String) -> Dictionary:
	for s: Dictionary in STYLES:
		if s["id"] == id:
			return s
	return {}


static func label(id: String) -> String:
	var s := style(id)
	return str(s["name"]) if not s.is_empty() else "Normal bullet"


## Glow colour of a style (used for the shot's tracer and light).
static func glow_color(id: String) -> Color:
	var s := style(id)
	return s["glow"] if not s.is_empty() else Color(1.0, 0.7, 0.25)


## Fixed pseudo-random 0..1 for index i (so shapes do not jitter from frame to frame).
static func _h(i: float) -> float:
	return fposmod(sin(i * 12.9898) * 43758.5453, 1.0)


static func _a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


## Draws the orb of style `id` on `ci` at `c` with body radius `r`; `t` is time in seconds.
static func draw(ci: CanvasItem, id: String, c: Vector2, r: float, t: float) -> void:
	var s := style(id)
	if s.is_empty():
		return
	var core: Color = s["core"]
	var glow: Color = s["glow"]
	var ring: Color = s.get("ring", glow)
	var has_ring := s.has("ring")

	# Soft glow.
	for k in 4:
		ci.draw_circle(c, r * (2.0 - 0.38 * k), _a(glow, 0.07 + 0.06 * k))

	# Body.
	if s.has("splat"):
		var pts := PackedVector2Array()
		for i in 16:
			var ang := TAU * i / 16.0
			pts.append(c + Vector2.from_angle(ang) * r * (0.55 + 0.7 * _h(i + 3.0) + 0.08 * sin(t * 8.0 + i)))
		ci.draw_colored_polygon(pts, _a(glow, 0.9))
		ci.draw_circle(c, r * 0.4, core)
	elif s.has("dark"):
		ci.draw_circle(c, r, Color(0.05, 0.0, 0.03, 0.9))
		ci.draw_circle(c, r * 0.35, _a(core, 0.55))
	else:
		if s.has("disc"):
			ci.draw_circle(c, r, _a(glow.darkened(0.25), 0.8))
		ci.draw_circle(c, r * 0.55, _a(core, 0.9))
		ci.draw_circle(c, r * 0.3, WHITE)

	# Ring (ragged = a wobbling outline, like flame or torn edges).
	if s.has("ragged"):
		var edge := PackedVector2Array()
		for i in 25:
			var ang := TAU * (i % 24) / 24.0
			edge.append(c + Vector2.from_angle(ang) * r * (1.02 + 0.14 * sin(ang * 5.0 + t * 7.0) * _h(i * 1.0 + 1.0)))
		ci.draw_polyline(edge, ring, maxf(1.2, r * 0.18))
	elif has_ring:
		ci.draw_arc(c, r * 0.97, 0.0, TAU, 32, ring, maxf(1.0, r * 0.14))

	# Orbiting ellipses.
	for i in int(s.get("orbits", 0)):
		var pts2 := PackedVector2Array()
		var rot := PI * i / float(s["orbits"]) + t * 1.6
		for k in 25:
			var ang := TAU * k / 24.0
			pts2.append(c + Vector2(cos(ang) * r * 1.5, sin(ang) * r * 0.6).rotated(rot))
		ci.draw_polyline(pts2, _a(ring, 0.85), maxf(1.0, r * 0.1))

	# Swirling crescents.
	for i in int(s.get("arcs", 0)):
		var a0 := t * (2.5 + 0.4 * i) + TAU * i / float(s["arcs"])
		ci.draw_arc(c, r * (1.05 + 0.2 * i), a0, a0 + 1.5, 12, _a(core, 0.9), maxf(1.0, r * 0.12))

	# Spikes (a rotating star burst).
	var spikes := int(s.get("spikes", 0))
	for i in spikes:
		var ang := TAU * i / float(spikes) + t * 0.6
		var reach := r * (1.7 if i % 2 == 0 else 1.1)
		ci.draw_line(c, c + Vector2.from_angle(ang) * reach, _a(core, 0.85), maxf(1.0, r * 0.1))

	# Lightning.
	var bolts := int(s.get("bolts", 0))
	for i in bolts:
		var step := floorf(t * 12.0)
		var ang := TAU * i / float(bolts) + _h(step + i) * 0.8
		var p := c
		for k in 4:
			p += Vector2.from_angle(ang + (_h(step * 3.0 + i * 7.0 + k) - 0.5) * 1.6) * r * 0.45
			ci.draw_line(p - Vector2.from_angle(ang) * r * 0.45, p, WHITE, maxf(1.0, r * 0.1))

	# Sparkles.
	for i in int(s.get("sparks", 0)):
		var ang := _h(i * 2.0) * TAU + t * (0.4 + _h(i + 9.0))
		var dist := r * (0.9 + 0.9 * _h(i * 5.0 + 1.0))
		var tw := 0.5 + 0.5 * sin(t * 9.0 + i * 2.0)
		ci.draw_circle(c + Vector2.from_angle(ang) * dist, maxf(0.7, r * 0.1) * (0.6 + tw), _a(core, 0.5 + 0.5 * tw))

	# Little star in the middle.
	if s.has("star"):
		var star := PackedVector2Array()
		for i in 10:
			star.append(c + Vector2.from_angle(-PI * 0.5 + TAU * i / 10.0) * r * (0.5 if i % 2 == 0 else 0.22))
		ci.draw_colored_polygon(star, Color(1.0, 0.85, 0.3))


## A short burst where a shot lands: a flash, an expanding ring and sparks in the style's colours.
static func burst(parent: Node, pos: Vector2, id: String, r: float = 7.0) -> void:
	var s := style(id)
	if s.is_empty() or parent == null or not parent.is_inside_tree():
		return
	var n := Node2D.new()
	n.position = pos
	n.z_index = 16
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	n.material = mat
	parent.add_child(n)
	var state := {"k": 0.0}
	n.draw.connect(func() -> void:
		var k: float = state["k"]
		var glow: Color = s["glow"]
		var core: Color = s["core"]
		var fade := 1.0 - k
		n.draw_circle(Vector2.ZERO, r * (1.0 + 1.4 * k), _a(glow, 0.35 * fade))
		n.draw_circle(Vector2.ZERO, r * 0.6 * fade, _a(core, 0.9 * fade))
		n.draw_arc(Vector2.ZERO, r * (0.8 + 2.6 * k), 0.0, TAU, 28, _a(s.get("ring", glow), 0.9 * fade), maxf(1.0, 2.5 * fade))
		for i in 8:
			var ang := TAU * i / 8.0 + _h(i * 1.0) * 0.5
			var d := r * (0.6 + 3.0 * k) * (0.7 + 0.5 * _h(i + 4.0))
			n.draw_circle(Vector2.from_angle(ang) * d, maxf(0.6, 1.8 * fade), _a(core, fade)))
	var tw := n.create_tween()
	tw.tween_method(func(v: float) -> void:
		state["k"] = v
		n.queue_redraw(), 0.0, 1.0, 0.35)
	tw.tween_callback(n.queue_free)
