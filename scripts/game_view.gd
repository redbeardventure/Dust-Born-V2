extends Node2D
## Play-test screen: loads the working map with collisions and lighting and spawns a player.

const HeadArt := preload("res://scripts/head_art.gd")
const CountryMap := preload("res://scripts/country_map.gd")

var renderer: MapRenderer
var player: Player
var door_prompt: Label
var ammo_label: Label
var reload_bar: ProgressBar
var target_label: Label
var interact_label: Label
var message_label: Label
var shoot_btn: Button
const STICK_MARGIN_X := 80.0   # joystick / Shoot button distance from the left / right screen edge
const STICK_MARGIN_Y := 130.0  # ... and from the bottom edge
const KICK_ENTER_DIST := 45.0  # px past the door the player lands after a kick
const KICK_ROOM := 80.0  # Kick is only offered when this much space behind the door is clear
const DOOR_BTN := 68.0  # diameter of the round Open / Kick / Close buttons
var stick: TouchStick
var _action_panel: PanelContainer  # Skip turn / End combat; only shown in combat
var _minimap: Control
var _reload_frame: Control  # gold border around the screen while reloading
var _top_col: VBoxContainer  # Start combat / Untarget, beside the weapon button
var weapon_btn: Button  # the Inventory button (shows the equipped weapon)
var weapon_icon: Control
var _inventory: InventoryPopup  # the inventory screen, while it is up
const SkillTreeMenuScript := preload("res://scripts/skill_tree_menu.gd")
var _skill_tree: CanvasLayer  # the Skill Tree screen, while it is up
var shoot_icon: Control  # crosshair, equipped weapon and slot number drawn on the Shoot button
var quick_btns: Array = []  # quick slots 2 and 3: round buttons beside the Shoot button
var quick_icons: Array = []  # the Control drawing each quick button's item
var untarget_btn: Button
var next_target_btn: Button
var fight_btn: Button
var skip_btn: Button
var end_combat_btn: Button
var combat: Combat
var combat_panel: PanelContainer
var combat_border: Panel
var combat_title: Label
var combat_list: VBoxContainer
var combat_status: Label
var end_turn_btn: Button
var _hp_refresh := 0.0
var _bounty_total := 0     # bounty NPCs on the map when play-test started
var _saw_hostile := false  # (maps without bounties) a hostile NPC has been alive at some point
var _game_over := false
var _destinations: Array = []  # map polygons of type "destination": {points, coins?, bounties?}
var _changing_level := false
var _level_fade: TextureRect  # snapshot of the old floor, cross-faded into the new one while changing level
var _stairs_note_until := 0  # Time.get_ticks_msec() before which the "no stairs in a fight" hint stays quiet
var _dest_hint_until := 0      # Time.get_ticks_msec() before which the "can't leave yet" hint stays quiet
var _win_title := ""           # overrides the victory heading (set for destination wins)
const COMBAT_FONT := 10  # font size in the compact combat box

## Special-action cards dealt along the bottom of the screen during combat (one per turn).
## Effects are in Player.play_card().
const COMBAT_CARDS := [
	{"kind": "dash", "title": "Dash", "desc": "Double your movement this turn.", "accent": Color(0.25, 0.55, 0.9)},
	{"kind": "aim", "title": "Aimed Shot", "desc": "This turn's shot flies dead straight, hits 50% harder and reaches 50% further.", "accent": Color(0.8, 0.25, 0.2)},
	{"kind": "reload", "title": "Quick Reload", "desc": "Refill your gun without using your action.", "accent": Color(0.8, 0.6, 0.15)},
]
## Set to true to bring back the old always-available combat cards (Dash, Aimed Shot, Quick Reload).
## They are hidden for now; the earned hand of cards (hand_cards.gd) replaces them.
const SHOW_COMBAT_CARDS := false
## Set to true to bring back the deck of earned cards at the bottom of the screen (hidden for now).
const SHOW_HAND := false
const CARD_GAP := 12.0
var card_row: Control
var cards: Array = []  # ActionCard nodes
var _last_card := ""  # kind of the card played this turn (for its USED stamp)
const DeckPile := preload("res://scripts/deck_pile.gd")
const HandPopup := preload("res://scripts/hand_popup.gd")
var deck: Control  # face-down deck of earned cards (deck_pile.gd)
var _hand_popup: CanvasLayer  # the opened hand, while it is up
var ammo_icons: Control
const AMMO_SCALE := 3.0  # how much bigger the ammo graphic is drawn than its 22 px design
const PROFILE_SIZE := 80.0  # profile picture button in the top-left corner
const HUD_ICON_BTN := 52.0  # icon-only Inventory / Skill Tree / Projectile buttons under the minimap
const PROFILE_TEX := preload("res://assets/profile1.png")  # picture shown on that button
const HUD_X := 12.0 + PROFILE_SIZE + 8.0  # health, ammo and info lines start right of the profile picture
var door_buttons := {}  # "Open" / "Kick" / "Close" -> Button
var _msg_time := 0.0


func _process(delta: float) -> void:
	_check_game_over()
	renderer.update_canopy_fade(player.position, delta)
	renderer.update_roof_fade(player.position, delta)
	renderer.update_floor_lift(player.position)
	renderer.update_vision(player)  # NPCs and animals show only while the player can see them
	for op in get_tree().get_nodes_in_group("openings"):
		(op as OpeningNode).update_badge(player.global_position, player.level)
	_update_ammo()
	_update_combat_status()
	_update_combat_cards()
	# An opened door drops its selection marker (its Close button still works when you stand next to it).
	var sel := player.interact as OpeningNode
	if sel != null and sel.kind == "door" and sel.is_open:
		player.set_interact(null)
	if stick != null:
		player.joystick = stick.output
	if fight_btn != null:
		fight_btn.disabled = combat == null or combat.active
	if end_combat_btn != null:
		end_combat_btn.visible = combat != null and combat.active
		var can_end := combat != null and combat.can_player_end()
		end_combat_btn.disabled = not can_end
		end_combat_btn.tooltip_text = "End combat and restart it (free movement if no enemy sees you)" if can_end \
				else "Wait until you reach cover"
	if skip_btn != null:
		skip_btn.visible = combat != null and combat.active
		if _action_panel != null:
			_action_panel.visible = false  # the old box is empty now that the combat buttons are round
		skip_btn.disabled = not (combat != null and combat.is_player_turn() and not player.is_running())
	if next_target_btn != null:
		next_target_btn.disabled = player.hostile_targets().is_empty()
	if untarget_btn != null:
		untarget_btn.disabled = not (is_instance_valid(player.target) or is_instance_valid(player.interact))
	if weapon_icon != null:
		weapon_btn.tooltip_text = "Inventory (I)\nEquipped: %s" % Weapons.tooltip(Player.weapon)
	if shoot_icon != null:
		shoot_icon.queue_redraw()
	for i in quick_btns.size():
		var qb: Button = quick_btns[i]
		var qk: String = player.quick_item(i)
		qb.disabled = qk != "" and not player.quick_can_use(qk)
		qb.mouse_filter = Control.MOUSE_FILTER_IGNORE if qk == "" else Control.MOUSE_FILTER_STOP
		(quick_icons[i] as Control).queue_redraw()
		if qk == "":
			qb.tooltip_text = ""
		elif not Weapons.is_ranged(qk) or Weapons.RANGED[qk]["shot"] != "thrown":
			qb.tooltip_text = "Quick slot %d: swap to the %s (key %d)" % [i + 2, Weapons.label(qk), i + 2]
		else:
			qb.tooltip_text = "Quick slot %d: throw the %s (key %d)%s" % [i + 2, Weapons.label(qk), i + 2,
					"" if not qb.disabled else ("\nNot ready" if not player.quick_ready(qk) else "\nTarget something first" if player.turn_mode and not is_instance_valid(player.target) else "\nCan't throw now")]
	if shoot_btn != null:
		var my_go := not player.turn_mode or (player.my_turn and player.action_left)
		var fists := Player.weapon == "none"
		var armed := fists or Weapons.is_ranged(Player.weapon)
		# A gun fires any time (at the target, else straight ahead); a punch needs a target.
		var can_shoot := armed and my_go and (not fists or is_instance_valid(player.target))
		if player.turn_mode and not is_instance_valid(player.target):
			can_shoot = false  # in combat every shot needs a target
		if fists and can_shoot and player.turn_mode and not player.in_punch_reach(player.target):
			can_shoot = false  # in combat a punch needs the target right next to you
		var walled: bool = not fists and player.in_wall_cover()
		if walled:
			can_shoot = false  # hiding behind a wall: no line to shoot along
		shoot_btn.disabled = not can_shoot
		var verb := "Punch" if fists else "Shoot at"
		shoot_btn.tooltip_text = (("%s the target (hold to keep going)" % verb) if is_instance_valid(player.target) \
				else "Fire straight ahead (hold to keep going)") if can_shoot else (
				"Wait for your turn" if not my_go else
				"Behind a wall: run to another spot to shoot" if walled else
				"Target an NPC, barrel or crate first" if not is_instance_valid(player.target) else
				"Move next to the target to punch" if fists else "Pick a gun first")
		if not can_shoot:
			player.fire_held = false  # a disabled button never sends button_up
	if _reload_frame != null:
		_reload_frame.visible = player.is_reloading()
	if ammo_icons != null:
		var gun := Weapons.is_ranged(Player.weapon)
		var go := not player.turn_mode or (player.my_turn and player.action_left)
		var can_reload := gun and go and not player.is_reloading() and player.ammo() < player.mag(Player.weapon)
		ammo_icons.tooltip_text = "Click to reload%s" % (" (uses your action)" if player.turn_mode else "") if can_reload else (
				"" if not gun else
				"Wait for your turn" if not go else
				"Already reloading" if player.is_reloading() else "Magazine is full")
	if _msg_time > 0.0:
		_msg_time -= delta
		message_label.modulate.a = clampf(_msg_time / 0.5, 0.0, 1.0)  # fade over the last half second
	var door := _active_door()
	if door == null:
		door_prompt.text = ""
	elif door.is_open:
		door_prompt.text = ""
	else:
		door_prompt.text = "Locked door nearby" if door.locked else "Closed door nearby"
	_update_door_buttons(door)
	_update_stairs()


# ---------------------------------------------------------------- levels (stairs)

## Stairs work by direction, so they can't be used by accident. The steps climb toward the
## stairs' top end (local -y). From the lower of its two levels you go up by walking onto the steps
## and up them to the top end; from the upper level you walk onto them at the top and down to the
## bottom end. Crossing the steps sideways, stepping on and back off, or standing on them does
## nothing. Reaching the far end only switches the level; the player isn't moved, and since the
## walk is re-measured from there you never bounce straight back.
const STAIRS_END_ZONE := 0.22  # last part of the flight (fraction of its length) that takes you through
const STAIRS_MIN_TRAVEL := 0.45  # how much of the flight you must have walked along it first

var _stairs_on: StairsNode = null  # the stairwell the player is standing on
var _stairs_entry_y := 0.0  # where along it (local y) they stepped on


