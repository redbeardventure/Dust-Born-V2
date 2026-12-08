class_name NewWeaponPopup
extends CanvasLayer
## Full-screen weapon customization screen, shown (with the game paused) when the player picks up a
## gun or opens a weapon's specs from the inventory. Layout: the weapon in the middle with
## upgrade slots around it (Damage, Reload, Shot delay are bought with XP; Magazine is info only),
## and a stats panel on the right. Stat bars compare the weapon with the best of every weapon in
## Weapons.RANGED; the accent-coloured part of a bar is what upgrades have added.

signal closed

const ACCENT := Color(1.0, 0.82, 0.3)
const DIM := Color(0.72, 0.74, 0.78)
const BAR_BG := Color(1, 1, 1, 0.14)
const XP_COLOR := Color(0.55, 0.85, 1.0)
const HandCards := preload("res://scripts/hand_cards.gd")

## Upgrade slot positions on the weapon stage (fractions of its size, slot centre).
const SLOT_POS := {
	"damage": Vector2(0.17, 0.12),
	"reload": Vector2(0.83, 0.12),
	"accuracy": Vector2(0.17, 0.5),
	"range": Vector2(0.83, 0.5),
	"delay": Vector2(0.17, 0.88),
	"mag": Vector2(0.83, 0.88),
}
const SLOT_SIZE := Vector2(190, 60)
const BOX_SIZE := Vector2(24, 18)
const CELL_SIZE := Vector2(190, 82)  # slot button plus its row of upgrade boxes

var _key := ""
var _info_only := false
var _root: Control
var _close_btn: Button
var _picker: Control  # the "fit a mod" overlay while it is open


static func show_for(parent: Node, key: String, info_only: bool = false) -> NewWeaponPopup:
	var p := NewWeaponPopup.new()
	p.layer = 25
	p.process_mode = Node.PROCESS_MODE_ALWAYS  # works while the game is paused
	parent.add_child(p)
	p._key = key
	p._info_only = info_only
	p._build()
	return p


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if is_instance_valid(_picker):
			_close_picker()  # Esc closes the mod picker first
		else:
			_close()


func _player() -> Node:
	return get_tree().get_first_node_in_group("player")


