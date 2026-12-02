class_name BarnWallNode
extends Node2D
## Draws a thin old-barn wall along a polyline: weathered red vertical boards (seen from above as
## narrow strips across the wall) with dark gaps between them and a little shade change per board.

var points := PackedVector2Array()
var closed := false
var width := 4.0

const SHADOW_OFFSET := Vector2(5, 7)
const EDGE := Color(0.18, 0.06, 0.04)
const BOARD_LEN := 4.0
const TONES := [Color("8a3a2c"), Color("7c3226"), Color("94422f"), Color("73302a"), Color("863c2e"), Color("9a4a36")]


func _ready() -> void:
	queue_redraw()


func _draw() -> void:
	if points.size() < 2:
		return
	var path := PackedVector2Array(points)
	if closed and path.size() > 2:
		path.append(path[0])
	# Shadow and dark outline (square ends, like the Basic wall).
	draw_set_transform(SHADOW_OFFSET)
	draw_polyline(path, MapData.shadow_color(0.28), width + 3.0)
	draw_set_transform(Vector2.ZERO)
	draw_polyline(path, EDGE, width + 1.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(path[0].x) * 7.0 + absf(path[0].y) * 13.0) + path.size() * 31
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 0.01:
			continue
		var d := (b - a) / seg_len
		var n := Vector2(-d.y, d.x) * width * 0.5
		var t := 0.0
		while t < seg_len:
			var e := minf(t + BOARD_LEN, seg_len)
			var tone: Color = TONES[rng.randi() % TONES.size()]
			var s_in := t + (0.5 if t > 0.0 else 0.0)
			var e_in := e - (0.5 if e < seg_len else 0.0)
			t += BOARD_LEN
			if e_in - s_in < 0.5:
				continue
			var p0 := a + d * s_in
			var p1 := a + d * e_in
			draw_colored_polygon(PackedVector2Array([p0 - n, p1 - n, p1 + n, p0 + n]), tone)
			# Lit edge along one side of the board.
			draw_line(p0 - n, p0 + n, tone.lightened(0.18), 0.8)
	# Fill the outer corner of bends so joints stay solid.
	for i in range(1, path.size() - 1):
		draw_circle(path[i], width * 0.5, TONES[0])