func _update_stairs() -> void:
	if _changing_level or player == null or renderer == null:
		return
	var on: StairsNode = null
	var near: StairsNode = null
	for s in renderer.stairs_here():
		var st := s as StairsNode
		if st.contains(player.global_position, 2.0):
			on = st
			break
		if near == null and st.contains(player.global_position, -40.0):
			near = st
	if on != _stairs_on:
		_stairs_on = on  # stepped onto (or off) a stairwell: remember where they got on
		if on != null:
			_stairs_entry_y = on.to_local(player.global_position).y
	if on == null:
		if near != null and door_prompt != null and door_prompt.text == "":
			door_prompt.text = _stairs_text(near)
		return
	if door_prompt != null and door_prompt.text == "":
		door_prompt.text = _stairs_text(on)
	var up := on.destination(renderer.current_level) > renderer.current_level
	var half := on.thick * 0.5
	var y := on.to_local(player.global_position).y
	# Going up = toward -y; going down = toward +y. Through only at the far end, after walking along.
	var at_end := y <= -half + on.thick * STAIRS_END_ZONE if up else y >= half - on.thick * STAIRS_END_ZONE
	var travelled := (_stairs_entry_y - y) if up else (y - _stairs_entry_y)
	if not at_end or travelled < on.thick * STAIRS_MIN_TRAVEL:
		return
	if combat != null and combat.active:
		if Time.get_ticks_msec() > _stairs_note_until:
			_stairs_note_until = Time.get_ticks_msec() + 2000
			_flash_message("Can't use the stairs in a fight")
		return
	_take_stairs(on)


func _stairs_text(st: StairsNode) -> String:
	var dest := st.destination(renderer.current_level)
	return "Stairs %s to the %s" % ["up" if dest > renderer.current_level else "down", MapData.LEVEL_NAMES[dest].to_lower()]


## Switches the map and the player to the level at the other end, cross-fading from the old floor.
func _take_stairs(st: StairsNode) -> void:
	var dest := st.destination(renderer.current_level)
	var up := dest > renderer.current_level
	_changing_level = true
	player.set_interact(null)
	# The player stays exactly where they are (no walking on or jumping ahead); only the level
	# changes. They are left at the end of the flight they walked, so to go back they have to walk
	# the whole flight the other way (see _update_stairs).
	var tw := create_tween()
	tw.tween_callback(func() -> void:
		# Cross-fade: freeze the last frame of the old floor over the screen, switch floors
		# underneath, then fade the snapshot out so the new floor shows through (no black between).
		_level_fade.texture = ImageTexture.create_from_image(get_viewport().get_texture().get_image())
		_level_fade.modulate.a = 1.0
		_level_fade.visible = true
		_stairs_on = null  # re-read where they stand next frame, as if they just stepped on
		_set_level(dest)
		renderer.note_stairs_arrival(player.global_position, st)  # uncover the building they came into
		_flash_message("%s the stairs to the %s" % ["Up" if up else "Down", MapData.LEVEL_NAMES[dest].to_lower()]))
	tw.tween_property(_level_fade, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void:
		_level_fade.visible = false
		_level_fade.texture = null
		_changing_level = false)


## Puts the map, the player and the minimap on `lvl`.
func _set_level(lvl: int) -> void:
	renderer.set_level(lvl)
	player.set_level(lvl)
	if _minimap is Minimap:
		(_minimap as Minimap).set_level(lvl)


## The door the Open / Kick / Close buttons act on: a selected door the player has walked up to,
## otherwise the nearest door within reach (null when none).
func _active_door() -> OpeningNode:
	var sel: OpeningNode = player.interact as OpeningNode if is_instance_valid(player.interact) else null
	if player.is_at_interact() and sel != null and sel.kind == "door":
		return sel
	return renderer.nearest_door(player.position)


## The broken window the Climb button acts on: a selected one the player has walked up to,
## otherwise the nearest within reach (null when none).
func _active_window() -> OpeningNode:
	var sel: OpeningNode = player.interact as OpeningNode if is_instance_valid(player.interact) else null
	if player.is_at_interact() and sel != null and sel.kind == "window" and sel.is_climbable():
		return sel
	return renderer.nearest_broken_window(player.position)


## Climbs through the broken window beside the player to the far side.
func _climb() -> void:
	var win := _active_window()
	if win == null or player.hp <= 0 or (player.turn_mode and not player.my_turn):
		return
	if not _can_enter(win):
		_flash_message("No room to climb through here")
		return
	player.slide_to(_kick_dest(win), 0.7)
	player.set_interact(null)


## Close shows only beside an open door; Open and Kick only beside a closed one.
## Open also shows beside a targeted, unopened crate, since it opens crates too.
func _update_door_buttons(door: OpeningNode) -> void:
	if door_buttons.is_empty():
		return
	var near_closed := door != null and not door.is_open
	var crate := _reachable_container()
	var crate_ready := crate != null and not crate.opened
	door_buttons["Open"].visible = near_closed or crate_ready
	door_buttons["Kick"].visible = near_closed and door.kind == "door" and not door.locked and _can_enter(door)
	var eat_btn: Button = door_buttons["Eat"]
	eat_btn.visible = player.food > 0
	eat_btn.text = "Eat\nx%d" % player.food
	eat_btn.disabled = player.hp >= Player.MAX_HP or (player.turn_mode and not player.my_turn)
	door_buttons["Pickup"].visible = player.hp > 0 and player.nearest_pickup() != null
	door_buttons["Climb"].visible = player.hp > 0 and _active_window() != null


## The chest, crate or barrel the Open button acts on: the targeted one if the player is next to
## it, otherwise the nearest unopened one within reach (null when none).
func _reachable_container() -> PropNode:
	var t: PropNode = player.target as PropNode if is_instance_valid(player.target) else null
	if t != null and t.is_openable() and _crate_in_reach(t):
		return t
	var best: PropNode = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("containers"):
		var pn := n as PropNode
		if pn == null or not pn.is_openable() or pn.opened or not _crate_in_reach(pn):
			continue
		var d := player.global_position.distance_to(pn.global_position)
		if d < best_d:
			best_d = d
			best = pn
	return best


## Close enough to a crate to open it by hand.
func _crate_in_reach(crate: PropNode) -> bool:
	if crate.level != MapRenderer.active_level or crate.off_level:
		return false  # on another floor
	return player.global_position.distance_to(crate.global_position) <= crate._radius() + 30.0


## Short message in the middle of the screen (e.g. what was found in a crate); fades after a moment.
func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.modulate.a = 1.0
	_msg_time = 2.0


func _update_ammo() -> void:
	if ammo_label == null:
		return
	var t := player.target
	if is_instance_valid(t) and t is PropNode:
		var pn := t as PropNode
		var state := ""
		if pn.is_openable():
			state = "   (opened)" if pn.opened else ("   (use Open)" if _crate_in_reach(pn) else "")
		if pn.kind == "trunk":
			target_label.text = "Target: %s%s" % [pn.label(), state]
		else:
			target_label.text = "Target: %s   HP %d / %d%s" % [pn.label(), pn.hp, pn.max_hp(), state]
	elif is_instance_valid(t):
		target_label.text = "Target: %s   HP %d / %d" % [t.get("npc_name"), t.get("hp"), t.get("max_hp")]
	else:
		target_label.text = ""
	var o := player.interact
	if is_instance_valid(o):
		var name_txt := "Door" if o.get("kind") == "door" else "Window"
		if not player.is_at_interact():
			interact_label.text = "Selected: %s   (%s)" % [name_txt, "walking there..." if player.is_walking() else "can't reach it"]
		elif o.get("kind") == "door":
			interact_label.text = "Selected: Door   (%s)" % ("open" if o.get("is_open") else ("locked" if o.get("locked") else "closed"))
		else:
			interact_label.text = "Selected: Window"
	else:
		interact_label.text = ""
	var w := Player.weapon
	if not Weapons.is_ranged(w):
		ammo_label.text = ""
		reload_bar.visible = false
		if ammo_icons != null:
			ammo_icons.visible = false
		return
	var txt := "%s   Ammo %d / %d" % [Weapons.label(w), player.ammo(), player.mag(w)]
	if player.is_reloading():
		txt += "   Reloading..."
	elif player.ammo() < player.mag(w):
		txt += ""
	ammo_label.text = txt
	reload_bar.visible = player.is_reloading()
	reload_bar.value = player.reload_progress()
	if ammo_icons != null:
		ammo_icons.visible = true
		ammo_icons.queue_redraw()


