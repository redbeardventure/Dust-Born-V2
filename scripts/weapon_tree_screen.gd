class_name WeaponTreeScreen
extends CanvasLayer
## Full-screen upgrade tree for one weapon type (see WeaponTree for the parts). Opened from the
## weapon customization screen or the inventory "+". One row per branch (Accuracy, Damage, Rate of
## Fire, Reload, Capacity, Range); parts run left to right and each needs the one before it.
## Click an unlocked part to buy it with XP.

signal closed

const ACCENT := Color(1.0, 0.82, 0.3)
const DIM := Color(0.72, 0.74, 0.78)
const XP_COLOR := Color(0.55, 0.85, 1.0)
const CARD := Vector2(190, 72)
const PITCH := Vector2(214, 82)  # distance between card corners, per column / per row
const LABEL_W := 120.0  # branch caption column on the left

var _key := ""
var _root: Control


static func show_for(parent: Node, key: String) -> WeaponTreeScreen:
	var s := WeaponTreeScreen.new()
	s.layer = 26  # above the customization screen (25)
	s.process_mode = Node.PROCESS_MODE_ALWAYS  # works while the game is paused
	parent.add_child(s)
	s._key = key
	s._build()
	return s


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _player() -> Node:
	return get_tree().get_first_node_in_group("player")


