class_name StumpsLessons
extends Node
## Stumps' practice battle, set up from the home port (GameState.start_practice):
## your ship against a battered skiff, with Stumps pausing the fight to teach
## the basics as they come up. No boarding here, just guns, crew, fires and
## leaks.
##
## The lessons, in order, each shown when its moment comes (see tick):
##   welcome   at once: pausing
##   loaded    the first time the guns are loaded: firing and shot
##   crew      after our first broadside: hands, specialists, moving them
##   fire      FIRE_AFTER seconds later Stumps starts a fire aboard us
##   leak      when that's out (or LEAK_AFTER seconds) he springs a leak
##   turn      TURN_AFTER seconds later: coming about, raking
## Our ship can't be lost, and the skiff can't sink or strike until every
## lesson has been given (hold). Running away ends it early.
## When the fight ends, finish() shows his last word and the way home.
## The battle screen calls tick, hold and finish (see battle_screen.gd).

const FIRE_AFTER := 6.0  # seconds after the crew lesson
const LEAK_AFTER := 14.0  # most seconds to wait for the fire to go out
const TURN_AFTER := 8.0  # seconds after the leak
const PANEL_POS := Vector2(160, 78)
const PANEL_SIZE := Vector2(320, 0)
const FONT_SIZE := 10
const PANEL_COLOR := Color(0.1, 0.08, 0.06, 0.95)  # weathered wood, near enough

const LESSONS := {
	"welcome": "Stumps here. Two eyes, two legs, two arms, and none of 'em me own. Back in me glory days I sank more Company ships than you've had hot dinners. Here's a battered old skiff to practise on.\n\nFirst thing: SPACE stops the clock. Use it whenever ye need to think. Every order works while it's stopped.",
	"loaded": "See the yellow bar under your hull? That's your broadside loading, and she's loaded now. Press F (or the Fire button) and she lets fly as soon as she bears. Tick Auto-fire and the gun crews fire every time they're ready.\n\nRound shot never runs out. Chain, grape and heated shot do, so pick 'em from the list when ye need 'em: chain for her sails, grape for her crew, heated to set her alight.",
	"crew": "Good shooting! Now, your hands work the whole ship: the more of 'em left, the faster everything goes.\n\nThe coloured dots are your specialists. Click one, then click a room, to move 'em. A master gunner at the guns facing the enemy reloads faster and aims truer. A helmsman at the helm dodges shot. A carpenter doubles the work in the room he stands in. Wounded? Send 'em to the sickbay, the + room.",
	"fire": "FIRE! She's burning below! Your hands fight fires on their own, but a fire grows, spreads to the next room, eats the hull and roasts anyone standing in it.\n\nSend your carpenter into that room to double the work, and get everyone else out. Back in me glory days I lost a leg to a fire. The left one. Or the right. Both, in the end.",
	"leak": "And now she's sprung a leak, a hole below the waterline. Water floods the room, slows the work there and drowns the hull a little at a time.\n\nThe hands plug leaks on their own, and a carpenter plugs 'em quicker. Fires first, leaks next, repairs last: that's the order the hands work in.",
	"turn": "Last lesson. Each side of your ship has its own guns, and only the side facing her can fire. Press C to come about and bring the other broadside to bear while the first one reloads.\n\nWhile ye turn ye can't fire, ye're easier to hit, and a shot through your stern rakes ye for double damage. Catch HER turning and you rake her. Now: sink that skiff!",
	"won": "Ha! Down she goes. That's the way of it: load, fire, keep the fire out and the water out, and come about when it pays.\n\nBack in me glory days... well. Your glory days are still ahead of ye. Go and find 'em.",
	"lost": "Well, that's one way to learn. Come back when ye've stopped shaking and we'll go again.",
}
const ORDER: Array[String] = ["welcome", "loaded", "crew", "fire", "leak", "turn"]

var _b: Node  # the battle screen
var _next := 0  # index into ORDER of the next lesson
var _t := 0.0  # seconds since the last lesson was dismissed
var _was_loaded := false
var _fire_room := ""
var _panel: PanelContainer
var _label: Label


func setup(battle: Node, ui_root: Control) -> void:
	_b = battle
	_panel = PanelContainer.new()
	_panel.position = PANEL_POS
	_panel.custom_minimum_size = PANEL_SIZE
	_panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_content_margin_all(6)
	_panel.add_theme_stylebox_override("panel", style)
	ui_root.add_child(_panel)
	var box := VBoxContainer.new()
	_panel.add_child(box)
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(PANEL_SIZE.x - 12, 0)
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	box.add_child(_label)
	var aye := Button.new()
	aye.text = "Aye, Stumps"
	aye.focus_mode = Control.FOCUS_NONE
	aye.add_theme_font_size_override("font_size", FONT_SIZE)
	aye.pressed.connect(_dismiss)
	box.add_child(aye)
	_show("welcome")


## Every lesson has been given: the skiff may go down now.
func done() -> bool:
	return _next >= ORDER.size()


## Called each unpaused frame by the battle screen.
func tick(delta: float) -> void:
	if done() or _panel.visible:
		return
	_t += delta
	var player: BattleShip = _b.player
	var loaded := player.is_loaded()
	var fired := _was_loaded and not loaded
	_was_loaded = loaded
	match ORDER[_next]:
		"loaded":
			if loaded:
				_show("loaded")
		"crew":
			if fired:
				_show("crew")
		"fire":
			if _t >= FIRE_AFTER:
				_fire_room = _room_for(player, _b._player_view, ["hold", "sickbay", "magazine"])
				DamageControl.ignite(player.rooms[_fire_room])
				_show("fire")
		"leak":
			if float(player.rooms[_fire_room]["fire"]) <= 0.0 or _t >= LEAK_AFTER:
				var room := _room_for(player, _b._player_view, DamageControl.LEAK_ROOMS)
				player.rooms[room]["leak"] = true
				player.rooms[room]["plug"] = 0.0
				_show("leak")
		"turn":
			if _t >= TURN_AFTER:
				_show("turn")


## Practice can't be lost: our ship never sinks or strikes. The skiff can't
## either until every lesson has been given.
func hold(player: BattleShip, enemy: BattleShip) -> void:
	player.hull = maxi(1, player.hull)
	player.hands = maxi(1, player.hands)
	if done():
		return
	enemy.hull = maxi(1, enemy.hull)
	enemy.hands = maxi(1, enemy.hands)


## The fight is over: Stumps' last word, and back to the home port.
func finish(won: bool) -> void:
	_panel.visible = false
	_b._show_result(LESSONS["won" if won else "lost"], "Back to %s" % Hub.HOME_PORT, GameState.end_practice)


func _show(id: String) -> void:
	_label.text = "Stumps: " + str(LESSONS[id])
	_panel.visible = true
	_next += 1
	get_tree().paused = true


func _dismiss() -> void:
	_panel.visible = false
	_t = 0.0
	get_tree().paused = false


## The first room of one of these types, else any room.
func _room_for(ship: BattleShip, view: ShipView, types: Array) -> String:
	for room in view.rooms:
		if types.has(room["type"]):
			return str(room["id"])
	return str(ship.rooms.keys()[0])
