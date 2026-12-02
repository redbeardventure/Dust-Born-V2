class_name WeaponMods
extends RefCounted
## Mods that fill the empty mod boxes on a weapon's customization screen (see new_weapon_popup.gd).
## Every weapon has SLOTS boxes; each holds one mod, and a mod can be fitted to a weapon once.
## They live on the Player (`mods`: weapon key -> Array of mod ids, "" = empty box) and are bought with XP.
## To add a mod: add it to MODS, then give it an effect in Projectile.fire / on_hit (or range_mul).

const SLOTS := 2
const RANGE_MUL := 1.5          # "Long Range": shots reach 50% further
const DOUBLE_SPREAD := 0.04     # radians between the two shots of "Double Bullet"
const BURN_TICKS := 3
const BURN_INTERVAL := 1.0      # seconds between burn ticks
const BURN_FRACTION := 0.25     # each tick deals this share of the hit's damage (at least 1)
const CHILL_SECONDS := 10.0     # a chilled target moves at half speed this long

const FIRE_TINT := Color(1.0, 0.55, 0.3)
const ICE_TINT := Color(0.55, 0.8, 1.0)

const MODS := {
	"double": {"label": "Double Bullet", "cost": 30, "color": Color(1.0, 0.82, 0.3),
			"desc": "Each shot fires twice."},
	"fire": {"label": "Fire Bullet", "cost": 25, "color": Color(1.0, 0.45, 0.2), "hidden": true,
			"desc": "Sets the target alight: 3 burn ticks of 25% of the hit's damage."},
	"ice": {"label": "Ice Bullet", "cost": 25, "color": Color(0.5, 0.8, 1.0), "hidden": true,
			"desc": "Chills the target: half movement for 10 seconds."},
	"range": {"label": "Longer Range", "cost": 20, "color": Color(0.5, 0.9, 0.5),
			"desc": "+50% range."},
	"dust_bowl": {"label": "Dust Bowl", "cost": 30, "color": Color(0.82, 0.65, 0.35), "only": "pistol",
			"desc": "Every 3rd, 4th or 5th shot is a tumbleweed that rolls toward the enemy for double damage."},
}

const WEED_MIN_SHOTS := 3       # "Dust Bowl": a tumbleweed replaces every 3rd to 5th shot
const WEED_MAX_SHOTS := 5
const WEED_SPEED := 280.0       # px/s: a slow roll
const WEED_DAMAGE_MUL := 2.0


## Whether the mod may be fitted to this weapon (a mod with "only" is limited to that weapon).
static func allowed(id: String, weapon: String) -> bool:
	return MODS.has(id) and not bool(MODS[id].get("hidden", false)) and str(MODS[id].get("only", weapon)) == weapon


## Dust Bowl: counts one shot by `shooter` and returns true when this one is the tumbleweed.
static func weed_due(shooter: Node) -> bool:
	var left := int(shooter.get_meta("weed_left", 0))
	if left <= 0:
		left = randi_range(WEED_MIN_SHOTS, WEED_MAX_SHOTS)
	left -= 1
	if left > 0:
		shooter.set_meta("weed_left", left)
		return false
	shooter.set_meta("weed_left", randi_range(WEED_MIN_SHOTS, WEED_MAX_SHOTS))
	return true


## The weapon's boxes, always SLOTS long ("" for an empty box).
static func slots(mods: Dictionary, weapon: String) -> Array:
	var arr: Array = mods.get(weapon, [])
	while arr.size() < SLOTS:
		arr.append("")
	mods[weapon] = arr
	return arr


## The mods actually fitted to the weapon (no empty entries).
static func active(mods: Dictionary, weapon: String) -> Array:
	var out: Array = []
	for id in (mods.get(weapon, []) as Array):
		if str(id) != "":
			out.append(str(id))
	return out


static func is_fitted(mods: Dictionary, weapon: String, id: String) -> bool:
	return (mods.get(weapon, []) as Array).has(id)


## Fits `id` into box `slot` (replacing what was there). Returns false if it is not allowed.
static func fit(mods: Dictionary, weapon: String, slot: int, id: String) -> bool:
	if not allowed(id, weapon) or slot < 0 or slot >= SLOTS:
		return false
	var arr := slots(mods, weapon)
	if arr.has(id) and arr[slot] != id:
		return false  # already fitted in another box
	arr[slot] = id
	return true


static func clear(mods: Dictionary, weapon: String, slot: int) -> void:
	var arr := slots(mods, weapon)
	if slot >= 0 and slot < SLOTS:
		arr[slot] = ""


## Range multiplier from the fitted mods (1.0 without "Longer Range").
static func range_mul(mod_ids: Array) -> float:
	return RANGE_MUL if mod_ids.has("range") else 1.0


## Recolours a projectile's orange palette for its elemental mod.
static func tint(c: Color, mod_ids: Array) -> Color:
	if mod_ids.has("ice"):
		return Color(c.b, c.g, c.r, c.a)  # orange -> blue
	if mod_ids.has("fire"):
		return Color(c.r, c.g * 0.6, c.b, c.a)  # orange -> redder
	return c


## Elemental effects of a shot that hit `target` for `damage` (called by Projectile).
static func on_hit(target: Node, shooter: Node, damage: int, mod_ids: Array) -> void:
	if not is_instance_valid(target) or not "hp" in target or int(target.get("hp")) <= 0:
		return
	if mod_ids.has("fire"):
		_ignite(target, shooter, maxi(1, roundi(damage * BURN_FRACTION)))
	if mod_ids.has("ice"):
		_chill(target)


static func _ignite(target: Node, shooter: Node, dmg: int) -> void:
	var running := target.has_meta("burn_left")
	target.set_meta("burn_left", BURN_TICKS)  # a second hit restarts the count
	_refresh_tint(target)
	if not running:
		_burn_tick(target, shooter, dmg)


static func _burn_tick(target: Node, shooter: Node, dmg: int) -> void:
	target.get_tree().create_timer(BURN_INTERVAL, false).timeout.connect(func() -> void:
		if not is_instance_valid(target) or not target.is_inside_tree():
			return
		if int(target.get("hp")) <= 0:
			return
		var left := int(target.get_meta("burn_left", 0)) - 1
		target.call("take_damage", dmg, shooter if is_instance_valid(shooter) else null)
		if not is_instance_valid(target) or int(target.get("hp")) <= 0:
			return
		if left <= 0:
			target.remove_meta("burn_left")
			_refresh_tint(target)
		else:
			target.set_meta("burn_left", left)
			_burn_tick(target, shooter, dmg))


static func _chill(target: Node) -> void:
	var until := Time.get_ticks_msec() + int(CHILL_SECONDS * 1000.0)
	target.set_meta("chill_until", until)
	_refresh_tint(target)
	target.get_tree().create_timer(CHILL_SECONDS, false).timeout.connect(func() -> void:
		if is_instance_valid(target):
			_refresh_tint(target))


## Fire tint wins over ice while burning; plain white once neither applies.
static func _refresh_tint(target: Node) -> void:
	if not target is CanvasItem:
		return
	var col := Color.WHITE
	if target.has_meta("burn_left"):
		col = FIRE_TINT
	elif Time.get_ticks_msec() < int(target.get_meta("chill_until", 0)):
		col = ICE_TINT
	(target as CanvasItem).modulate = col
