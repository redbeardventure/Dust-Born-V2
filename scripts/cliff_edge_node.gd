class_name CliffEdgeNode
extends Node2D
## A cliff edge seen from above: a dark lip along the path, with a faceted rock face dropping away
## on one side. The face fades to transparent at its outer edge (and tapers at open ends), so it
## sits on any ground texture. `width` is how deep the rock face is; `flip` puts it on the other side.

var points := PackedVector2Array()
var closed := false
var width := 28.0
var flip := false

const STEP := 14.0  # distance between samples along the path (one rock facet each)
## Bands across the face: [fraction of the depth, colour]. The last one is fully transparent.
const BANDS := [
	[0.0, Color(0.38, 0.39, 0.43, 1.0)],
	[0.12, Color(0.31, 0.32, 0.36, 1.0)],
	[0.45, Color(0.22, 0.23, 0.27, 0.96)],
	[0.78, Color(0.15, 0.16, 0.2, 0.62)],
	[1.0, Color(0.1, 0.11, 0.14, 0.0)],
]
const LIP := Color(0.06, 0.06, 0.08)
const STRATA := Color(0.05, 0.05, 0.07, 0.55)


func _ready() -> void:
	queue_redraw()


## Deterministic 0..1 noise from two numbers (no random state, so redraws look the same).
static func _noise(a: float, b: float) -> float:
	return fposmod(sin(a * 12.9898 + b * 78.233) * 43758.5453, 1.0)


## The path cut into evenly spaced samples: [{p: position, n: unit normal towards the drop}].
func _samples() -> Array:
	var path := PackedVector2Array(points)
	if closed and path.size() > 2:
		path.append(path[0])
	var total := 0.0
	for i in path.size() - 1:
		total += path[i].distance_to(path[i + 1])
	if total < 1.0:
		return []
	var count := maxi(2, roundi(total / STEP))
	var pos: Array = []
	var seg := 0
	var seg_start := 0.0
	for k in count + 1:
		var dist := total * float(k) / float(count)
		while seg < path.size() - 2 and seg_start + path[seg].distance_to(path[seg + 1]) < dist:
			seg_start += path[seg].distance_to(path[seg + 1])
			seg += 1
		var sl := path[seg].distance_to(path[seg + 1])
		var t := 0.0 if sl < 0.001 else clampf((dist - seg_start) / sl, 0.0, 1.0)
		pos.append(path[seg].lerp(path[seg + 1], t))
	var out: Array = []
	var n := pos.size()
	var wrap := closed and points.size() > 2
	for k in n:
		var prev: Vector2 = pos[(k - 1 + n - 1) % (n - 1)] if wrap else pos[maxi(k - 1, 0)]
		var next: Vector2 = pos[(k + 1) % (n - 1)] if wrap else pos[mini(k + 1, n - 1)]
		var tdir := (next - prev).normalized()
		var nrm := Vector2(-tdir.y, tdir.x)
		out.append({"p": pos[k], "n": -nrm if flip else nrm})
	return out


func _draw() -> void:
	if points.size() < 2:
		return
	var s := _samples()
	var n := s.size()
	if n < 2:
		return
	# Depth of the face at each sample: ragged, and tapering to nothing at the ends of an open path.
	var depth: Array = []
	for k in n:
		var d := width * (0.75 + 0.5 * _noise(float(k), 1.0))
		if not closed:
			d *= minf(1.0, (minf(float(k), float(n - 1 - k)) + 0.4) / 3.0)
		depth.append(d)
	var lip: PackedVector2Array = PackedVector2Array()
	for k in n:
		var p: Vector2 = s[k]["p"]
		lip.append(p - (s[k]["n"] as Vector2) * (_noise(float(k), 2.0) * 2.5))
	# Rock face: one flat-shaded quad per band per facet.
	for k in n - 1:
		var shade := 0.82 + 0.36 * _noise(float(k), 3.0)
		for b in BANDS.size() - 1:
			var f0: float = BANDS[b][0]
			var f1: float = BANDS[b + 1][0]
			var c0: Color = BANDS[b][1]
			var c1: Color = BANDS[b + 1][1]
			c0 = Color(c0.r * shade, c0.g * shade, c0.b * shade, c0.a)
			c1 = Color(c1.r * shade, c1.g * shade, c1.b * shade, c1.a)
			var pa: Vector2 = s[k]["p"]
			var pb: Vector2 = s[k + 1]["p"]
			var na: Vector2 = s[k]["n"]
			var nb: Vector2 = s[k + 1]["n"]
			var da: float = depth[k]
			var db: float = depth[k + 1]
			var quad := PackedVector2Array([pa + na * da * f0, pb + nb * db * f0, pb + nb * db * f1, pa + na * da * f1])
			if b == 0:
				quad[0] = lip[k]
				quad[1] = lip[k + 1]
			draw_polygon(quad, PackedColorArray([c0, c0, c1, c1]))
	# Strata: jagged dark lines running along the face.
	for fr in [0.34, 0.62]:
		var line := PackedVector2Array()
		for k in n:
			var p: Vector2 = s[k]["p"]
			var off: float = float(depth[k]) * (fr + (_noise(float(k), fr * 10.0) - 0.5) * 0.14)
			line.append(p + (s[k]["n"] as Vector2) * off)
		draw_polyline(line, STRATA, 1.6)
	# Cracks: short dark slashes down the face.
	for k in range(1, n - 1, 3):
		var p: Vector2 = s[k]["p"]
		var nrm: Vector2 = s[k]["n"]
		var tangent := nrm.orthogonal()
		var a := p + nrm * float(depth[k]) * 0.12
		var b := p + nrm * float(depth[k]) * (0.45 + 0.2 * _noise(float(k), 4.0)) + tangent * (_noise(float(k), 5.0) - 0.5) * 8.0
		draw_line(a, b, STRATA, 1.3)
	# The lip: a dark outline where the ground ends.
	draw_polyline(lip, LIP, 2.6)
