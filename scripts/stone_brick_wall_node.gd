class_name StoneBrickWallNode
extends Node2D
## Draws an even, gray stone-brick wall along a polyline: evenly sized blocks laid in
## staggered rows with thin dark mortar lines and only a slight shade change between blocks.

var points := PackedVector2Array()
var closed := false
var width := 12.0
var flat_ends := false
## Set true for the tan sandstone palette.
var sandstone := false

const SHADOW_OFFSET := Vector2(5, 7)
const GRAY_MORTAR := Color(0.2, 0.2, 0.22)
const BLOCK_LEN := 14.0
const SAND_MORTAR := Color(0.36, 0.27, 0.17)
const SAND_TONES := [Color("c4a272"), Color("cba97a"), Color("bb9a6a"), Color("d0ae80"), Color("c0a070")]
const GRAY_TONES := [Color("8c8d90"), Color("919295"), Color("86878b"), Color("95969a"), Color("8a8b8f")]


func _ready() -> void:
	queue_redraw()


func _draw() -> void:
	if points.size() < 2:
		return
	var MORTAR: Color = SAND_MORTAR if sandstone else GRAY_MORTAR
	var TONES: Array = SAND_TONES if sandstone else GRAY_TONES
	var path := PackedVector2Array(points)
	if closed and path.size() > 2:
		path.append(path[0])
	# Shadow.
	draw_set_transform(SHADOW_OFFSET)
	draw_polyline(path, MapData.shadow_color(0.28), width + 4.0)
	draw_set_transform(Vector2.ZERO)
	# Mortar base, with round corner joints.
	draw_polyline(path, MORTAR, width + 2.0)
	for i in path.size():
		if i > 0 and i < path.size() - 1 or closed or not flat_ends:
			draw_circle(path[i], width * 0.5 + 1.0, MORTAR)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(path[0].x) * 7.0 + absf(path[0].y) * 13.0) + path.size() * 31
	var rows := maxi(1, roundi(width / 6.0))
	var row_h := width / float(rows)
	var travelled := 0.0
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 0.01:
			continue
		var d := (b - a) / seg_len
		var n := Vector2(-d.y, d.x)
		for r in rows:
			var y0 := -width * 0.5 + float(r) * row_h + 0.7
			var y1 := -width * 0.5 + float(r + 1) * row_h - 0.7
			var stagger := BLOCK_LEN * 0.5 * float(r % 2)
			var t := -stagger
			while t < seg_len:
				var s := maxf(t, 0.0)
				var e := minf(t + BLOCK_LEN, seg_len)
				t += BLOCK_LEN
				if e - s < 1.5:
					continue
				var s_in := s + (0.7 if t - BLOCK_LEN >= 0.0 else 0.0)
				var e_in := e - (0.7 if e < seg_len else 0.0)
				var tone: Color = TONES[rng.randi() % TONES.size()]
				var quad := PackedVector2Array([a + d * s_in + n * y0, a + d * e_in + n * y0, a + d * e_in + n * y1, a + d * s_in + n * y1])
				draw_colored_polygon(quad, tone)
				# Soft top-edge highlight and bottom-edge shade for a chiselled look.
				draw_line(a + d * s_in + n * (y0 + 0.5), a + d * e_in + n * (y0 + 0.5), tone.lightened(0.15), 1.0)
				draw_line(a + d * s_in + n * (y1 - 0.5), a + d * e_in + n * (y1 - 0.5), tone.darkened(0.15), 1.0)
		travelled += seg_len
	# Cover the joints with a plain gray cap so corners look solid.
	for i in path.size():
		if i == 0 or i == path.size() - 1:
			if flat_ends and not closed:
				continue
		draw_circle(path[i], width * 0.5 - 0.7, TONES[0])
