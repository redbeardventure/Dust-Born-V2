extends Node2D
## Editor-only view of a one-way "edge" wall: a purple line with arrows showing the
## direction the player is allowed to cross. Not created in play mode.

var points := PackedVector2Array()
var closed := false
var flip := false
var blocker := false  # blocks both ways: plain line, no arrows

const PURPLE := Color(0.7, 0.3, 1.0)
const ARROW_GAP := 48.0


func _ready() -> void:
	var m := CanvasItemMaterial.new()
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED  # stays bright whatever the map ambient is
	material = m
	queue_redraw()


## Direction the player may cross a segment running along `d`. A one-way shape blocks movement
## along its local +Y (which is (-d.y, d.x) here), so the open direction is the opposite one.
static func pass_dir(d: Vector2, flipped: bool) -> Vector2:
	var n := Vector2(-d.y, d.x)
	return n if flipped else -n


func _draw() -> void:
	if points.size() < 2:
		return
	var path := PackedVector2Array(points)
	if closed and path.size() > 2:
		path.append(path[0])
	draw_polyline(path, Color(0.1, 0.0, 0.15, 0.6), 5.0)
	draw_polyline(path, PURPLE, 3.0)
	if blocker:
		return
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 1.0:
			continue
		var d := (b - a) / seg_len
		var dir := pass_dir(d, flip)
		var count := maxi(1, roundi(seg_len / ARROW_GAP))
		for k in count:
			var c := a + d * (seg_len * (float(k) + 0.5) / float(count))
			var tail := c - dir * 7.0
			var tip := c + dir * 9.0
			var side := Vector2(-dir.y, dir.x) * 5.0
			draw_line(tail, tip, PURPLE.lightened(0.3), 2.0)
			draw_colored_polygon(PackedVector2Array([tip + dir * 3.0, tip - dir * 4.0 + side, tip - dir * 4.0 - side]), PURPLE.lightened(0.3))
