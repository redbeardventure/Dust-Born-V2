class_name SplinterWallNode
extends Node2D
## Draws a rough-cut wooden wall along a polyline: uneven boards of different lengths and shades,
## with ragged edges. The look is seeded from the wall's
## position, so it stays the same every time the map is rebuilt.

var points := PackedVector2Array()
var closed := false
var width := 8.0

const SHADOW_OFFSET := Vector2(5, 7)
const EDGE := Color(0.1, 0.06, 0.03)
const TONES := [Color("5b4029"), Color("6b4b2f"), Color("4d3623"), Color("7a5836"), Color("574030"), Color("69523a")]


func _ready() -> void:
	queue_redraw()


func _draw() -> void:
	if points.size() < 2:
		return
	var path := PackedVector2Array(points)
	if closed and path.size() > 2:
		path.append(path[0])
	var seed_v := int(absf(path[0].x) * 7.0 + absf(path[0].y) * 13.0) + path.size() * 101
	for pass_i in 2:
		var shadow := pass_i == 0
		var rng := RandomNumberGenerator.new()  # same seed both passes, so the shadow matches the boards
		rng.seed = seed_v
		draw_set_transform(SHADOW_OFFSET if shadow else Vector2.ZERO)
		for i in path.size() - 1:
			_draw_segment(path[i], path[i + 1], rng, shadow)
		var hw := width * 0.5
		for i in path.size():  # fill the corners and ends
			var c := MapData.shadow_color(0.28) if shadow else EDGE
			draw_circle(path[i], hw + 1.0, c)
			if not shadow:
				draw_circle(path[i], hw - 1.0, TONES[rng.randi() % TONES.size()])
	draw_set_transform(Vector2.ZERO)


func _draw_segment(a: Vector2, b: Vector2, rng: RandomNumberGenerator, shadow: bool) -> void:
	var seg_len := a.distance_to(b)
	if seg_len < 0.01:
		return
	var d := (b - a) / seg_len
	var n := Vector2(-d.y, d.x)
	var hw := width * 0.5
	var shade := MapData.shadow_color(0.28)
	var t := 0.0
	while t < seg_len:
		var plank := minf(rng.randf_range(7.0, 20.0), seg_len - t)
		var p0 := a + d * t
		var p1 := a + d * (t + plank)
		# Each board edge sits a little in or out, so the wall outline is uneven.
		var o0 := rng.randf_range(-0.18, 0.22) * width
		var o1 := rng.randf_range(-0.18, 0.22) * width
		var o2 := rng.randf_range(-0.18, 0.22) * width
		var o3 := rng.randf_range(-0.18, 0.22) * width
		var quad := PackedVector2Array([p0 + n * (hw + o0), p1 + n * (hw + o1), p1 - n * (hw + o2), p0 - n * (hw + o3)])
		var tone: Color = TONES[rng.randi() % TONES.size()]
		var grain := rng.randf()
		if shadow:
			draw_colored_polygon(quad, shade)
		else:
			draw_colored_polygon(quad, EDGE)
			var inner := PackedVector2Array([p0 + n * (hw + o0 - 1.2) + d * 0.8, p1 + n * (hw + o1 - 1.2) - d * 0.8,
					p1 - n * (hw + o2 - 1.2) - d * 0.8, p0 - n * (hw + o3 - 1.2) + d * 0.8])
			draw_colored_polygon(inner, tone)
			# Grain streaks and a lighter strip along the top of the board.
			var g0 := n * lerpf(-hw * 0.5, hw * 0.5, grain)
			draw_line(p0 + g0 + d * 1.5, p1 + g0 - d * 1.5, tone.darkened(0.3), 1.0)
			draw_line(p0 + n * hw * 0.35 + d * 1.5, p1 + n * hw * 0.35 - d * 1.5, tone.lightened(0.18), 1.0)
		t += plank