## Loaded rounds are bright, spent ones dark. While reloading, the missing rounds fill in one by one with the progress.
func _draw_ammo_icons() -> void:
	var w := Player.weapon
	var mag := player.mag(w)
	if mag <= 0:
		return
	var loaded := player.ammo()
	if player.is_reloading():
		# Rounds still in the gun stay lit; only the missing slots fill in as the reload progresses.
		var have := player.ammo()
		loaded = have + int(floor(player.reload_progress() * float(mag - have)))
	var c := ammo_icons
	# Drawn on a small design grid, then scaled up and centred in the box above the Shoot button.
	var content_w := 22.0 if w == "pistol" else float(mag) * 15.0 - 3.0 if w == "flintlock" else float(mag) * ((7.0 if w == "shotgun" else 5.0) + 3.0) - 3.0
	if w == "dynamite" or w == "bottle":
		content_w = float(mag) * 13.0 - 3.0
	var origin := Vector2((c.size.x - content_w * AMMO_SCALE) * 0.5, (c.size.y - 22.0 * AMMO_SCALE) * 0.5)
	c.draw_set_transform(origin, 0.0, Vector2(AMMO_SCALE, AMMO_SCALE))
	if w == "bottle":
		# One green bottle per bottle carried.
		for i in mag:
			var x := float(i) * 13.0
			c.draw_rect(Rect2(x, 9, 10, 12), Color("2f6b3c"))  # body
			c.draw_rect(Rect2(x, 9, 10, 12), Color("12301a"), false, 1.0)
			c.draw_rect(Rect2(x + 3, 3, 4, 7), Color("2f6b3c"))  # neck
			c.draw_rect(Rect2(x + 3, 1, 4, 3), Color("8a6034"))  # cork
			c.draw_rect(Rect2(x + 2, 11, 2, 6), Color(1, 1, 1, 0.4))  # glint
		c.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	if w == "dynamite":
		# Sticks standing in a row: red with a paper band and a fuse; an empty slot is a dark outline.
		for i in mag:
			var x := float(i) * 13.0
			var r := Rect2(x, 5, 10, 16)
			if i < loaded:
				c.draw_rect(r, Color("b8321f"))
				c.draw_rect(Rect2(x, 11, 10, 5), Color("d8c08a"))  # paper band
				c.draw_line(Vector2(x + 5, 5), Vector2(x + 7, 1), Color("5a4a2a"), 1.5)  # fuse
				c.draw_circle(Vector2(x + 7, 1), 1.6, Color(1.0, 0.85, 0.35))
			else:
				c.draw_rect(r, Color(0.0, 0.0, 0.0, 0.35))
				c.draw_rect(r, Color(0.6, 0.6, 0.6, 0.5), false, 1.0)
		c.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	if w == "pistol":
		# Revolver cylinder seen end-on: one chamber per round.
		var cen := Vector2(11, 11)
		c.draw_circle(cen, 10.5, Color(0.22, 0.22, 0.26))
		c.draw_arc(cen, 10.5, 0.0, TAU, 24, Color(0.05, 0.05, 0.06), 1.5)
		c.draw_circle(cen, 2.0, Color(0.12, 0.12, 0.14))
		for i in mag:
			var a := -PI * 0.5 + TAU * float(i) / float(mag)
			var p := cen + Vector2(cos(a), sin(a)) * 6.3
			if i < loaded:
				c.draw_circle(p, 2.6, Color("d4a640"))  # brass case head
				c.draw_circle(p, 1.0, Color("8a6a24"))  # primer
			else:
				c.draw_circle(p, 2.6, Color(0.05, 0.05, 0.06))  # empty chamber
		c.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	if w == "flintlock":
		# Round lead balls: dull grey sphere with a soft highlight; an empty slot is a dark ring.
		for i in mag:
			var p := Vector2(float(i) * 15.0 + 6.0, 11.0)
			if i < loaded:
				c.draw_circle(p, 6.0, Color(0.16, 0.17, 0.2))  # dark edge
				c.draw_circle(p, 5.0, Color(0.46, 0.48, 0.53))  # lead
				c.draw_circle(p + Vector2(-1.5, -1.5), 1.8, Color(0.75, 0.77, 0.82))  # highlight
			else:
				c.draw_circle(p, 6.0, Color(0.0, 0.0, 0.0, 0.35))
				c.draw_arc(p, 6.0, 0.0, TAU, 20, Color(0.6, 0.6, 0.6, 0.5), 1.0)
		c.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	# Rifle rounds / shotgun shells standing in a row.
	var shell := w == "shotgun"
	var body := Color("b8322a") if shell else Color("d4a640")
	var tip := Color("d4b050") if shell else Color("b07840")
	var bw := 7.0 if shell else 5.0
	for i in mag:
		var x := float(i) * (bw + 3.0)
		var r := Rect2(x, 3, bw, 16)
		if i < loaded:
			c.draw_rect(Rect2(x, 3 + (0 if shell else 5), bw, 16 - (0 if shell else 5)), body)
			if shell:
				c.draw_rect(Rect2(x, 15, bw, 4), tip)  # brass base
			else:
				c.draw_colored_polygon(PackedVector2Array([Vector2(x, 8), Vector2(x + bw, 8), Vector2(x + bw * 0.5, 2)]), tip)  # bullet
		else:
			c.draw_rect(r, Color(0.0, 0.0, 0.0, 0.35))
			c.draw_rect(r, Color(0.6, 0.6, 0.6, 0.5), false, 1.0)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


## Where the player lands after kicking `door` in: through the doorway to the far side.
func _kick_dest(door: OpeningNode) -> Vector2:
	var far_side := door.to_global(-door.to_local(player.global_position))
	return door.approach_point(far_side, KICK_ENTER_DIST)


## Spot `gap` px past the door's wall face, on the far side from the player.
func _inside_point(door: OpeningNode, gap: float) -> Vector2:
	return door.approach_point(door.to_global(-door.to_local(player.global_position)), gap)


## True when there is room behind the door for the player to step in: the landing spot and the
## space just inside the doorway are clear of walls, solid props and water.
func _can_enter(door: OpeningNode) -> bool:
	var space := player.get_world_2d().direct_space_state
	var shape := CircleShape2D.new()
	shape.radius = 11.0  # a little over the player's 10 px body
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.collision_mask = player.collision_mask
	q.exclude = [player.get_rid()]
	# Sample the space behind the door: inside the doorway, the landing spot, and out to KICK_ROOM.
	for gap in [20.0, KICK_ENTER_DIST, (KICK_ENTER_DIST + KICK_ROOM) * 0.5, KICK_ROOM]:
		var p := _inside_point(door, gap)
		q.transform = Transform2D(0.0, p)
		if not space.intersect_shape(q, 1).is_empty() or player._in_water(p):
			return false
	return true


## E opens/closes the nearest door, K kicks a closed one open (only when there is room to step in).
## `only` limits the action: "open" never closes, "close" never opens.
func _use_door(kick: bool, only: String = "") -> void:
	# Open (or E) on a targeted crate the player is standing next to opens it.
	var crate := _reachable_container()
	if not kick and only != "close" and crate != null:
		if crate.opened:
			_flash_message("Already opened")
			return
		if crate.locked:
			if player.keys <= 0:
				_flash_message("Locked - find a key")
				return
			player.keys -= 1
			crate.unlock()  # the key is used up; the "Found" message below follows
		var found := crate.open_container(player.global_position)
		if found == "water":
			_flash_message("The %s is full of water" % crate.label().to_lower())
		else:
			_flash_message("Found: %s" % MapData.NPC_LOOT.get(found, found) if found != "none" else "The %s is empty" % crate.label().to_lower())
		return
	var door := _active_door()  # a selected door the player walked up to beats the nearest one
	if door == null:
		return
	if door.is_open:
		if kick or only == "open" or door.blocks_point(player.position):
			return  # can't close a door on yourself
		door.close()
	else:
		if only == "close":
			return
		if door.locked:
			if kick:
				_flash_message("The door is locked")
				return
			if player.keys <= 0:
				_flash_message("Locked - find a key (or use dynamite)")
				return
			player.keys -= 1
			door.unlock()  # the key is used up; the door opens below
			_flash_message("Unlocked the door")
		if kick and door.kind == "door" and not _can_enter(door):
			_flash_message("No room to burst in here")
			return
		door.open(player.position, kick)
		if kick and door.is_open:  # (windows don't open, so there is nothing to burst through)
			# Burst in: step through the doorway to the far side at the same time.
			player.slide_to(_kick_dest(door))
			player.draw_weapon()  # bursting in: the gun comes out
			_ambush_from_kick(door)
	var reach := door.width + 24.0
	player.refresh_nav(Rect2(door.position - Vector2(reach, reach), Vector2(reach, reach) * 2.0))


func _ready() -> void:
	MapData.ensure_loaded()
	var data := MapData.working

	renderer = MapRenderer.new()
	renderer.physics_enabled = true
	add_child(renderer)
	var start_level := clampi(int(data.get("spawn_level", MapData.LEVEL_GROUND)), MapData.LEVEL_BASEMENT, MapData.LEVEL_UPPER)
	renderer.current_level = start_level
	renderer.build(data)
	_bounty_total = get_tree().get_nodes_in_group("bounty").size()
	for p in data["polygons"]:
		if str(p["type"]) == "destination" and (p["points"] as PackedVector2Array).size() >= 3:
			_destinations.append(p)

	player = Player.new()
	player.map_size = data["size"]
	player.position = data["spawn"]
	player.level = start_level
	add_child(player)

	var vulture := VultureShadow.new()
	vulture.map_size = data["size"]
	vulture.renderer = renderer
	add_child(vulture)

	var layer := CanvasLayer.new()
	add_child(layer)
	_level_fade = TextureRect.new()  # snapshot of the old floor, cross-faded away on the stairs (under the HUD)
	_level_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_level_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_level_fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_level_fade.stretch_mode = TextureRect.STRETCH_SCALE
	_level_fade.visible = false
	layer.add_child(_level_fade)
	door_prompt = Label.new()
	door_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	door_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	door_prompt.offset_top = -60
	door_prompt.add_theme_font_size_override("font_size", 18)
	door_prompt.add_theme_color_override("font_shadow_color", Color.BLACK)
	door_prompt.add_theme_constant_override("shadow_offset_x", 1)
	door_prompt.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(door_prompt)
	message_label = Label.new()
	message_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	message_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	message_label.offset_top = -100
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 20)
	message_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	message_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	message_label.add_theme_constant_override("shadow_offset_x", 1)
	message_label.add_theme_constant_override("shadow_offset_y", 1)
	message_label.modulate.a = 0.0
	layer.add_child(message_label)
	combat = Combat.new()
	combat.player = player
	add_child(combat)
	combat.message.connect(_flash_message)
	player.notice.connect(_flash_message)
	player.respawned.connect(func() -> void:
		# Knocked out: if the saved Away Point is on another floor, switch to it.
		if player.respawn_level >= 0 and player.respawn_level != renderer.current_level:
			_set_level(player.respawn_level))
	player.weapon_picked.connect(func(key: String) -> void:
		if Weapons.is_ranged(key):
			_flash_message("Picked up: %s" % Weapons.label(key)))
	combat.changed.connect(_refresh_combat_panel)
	_build_combat_panel(layer)
	_build_combat_cards(layer)
	_build_hand(layer)
	_build_hat_picker(layer)
	_minimap = Minimap.create(data)  # overview map, top-right
	(_minimap as Minimap).set_level(start_level)
	layer.add_child(_minimap)
	_build_weapon_bar(layer)
	_build_action_bar(layer)
	_build_health_bar(layer)
	_build_joystick(layer)
	_reload_frame = Control.new()
	_reload_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reload_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_frame.visible = false
	_reload_frame.draw.connect(func() -> void:
		_reload_frame.draw_rect(Rect2(Vector2.ZERO, _reload_frame.size).grow(-4.0), Color(1.0, 0.82, 0.2, 0.9), false, 8.0))
	_reload_frame.resized.connect(_reload_frame.queue_redraw)
	layer.add_child(_reload_frame)
	if not _destinations.is_empty():
		var arrow := DestinationArrow.new()  # points at the nearest destination from the screen border
		arrow.player = player
		for d in _destinations:
			var box := Rect2((d["points"] as PackedVector2Array)[0], Vector2.ZERO)
			for pt in d["points"]:
				box = box.expand(pt)
			arrow.targets.append(box.get_center())
		layer.add_child(arrow)  # added last so it draws above the minimap and other HUD
		var goal_coins := 0
		for d in _destinations:
			goal_coins = maxi(goal_coins, int(d.get("coins", 0)))
		_flash_message("Objective: reach the destination" + (" with %d coins" % goal_coins if goal_coins > 0 else ""))


## On-screen joystick at the bottom left; its push drives player.joystick (same as the arrow keys).
func _build_joystick(layer: CanvasLayer) -> void:
	stick = TouchStick.new()
	stick.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	var x := STICK_MARGIN_X + 50.0  # nudged right of the Shoot button's mirrored margin
	stick.offset_left = x
	stick.offset_bottom = -STICK_MARGIN_Y
	stick.offset_top = -STICK_MARGIN_Y - stick.custom_minimum_size.y
	stick.offset_right = x + stick.custom_minimum_size.x
	layer.add_child(stick)


