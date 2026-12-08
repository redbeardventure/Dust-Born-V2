class_name InventoryPopup
extends CanvasLayer
## Inventory screen (replaces the old weapon wheel). Shown over the paused game.
## Top: the three quick slots. Slot 1 is the equipped weapon (the Shoot button); slots 2 and 3 are the
## quick-use buttons beside it. Below: everything carried. Click an item to select it, then put it in a
## slot with the buttons under the grid (or by clicking a slot box). Esc / I / the X closes it.

signal closed

const ACCENT := Color(1.0, 0.82, 0.3)
const DIM := Color(0.72, 0.74, 0.78)
const XP_COLOR := Color(0.55, 0.85, 1.0)
const ITEM_SIZE := Vector2(118, 104)
const SLOT_SIZE := Vector2(150, 118)

var player: Player
var _root: Control
var _selected := ""
var _info_open := false  # a specs card is showing over the inventory: ignore keys
var _msg := ""


static func show_for(parent: Node, p: Player) -> InventoryPopup:
	var inv := InventoryPopup.new()
	inv.layer = 20
	inv.process_mode = Node.PROCESS_MODE_ALWAYS  # clickable while the game is paused
	inv.player = p
	parent.add_child(inv)
	inv._selected = Player.weapon
	inv._build()
	return inv


func _input(event: InputEvent) -> void:
	if _info_open:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.keycode == KEY_I):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	queue_free()


## Every weapon / item the player carries, in a fixed order: fists first, then the guns and thrown items.
func _items() -> Array:
	var out: Array = ["none"]
	for k in Weapons.PLAYER_CHOICES:
		if player.has_weapon(k):
			out.append(k)
	return out


## 1, 2 or 3 when `key` is in that slot, else 0.
func _slot_number(key: String) -> int:
	if key == Player.weapon:
		return 1
	var q := player.quick_slot_of(key)
	return q + 2 if q >= 0 else 0


func _build() -> void:
	if _root != null:
		_root.queue_free()
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.08, 0.14, 0.94)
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

	# Title with the close X on the right.
	var head := HBoxContainer.new()
	page.add_child(head)
	var title := _label("INVENTORY", 28, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var x_btn := Button.new()
	x_btn.text = "X"
	x_btn.focus_mode = Control.FOCUS_NONE
	x_btn.tooltip_text = "Close (Esc or I)"
	x_btn.add_theme_font_size_override("font_size", 20)
	x_btn.custom_minimum_size = Vector2(40, 40)
	x_btn.pressed.connect(_close)
	head.add_child(x_btn)
	page.add_child(_rule())

	# Quick slots.
	page.add_child(_label("QUICK SLOTS", 14, DIM))
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 16)
	page.add_child(slots)
	for s in 3:
		slots.add_child(_build_slot(s))
	var legend := _label("Slot 1 is the Shoot button. Slots 2 and 3 sit beside it: a thrown item (bottle, dynamite) is thrown at once; a gun swaps into slot 1.", 12, DIM)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(legend)
	page.add_child(_rule())

	# Carried weapons and items.
	page.add_child(_label("WEAPONS AND ITEMS", 14, DIM))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	page.add_child(grid)
	for key in _items():
		grid.add_child(_build_item(key))

	# The selected item: description and what to do with it.
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	page.add_child(info)
	var desc := _label(Weapons.tooltip(_selected) if _selected != "" else "Select an item", 14, Color.WHITE)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(desc)
	var can_put := _selected != "" and (player.has_weapon(_selected) or _selected == "none")
	info.add_child(_action_button("Equip (slot 1)", can_put, func() -> void: _assign(0)))
	var can_quick := can_put and _selected != "none"
	info.add_child(_action_button("Quick slot 2", can_quick, func() -> void: _assign(1)))
	info.add_child(_action_button("Quick slot 3", can_quick, func() -> void: _assign(2)))
	info.add_child(_action_button("Specs", _selected != "" and Weapons.is_ranged(_selected) and player.has_weapon(_selected), _open_specs))
	var msg := _label(_msg, 12, Color(1.0, 0.55, 0.45))
	page.add_child(msg)
	page.add_child(_rule())

	# Supplies.
	var supplies := HBoxContainer.new()
	supplies.add_theme_constant_override("separation", 24)
	page.add_child(supplies)
	supplies.add_child(_label("Gold: %d" % player.gold, 16, Color(1.0, 0.86, 0.35)))
	supplies.add_child(_label("Keys: %d" % player.keys, 16, Color.WHITE))
	supplies.add_child(_label("Food: %d" % player.food, 16, Color.WHITE))
	var eat := _action_button("Eat (+%d HP)" % Player.EAT_HEAL, player.food > 0 and player.hp < Player.MAX_HP, func() -> void:
		player.eat()
		_build())
	supplies.add_child(eat)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	supplies.add_child(spacer)
	supplies.add_child(_label("%d XP" % player.xp, 20, XP_COLOR))