## Builds (or rebuilds, after an upgrade is bought) the whole screen.
func _build() -> void:
	if _root != null:
		_root.queue_free()
	var key := _key
	var w: Dictionary = Weapons.RANGED[key]
	var player := _player()
	var ups: Dictionary = player.get("upgrades") if player != null and "upgrades" in player else {}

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

	# Title.
	var title := _label("WEAPON CUSTOMIZATION" if _info_only else "NEW WEAPON", 28, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)
	page.add_child(_rule())

	# Middle: weapon stage on the left, stats panel on the right.
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 24)
	page.add_child(mid)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	left.add_child(_build_stage(key, w, ups, player))
	left.add_child(_build_mods(key, player))
	mid.add_child(left)
	mid.add_child(_build_stats(key, w, ups, player))

	# Footer: back button / hint on the left, XP on the right.
	page.add_child(_rule())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	page.add_child(foot)
	_close_btn = Button.new()
	_close_btn.text = "Back" if _info_only else "Continue"
	_close_btn.custom_minimum_size = Vector2(120, 36)
	_close_btn.pressed.connect(_close)
	foot.add_child(_close_btn)
	var tree_btn := Button.new()
	tree_btn.text = "Upgrade Tree"
	tree_btn.custom_minimum_size = Vector2(140, 36)
	tree_btn.disabled = player == null or not "upgrades" in player
	tree_btn.pressed.connect(_open_tree)
	foot.add_child(tree_btn)
	var hint := _label("" if _info_only else "Now in your hands. Switch weapons any time from the inventory (I).", 12, DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(hint)
	var xp := _label("%d XP" % int(player.get("xp")) if player != null and "xp" in player else "", 26, XP_COLOR)
	foot.add_child(xp)
	_close_btn.grab_focus.call_deferred()  # Space / Enter also close

	# Close X in the top right corner (drawn last, so it sits above everything else).
	var x_btn := Button.new()
	x_btn.text = "X"
	x_btn.focus_mode = Control.FOCUS_NONE
	x_btn.tooltip_text = "Close"
	x_btn.add_theme_font_size_override("font_size", 20)
	x_btn.custom_minimum_size = Vector2(40, 40)
	x_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	x_btn.offset_left = -52.0
	x_btn.offset_right = -12.0
	x_btn.offset_top = 12.0
	x_btn.offset_bottom = 52.0
	x_btn.pressed.connect(_close)
	_root.add_child(x_btn)


## The weapon picture with the upgrade slots around it, joined to the weapon by thin lines.
func _build_stage(key: String, w: Dictionary, ups: Dictionary, player: Node) -> Control:
	var stage := Control.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.custom_minimum_size = Vector2(560, 400)

	var mag: int = int(player.call("mag", key)) if player != null and player.has_method("mag") else int(w["mag"])
	var slots := {}
	slots["damage"] = _upgrade_slot(key, "damage", "Damage", "+%d%%" % roundi(WeaponUpgrades.level(ups, key, "damage") * 10.0), ups, player)
	slots["reload"] = _upgrade_slot(key, "reload", "Reload", "-%d%%" % roundi(WeaponUpgrades.level(ups, key, "reload") * 10.0), ups, player)
	slots["delay"] = _upgrade_slot(key, "delay", "Shot delay", "-%d%%" % roundi(WeaponUpgrades.level(ups, key, "delay") * 10.0), ups, player)
	slots["accuracy"] = _upgrade_slot(key, "accuracy", "Accuracy", "+%d%%" % roundi(WeaponUpgrades.level(ups, key, "accuracy") * 10.0), ups, player)
	slots["range"] = _upgrade_slot(key, "range", "Range", "+%d%%" % roundi(WeaponUpgrades.level(ups, key, "range") * 10.0), ups, player)
	slots["mag"] = _upgrade_slot(key, "mag", "Magazine", "%d rounds" % mag, ups, player)
	var cells := {}  # stat -> the slot button with its row of boxes underneath
	for k in slots:
		var s: Button = slots[k]
		s.custom_minimum_size = SLOT_SIZE
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 4)
		cell.custom_minimum_size = CELL_SIZE
		cell.size = CELL_SIZE
		cell.add_child(s)
		cell.add_child(_box_row(k, ups, key, player))
		stage.add_child(cell)
		cells[k] = cell

	var place := func() -> void:
		for k in cells:
			var c: Control = cells[k]
			c.position = stage.size * (SLOT_POS[k] as Vector2) - CELL_SIZE * 0.5
		stage.queue_redraw()
	stage.resized.connect(place)
	place.call_deferred()

	stage.draw.connect(func() -> void:
		var c := stage.size * 0.5
		for k in slots:
			var s: Control = cells[k]
			var from := s.position + CELL_SIZE * 0.5
			var edge := from + (c - from).normalized() * SLOT_SIZE.x * 0.5 if absf(c.x - from.x) > 1.0 else from
			stage.draw_line(edge, c + (from - c).normalized() * minf(stage.size.x, stage.size.y) * 0.18, Color(1, 1, 1, 0.3), 1.0, true)
		var box := minf(stage.size.x * 0.4, stage.size.y * 0.9)  # clear of the slots at both sides
		Weapons.draw_icon_at(stage, key, c, box))
	return stage