## Inventory button at the top right, showing the equipped weapon (fists at the start).
## Clicking it (or pressing I) opens the inventory, which pauses the game.
func _build_weapon_bar(layer: CanvasLayer) -> void:
	var panel := PanelContainer.new()
	layer.add_child(panel)
	# Icon-only Inventory / Skill Tree / Projectile buttons in a row, with Start combat / Untarget
	# stacked under them (those are added in _build_action_bar).
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)
	_top_col = VBoxContainer.new()
	_top_col.add_theme_constant_override("separation", 4)
	weapon_btn = Button.new()
	weapon_btn.focus_mode = Control.FOCUS_NONE  # keep keys for walking / shooting
	weapon_btn.custom_minimum_size = Vector2(HUD_ICON_BTN, HUD_ICON_BTN)
	weapon_btn.tooltip_text = "Inventory (I)"
	weapon_btn.pressed.connect(_open_inventory)
	row.add_child(weapon_btn)
	row.add_child(_build_skill_tree_button())
	row.add_child(_build_projectile_button(layer))
	col.add_child(_top_col)
	weapon_icon = Control.new()
	weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	weapon_icon.draw.connect(func() -> void:
		_draw_satchel(weapon_icon, weapon_icon.size * 0.5, weapon_icon.size.x * 0.68))
	weapon_btn.add_child(weapon_icon)
	# Top-right, under the minimap (right edges lined up).
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_END
	var map_right := _minimap.offset_right if _minimap != null else -12.0
	var map_bottom := _minimap.offset_bottom if _minimap != null else 172.0
	panel.offset_right = map_right
	panel.offset_top = map_bottom + 8.0


## Debug: button beside the weapon button showing the chosen projectile look (see ProjectileFx).
## Clicking it drops down a grid with an animated sample of every style; all are selectable.
func _build_projectile_button(layer: CanvasLayer) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(HUD_ICON_BTN, HUD_ICON_BTN)
	btn.tooltip_text = "Projectile look (debug: all unlocked)"
	var icon := _projectile_icon(func() -> String: return Player.projectile_fx, 9.0, false)
	btn.add_child(icon)

	var popup := PopupPanel.new()
	layer.add_child(popup)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	popup.add_child(grid)
	var ids: Array[String] = [""]
	for s: Dictionary in ProjectileFx.STYLES:
		ids.append(str(s["id"]))
	for id in ids:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(56, 56)
		b.tooltip_text = ProjectileFx.label(id)
		b.add_child(_projectile_icon(func() -> String: return id, 9.0, false))
		b.pressed.connect(func() -> void:
			Player.projectile_fx = id
			popup.hide())
		grid.add_child(b)
	btn.pressed.connect(func() -> void:
		popup.popup_on_parent(Rect2i(Vector2i(btn.global_position) + Vector2i(0, int(btn.size.y) + 4), Vector2i.ZERO)))
	return btn


## A control that draws the sample orb of the style `id_of` returns (the plain bullet for "").
## It redraws on a short timer so the orb animates; `label` also prints a "Projectile" caption.
func _projectile_icon(id_of: Callable, radius: float, label: bool) -> Control:
	var icon := Control.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.draw.connect(func() -> void:
		var id: String = id_of.call()
		var c := icon.size * 0.5 - Vector2(0, 6 if label else 0)
		icon.draw_rect(Rect2(c - Vector2(radius, radius) * 1.8, Vector2(radius, radius) * 3.6), Color(0.05, 0.06, 0.1, 0.8))
		if id == "":
			icon.draw_circle(c, radius * 0.4, Color(1.0, 0.95, 0.8))  # the plain bullet
			icon.draw_arc(c, radius * 0.8, 0.0, TAU, 20, Color(1.0, 0.7, 0.25, 0.7), 2.0)
		else:
			ProjectileFx.draw(icon, id, c, radius, Time.get_ticks_msec() / 1000.0)
		if label:
			icon.draw_string(ThemeDB.fallback_font, Vector2(0, icon.size.y - 6), "Projectile",
					HORIZONTAL_ALIGNMENT_CENTER, icon.size.x, 11, Color(1, 1, 1, 0.9)))
	var timer := Timer.new()
	timer.wait_time = 0.04
	timer.autostart = true
	timer.timeout.connect(icon.queue_redraw)
	icon.add_child(timer)
	return icon


## A kicked-in door surprises the hostile NPCs inside the building it belongs to (the roof the
## door sits on or beside). If there are any, combat starts at once with them caught off guard.
func _ambush_from_kick(door: OpeningNode) -> void:
	if combat == null or combat.active:
		return
	var surprised: Array = []
	for roof in MapData.working.get("roofs", []):
		var pts: PackedVector2Array = roof["points"]
		if pts.size() < 3 or MapData.level_of(roof) != door.level or not _door_on_roof(door.global_position, pts):
			continue
		for n in get_tree().get_nodes_in_group("npcs"):
			var npc := n as NpcNode
			if npc != null and npc.hp > 0 and npc.level == door.level and npc.disposition == "hostile" and not surprised.has(npc) \
					and Geometry2D.is_point_in_polygon(npc.global_position, pts):
				surprised.append(npc)
	if surprised.is_empty():
		return
	if Combat.turn_based:
		combat.start_ambush(surprised)
	else:
		for npc in surprised:
			if not npc is AnimalNode:
				(npc as NpcNode).daze()  # real-time: stunned for 2 seconds


## True when `p` is inside the roof outline or within a door's thickness of its edge.
func _door_on_roof(p: Vector2, pts: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(p, pts):
		return true
	for i in pts.size():
		var closest := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()])
		if closest.distance_to(p) <= 32.0:
			return true
	return false


## Skill Tree button beside the Inventory button: a little branching tree. Opens the Skill Tree (T).
func _build_skill_tree_button() -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE  # keep keys for walking / shooting
	btn.custom_minimum_size = Vector2(HUD_ICON_BTN, HUD_ICON_BTN)
	btn.tooltip_text = "Skill Tree (T)"
	btn.pressed.connect(_open_skill_tree)
	var icon := Control.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.draw.connect(func() -> void:
		var c := icon.size * 0.5
		var u := icon.size.x / 96.0  # artwork was drawn for a 96 px button
		var line := Color(1, 1, 1, 0.55)
		var root := c + Vector2(-26, 0) * u
		var mid: Array[Vector2] = [c + Vector2(0, -20) * u, c, c + Vector2(0, 20) * u]
		var tips: Array[Vector2] = [c + Vector2(26, -20) * u, c + Vector2(26, 0) * u, c + Vector2(26, 20) * u]
		var cols: Array[Color] = [Color(0.5, 0.85, 0.5), Color(0.85, 0.3, 0.25), Color(0.35, 0.65, 0.9)]
		for i in 3:
			icon.draw_line(root, mid[i], line, maxf(2.0 * u, 1.5), true)
			icon.draw_line(mid[i], tips[i], line, maxf(2.0 * u, 1.5), true)
		icon.draw_circle(root, 8.0 * u, Color(1.0, 0.82, 0.3))
		for i in 3:
			icon.draw_circle(mid[i], 6.0 * u, cols[i])
			icon.draw_circle(tips[i], 6.0 * u, Color(cols[i], 0.6)))
	btn.add_child(icon)
	return btn


## Opens the Skill Tree (weapon types first, then a type's full tree) and pauses the game.
func _open_skill_tree() -> void:
	if _game_over or _inventory != null or _hand_popup != null or _skill_tree != null:
		return
	player.fire_held = false
	_skill_tree = SkillTreeMenuScript.show_for(self)
	_skill_tree.closed.connect(func() -> void:
		_skill_tree = null
		if not _game_over:
			get_tree().paused = false)
	get_tree().paused = true


## Opens the radial weapon picker over the game and pauses everything until it is closed.
func _open_inventory() -> void:
	if _game_over or _inventory != null or _hand_popup != null or _skill_tree != null:
		return
	player.fire_held = false
	_inventory = InventoryPopup.show_for(self, player)
	_inventory.closed.connect(func() -> void:
		_inventory = null
		if not _game_over:
			get_tree().paused = false)
	get_tree().paused = true


## A leather satchel (tan flap, rust body, two buckled straps, metal handle), `w` px wide,
## drawn centred on `c`. Used as the Inventory button picture.
func _draw_satchel(ci: Control, c: Vector2, w: float) -> void:
	var u := w / 62.0
	var ink := Color(0.12, 0.07, 0.04)
	var body := Color(0.66, 0.34, 0.2)
	var body_dark := Color(0.5, 0.24, 0.14)
	var flap := Color(0.82, 0.62, 0.4)
	var strap := Color(0.62, 0.27, 0.16)
	var metal := Color(0.62, 0.64, 0.66)
	var P := func(x: float, y: float) -> Vector2: return c + Vector2(x, y) * u
	# Shoulder strap loop on the left.
	ci.draw_polyline(PackedVector2Array([P.call(-27, -6), P.call(-33, 6), P.call(-30, 18), P.call(-24, 20)]), ink, 5.0 * u)
	ci.draw_polyline(PackedVector2Array([P.call(-27, -6), P.call(-33, 6), P.call(-30, 18), P.call(-24, 20)]), strap, 3.0 * u)
	# Carry handle.
	ci.draw_arc(P.call(0, -14), 11.0 * u, PI * 1.08, PI * 1.92, 14, ink, 5.0 * u)
	ci.draw_arc(P.call(0, -14), 11.0 * u, PI * 1.08, PI * 1.92, 14, metal, 2.6 * u)
	# Body with the two front pockets.
	var body_pts := PackedVector2Array([P.call(-28, 2), P.call(28, 2), P.call(29, 22), P.call(24, 25), P.call(-24, 25), P.call(-29, 22)])
	ci.draw_colored_polygon(body_pts, body)
	ci.draw_colored_polygon(PackedVector2Array([P.call(-27, 12), P.call(-4, 12), P.call(-4, 25), P.call(-24, 25), P.call(-28, 22)]), body_dark)
	ci.draw_colored_polygon(PackedVector2Array([P.call(4, 12), P.call(27, 12), P.call(29, 22), P.call(24, 25), P.call(4, 25)]), body_dark)
	ci.draw_polyline(PackedVector2Array([P.call(-28, 2), P.call(-29, 22), P.call(-24, 25), P.call(24, 25), P.call(29, 22), P.call(28, 2)]), ink, 1.8 * u)
	# Flap.
	var flap_pts := PackedVector2Array([P.call(-30, -10), P.call(26, -14), P.call(30, -6), P.call(28, 10), P.call(-26, 14), P.call(-31, 4)])
	ci.draw_colored_polygon(flap_pts, flap)
	ci.draw_colored_polygon(PackedVector2Array([P.call(-10, 0), P.call(28, -4), P.call(28, 10), P.call(-26, 14), P.call(-31, 4)]), Color(0.74, 0.5, 0.3, 0.55))
	flap_pts.append(flap_pts[0])
	ci.draw_polyline(flap_pts, ink, 1.8 * u)
	# Straps over the flap, each with a buckle.
	for sx in [-15.0, 17.0]:
		var sp := PackedVector2Array([P.call(sx - 4, -12), P.call(sx + 4, -13), P.call(sx + 4, 22), P.call(sx - 4, 23)])
		ci.draw_colored_polygon(sp, strap)
		sp.append(sp[0])
		ci.draw_polyline(sp, ink, 1.4 * u)
		var b := Rect2(P.call(sx - 6, 10), Vector2(12, 8) * u)
		ci.draw_rect(b, metal, false, 2.2 * u)
		ci.draw_rect(Rect2(P.call(sx - 3, 12), Vector2(6, 3) * u), ink, false, 1.0 * u)
	# Clasp stud on the flap.
	ci.draw_circle(P.call(2, -4), 3.0 * u, metal)
	ci.draw_arc(P.call(2, -4), 3.0 * u, 0.0, TAU, 12, ink, 1.2 * u)