func _build() -> void:
	if _root != null:
		_root.queue_free()
	var player := _player()
	var ups: Dictionary = player.get("upgrades") if player != null and "upgrades" in player else {}
	var xp := int(player.get("xp")) if player != null and "xp" in player else 0

	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.08, 0.14, 0.97)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	_root.add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	margin.add_child(page)

	var title := _label("%s SKILL TREE" % WeaponTree.type_label(_key).to_upper(), 28, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	page.add_child(_rule())

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(center)

	if not WeaponTree.has_tree(_key):
		center.add_child(_label("This weapon has no upgrades.", 18, DIM))
	else:
		center.add_child(_build_field(ups, xp))

	page.add_child(_rule())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	page.add_child(foot)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(120, 36)
	back.pressed.connect(_close)
	foot.add_child(back)
	var hint := _label("Click a part to buy it. Each part needs the one to its left.", 12, DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(hint)
	foot.add_child(_label("%d XP" % xp, 26, XP_COLOR))
	back.grab_focus.call_deferred()


## The grid of branches: caption on the left, then the branch's parts joined by arrows.
func _build_field(ups: Dictionary, xp: int) -> Control:
	var cols := 0
	for stat in WeaponTree.BRANCHES:
		cols = maxi(cols, WeaponTree.branch(_key, stat).size())
	var rows := WeaponTree.BRANCHES.size()
	var field := Control.new()
	field.custom_minimum_size = Vector2(LABEL_W + PITCH.x * (cols - 1) + CARD.x, PITCH.y * (rows - 1) + CARD.y)

	var rects := {}  # part id -> card rect inside the field
	for r in rows:
		var stat: String = WeaponTree.BRANCHES[r]
		var prog := WeaponTree.progress(ups, _key, stat)
		var cap := _label("%s\n%d/%d" % [WeaponTree.BRANCH_LABELS[stat], prog.x, prog.y], 15, WeaponTree.BRANCH_COLORS[stat])
		cap.position = Vector2(0, PITCH.y * r)
		cap.size = Vector2(LABEL_W - 12.0, CARD.y)
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		field.add_child(cap)
		for n in WeaponTree.branch(_key, stat):
			rects[str(n["id"])] = Rect2(Vector2(LABEL_W + PITCH.x * int(n["tier"]), PITCH.y * r), CARD)

	# Arrows from each part to the one it unlocks, under the cards.
	var arrows := Control.new()
	arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrows.draw.connect(func() -> void:
		for n in WeaponTree.nodes(_key):
			var req := str(n["needs"])
			if req == "":
				continue
			var from: Rect2 = rects[req]
			var to: Rect2 = rects[str(n["id"])]
			var done := WeaponTree.is_owned(ups, _key, req)
			_draw_arrow(arrows, from.position + Vector2(from.size.x, from.size.y * 0.5),
					to.position + Vector2(0, to.size.y * 0.5), Color(ACCENT, 0.9) if done else Color(1, 1, 1, 0.3)))
	field.add_child(arrows)

	for n in WeaponTree.nodes(_key):
		var card := _card(n, ups, xp)
		var rc: Rect2 = rects[str(n["id"])]
		card.position = rc.position
		card.size = rc.size
		field.add_child(card)
	return field


## One part card: name, effect, and price / OWNED / LOCKED. Clicking buys it.
func _card(n: Dictionary, ups: Dictionary, xp: int) -> Button:
	var id := str(n["id"])
	var owned := WeaponTree.is_owned(ups, _key, id)
	var unlocked := WeaponTree.is_unlocked(ups, _key, id)
	var cost := int(n["cost"])
	var col: Color = n["color"]
	var a := 1.0 if unlocked or owned else 0.45

	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.disabled = owned or not unlocked or xp < cost
	b.tooltip_text = _tooltip(n, ups, owned, unlocked, cost)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(col, 0.18) if owned else (Color(1, 1, 1, 0.07) if unlocked else Color(1, 1, 1, 0.03))
	style.border_color = ACCENT if owned else (Color(col, 0.9) if unlocked else Color(1, 1, 1, 0.2))
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	for s in ["normal", "disabled", "hover", "pressed", "focus"]:
		var st := style.duplicate() as StyleBoxFlat
		if s == "hover":
			st.bg_color = Color(1, 1, 1, 0.16)
		b.add_theme_stylebox_override(s, st)
	if not b.disabled:
		b.pressed.connect(func() -> void: _buy(id))

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 6
	box.offset_right = -6
	box.offset_top = 4
	box.offset_bottom = -4
	box.add_theme_constant_override("separation", 0)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var name_l := _label(str(n["label"]), 13, Color(1, 1, 1, a))
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name_l)
	var eff := _label(str(n["desc"]), 11, Color(col, a))
	eff.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	eff.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(eff)
	var status := "OWNED" if owned else ("%d XP" % cost if unlocked else "LOCKED")
	var st_l := _label(status, 11, ACCENT if owned else (XP_COLOR if unlocked else DIM))
	st_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(st_l)
	return b


func _tooltip(n: Dictionary, ups: Dictionary, owned: bool, unlocked: bool, cost: int) -> String:
	var t := "%s\n%s" % [n["label"], n["desc"]]
	if owned:
		return t + "\nOwned."
	if not unlocked:
		return t + "\nLocked. Needs: " + WeaponTree.missing(ups, _key, str(n["id"]))
	return t + "\nCost: %d XP" % cost


func _buy(id: String) -> void:
	var player := _player()
	if player == null or not "upgrades" in player:
		return
	var ups: Dictionary = player.get("upgrades")
	var cost := int(WeaponTree.node(_key, id)["cost"])
	if int(player.get("xp")) < cost or not WeaponTree.buy(ups, _key, id):
		return
	player.set("xp", int(player.get("xp")) - cost)
	player.emit_signal("xp_changed", int(player.get("xp")), 0)
	_build()


func _close() -> void:
	closed.emit()
	queue_free()


## A line with an arrowhead at `to`.
static func _draw_arrow(ci: CanvasItem, from: Vector2, to: Vector2, col: Color) -> void:
	var tip := to - Vector2(2, 0)
	var start := from + Vector2(2, 0)
	ci.draw_line(start, tip - Vector2(8, 0), col, 2.0, true)
	var d := (tip - start).normalized()
	var side := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([tip, tip - d * 10.0 + side * 6.0, tip - d * 10.0 - side * 6.0]), col)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.3)
	r.custom_minimum_size.y = 1
	return r
