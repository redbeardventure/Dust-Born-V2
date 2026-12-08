class_name WeaponTreeScreen
extends CanvasLayer
## Full-screen upgrade tree for one weapon (see WeaponTree for the nodes). Opened from the weapon
## customization screen. Click an unlocked node to buy its next level with XP; arrows show which
## nodes unlock which.

signal closed

const ACCENT := Color(1.0, 0.82, 0.3)
const DIM := Color(0.72, 0.74, 0.78)
const XP_COLOR := Color(0.55, 0.85, 1.0)
const CARD := Vector2(150, 150)
const PITCH := Vector2(230, 190)  # distance between card centres, per column / per row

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

	var title := _label("%s UPGRADE TREE" % str(Weapons.RANGED[_key]["label"]).to_upper(), 28, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	page.add_child(_rule())

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(center)
	var cols := 0
	var rows := 0.0
	for n in WeaponTree.NODES:
		cols = maxi(cols, int(n["col"]) + 1)
		rows = maxf(rows, float(n["row"]) + 1.0)
	var field := Control.new()
	field.custom_minimum_size = Vector2(PITCH.x * (cols - 1) + CARD.x, PITCH.y * (rows - 1.0) + CARD.y + 40.0)
	center.add_child(field)

	var rects := {}  # node id -> card rect inside the field
	for n in WeaponTree.NODES:
		var pos := Vector2(PITCH.x * float(n["col"]), 40.0 + PITCH.y * float(n["row"]))
		rects[str(n["id"])] = Rect2(pos, CARD)

	# Arrows from each prerequisite to the node it unlocks, under the cards.
	var arrows := Control.new()
	arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrows.draw.connect(func() -> void:
		for n in WeaponTree.NODES:
			var to: Rect2 = rects[str(n["id"])]
			for req in (n["needs"] as Dictionary):
				var from: Rect2 = rects[str(req)]
				var done := WeaponTree.level(ups, _key, str(req)) >= int((n["needs"] as Dictionary)[req])
				_draw_arrow(arrows, from.position + Vector2(from.size.x, from.size.y * 0.5),
						to.position + Vector2(0, to.size.y * 0.5), Color(ACCENT, 0.9) if done else Color(1, 1, 1, 0.3)))
	field.add_child(arrows)

	for n in WeaponTree.NODES:
		var card := _card(n, ups, xp)
		var r: Rect2 = rects[str(n["id"])]
		card.position = r.position
		card.size = r.size
		field.add_child(card)

	page.add_child(_rule())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	page.add_child(foot)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(120, 36)
	back.pressed.connect(_close)
	foot.add_child(back)
	var hint := _label("Click a node to buy a level. A node unlocks once the nodes feeding it reach the level shown on its card.", 12, DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(hint)
	foot.add_child(_label("%d XP" % xp, 26, XP_COLOR))
	back.grab_focus.call_deferred()


## One node card: title, icon square, level and price. Clicking buys a level.
func _card(n: Dictionary, ups: Dictionary, xp: int) -> Button:
	var id := str(n["id"])
	var lv := WeaponTree.level(ups, _key, id)
	var mx := int(n["max"])
	var maxed := lv >= mx
	var unlocked := WeaponTree.is_unlocked(ups, _key, id)
	var cost := int(n["cost"])
	var col: Color = n["color"]

	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.disabled = maxed or not unlocked or xp < cost
	b.tooltip_text = _tooltip(n, ups, lv, maxed, unlocked, cost)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.07) if unlocked else Color(1, 1, 1, 0.03)
	style.border_color = ACCENT if maxed else (Color(col, 0.9) if unlocked else Color(1, 1, 1, 0.2))
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	for s in ["normal", "disabled", "hover", "pressed", "focus"]:
		var st := style.duplicate() as StyleBoxFlat
		if s == "hover":
			st.bg_color = Color(1, 1, 1, 0.16)
		b.add_theme_stylebox_override(s, st)
	if not b.disabled:
		b.pressed.connect(func() -> void: _buy(id))

	b.draw.connect(func() -> void:
		var f := ThemeDB.fallback_font
		var a := 1.0 if unlocked else 0.4
		b.draw_string(f, Vector2(0, 20), str(n["label"]), HORIZONTAL_ALIGNMENT_CENTER, b.size.x, 15, Color(1, 1, 1, a))
		var icon := Rect2(Vector2(b.size.x * 0.5 - 30.0, 30.0), Vector2(60, 60))
		b.draw_rect(icon, Color(col, 0.25 * a), true)
		b.draw_rect(icon, Color(col, a), false, 2.0)
		b.draw_string(f, icon.position + Vector2(0, 38), _glyph(str(n["stat"])), HORIZONTAL_ALIGNMENT_CENTER, icon.size.x, 22, Color(col, a))
		# Level pips: the filled share of the bar is the node's progress.
		var bar := Rect2(Vector2(12, 98), Vector2(b.size.x - 24.0, 8))
		b.draw_rect(bar, Color(1, 1, 1, 0.14), true)
		b.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(lv) / float(mx), bar.size.y)), ACCENT if maxed else col, true)
		b.draw_string(f, Vector2(0, 126), "%d/%d" % [lv, mx], HORIZONTAL_ALIGNMENT_CENTER, b.size.x, 16, Color(1, 1, 1, a))
		var foot := "MAX" if maxed else ("%d XP" % cost if unlocked else "LOCKED")
		b.draw_string(f, Vector2(0, 144), foot, HORIZONTAL_ALIGNMENT_CENTER, b.size.x, 12, XP_COLOR if unlocked and not maxed else DIM))
	return b


static func _glyph(stat: String) -> String:
	match stat:
		"damage": return "DMG"
		"reload": return "RLD"
		"accuracy": return "ACC"
		"delay": return "SPD"
		"range": return "RNG"
		"mag": return "+1"
	return "?"


func _tooltip(n: Dictionary, ups: Dictionary, lv: int, maxed: bool, unlocked: bool, cost: int) -> String:
	var t := "%s\n%s" % [n["label"], n["desc"]]
	if str(n["stat"]) != "mag":
		var total := float(n["step"]) * lv * 100.0
		t += "\nCurrently: %s%d%%" % ["-" if str(n["stat"]) in ["reload", "delay", "accuracy"] else "+", roundi(total)]
	if maxed:
		return t + "\nMaxed."
	if not unlocked:
		return t + "\nLocked. Needs: " + WeaponTree.missing(ups, _key, str(n["id"]))
	return t + "\nNext level: %d XP" % cost


func _buy(id: String) -> void:
	var player := _player()
	if player == null or not "upgrades" in player:
		return
	var ups: Dictionary = player.get("upgrades")
	var cost := int(WeaponTree.node(id)["cost"])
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
	var tip := to - Vector2(4, 0)
	var start := from + Vector2(6, 0)
	ci.draw_line(start, tip - Vector2(10, 0), col, 3.0, true)
	var d := (tip - start).normalized()
	var side := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([tip, tip - d * 14.0 + side * 8.0, tip - d * 14.0 - side * 8.0]), col)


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