## A quick slot button (or its 2 / 3 key): throws the slot's item at the target (else straight
## ahead), or swaps a gun into the main slot. An empty slot does nothing.
func _on_quick_pressed(i: int) -> void:
	if _game_over or get_tree().paused:
		return
	if player.quick_item(i) == "":
		return  # empty slots do nothing
	var aim: Vector2 = player.target.global_position if is_instance_valid(player.target) else player.global_position + player.facing * 100.0
	player.quick_use(i, aim)


## A gun was picked up off the ground: pause and show its stats until the player continues.
func _show_new_weapon(key: String) -> void:
	if _game_over or not Weapons.is_ranged(key):
		return
	get_tree().paused = true
	NewWeaponPopup.show_for(self, key).closed.connect(func() -> void:
		if not _game_over:
			get_tree().paused = false)


## Win: every bounty NPC on the map is dead. A map without bounties is won once no hostile NPC
## is left alive (after at least one hostile has been seen, so a peaceful map never "ends").
func _check_game_over() -> void:
	if _game_over:
		return
	var won := false
	var why := ""
	if not _destinations.is_empty():
		# The map has a destination: walking into one (with its requirements met) is the only way to win.
		_check_destinations()
		return
	if _bounty_total > 0:
		won = get_tree().get_nodes_in_group("bounty").is_empty()
		why = "Every bounty has been collected." if _bounty_total > 1 else "The bounty has been collected."
	else:
		var hostiles := 0
		for n in get_tree().get_nodes_in_group("npcs"):
			# Animals (AnimalNode extends NpcNode) don't count: wildlife doesn't block the win.
			if n is NpcNode and not (n is AnimalNode) and (n as NpcNode).disposition == "hostile" and (n as NpcNode).hp > 0:
				hostiles += 1
		if hostiles > 0:
			_saw_hostile = true
		won = _saw_hostile and hostiles == 0
		why = "All hostiles have been defeated."
	if won:
		_show_game_over(why)


## Destination areas (polygons of type "destination"): finishing needs the player inside one while
## the purse holds its coins and, if it asks for that, every bounty is dead. Otherwise a short
## message says what is missing (at most every 2.5 seconds, so standing inside doesn't spam it).
func _check_destinations() -> void:
	var inside: Dictionary = {}
	for d in _destinations:
		if Geometry2D.is_point_in_polygon(player.global_position, d["points"]):
			inside = d
			var need_coins := int(d.get("coins", 0))
			var bounties_left := get_tree().get_nodes_in_group("bounty").size() if bool(d.get("bounties", false)) else 0
			if player.gold >= need_coins and bounties_left == 0:
				_win_title = "MAP COMPLETE"
				_show_game_over("You reached the destination." if need_coins <= 0 else "You reached the destination with %d coins." % player.gold)
				return
	if inside.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now < _dest_hint_until:
		return
	_dest_hint_until = now + 2500
	var missing: Array = []
	if player.gold < int(inside.get("coins", 0)):
		missing.append("%d more coins" % (int(inside["coins"]) - player.gold))
	var left := get_tree().get_nodes_in_group("bounty").size()
	if bool(inside.get("bounties", false)) and left > 0:
		missing.append("%d bount%s to collect" % [left, "y" if left == 1 else "ies"])
	_flash_message("Can't leave yet: need " + " and ".join(missing))


func _show_game_over(why: String) -> void:
	_game_over = true
	# Started from a location on the country map: finishing it unlocks the next one.
	var from_country := CountryMap.pending_id >= 0
	if from_country:
		CountryMap.mark_complete(CountryMap.pending_id)
	if combat != null:
		combat.end_combat("")
	var layer := CanvasLayer.new()
	layer.layer = 10
	layer.process_mode = Node.PROCESS_MODE_ALWAYS  # stays clickable while the game is paused
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.11, 0.07, 0.97)
	style.border_color = Color(0.85, 0.65, 0.25)
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := Label.new()
	title.text = _win_title if _win_title != "" else ("BOUNTY COLLECTED" if _bounty_total > 0 else "VICTORY")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	box.add_child(title)
	var info := Label.new()
	info.text = why
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var again := Button.new()
	again.text = "Play again"
	again.custom_minimum_size = Vector2(130, 40)
	again.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene())
	row.add_child(again)
	var back := Button.new()
	back.text = "Back to map" if from_country else "Back to editor"
	back.custom_minimum_size = Vector2(130, 40)
	back.pressed.connect(func() -> void:
		get_tree().paused = false
		if from_country:
			CountryMap.open_map_screen = true
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
		else:
			LoadingSpinner.change_scene(self, "res://scenes/map_editor.tscn", "Opening map editor..."))
	row.add_child(back)
	get_tree().paused = true  # the world stops; only the buttons above still work


