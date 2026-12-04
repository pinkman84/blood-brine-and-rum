class_name BattleCrew
extends RefCounted
## One crew member during a battle: where they are, where they're going,
## and who they are. Positions are in their ship's local space.

const SPEED := 45.0  # pixels per second
const MAX_HEALTH := 100.0
const WOUNDED := 50.0  # below this, a specialist's buff is halved
const LAST_STAND_HEALTH := 20.0  # health a specialist saved by peg legs is left with

var crew_name := ""
var role := ""
var level := 1
var alive := true
var health := MAX_HEALTH
var death_reported := false
var color := Color.WHITE
var room_id := ""
var pos := Vector2.ZERO
var target := Vector2.ZERO
var source: Dictionary = {}  # the run's crew entry, for writing results back
var last_stand := 0.0  # chance to survive a killing blow once per battle (peg legs augment)
var saved := false  # used their last stand this battle
var save_reported := false


func is_moving() -> bool:
	return pos.distance_to(target) > 0.5


func step(delta: float) -> void:
	pos = pos.move_toward(target, SPEED * delta)


## The room type this crew member is trained for (from data/crew).
func station() -> String:
	return str(Data.get_item("crew", role).get("station", "hold"))


## This specialist's multiplier or bonus for a stat (from "buffs" in data/crew).
## Multipliers default to 1, bonuses (like accuracy) to 0. A wounded specialist
## gives half the effect; a dead one gives none.
func buff(stat: String, default := 1.0) -> float:
	var buffs: Dictionary = Data.get_item("crew", role).get("buffs", {})
	var value := float(buffs.get(stat, default))
	value = default + (value - default) * Hub.buff_scale(level)  # seasoned and veteran hands are better at it
	if not alive:
		return default
	if is_wounded():
		return default + (value - default) * 0.5
	return value


func is_wounded() -> bool:
	return alive and health < WOUNDED


## Takes damage. Returns true if this killed them.
func hurt(amount: float) -> bool:
	if not alive or amount <= 0.0:
		return false
	health = maxf(0.0, health - amount)
	if health <= 0.0 and not saved and randf() < last_stand:
		saved = true  # patched up with a timber leg, and back to work
		health = LAST_STAND_HEALTH
		return false
	if health <= 0.0:
		alive = false
		return true
	return false


func heal(amount: float) -> void:
	if alive:
		health = minf(MAX_HEALTH, health + amount)


func role_name() -> String:
	return str(Data.get_item("crew", role).get("name", role))


# --- Placing crew on a ship ---------------------------------------------------
# Used by the battle screen and the ship screen.

## Puts each specialist back at the post they held at the end of the last
## battle, or else at their trained station, or else anywhere free.
static func place_all(view: ShipView, members: Array) -> Array:
	var placed: Array = []
	for m: Dictionary in members:
		var c := BattleCrew.new()
		c.crew_name = str(m.get("name", ""))
		c.role = str(m.get("role", ""))
		c.level = int(m.get("level", 1))
		c.health = float(m.get("health", BattleCrew.MAX_HEALTH))
		c.source = m
		c.color = Color.from_string(str(Data.get_item("crew", c.role).get("color", "")), Color.WHITE)
		var room: Dictionary = {}
		var post := view.room_by_id(str(m.get("post", "")))
		if not post.is_empty() and free_cell(view, post, placed, null) != null:
			room = post
		if room.is_empty():
			room = station_room(view, c.station(), placed)
		if room.is_empty():
			for r in view.rooms:
				if free_cell(view, r, placed, null) != null:
					room = r
					break
		var cell: Vector2 = Vector2.ZERO
		if not room.is_empty():
			cell = free_cell(view, room, placed, null)
		c.room_id = str(room.get("id", ""))
		c.pos = cell
		c.target = cell
		placed.append(c)
	return placed


static func station_room(view: ShipView, station: String, crew: Array) -> Dictionary:
	if station == "guns":
		var guns := view.gun_room("starboard")  # every battle starts starboard side on
		if not guns.is_empty() and free_cell(view, guns, crew, null) != null:
			return guns
	for room in view.rooms:
		if room["type"] == station and free_cell(view, room, crew, null) != null:
			return room
	return {}


## A spot in the room nobody is standing on or heading to. Null if the room is full.
static func free_cell(view: ShipView, room: Dictionary, crew: Array, mover: BattleCrew) -> Variant:
	for cell in view.cells_of(room):
		var taken := false
		for c: BattleCrew in crew:
			if c != mover and c.alive and c.target.distance_to(cell) < 1.0:
				taken = true
				break
		if not taken:
			return cell
	return null
