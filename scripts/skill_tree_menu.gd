class_name SkillTreeMenu
extends CanvasLayer
## Skill Tree screen, opened from the Skill Tree button on the game HUD (or the T key). Shows one
## card per weapon type (Revolver, Rifle, Shotgun) with how many parts are fitted. Clicking a card
## opens that type's full tree (WeaponTreeScreen) on top; closing it comes back here.

signal closed

const ACCENT := Color(1.0, 0.82, 0.3)
const DIM := Color(0.72, 0.74, 0.78)
const XP_COLOR := Color(0.55, 0.85, 1.0)
const CARD := Vector2(260, 300)

var _root: Control
var _tree_open := false  # a weapon tree is up over this screen


static func show_for(parent: Node) -> SkillTreeMenu:
	var m := SkillTreeMenu.new()
	m.layer = 25  # the weapon tree opens above it (26)
	m.process_mode = Node.PROCESS_MODE_ALWAYS  # works while the game is paused
	parent.add_child(m)
	m._build()
	return m


func _input(event: InputEvent) -> void:
	if _tree_open:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T):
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

	var title := _label("SKILL TREE", 28, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	page.add_child(_rule())

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(center)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	center.add_child(row)
	var first: Button = null
	for key in WeaponTree.TYPE_LABELS:
		var card := _card(str(key), ups)
		row.add_child(card)
		if first == null:
			first = card

	page.add_child(_rule())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	page.add_child(foot)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(120, 36)
	back.pressed.connect(_close)
	foot.add_child(back)
	var hint := _label("Choose a weapon type to see its full tree. Parts apply to every weapon of that type.", 12, DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(hint)
	foot.add_child(_label("%d XP" % xp, 26, XP_COLOR))
	(first if first != null else back).grab_focus.call_deferred()


## One weapon type: its picture, name, parts fitted and a row of branch progress bars.
func _card(key: String, ups: Dictionary) -> Button:
	var owned := 0
	var total := 0
	var progs := {}
	for stat in WeaponTree.BRANCHES:
		var p := WeaponTree.progress(ups, key, stat)
		progs[stat] = p
		owned += p.x
		total += p.y

	var b := Button.new()
	b.custom_minimum_size = CARD
	b.focus_mode = Control.FOCUS_ALL
	b.tooltip_text = "Open the %s skill tree" % WeaponTree.type_label(key)
	for s in ["normal", "hover", "pressed", "focus"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(1, 1, 1, 0.16) if s == "hover" else Color(1, 1, 1, 0.06)
		st.border_color = ACCENT if s in ["hover", "focus"] else Color(1, 1, 1, 0.35)
		st.set_border_width_all(2)
		st.set_corner_radius_all(8)
		b.add_theme_stylebox_override(s, st)
	b.pressed.connect(func() -> void: _open_tree(key))

	var ic := Control.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ic.draw.connect(func() -> void:
		var f := ThemeDB.fallback_font
		var w := ic.size.x
		ic.draw_string(f, Vector2(0, 34), WeaponTree.type_label(key).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, w, 22, Color.WHITE)
		Weapons.draw_icon_at(ic, key, Vector2(w * 0.5, 110), 120.0)
		ic.draw_string(f, Vector2(0, 192), "%d / %d parts" % [owned, total], HORIZONTAL_ALIGNMENT_CENTER, w, 15, ACCENT if owned == total else Color.WHITE)
		# One short bar per branch, in the branch colour.
		var y := 208.0
		for stat in WeaponTree.BRANCHES:
			var p: Vector2i = progs[stat]
			var col: Color = WeaponTree.BRANCH_COLORS[stat]
			ic.draw_string(f, Vector2(18, y + 9), str(WeaponTree.BRANCH_LABELS[stat]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, DIM)
			var bar := Rect2(Vector2(110, y + 2), Vector2(w - 128.0, 7))
			ic.draw_rect(bar, Color(1, 1, 1, 0.14), true)
			if p.y > 0:
				ic.draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(p.x) / float(p.y), bar.size.y)), col, true)
			y += 13.0)
	b.add_child(ic)
	return b


func _open_tree(key: String) -> void:
	_tree_open = true
	WeaponTreeScreen.show_for(self, key).closed.connect(func() -> void:
		_tree_open = false
		_build())  # parts and XP changed


func _close() -> void:
	closed.emit()
	queue_free()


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