## One upgrade: label, current bonus and level. Click it (or a box below) to fill the next box for BOX_COST XP.
func _upgrade_slot(key: String, stat: String, caption: String, bonus: String, ups: Dictionary, player: Node) -> Button:
	var lv := WeaponUpgrades.level(ups, key, stat)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	if lv >= WeaponUpgrades.MAX_LEVEL:
		b.text = "%s %s\nLevel %d  MAX" % [caption, bonus if lv > 0 or stat == "mag" else "", lv]
		b.disabled = true
	else:
		b.text = "%s %s\nLevel %d  |  %d XP per box" % [caption, bonus if lv > 0 or stat == "mag" else "", lv, WeaponUpgrades.BOX_COST]
		var xp := int(player.get("xp")) if player != null and "xp" in player else 0
		b.disabled = player == null or xp < WeaponUpgrades.BOX_COST
		b.tooltip_text = "Fill a box for %d XP. Fill all %d to upgrade %s." % [WeaponUpgrades.BOX_COST, WeaponUpgrades.BOXES, caption.to_lower()]
		b.pressed.connect(func() -> void: _buy(stat))
	return b


## The row of empty boxes under an upgrade. Filled boxes glow XP-blue; each click fills the next one.
func _box_row(stat: String, ups: Dictionary, key: String, player: Node) -> Control:
	var n := WeaponUpgrades.filled(ups, key, stat)
	var maxed := WeaponUpgrades.level(ups, key, stat) >= WeaponUpgrades.MAX_LEVEL
	var xp := int(player.get("xp")) if player != null and "xp" in player else 0
	var can_buy := player != null and not maxed and xp >= WeaponUpgrades.BOX_COST
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 5)
	for i in WeaponUpgrades.BOXES:
		var bx := Control.new()
		bx.custom_minimum_size = BOX_SIZE
		var is_filled := i < n
		bx.draw.connect(func() -> void:
			var r := Rect2(Vector2.ZERO, bx.size)
			if is_filled:
				for g in 3:  # soft glow around the box
					bx.draw_rect(r.grow(float(3 - g) * 1.5), Color(XP_COLOR, 0.12), true)
				bx.draw_rect(r, XP_COLOR, true)
				bx.draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 4)), Color(1, 1, 1, 0.45), true)
			else:
				bx.draw_rect(r, Color(1, 1, 1, 0.06), true)
				bx.draw_rect(r, Color(1, 1, 1, 0.4), false, 1.0))
		if i == n and can_buy:
			bx.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			bx.tooltip_text = "Fill for %d XP" % WeaponUpgrades.BOX_COST
			bx.gui_input.connect(func(ev: InputEvent) -> void:
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					_buy(stat))
		row.add_child(bx)
	return row


## The row of mod boxes under the weapon. Empty boxes show "+ Empty"; click one to fit a mod.
func _build_mods(key: String, player: Node) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var cap := _label("MODS", 12, DIM)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(cap)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var fitted: Array = WeaponMods.slots(player.get("mods"), key) if player != null and "mods" in player else []
	for i in WeaponMods.SLOTS:
		var id := str(fitted[i]) if i < fitted.size() else ""
		var b := Button.new()
		b.custom_minimum_size = SLOT_SIZE
		b.focus_mode = Control.FOCUS_ALL
		b.disabled = player == null or not "mods" in player
		if id == "":
			b.text = "+\nEmpty mod slot"
			b.tooltip_text = "Click to fit a mod"
		else:
			var md: Dictionary = WeaponMods.MODS[id]
			b.text = str(md["label"])
			b.add_theme_color_override("font_color", md["color"])
			b.tooltip_text = "%s\nClick to change or remove." % md["desc"]
		var slot := i
		b.pressed.connect(func() -> void: _open_picker(slot))
		row.add_child(b)
	return box


