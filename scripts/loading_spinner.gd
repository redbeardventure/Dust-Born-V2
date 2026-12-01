class_name LoadingSpinner
extends CanvasLayer
## A "Loading..." spinner shown while switching to the map editor or into a map. It sits on the
## tree's root (not in a scene), so it survives the scene change, and removes itself once the new
## scene has finished setting up.

const RADIUS := 26.0

var _angle := 0.0
var _icon: Control
var _label := "Loading..."


## Shows the spinner, gives it a frame to appear, then changes to the scene at `path`.
static func change_scene(from: Node, path: String, label: String = "Loading...") -> void:
	var tree := from.get_tree()
	if tree == null:
		return
	var s := LoadingSpinner.new()
	s._label = label
	tree.root.add_child(s)
	await tree.process_frame
	await tree.process_frame  # drawn on screen before the (blocking) scene setup starts
	var old := tree.current_scene
	tree.change_scene_to_file(path)
	# Wait for the new scene to be in place and ready, then a couple more frames so its first
	# picture (and anything it awaits right away, e.g. physics) is up before the spinner goes.
	while is_instance_valid(s) and (tree.current_scene == null or tree.current_scene == old or not tree.current_scene.is_node_ready()):
		await tree.process_frame
	for i in 3:
		await tree.process_frame
	if is_instance_valid(s):
		s.queue_free()


func _ready() -> void:
	layer = 100  # above every game / editor layer
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps spinning even if the game is paused
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # no clicks get through while loading
	add_child(dim)
	_icon = Control.new()
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.draw.connect(_draw_icon)
	add_child(_icon)


func _process(delta: float) -> void:
	_angle = fmod(_angle + delta * TAU * 1.2, TAU)
	_icon.queue_redraw()


func _draw_icon() -> void:
	var c := _icon.size * 0.5
	# Faint full ring, with a bright arc chasing round it.
	_icon.draw_arc(c, RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.15), 6.0, true)
	_icon.draw_arc(c, RADIUS, _angle, _angle + TAU * 0.3, 24, Color(1.0, 0.82, 0.3), 6.0, true)