## Turn order panel (left side), shown only during turn-based combat: round number, everyone's
## d20 initiative roll in turn order with the current turn marked, what you have left this turn,
## and an End turn button.
func _build_combat_panel(layer: CanvasLayer) -> void:
	# Red frame around the whole screen while turn-based combat is on.
	combat_border = Panel.new()
	combat_border.set_anchors_preset(Control.PRESET_FULL_RECT)
	combat_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_border.visible = false
	var border_style := StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0)
	border_style.set_border_width_all(6)
	border_style.border_color = Color(0.85, 0.15, 0.12, 0.85)
	combat_border.add_theme_stylebox_override("panel", border_style)
	layer.add_child(combat_border)

	combat_panel = PanelContainer.new()
	combat_panel.visible = false
	# Left edge, below the HP / ammo / target lines.
	combat_panel.position = Vector2(12, 146)
	# Compact: half the size of the first version (small fonts, tight margins).
	combat_panel.custom_minimum_size.x = 120
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.08, 0.08, 0.88)
	style.border_color = Color(0.85, 0.3, 0.25)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(4)
	combat_panel.add_theme_stylebox_override("panel", style)
	layer.add_child(combat_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	combat_panel.add_child(box)
	combat_title = Label.new()
	combat_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	combat_title.add_theme_font_size_override("font_size", COMBAT_FONT)
	combat_title.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	box.add_child(combat_title)
	var sub := Label.new()
	sub.text = "Initiative (d20)"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", COMBAT_FONT - 2)
	sub.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	box.add_child(sub)
	combat_list = VBoxContainer.new()
	combat_list.add_theme_constant_override("separation", 0)
	box.add_child(combat_list)
	combat_status = Label.new()
	combat_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	combat_status.add_theme_font_size_override("font_size", COMBAT_FONT)
	box.add_child(combat_status)
	end_turn_btn = Button.new()
	end_turn_btn.text = "End turn"
	end_turn_btn.focus_mode = Control.FOCUS_NONE
	end_turn_btn.add_theme_font_size_override("font_size", COMBAT_FONT)
	end_turn_btn.custom_minimum_size = Vector2(0, 20)
	end_turn_btn.pressed.connect(func() -> void: combat.end_player_turn())
	box.add_child(end_turn_btn)


## Three special-action cards at the bottom centre, half tucked below the screen edge; hover to
## lift one fully and read it, click to play it. Shown only during combat.
func _build_combat_cards(layer: CanvasLayer) -> void:
	card_row = Control.new()
	card_row.visible = false
	card_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := COMBAT_CARDS.size() * ActionCard.SIZE.x + (COMBAT_CARDS.size() - 1) * CARD_GAP
	card_row.anchor_left = 0.5
	card_row.anchor_right = 0.5
	card_row.anchor_top = 1.0
	card_row.anchor_bottom = 1.0
	card_row.offset_left = -w * 0.5
	card_row.offset_right = w * 0.5
	layer.add_child(card_row)
	for i in COMBAT_CARDS.size():
		var d: Dictionary = COMBAT_CARDS[i]
		var card := ActionCard.new()
		card.kind = d["kind"]
		card.title = d["title"]
		card.desc = d["desc"]
		card.accent = d["accent"]
		card.rest_y = -ActionCard.SIZE.y * 0.5  # top half on screen, bottom half hidden
		card.position = Vector2(i * (ActionCard.SIZE.x + CARD_GAP), card.rest_y)
		card.played.connect(_on_card_played)
		card_row.add_child(card)
		cards.append(card)


## The player's hand: cards earned with XP (one per 5 XP, see hand_cards.gd), shown along the bottom
## of the screen just left of the combat cards, as a face-down deck. Click it to open the hand.
func _build_hand(layer: CanvasLayer) -> void:
	deck = DeckPile.new()
	deck.rest_y = -DeckPile.SIZE.y * 0.6  # 60% of the deck shows, the rest is below the screen edge
	# With the combat cards hidden the deck sits in the middle; otherwise just left of them.
	var combat_w := (COMBAT_CARDS.size() * ActionCard.SIZE.x + (COMBAT_CARDS.size() - 1) * CARD_GAP) if SHOW_COMBAT_CARDS else -(CARD_GAP * 4.0 + ActionCard.SIZE.x)
	# The deck moves by `position` (hover lift), so it sits in a zero-size holder anchored to the
	# bottom centre, like the combat card row, instead of being anchored itself.
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.anchor_left = 0.5
	holder.anchor_right = 0.5
	holder.anchor_top = 1.0
	holder.anchor_bottom = 1.0
	holder.visible = SHOW_HAND
	layer.add_child(holder)
	deck.position = Vector2(-combat_w * 0.5 - CARD_GAP * 2.0 - DeckPile.SIZE.x, deck.rest_y)
	deck.tooltip_text = "Your cards (1 per 5 XP). Click to open."
	deck.pressed.connect(_open_hand)
	holder.add_child(deck)
	deck.set_count(player.hand.size())
	player.hand_changed.connect(func() -> void: deck.set_count(player.hand.size()))
	player.card_drawn.connect(func(kind: String) -> void:
		if SHOW_HAND:
			_flash_message("New card drawn! (%d in your deck)" % player.hand.size()))


## A round, initially hidden combat button (Skip turn / End combat), styled like the door buttons.
func _round_combat_button(text: String, font_col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", font_col)
	b.add_theme_color_override("font_disabled_color", Color(font_col, 0.4))
	for st in ["normal", "hover", "pressed", "disabled"]:
		var fill := Color(0.18, 0.14, 0.08, 0.7) if st != "pressed" else Color(0.5, 0.38, 0.15, 0.85)
		if st == "disabled":
			fill = Color(0.1, 0.1, 0.1, 0.45)
		b.add_theme_stylebox_override(st, _round_style(fill, DOOR_BTN / 2.0, Color(0.9, 0.78, 0.4, 0.85 if st != "disabled" else 0.35)))
	b.visible = false  # shown in combat by _process
	return b


## Draws quick slot `i` (0 = slot 2, 1 = slot 3) on its round button: the item, its count or reload
## progress, and the slot number. An empty slot shows a faint plus.
func _draw_quick_icon(ic: Control, i: int) -> void:
	var f := ThemeDB.fallback_font
	var c := ic.size * 0.5
	var key: String = player.quick_item(i)
	var dim := 1.0
	if key == "":
		ic.draw_string(f, Vector2(0, c.y + 9.0), "+", HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 28, Color(1, 1, 1, 0.3))
	else:
		var qb: Button = quick_btns[i]
		dim = 0.4 if qb.disabled else 1.0
		var ready_frac := 1.0
		if Weapons.RANGED[key]["shot"] == "thrown" and key != "bottle" and key != "dynamite":
			var total := float(Weapons.RANGED[key]["reload"]) * WeaponUpgrades.reload_mul(player.upgrades, key)
			ready_frac = 1.0 - clampf(player.quick_cooldown(key) / maxf(total, 0.01), 0.0, 1.0)
		Weapons.draw_icon_at(ic, key, c + Vector2(0, -3), 36.0)
		if dim < 1.0:
			ic.draw_circle(c, DOOR_BTN * 0.5 - 4.0, Color(0, 0, 0, 0.35))  # greyed out while not usable
		if ready_frac < 1.0:
			ic.draw_arc(c, DOOR_BTN * 0.5 - 5.0, -PI * 0.5, -PI * 0.5 + TAU * ready_frac, 32, Color(1.0, 0.82, 0.3), 3.0)  # reload progress
		if key == "bottle":
			ic.draw_string(f, Vector2(0, ic.size.y - 9.0), "x%d" % player.bottles, HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 13, Color(1, 1, 1, 0.95))
		elif key == "dynamite":
			ic.draw_string(f, Vector2(0, ic.size.y - 9.0), "x%d" % player.sticks, HORIZONTAL_ALIGNMENT_CENTER, ic.size.x, 13, Color(1, 1, 1, 0.95))
	ic.draw_string(f, Vector2(ic.size.x * 0.5 - 4.0, 16.0), str(i + 2), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.82, 0.3, 0.9))


## Puts a round button on the circle around the Shoot button, at `angle` degrees (0 = right, 90 = down).
func _place_round_button(b: Button, angle: float, shoot_c: Vector2, ring: float = -1.0) -> void:
	var centre: Vector2 = shoot_c + Vector2.from_angle(deg_to_rad(angle)) * (ring if ring > 0.0 else 70.0 + DOOR_BTN * 0.5 + 8.0)
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.anchor_top = 1.0
	b.anchor_bottom = 1.0
	b.offset_left = centre.x - DOOR_BTN * 0.5
	b.offset_right = centre.x + DOOR_BTN * 0.5
	b.offset_top = centre.y - DOOR_BTN * 0.5
	b.offset_bottom = centre.y + DOOR_BTN * 0.5


## Opens the deck: the cards turn face up over the paused game until it is closed.
func _open_hand() -> void:
	if _game_over or _inventory != null or _hand_popup != null or _skill_tree != null or player.hand.is_empty():
		return
	player.fire_held = false
	_hand_popup = HandPopup.new()
	add_child(_hand_popup)
	_hand_popup.setup(player)
	_hand_popup.closed.connect(func() -> void:
		_hand_popup = null
		if not _game_over:
			get_tree().paused = false)
	get_tree().paused = true


func _on_card_played(kind: String) -> void:
	if not player.play_card(kind):
		return
	_last_card = kind
	for d in COMBAT_CARDS:
		if d["kind"] == kind:
			_flash_message("%s!" % d["title"])


## Per frame: show the cards in combat, grey out those that can't be played right now, and lift
## the door prompt / messages above them.
func _update_combat_cards() -> void:
	if card_row == null:
		return
	var on := combat != null and combat.active
	var cards_shown := on and SHOW_COMBAT_CARDS
	card_row.visible = cards_shown
	if combat_border != null:
		combat_border.visible = on
	door_prompt.offset_top = -60.0 - (90.0 if cards_shown else 0.0)
	message_label.offset_top = -100.0 - (90.0 if cards_shown else 0.0)
	if not on:
		return
	if not player.card_played:
		_last_card = ""
	for c in cards:
		var card: ActionCard = c
		card.set_state(player.can_play_card(card.kind), player.card_played and card.kind == _last_card)


func _refresh_combat_panel() -> void:
	if combat_panel == null:
		return
	combat_panel.visible = combat.active
	if not combat.active:
		return
	combat_title.text = "COMBAT - Round %d" % combat.round_num
	for c in combat_list.get_children():
		combat_list.remove_child(c)
		c.queue_free()
	for i in combat.order.size():
		var e: Dictionary = combat.order[i]
		var current: bool = i == combat.turn
		var row := Label.new()
		var who := str(e["name"])
		var node = e["node"]  # untyped: may be an NPC freed this frame
		if not is_instance_valid(node):
			continue
		if node is NpcNode:
			who += "  (HP %d)" % (node as NpcNode).hp
		elif node == player:
			who += "  (HP %d)" % player.hp
		row.text = "%s %2d   %s" % [">" if current else "  ", int(e["roll"]), who]
		var col := Color(0.6, 0.85, 1.0) if node == player else Color(1.0, 0.6, 0.55)
		if current:
			col = Color(1.0, 0.88, 0.35)
		row.add_theme_color_override("font_color", col)
		row.add_theme_font_size_override("font_size", COMBAT_FONT)
		combat_list.add_child(row)
	_update_combat_status()


## Per-frame part of the panel: what the player still has this turn.
func _update_combat_status() -> void:
	if combat_status == null or combat == null or not combat.active:
		return
	_hp_refresh -= get_process_delta_time()
	if _hp_refresh <= 0.0:
		_hp_refresh = 0.3
		_refresh_combat_panel()  # keeps the HP figures in the list current
		return
	if combat.is_player_turn():
		var act := "action used"
		if player.action_left:
			act = "action ready" if player.extra_actions == 0 else "%d actions ready" % (player.extra_actions + 1)
		if player.is_running():
			combat_status.text = "Your turn\nrunning..."
		else:
			combat_status.text = "Your turn\n%s%s" % ["" if player.has_spots() else "no cover in reach, ", act]
		end_turn_btn.disabled = false
	else:
		combat_status.text = "%s's turn..." % combat.current_name()
		end_turn_btn.disabled = true


## Open / Kick / Close buttons at the bottom right, left of the weapon column.
func _build_action_bar(layer: CanvasLayer) -> void:
	var panel := PanelContainer.new()
	layer.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	_action_panel = panel
	# Open / Kick / Close: round buttons fanned out to the left of the Shoot circle.
	# [label, kick?, only, angle in degrees (0 = right, 90 = down)]
	var defs := [["Open", false, "open", 210.0], ["Kick", true, "", 165.0], ["Eat", false, "", 235.0, 160.0], ["Pickup", false, "", 90.0], ["Climb", false, "", 187.0]]
	var shoot_c := Vector2(-(STICK_MARGIN_X + 80.0), -(STICK_MARGIN_Y + 80.0))  # Shoot circle centre, from the bottom-right corner
	for d in defs:
		var b := Button.new()
		b.text = d[0]
		b.focus_mode = Control.FOCUS_NONE  # keep keys for walking / shooting
		b.add_theme_font_size_override("font_size", 15)
		for st in ["normal", "hover", "pressed", "disabled"]:
			var fill := Color(0.18, 0.14, 0.08, 0.7) if st != "pressed" else Color(0.5, 0.38, 0.15, 0.85)
			b.add_theme_stylebox_override(st, _round_style(fill, DOOR_BTN / 2.0, Color(0.9, 0.78, 0.4, 0.85)))
		if d[0] == "Eat":
			b.pressed.connect(func() -> void: player.eat())
			b.tooltip_text = "Eat food: heal 25 HP"
		elif d[0] == "Climb":
			b.pressed.connect(_climb)
			b.tooltip_text = "Climb through the broken window"
		elif d[0] == "Pickup":
			b.pressed.connect(func() -> void: player.pick_up_nearest())
			b.tooltip_text = "Pick up the bottle or weapon"
		else:
			b.pressed.connect(_use_door.bind(d[1], d[2]))
		b.visible = false  # shown by _update_door_buttons() when a matching door is near (Eat: when carrying food)
		layer.add_child(b)
		var ring: float = float(d[4]) if d.size() > 4 else 70.0 + DOOR_BTN * 0.5 + 8.0
		var centre: Vector2 = shoot_c + Vector2.from_angle(deg_to_rad(float(d[3]))) * ring
		b.anchor_left = 1.0
		b.anchor_right = 1.0
		b.anchor_top = 1.0
		b.anchor_bottom = 1.0
		b.offset_left = centre.x - DOOR_BTN * 0.5
		b.offset_right = centre.x + DOOR_BTN * 0.5
		b.offset_top = centre.y - DOOR_BTN * 0.5
		b.offset_bottom = centre.y + DOOR_BTN * 0.5
		door_buttons[d[0]] = b
	# Shoot: fires at the current target; holding it keeps firing at the weapon's rate.
	# Disabled (in _process) while there is no target or no gun selected.
	# Drawn ammo just above the Shoot button: a revolver cylinder for the pistol, a row of rounds otherwise.
	ammo_icons = Control.new()
	# Clicking the bullets reloads now. In a fight that uses the turn's action (the Quick Reload card doesn't).
	ammo_icons.mouse_filter = Control.MOUSE_FILTER_STOP
	ammo_icons.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ammo_icons.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			player.reload())
	# Ammo sits just above the round Shoot button (bottom right, mirroring the joystick).
	var ammo_h := 22.0 * AMMO_SCALE + 6.0
	ammo_icons.visible = false
	ammo_icons.draw.connect(_draw_ammo_icons)
	layer.add_child(ammo_icons)
	ammo_icons.anchor_left = 1.0
	ammo_icons.anchor_right = 1.0
	ammo_icons.anchor_top = 1.0
	ammo_icons.anchor_bottom = 1.0
	ammo_icons.offset_left = -(STICK_MARGIN_X + 120.0)  # 30 px right of the Shoot circle's centre line
	ammo_icons.offset_right = -(STICK_MARGIN_X - 20.0)
	ammo_icons.offset_bottom = -(STICK_MARGIN_Y + 150.0 + 4.0 + 80.0)  # above the two quick slot buttons
	ammo_icons.offset_top = ammo_icons.offset_bottom - ammo_h
	shoot_btn = Button.new()
	shoot_btn.focus_mode = Control.FOCUS_NONE
	shoot_btn.custom_minimum_size = Vector2(140, 140)  # same size as the joystick ring
	# Target / crosshair icon instead of text.
	var target_icon := Control.new()
	target_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	target_icon.draw.connect(func() -> void:
		var c := target_icon.size * 0.5
		var tint := Color(0.7, 0.45, 0.4, 0.6) if shoot_btn.disabled else Color(1.0, 0.55, 0.45)
		target_icon.draw_arc(c, 24.0, 0.0, TAU, 48, tint, 3.0, true)
		target_icon.draw_arc(c, 11.0, 0.0, TAU, 32, tint, 2.5, true)
		target_icon.draw_circle(c, 3.0, tint)
		for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:  # ticks crossing the outer ring
			target_icon.draw_line(c + dir * 19.0, c + dir * 32.0, tint, 3.0)
		# Quick slot 1: the equipped weapon sits under the crosshair, with the slot number.
		Weapons.draw_icon_at(target_icon, Player.weapon, c + Vector2(0, 51), 28.0)
		target_icon.draw_string(ThemeDB.fallback_font, Vector2(c.x - 46.0, c.y - 34.0), "1", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, tint))
	shoot_icon = target_icon
	shoot_btn.add_child(target_icon)
	shoot_btn.draw.connect(target_icon.queue_redraw)  # follows the enabled / disabled look
	shoot_btn.add_theme_font_size_override("font_size", 24)
	shoot_btn.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	shoot_btn.add_theme_color_override("font_disabled_color", Color(0.7, 0.45, 0.4, 0.6))
	shoot_btn.add_theme_stylebox_override("normal", _round_style(Color(0.35, 0.1, 0.08, 0.6)))
	shoot_btn.add_theme_stylebox_override("hover", _round_style(Color(0.45, 0.13, 0.1, 0.7)))
	shoot_btn.add_theme_stylebox_override("pressed", _round_style(Color(0.7, 0.2, 0.15, 0.8)))
	shoot_btn.add_theme_stylebox_override("disabled", _round_style(Color(0.1, 0.1, 0.1, 0.35)))
	shoot_btn.button_down.connect(func() -> void:
		player.fire_held = true
		# A quick tap still fires once: at the target, else straight ahead.
		if is_instance_valid(player.target):
			player.shoot_at(player.target.global_position)
		else:
			player.shoot_at(player.global_position + player.facing * 100.0))
	shoot_btn.button_up.connect(func() -> void: player.fire_held = false)
	layer.add_child(shoot_btn)
	shoot_btn.anchor_left = 1.0
	shoot_btn.anchor_right = 1.0
	shoot_btn.anchor_top = 1.0
	shoot_btn.anchor_bottom = 1.0
	shoot_btn.offset_right = -(STICK_MARGIN_X + 10.0)
	shoot_btn.offset_left = shoot_btn.offset_right - 140.0
	shoot_btn.offset_bottom = -(STICK_MARGIN_Y + 10.0)
	shoot_btn.offset_top = shoot_btn.offset_bottom - 140.0

	# Quick slots 2 and 3: round buttons above the Shoot circle. They show the item put there from the
	# inventory; a tap uses it. [angle, ring]
	var quick_defs := [[272.0, 112.0], [322.0, 120.0]]
	for i in quick_defs.size():
		var qb := Button.new()
		qb.focus_mode = Control.FOCUS_NONE
		for st in ["normal", "hover", "pressed", "disabled"]:
			var fill := Color(0.18, 0.14, 0.08, 0.7) if st != "pressed" else Color(0.5, 0.38, 0.15, 0.85)
			if st == "disabled":
				fill = Color(0.1, 0.1, 0.1, 0.45)
			qb.add_theme_stylebox_override(st, _round_style(fill, DOOR_BTN / 2.0, Color(0.9, 0.78, 0.4, 0.85 if st != "disabled" else 0.35)))
		var qi := Control.new()
		qi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		qi.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		qi.draw.connect(_draw_quick_icon.bind(qi, i))
		qb.add_child(qi)
		qb.pressed.connect(_on_quick_pressed.bind(i))
		layer.add_child(qb)
		_place_round_button(qb, float(quick_defs[i][0]), shoot_c, float(quick_defs[i][1]))
		quick_btns.append(qb)
		quick_icons.append(qi)

	# Skip turn: shown only in combat; gives up whatever is left of your turn.
	# Round buttons below the Shoot circle, like the door buttons beside it.
	skip_btn = _round_combat_button("Skip\nturn", Color(0.7, 0.85, 1.0))
	skip_btn.tooltip_text = "Do nothing this turn and pass to the next in the initiative order"
	skip_btn.pressed.connect(func() -> void:
		player.fire_held = false
		combat.end_player_turn())
	layer.add_child(skip_btn)
	_place_round_button(skip_btn, 120.0, shoot_c)
	# End combat: shown only in combat; resets the fight (usable any time except while running to cover).
	end_combat_btn = _round_combat_button("End\ncombat", Color(0.75, 1.0, 0.75))
	end_combat_btn.pressed.connect(func() -> void:
		player.fire_held = false
		combat.player_end_combat())
	layer.add_child(end_combat_btn)
	_place_round_button(end_combat_btn, 60.0, shoot_c)
	# Next target: always shown; cycles through hostile NPCs / animals in range or in the fight.
	next_target_btn = _round_combat_button("Next\ntarget", Color(1.0, 0.6, 0.5))
	next_target_btn.tooltip_text = "Target the next hostile NPC or animal in range or in the fight"
	next_target_btn.visible = true
	next_target_btn.pressed.connect(func() -> void:
		player.fire_held = false
		player.next_hostile_target())
	layer.add_child(next_target_btn)
	_place_round_button(next_target_btn, 0.0, shoot_c)
	# Start combat yourself: you go first, and keep taking turns while nobody has noticed you.
	fight_btn = Button.new()
	fight_btn.text = "Start combat"
	fight_btn.tooltip_text = "Start a fight on your terms: you act first, and keep acting while no hostile has noticed you (sneak up from behind)"
	fight_btn.focus_mode = Control.FOCUS_NONE
	fight_btn.custom_minimum_size = Vector2(90, 40)
	fight_btn.add_theme_color_override("font_color", Color(1.0, 0.7, 0.4))
	fight_btn.visible = false  # hidden for now; set to true to bring the button back
	fight_btn.pressed.connect(func() -> void: combat.start_player_initiated())
	_top_col.add_child(fight_btn)
	# Untarget: clears the target (NPC / barrel / crate) and the selected door or window.
	untarget_btn = Button.new()
	untarget_btn.text = "Untarget"
	untarget_btn.tooltip_text = "Clear the current target and selection"
	untarget_btn.focus_mode = Control.FOCUS_NONE
	untarget_btn.custom_minimum_size = Vector2(90, 40)
	untarget_btn.pressed.connect(func() -> void:
		player.fire_held = false
		player.clear_target_by_hand()
		player.set_interact(null))
	_top_col.add_child(untarget_btn)
	# Auto reload (toggle): tops the magazine up by itself shortly after you stop firing.
	var auto_btn := Button.new()
	auto_btn.toggle_mode = true
	auto_btn.button_pressed = Player.auto_reload
	auto_btn.text = "Auto reload: %s" % ("on" if Player.auto_reload else "off")
	auto_btn.tooltip_text = "When on, a partly used magazine is reloaded %.0f s after your last shot" % Player.AUTO_RELOAD_DELAY
	auto_btn.focus_mode = Control.FOCUS_NONE
	auto_btn.custom_minimum_size = Vector2(90, 56)
	auto_btn.toggled.connect(func(on: bool) -> void:
		Player.auto_reload = on
		auto_btn.text = "Auto reload: %s" % ("on" if on else "off"))
	auto_btn.visible = false  # hidden for now; set to true to bring the toggle back
	col.add_child(auto_btn)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -(STICK_MARGIN_X + 80.0 + 70.0 + 8.0 + DOOR_BTN + 12.0)  # left of the Shoot circle and its door buttons
	panel.offset_bottom = -40


