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
var _selected_slot := -1  # slot box (0..2) waiting for a weapon, or -1
var _info_open := false  # a specs card is showing over the inventory: ignore keys
var _msg := ""


static func show_for(parent: Node, p: Player) -> InventoryPopup:
	var inv := InventoryPopup.new()
	inv.layer = 20
	inv.process_mode = Node.PROCESS_MODE_ALWAYS  # clickable while the game is paused
	inv.player = p
	parent.add_child(inv)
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


## Every slot number (1, 2, 3) that holds `key`.
func _slot_numbers(key: String) -> Array:
	var out: Array = []
	if key == Player.weapon:
		out.append(1)
	for i in 2:
		if player.quick_item(i) == key:
			out.append(i + 2)
	return out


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
	var legend := _label("Click a slot, then click a weapon below to put it there. Slot 1 is the Shoot button. Slots 2 and 3 sit beside it (the same weapon can fill both): a thrown item (bottle, dynamite) is thrown at once; a gun swaps into slot 1.", 12, DIM)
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
	var hint := "Choose a weapon to put in slot %d." % (_selected_slot + 1) if _selected_slot >= 0 else "Select a slot above to change what is in it. The blue + opens a weapon's upgrade tree."
	var desc := _label(hint, 14, ACCENT if _selected_slot >= 0 else Color.WHITE)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(desc)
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
	b.tooltip_text = "Select this slot, then pick a weapon below"
	b.add_theme_stylebox_override("normal", _box_style(s == _selected_slot, key != ""))
	b.add_theme_stylebox_override("hover", _box_style(true, key != ""))
	b.add_theme_stylebox_override("pressed", _box_style(true, key != ""))
	b.pressed.connect(func() -> void:
		_selected_slot = -1 if _selected_slot == s else s
		_msg = ""
		_build())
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
	# Tiles are only clickable while a slot is selected: a click puts the weapon in that slot.
	var pickable := _selected_slot >= 0
	b.add_theme_stylebox_override("normal", _box_style(false, true))
	b.add_theme_stylebox_override("hover", _box_style(pickable, true))
	b.add_theme_stylebox_override("pressed", _box_style(pickable, true))
	b.add_theme_stylebox_override("disabled", _box_style(false, true))
	if pickable:
		b.pressed.connect(func() -> void: _assign(_selected_slot, key))
	else:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the + button on it still works
	var ic := Control.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var slot_nos := _slot_numbers(key)
	ic.draw.connect(func() -> void:
		var f := ThemeDB.fallback_font
		Weapons.draw_icon_at(ic, key, Vector2(ic.size.x * 0.5, ic.size.y * 0.42), 48.0)
		ic.draw_string(f, Vector2(0, ic.size.y - 8), _name_of(key), HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 13, Color.WHITE)
		for n in slot_nos.size():
			var c := Vector2(14 + 24 * n, 14)
			ic.draw_circle(c, 10.0, ACCENT)
			ic.draw_string(f, c + Vector2(-5, 5), str(slot_nos[n]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.1, 0.08, 0.05)))
	b.add_child(ic)
	# Blue "+" in the top-right corner: opens this weapon's upgrade tree.
	if Weapons.is_ranged(key):
		var up := Button.new()
		up.text = "+"
		up.focus_mode = Control.FOCUS_NONE
		up.tooltip_text = "Upgrade %s" % Weapons.label(key)
		up.add_theme_font_size_override("font_size", 18)
		up.add_theme_color_override("font_color", Color.WHITE)
		up.add_theme_color_override("font_hover_color", Color.WHITE)
		up.add_theme_color_override("font_pressed_color", Color.WHITE)
		for st in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = {"normal": Color(0.2, 0.5, 0.95), "hover": Color(0.35, 0.65, 1.0), "pressed": Color(0.12, 0.38, 0.8)}[st]
			sb.set_corner_radius_all(13)
			sb.content_margin_left = 0
			sb.content_margin_right = 0
			up.add_theme_stylebox_override(st, sb)
		up.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		up.offset_left = -32
		up.offset_right = -6
		up.offset_top = 6
		up.offset_bottom = 32
		up.pressed.connect(func() -> void: _open_tree_for(key))
		b.add_child(up)
	return b


func _name_of(key: String) -> String:
	if key == "none":
		return "Fists"
	if key == "bottle":
		return "Bottle x%d" % player.bottles
	return Weapons.label(key)


## Puts `key` in slot `s` (0 = equip) and un-selects the slot when it worked.
func _assign(s: int, key: String) -> void:
	_msg = ""
	if player.assign_quick(s, key):
		_selected_slot = -1
	else:
		_msg = "That item can't go in slot %d." % (s + 1)
	_build()


## The blue "+" on a weapon tile: its upgrade tree opens straight over the inventory.
func _open_tree_for(key: String) -> void:
	if not Weapons.is_ranged(key):
		return
	_info_open = true  # ignore Esc / I while the tree is up
	WeaponTreeScreen.show_for(self, key).closed.connect(func() -> void:
		_info_open = false
		_build())  # XP changed


func _open_specs_for(key: String) -> void:
	if not Weapons.is_ranged(key):
		return
	_info_open = true  # the specs card sits over the inventory; the game stays paused
	NewWeaponPopup.show_for(self, key, true).closed.connect(func() -> void:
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