## Overlay listing the mods that can go in box `slot`, plus a way to empty it.
func _open_picker(slot: int) -> void:
	_close_picker()
	var player := _player()
	if player == null or not "mods" in player:
		return
	var mods: Dictionary = player.get("mods")
	var current := str(WeaponMods.slots(mods, _key)[slot])
	var xp := int(player.get("xp"))

	_picker = Control.new()
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_picker)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.add_child(center)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.11, 0.18)
	style.border_color = Color(1, 1, 1, 0.6)
	style.set_border_width_all(1)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.custom_minimum_size.x = 340
	panel.add_child(col)
	col.add_child(_label("FIT A MOD", 20, Color.WHITE))
	col.add_child(_rule())

	for id in WeaponMods.MODS:
		if not WeaponMods.allowed(str(id), _key):
			continue  # weapon-specific mod (e.g. Dust Bowl is revolver only)
		var md: Dictionary = WeaponMods.MODS[id]
		var b := Button.new()
		b.custom_minimum_size.y = 52
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_color_override("font_color", md["color"])
		var elsewhere: bool = WeaponMods.is_fitted(mods, _key, str(id)) and str(id) != current
		if id == current:
			b.text = "%s  (fitted)\n%s" % [md["label"], md["desc"]]
			b.disabled = true
		elif elsewhere:
			b.text = "%s  (already fitted)\n%s" % [md["label"], md["desc"]]
			b.disabled = true
		else:
			b.text = "%s  - %d XP\n%s" % [md["label"], md["cost"], md["desc"]]
			b.disabled = xp < int(md["cost"])
			var mod_id := str(id)
			b.pressed.connect(func() -> void: _fit(slot, mod_id))
		col.add_child(b)
	if current != "":
		var rm := Button.new()
		rm.text = "Empty this slot (no refund)"
		rm.pressed.connect(func() -> void: _fit(slot, ""))
		col.add_child(rm)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_picker)
	col.add_child(cancel)
	cancel.grab_focus.call_deferred()


func _close_picker() -> void:
	if is_instance_valid(_picker):
		_picker.queue_free()
	_picker = null


## Fits `id` into box `slot` (spending its XP price), or empties the box when `id` is "".
func _fit(slot: int, id: String) -> void:
	var player := _player()
	if player == null or not "mods" in player:
		return
	var mods: Dictionary = player.get("mods")
	if id == "":
		WeaponMods.clear(mods, _key, slot)
	else:
		var price := int(WeaponMods.MODS[id]["cost"])
		if int(player.get("xp")) < price or not WeaponMods.fit(mods, _key, slot, id):
			return
		player.set("xp", int(player.get("xp")) - price)
		player.emit_signal("xp_changed", int(player.get("xp")), 0)
	_picker = null  # freed with the rebuilt screen
	_build()


func _buy(stat: String) -> void:
	var player := _player()
	if player == null or not "upgrades" in player:
		return
	var ups: Dictionary = player.get("upgrades")
	var price := WeaponUpgrades.BOX_COST
	if int(player.get("xp")) < price or not WeaponUpgrades.fill_box(ups, _key, stat):
		return
	player.set("xp", int(player.get("xp")) - price)
	player.emit_signal("xp_changed", int(player.get("xp")), 0)
	_build()