## Flat round-cornered box that draws as a circle on a square button (used by the Shoot button).
func _round_style(fill: Color, radius := 70.0, border := Color(1.0, 0.55, 0.45, 0.8)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(int(radius))
	s.set_border_width_all(3)
	s.border_color = border
	return s


## Player health bar under the controls hint.
func _build_health_bar(layer: CanvasLayer) -> void:
	var bar := ProgressBar.new()
	bar.position = Vector2(HUD_X, 34)
	bar.custom_minimum_size = Vector2(200, 18)
	bar.max_value = Player.MAX_HP
	bar.value = player.hp
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.8, 0.2, 0.2)
	bar.add_theme_stylebox_override("fill", fill)
	layer.add_child(bar)
	var txt := Label.new()
	txt.position = Vector2(HUD_X + 208, 32)
	txt.text = "HP %d / %d" % [player.hp, Player.MAX_HP]
	layer.add_child(txt)
	# Morale bar under the HP bar. Running away from a fight lowers it.
	var morale_bar := ProgressBar.new()
	morale_bar.position = Vector2(HUD_X, 56)
	morale_bar.custom_minimum_size = Vector2(200, 10)
	morale_bar.max_value = Player.MAX_MORALE
	morale_bar.value = player.morale
	morale_bar.show_percentage = false
	var mfill := StyleBoxFlat.new()
	mfill.bg_color = Color(0.3, 0.55, 0.95)
	morale_bar.add_theme_stylebox_override("fill", mfill)
	layer.add_child(morale_bar)
	var morale_txt := Label.new()
	morale_txt.position = Vector2(HUD_X + 208, 50)
	morale_txt.text = "Morale %d / %d" % [player.morale, Player.MAX_MORALE]
	layer.add_child(morale_txt)
	player.morale_changed.connect(func(m: int, max_m: int) -> void:
		morale_bar.value = m
		morale_txt.text = "Morale %d / %d" % [m, max_m])
	# Ammo for the selected weapon, with a reload bar; updated every frame in _process.
	ammo_label = Label.new()
	ammo_label.position = Vector2(HUD_X, 70)
	ammo_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	ammo_label.add_theme_constant_override("shadow_offset_x", 1)
	ammo_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(ammo_label)
	target_label = Label.new()
	target_label.position = Vector2(HUD_X, 106)
	target_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	target_label.add_theme_constant_override("shadow_offset_x", 1)
	target_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(target_label)
	interact_label = Label.new()
	interact_label.position = Vector2(HUD_X, 126)
	interact_label.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))  # cyan, like the selection brackets
	interact_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	interact_label.add_theme_constant_override("shadow_offset_x", 1)
	interact_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(interact_label)
	reload_bar = ProgressBar.new()
	reload_bar.position = Vector2(HUD_X, 94)
	reload_bar.custom_minimum_size = Vector2(200, 8)
	reload_bar.max_value = 1.0
	reload_bar.step = 0.0
	reload_bar.show_percentage = false
	var rfill := StyleBoxFlat.new()
	rfill.bg_color = Color(0.95, 0.8, 0.35)
	reload_bar.add_theme_stylebox_override("fill", rfill)
	layer.add_child(reload_bar)
	# Purse: coin icon and total, right of the HP text.
	var purse_icon := Control.new()
	purse_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	purse_icon.position = Vector2(HUD_X + 318, 33)
	purse_icon.custom_minimum_size = Vector2(20, 20)
	purse_icon.draw.connect(func() -> void: LootDrop.draw_icon(purse_icon, "gold", Vector2(10, 10), 1.0))
	layer.add_child(purse_icon)
	var purse := Label.new()
	purse.position = Vector2(HUD_X + 342, 32)
	purse.text = "Purse: %d gold" % player.gold
	purse.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))
	purse.add_theme_color_override("font_shadow_color", Color.BLACK)
	purse.add_theme_constant_override("shadow_offset_x", 1)
	purse.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(purse)
	player.gold_changed.connect(func(total: int, added: int) -> void:
		purse.text = "Purse: %d gold" % total
		_flash_message("Picked up %d gold coins" % added))
	# XP total, top-left above the HP bar (where the controls hint used to be).
	var xp_label := Label.new()
	xp_label.position = Vector2(HUD_X, 8)
	xp_label.text = "XP: %d" % player.xp
	xp_label.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	xp_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	xp_label.add_theme_constant_override("shadow_offset_x", 1)
	xp_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(xp_label)
	player.xp_changed.connect(func(total: int, added: int) -> void:
		xp_label.text = "XP: %d" % total
		if added > 0:
			_flash_message("+%d XP" % added))
	player.health_changed.connect(func(hp: int, max_hp: int) -> void:
		bar.value = hp
		txt.text = "HP %d / %d" % [hp, max_hp])


