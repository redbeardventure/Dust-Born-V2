class_name StairsNode
extends Node2D
## A stairwell joining two levels (see MapData.new_stairs). It shows on both levels it joins. Local +x
## runs across the steps, local -y is the way up. In play-test, walking onto it takes the player to
## the other level; a label above it says where it leads.

var level := MapData.LEVEL_GROUND  # the level it was placed on
var to_level := MapData.LEVEL_UPPER  # the level at the other end
var width := 56.0
var thick := 80.0  # length of the stairwell (named like OpeningNode's so the selection marker fits)
var physics := false  # play-test: joins group "stairs" and can be used

var _label: Node2D

const LABEL_Z := 20  # above roofs (18) and door badges (19)


func _ready() -> void:
	if physics:
		add_to_group("stairs")
	set_process(false)


## The level you arrive on when using these stairs from `from_level`.
func destination(from_level: int) -> int:
	return to_level if from_level == level else level


## True when the stairs can be used from `from_level` (it is one of the two levels they join).
func serves(from_level: int) -> bool:
	return from_level == level or from_level == to_level


## Called when the viewing level changes so the text ("up" / "down") is redrawn.
func refresh() -> void:
	queue_redraw()
	if _label != null:
		_label.queue_redraw()


## Local-space test: is `p` (world) over the stairs, shrunk by `shrink` px on every side.
func contains(p: Vector2, shrink: float = 0.0) -> bool:
	var l := to_local(p)
	return absf(l.x) <= width * 0.5 - shrink and absf(l.y) <= thick * 0.5 - shrink


func hit_test(p: Vector2) -> bool:
	return serves(MapRenderer.active_level) and contains(p, -6.0)


## Where the player walks to when clicking the stairs: the far end of the flight in the direction
## of travel (top when going up, bottom when going down), so the click takes them through.
func approach_point(_from: Vector2, _gap: float = 20.0) -> Vector2:
	var up := destination(_viewer()) > _viewer()
	return to_global(Vector2(0, (-thick * 0.5 + 6.0) if up else (thick * 0.5 - 6.0)))


func _viewer() -> int:
	return MapRenderer.active_level


func _going_up() -> bool:
	return destination(_viewer()) > _viewer()


func _accent() -> Color:
	return Color(1.0, 0.82, 0.25) if _going_up() else Color(0.45, 0.8, 1.0)


func _draw() -> void:
	var w := width
	var t := thick
	var dest := destination(_viewer())
	var dark := dest == MapData.LEVEL_BASEMENT or _viewer() == MapData.LEVEL_BASEMENT
	# Same dark, purple-grey wood as the "Stairs: wood" textures.
	var wood := Color("2e2220") if dark else Color("3a2c2a")
	var wood_hi := Color("48372f") if dark else Color("5a4640")
	var edge := Color(0.05, 0.03, 0.03)
	var box := Rect2(-w * 0.5, -t * 0.5, w, t)
	draw_rect(Rect2(box.position + Vector2(4, 5), box.size), MapData.shadow_color(0.3))
	draw_rect(box, wood)
	# Thin treads (about 8 px each): dark seam, narrow bright lip, then a fade darker toward the
	# next riser. Steps get lighter toward the top (the -y end).
	var steps := maxi(int(t / 8.0), 3)
	var step_h := t / float(steps)
	for i in steps:
		var y0 := box.position.y + step_h * float(i)
		var base := wood.lerp(wood_hi, 1.0 - float(i) / float(steps))
		var bands := 4
		for b in bands:
			var f := float(b) / float(bands)
			draw_rect(Rect2(box.position.x, y0 + step_h * f, w, step_h / float(bands) + 0.5), base.darkened(0.4 * f))
		draw_rect(Rect2(box.position.x, y0 + 1.0, w, 1.5), base.lightened(0.25))  # lip
		draw_line(Vector2(box.position.x, y0), Vector2(box.end.x, y0), Color(edge, 0.85), 1.0)  # seam
	# Side rails.
	draw_rect(Rect2(box.position.x, box.position.y, 4.0, t), Color("1e1514"))
	draw_rect(Rect2(box.end.x - 4.0, box.position.y, 4.0, t), Color("1e1514"))
	draw_rect(box, edge, false, 2.0)
	# Arrow along the stairs: it points up the steps (-y) when going up, down (+y) when going down.
	var up := _going_up()
	var acol := _accent()
	var dir := -1.0 if up else 1.0
	var tip := Vector2(0, dir * t * 0.3)
	var tail := Vector2(0, -dir * t * 0.2)
	var hw := minf(w * 0.28, 14.0)
	draw_line(tail, tip - Vector2(0, dir * 4.0), Color(edge, 0.9), 7.0)
	draw_line(tail, tip - Vector2(0, dir * 4.0), acol, 4.0)
	var head := PackedVector2Array([tip + Vector2(0, dir * 5.0), tip + Vector2(-hw, -dir * 7.0), tip + Vector2(hw, -dir * 7.0)])
	draw_colored_polygon(head, acol)
	draw_polyline(PackedVector2Array([head[0], head[1], head[2], head[0]]), edge, 1.5)