## One of the three quick-slot boxes (slot 1 shows the equipped weapon).
func _build_slot(s: int) -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var key := Player.weapon if s == 0 else player.quick_item(s - 1)
	var b := Button.new()
	b.custom_minimum_size = SLOT_SIZE
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Put the selected item here" if key == "" or s > 0 else "Equipped weapon"
	b.add_theme_stylebox_override("normal", _box_style(false, key != ""))
	b.add_theme_stylebox_override("hover", _box_style(true, key != ""))
	b.add_theme_stylebox_override("pressed", _box_style(true, key != ""))
	b.pressed.connect(func() -> void: _assign(s))
	col.add_child(b)
	var ic := Control.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ic.draw.connect(func() -> void:
		var f := ThemeDB.fallback_font
		ic.draw_string(f, Vector2(10, 22), "SLOT %d" % (s + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ACCENT)
		if key == "":
			ic.draw_string(f, Vector2(0, ic.size.y * 0.5 + 8), "empty", HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 16, Color(1, 1, 1, 0.3))
			return
		Weapons.draw_icon_at(ic, key, Vector2(ic.size.x * 0.5, ic.size.y * 0.46), 56.0)
		ic.draw_string(f, Vector2(0, ic.size.y - 10), _name_of(key), HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 14, Color.WHITE))
	b.add_child(ic)
	if s > 0:
		var clear := Button.new()
		clear.text = "Clear"
		clear.focus_mode = Control.FOCUS_NONE
		clear.disabled = key == ""
		clear.pressed.connect(func() -> void:
			player.assign_quick(s, "")
			_build())
		col.add_child(clear)
	return col


## One carried item tile. The number badge shows which slot it is in.
func _build_item(key: String) -> Control:
	var b := Button.new()
	b.custom_minimum_size = ITEM_SIZE
	b.focus_mode = Control.FOCUS_NONE
	var sel := key == _selected
	b.add_theme_stylebox_override("normal", _box_style(sel, true))
	b.add_theme_stylebox_override("hover", _box_style(true, true))
	b.add_theme_stylebox_override("pressed", _box_style(true, true))
	b.pressed.connect(func() -> void:
		_selected = key
		_msg = ""
		_build())
	var ic := Control.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var slot_no := _slot_number(key)
	ic.draw.connect(func() -> void:
		var f := ThemeDB.fallback_font
		Weapons.draw_icon_at(ic, key, Vector2(ic.size.x * 0.5, ic.size.y * 0.42), 48.0)
		ic.draw_string(f, Vector2(0, ic.size.y - 8), _name_of(key), HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 13, Color.WHITE)
		if slot_no > 0:
			ic.draw_circle(Vector2(14, 14), 10.0, ACCENT)
			ic.draw_string(f, Vector2(9, 19), str(slot_no), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.1, 0.08, 0.05)))
	b.add_child(ic)
	return b


func _name_of(key: String) -> String:
	if key == "none":
		return "Fists"
	if key == "bottle":
		return "Bottle x%d" % player.bottles
	return Weapons.label(key)


## Puts the selected item in slot `s` (0 = equip).
func _assign(s: int) -> void:
	_msg = ""
	if _selected == "":
		_msg = "Select an item first."
	elif not player.assign_quick(s, _selected):
		_msg = "That item can't go in slot %d." % (s + 1)
	_build()


func _open_specs() -> void:
	if not Weapons.is_ranged(_selected):
		return
	_info_open = true  # the specs card sits over the inventory; the game stays paused
	NewWeaponPopup.show_for(self, _selected, true).closed.connect(func() -> void:
		_info_open = false)


func _action_button(text: String, enabled: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(120, 36)
	b.disabled = not enabled
	b.pressed.connect(cb)
	return b


func _box_style(highlight: bool, filled: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.18, 0.14, 0.08, 0.85) if filled else Color(0.1, 0.1, 0.12, 0.6)
	s.set_corner_radius_all(8)
	s.set_border_width_all(3 if highlight else 2)
	s.border_color = ACCENT if highlight else Color(0.9, 0.78, 0.4, 0.4)
	return s


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _rule() -> HSeparator:
	return HSeparator.new()