## Profile picture in the top-left corner (the character with the current head and shirt colour).
## Clicking it opens / closes the profile panel below it: hat and hair choices, and a shirt colour
## picker. Each head button shows a preview drawn with the same artwork as the player.
func _build_hat_picker(layer: CanvasLayer) -> void:
	var profile := Button.new()
	profile.position = Vector2(12, 8)
	profile.custom_minimum_size = Vector2(PROFILE_SIZE, PROFILE_SIZE)
	profile.focus_mode = Control.FOCUS_NONE  # keep arrow keys for walking
	profile.tooltip_text = "Profile: change hat / hair"
	layer.add_child(profile)
	# The supplied picture, scaled to fit inside the button with its proportions kept.
	var portrait := TextureRect.new()
	portrait.texture = PROFILE_TEX
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	portrait.offset_left = 4
	portrait.offset_top = 4
	portrait.offset_right = -4
	portrait.offset_bottom = -4
	profile.add_child(portrait)

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 8 + PROFILE_SIZE + 6)
	panel.visible = false
	layer.add_child(panel)
	profile.pressed.connect(func() -> void: panel.visible = not panel.visible)
	var box := VBoxContainer.new()
	panel.add_child(box)
	# Hat: a collapsible menu (like the cape one). The header shows the current hat; clicking it
	# opens / closes the grid of hat previews below it.
	var hat_head := Button.new()
	hat_head.focus_mode = Control.FOCUS_NONE
	hat_head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	hat_head.tooltip_text = "Hat / hair"
	box.add_child(hat_head)
	var row := GridContainer.new()
	row.columns = 6
	row.visible = false  # collapsed until the header is clicked
	box.add_child(row)
	var refresh_hat_head := func() -> void:
		hat_head.text = "Hat: %s  %s" % [HeadArt.style_name(Player.head_style), "\u25B2" if row.visible else "\u25BC"]
	refresh_hat_head.call()
	hat_head.pressed.connect(func() -> void:
		row.visible = not row.visible
		refresh_hat_head.call())
	var group := ButtonGroup.new()
	for i in HeadArt.count():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE  # keep arrow keys for walking
		b.custom_minimum_size = Vector2(56, 56)
		b.tooltip_text = HeadArt.style_name(i)
		b.button_pressed = i == Player.head_style
		var icon := Control.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.draw.connect(func() -> void: HeadArt.draw(icon, i, icon.size * 0.5, -PI * 0.5, 1.45))
		b.add_child(icon)
		b.pressed.connect(func() -> void:
			player.set_head(i)
			portrait.queue_redraw()
			refresh_hat_head.call())
		row.add_child(b)
	# Cape style: the cape variations (classic, ripped, ...).
	var cape_pick := OptionButton.new()
	cape_pick.focus_mode = Control.FOCUS_NONE
	cape_pick.tooltip_text = "Cape style"
	for cape_name: String in Player.CAPE_STYLE_NAMES:
		cape_pick.add_item("Cape: " + cape_name)
	cape_pick.select(Player.cape_style)
	cape_pick.item_selected.connect(func(idx: int) -> void:
		Player.cape_style = idx
		player.queue_redraw())
	box.add_child(cape_pick)
	# Turn Based: on = fights switch to turn-based combat; off = everyone fights in real time.
	var turn_switch := CheckButton.new()
	turn_switch.text = "Turn Based"
	turn_switch.focus_mode = Control.FOCUS_NONE
	turn_switch.button_pressed = Combat.turn_based
	turn_switch.tooltip_text = "On: fights become turn-based combat. Off: no turns, just fight in real time."
	turn_switch.toggled.connect(func(on: bool) -> void:
		Combat.turn_based = on
		if not on and combat != null and combat.active:
			combat.end_combat("Turn-based combat off"))
	box.add_child(turn_switch)
	# Auto pickup: on = guns and bottles are taken by walking over them; off = Pickup button / E only.
	var pickup_switch := CheckButton.new()
	pickup_switch.text = "Auto pickup"
	pickup_switch.focus_mode = Control.FOCUS_NONE
	pickup_switch.button_pressed = Player.auto_pickup
	pickup_switch.tooltip_text = "On: walk over a weapon or bottle to pick it up. Off: use the Pickup button (or E)."
	pickup_switch.toggled.connect(func(on: bool) -> void: Player.auto_pickup = on)
	box.add_child(pickup_switch)
	# Kill log: animals and NPCs the player has killed.
	var kill_log := Label.new()
	box.add_child(kill_log)
	var refresh_kills := func() -> void:
		var lines := PackedStringArray(["Killed - NPCs: %d" % Player.npcs_killed])
		var total := 0
		for sp: String in Player.animals_killed:
			var def: Dictionary = MapData.ANIMALS.get(sp, {})
			lines.append("  %s: %d" % [str(def.get("label", sp)), int(Player.animals_killed[sp])])
			total += int(Player.animals_killed[sp])
		lines.append("  Animals total: %d" % total)
		kill_log.text = "\n".join(lines)
	refresh_kills.call()
	panel.visibility_changed.connect(refresh_kills)
	box.add_child(HSeparator.new())
	# Restart map: reloads this scene, so the map, the player and the enemies start over.
	var restart_btn := Button.new()
	restart_btn.text = "Restart map"
	restart_btn.tooltip_text = "Start this map again from the beginning"
	restart_btn.focus_mode = Control.FOCUS_NONE  # keep keys for walking / shooting
	restart_btn.pressed.connect(func() -> void:
		player.fire_held = false
		get_tree().paused = false
		get_tree().reload_current_scene())
	box.add_child(restart_btn)
	# Exit: back to the home (main menu) screen.
	var exit_btn := Button.new()
	exit_btn.text = "Exit"
	exit_btn.tooltip_text = "Leave this map and return to the home screen"
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.pressed.connect(func() -> void:
		player.fire_held = false
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	box.add_child(exit_btn)
	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func() -> void: panel.visible = false)
	box.add_child(close)


## True when the screen point is on one of the quick slot buttons.
func _on_quick_button(pos: Vector2) -> bool:
	for b in quick_btns:
		if (b as Button).get_global_rect().has_point(pos):
			return true
	return false


var _shoot_touch := -1  # finger index holding the Shoot button (-1 = none)
var _pinch_fingers := {}  # finger index -> screen position, for fingers free to pinch


## Two free fingers moving apart / together zoom the camera (limits are set in Player).
## Fingers that start on the joystick or the Shoot button don't count.
func _pinch_input(event: InputEvent) -> void:
	if player == null or get_tree().paused:
		return
	var touch := event as InputEventScreenTouch
	if touch != null:
		if not touch.pressed:
			_pinch_fingers.erase(touch.index)
		elif not (stick != null and stick.get_global_rect().has_point(touch.position)) \
				and not (shoot_btn != null and shoot_btn.get_global_rect().has_point(touch.position)) \
				and not _on_quick_button(touch.position):
			_pinch_fingers[touch.index] = touch.position
		return
	var drag := event as InputEventScreenDrag
	if drag == null or not _pinch_fingers.has(drag.index):
		return
	if _pinch_fingers.size() == 2:
		var old_d: float = _pinch_fingers.values()[0].distance_to(_pinch_fingers.values()[1])
		_pinch_fingers[drag.index] = drag.position
		var new_d: float = _pinch_fingers.values()[0].distance_to(_pinch_fingers.values()[1])
		if old_d > 8.0:
			player.pinch_zoom(new_d / old_d)
	else:
		_pinch_fingers[drag.index] = drag.position


## Second-finger taps. A phone only turns the FIRST finger into mouse clicks, so while one finger
## holds the joystick, taps on the ammo icons (reload) and the Shoot button would be ignored.
## Real touch events are handled here, by hit-testing those two controls.
func _input(event: InputEvent) -> void:
	_pinch_input(event)
	var touch := event as InputEventScreenTouch
	if touch == null or player == null or get_tree().paused:
		return
	if touch.pressed:
		if ammo_icons != null and ammo_icons.visible and ammo_icons.get_global_rect().has_point(touch.position):
			player.reload()
		elif shoot_btn != null and not shoot_btn.disabled and shoot_btn.get_global_rect().has_point(touch.position):
			_shoot_touch = touch.index
			shoot_btn.button_down.emit()  # same as pressing it with the mouse
		else:
			for b in door_buttons.values() + quick_btns:
				if b.visible and not b.disabled and b.get_global_rect().has_point(touch.position):
					b.pressed.emit()
					break
	elif touch.index == _shoot_touch:
		_shoot_touch = -1
		shoot_btn.button_up.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				LoadingSpinner.change_scene(self, "res://scenes/map_editor.tscn", "Opening map editor...")
			KEY_F3:  # debug: show / hide NPC field of view
				NpcNode.show_fov = not NpcNode.show_fov
				for n in get_tree().get_nodes_in_group("npcs"):
					(n as Node2D).queue_redraw()
			KEY_I:
				_open_inventory()
			KEY_T:
				_open_skill_tree()
			KEY_2:
				_on_quick_pressed(0)  # quick slot 2
			KEY_3:
				_on_quick_pressed(1)  # quick slot 3
			KEY_E:
				if not player.pick_up_nearest():  # a bottle or gun in reach is taken first, else E works a door
					_use_door(false)
			KEY_K:
				_use_door(true)