## The right-hand panel: weapon name and the stat bars.
func _build_stats(key: String, w: Dictionary, ups: Dictionary, player: Node) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1, 1, 1, 0.05)
	style.border_color = Color(1, 1, 1, 0.6)
	style.set_border_width_all(1)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	col.add_child(_label(str(w["label"]).to_upper(), 30, Color.WHITE))
	col.add_child(_rule())

	# Damage: one trigger pull (every pellet for the shotgun), with and without upgrades.
	var dmg := Weapons.damage_range(key)
	var card_mul := float(player.call("card_damage_mul", key)) if player != null and player.has_method("card_damage_mul") else 1.0
	var base_mul := card_mul
	var full_mul := WeaponUpgrades.damage_mul(ups, key) * card_mul
	var lo := roundi(dmg.x * full_mul)
	var hi := roundi(dmg.y * full_mul)
	var dmg_text := str(lo) if lo == hi else "%d - %d" % [lo, hi]
	var best_dmg := _best("dmg", true)
	col.add_child(_stat("DAMAGE", dmg_text, float(dmg.y) * base_mul / best_dmg, float(dmg.y) * full_mul / best_dmg))

	# Shorter is better for the time stats, so their bars fill up as the time drops.
	var reload_base := float(w["reload"])
	var reload_s := reload_base * WeaponUpgrades.reload_mul(ups, key)
	col.add_child(_stat("RELOAD", "%.1f s" % reload_s, _best("reload", false) / reload_base, _best("reload", false) / reload_s))
	var delay_base := float(w["cooldown"])
	var delay_s := delay_base * WeaponUpgrades.delay_mul(ups, key)
	col.add_child(_stat("SHOT DELAY", "%.2f s" % delay_s, _best("cooldown", false) / delay_base, _best("cooldown", false) / delay_s))

	# Accuracy: the spread cone (half-angle). Tighter is better, so the bar fills as it shrinks
	# (square-rooted so the shotgun's wide spread still shows a visible bar).
	var spread_base := float(w["spread"])
	var spread_now := spread_base * WeaponUpgrades.spread_mul(ups, key)
	var best_spread := _best("spread", false)
	col.add_child(_stat("ACCURACY", "%.1f%s" % [rad_to_deg(spread_now), "\u00b0 spread"], sqrt(best_spread / spread_base), sqrt(best_spread / maxf(spread_now, 0.001))))

	var range_mod := WeaponMods.range_mul(WeaponMods.active(player.get("mods"), key)) if player != null and "mods" in player else 1.0
	range_mod *= WeaponUpgrades.range_mul(ups, key)
	var tiles := float(w["range"]) * range_mod / Weapons.TILE
	var rng := float(w["range"]) / _best("range", true)
	var rng_full := minf(rng * range_mod, 1.0)  # accent part of the bar = what Longer Range added
	col.add_child(_stat("RANGE", "%s tiles" % String.num(tiles, 1).trim_suffix(".0"), rng, rng_full))
	var mag: int = int(player.call("mag", key)) if player != null and player.has_method("mag") else int(w["mag"])
	var mag_fill := float(mag) / _best("mag", true)
	col.add_child(_stat("AMMO", "%d rounds" % mag, mag_fill, mag_fill))

	# Upgrade cards played on this weapon, and what they added.
	var card_kind := HandCards.upgrade_card_for(key)
	var card_count := HandCards.upgrade_count(player, key) if player != null and card_kind != "" else 0
	if card_count > 0:
		col.add_child(_rule())
		col.add_child(_label("BONUS", 12, DIM))
		var cd: Dictionary = HandCards.CARDS[card_kind]
		var added := _label("%s  x%d\n%s" % [cd["title"], card_count, HandCards.upgrade_effect(key, card_count)], 14, ACCENT)
		col.add_child(added)
	return panel


## Best value of a stat across all weapons: the largest, or the smallest when `high` is false.
func _best(stat: String, high: bool) -> float:
	var best := 0.0 if high else INF
	for k in Weapons.RANGED:
		var v := float(Weapons.damage_range(k).y) if stat == "dmg" else float(Weapons.RANGED[k][stat])
		if stat == "dmg":
			v *= 1.0 + WeaponUpgrades.MAX_LEVEL * 0.1  # leave headroom so upgraded bars don't all cap at full
		best = maxf(best, v) if high else minf(best, v)
	return maxf(best, 0.001)


## Opens the weapon's upgrade tree; the stats here refresh when it closes.
func _open_tree() -> void:
	WeaponTreeScreen.show_for(self, _key).closed.connect(_build)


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


## One stat: caption and value on one line, then a bar. White = base value, accent = added by upgrades.
func _stat(caption: String, value: String, base_fill: float, full_fill: float) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var line := HBoxContainer.new()
	box.add_child(line)
	var cap := _label(caption, 13, DIM)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(cap)
	line.add_child(_label(value, 16, Color.WHITE))
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 8)
	bar.draw.connect(func() -> void:
		var sz := bar.size
		var base := clampf(base_fill, 0.0, 1.0)
		var full := clampf(full_fill, 0.0, 1.0)
		bar.draw_rect(Rect2(Vector2.ZERO, sz), BAR_BG)
		var shown := minf(base, full)
		bar.draw_rect(Rect2(0, 0, sz.x * shown, sz.y), Color.WHITE)
		if full > shown:
			bar.draw_rect(Rect2(sz.x * shown, 0, sz.x * (full - shown), sz.y), ACCENT))
	box.add_child(bar)
	return box
