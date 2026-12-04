extends Node
## Global game state. Autoloaded as `GameState` (see project.godot).
##
## Owns the current run and decides which screen is showing. Screens call
## into here (start a run, finish a node, end the run) and never load each
## other directly.

enum Screen { MENU, SEA_MAP, BATTLE, EVENT, SHOP, GAME_OVER, SEA_CHART, SHIP_SELECT, LOOT, OUTPOST, HUB, SHIP }

const SCREEN_SCENES := {
	Screen.MENU: "res://scenes/ui/menu.tscn",
	Screen.SEA_MAP: "res://scenes/map/sea_map.tscn",
	Screen.BATTLE: "res://scenes/battle/battle.tscn",
	Screen.EVENT: "res://scenes/ui/event.tscn",
	Screen.SHOP: "res://scenes/ui/shop.tscn",
	Screen.GAME_OVER: "res://scenes/ui/game_over.tscn",
	Screen.SEA_CHART: "res://scenes/map/sea_chart.tscn",
	Screen.SHIP_SELECT: "res://scenes/ui/ship_select.tscn",
	Screen.LOOT: "res://scenes/ui/loot.tscn",
	Screen.OUTPOST: "res://scenes/ui/outpost.tscn",
	Screen.HUB: "res://scenes/ui/hub.tscn",
	Screen.SHIP: "res://scenes/ui/ship.tscn",
}

const STARTING_SHIP := "sloop"
const PRACTICE_ENEMY := "practice_skiff"  # Stumps' practice target (data/enemies)

signal screen_changed(from: Screen, to: Screen)

var current_screen: Screen = Screen.MENU
var run: RunState = null
var last_run_summary: Dictionary = {}


func change_screen(to: Screen) -> void:
	if to == Screen.BATTLE and run != null:
		# Saved as the fight begins, with who we're fighting already set up:
		# quit mid-fight and continuing starts the same fight again.
		run.battle_pending = true
		SaveSystem.save_run(run)
	var from := current_screen
	current_screen = to
	get_tree().change_scene_to_file(SCREEN_SCENES[to])
	screen_changed.emit(from, to)


func screen_name(screen: Screen) -> String:
	return Screen.keys()[screen]


## The ship sets your stats and how each faction greets you (see Reputation).
func start_new_run(ship_id := STARTING_SHIP) -> void:
	run = RunState.new_run(Data.get_item("ships", ship_id))
	Voyage.enter_sea(run, Voyage.START_SEA)
	run.last_note = "You sound the Aeolus Horn and the wind swings to your will. The Company will come for it."
	SaveSystem.add_meta("voyages", 1)
	SaveSystem.save_meta()
	SaveSystem.save_run(run)
	change_screen(Screen.SEA_MAP)


## Stumps' practice battle: a throwaway run in this ship against a battered
## skiff. Never saved, so a voyage in progress is safe on disk.
func start_practice(ship_id: String) -> void:
	run = RunState.new_run(Data.get_item("ships", ship_id))
	run.practice = true
	run.forced_enemy = PRACTICE_ENEMY
	change_screen(Screen.BATTLE)


func end_practice() -> void:
	run = null
	change_screen(Screen.HUB)


func continue_run() -> void:
	run = SaveSystem.load_run()
	if run == null:
		change_screen(Screen.MENU)
	elif run.route.size() < run.sea_number:
		change_screen(Screen.SEA_CHART)  # we quit while choosing the next sea
	elif run.battle_pending:
		change_screen(Screen.BATTLE)  # we left in the middle of a fight
	elif run.loot_pending != "":
		change_screen(Screen.LOOT)  # we quit while sharing out the plunder
	elif run.forced_event != "":
		change_screen(Screen.EVENT)  # quitting doesn't get you out of a mutiny
	else:
		change_screen(Screen.SEA_MAP)


## Call when the player finishes a node. Moves on, saves, and goes to the
## ship screen (then the map).
func finish_node() -> void:
	run.port_taken = false
	run.loot_pending = ""
	if run.blockade_left > 0:
		# The blockade is a line of ships: the next one closes before we can draw breath.
		run.blockade_left -= 1
		run.forced_enemy = Voyage.BLOCKADE_SHIP
		SaveSystem.save_run(run)
		change_screen(Screen.BATTLE)
		return
	Morale.change(run, roundi(Perks.add(run, "morale_per_node")))
	# A day's sailing: the crew drinks its rum ration, or grumbles without one.
	if run.rum > 0:
		run.rum -= 1
	else:
		Morale.change(run, Morale.NO_RUM)
	var caught := Augments.catch_at_sea(run)  # the whaler, if we carry one
	if caught != "":
		run.last_note = caught if run.last_note == "" else run.last_note + " " + caught
	# Steps through the sea follow the map: we're one past the node just finished.
	# node_index is how far across the sea we are (the node's column), for
	# Voyage.progress. The sea ends when we've dealt with its exit.
	var here := int(run.map.get("current", -1))
	var at_exit := false
	if here >= 0:
		var node: Dictionary = run.map["nodes"][here]
		run.node_index = mini(int(node["layer"]) + 1, RunState.NODES_PER_SEA - 1)
		at_exit = str(node["type"]) == "elite" or str(node["type"]) == "boss"
	else:
		run.node_index += 1
	if at_exit:
		run.node_index = 0
		run.sea_number += 1
		run.map = {}  # the next sea's map is drawn when we first see it
		if run.sea_number > RunState.SEAS_PER_RUN:
			end_run(true)
			return
		if run.sea_number == RunState.SEAS_PER_RUN:
			Voyage.enter_sea(run, Voyage.FINAL_SEA)  # the last leg is always the Company's home waters
			var earned := Hub.mark("reached_final_sea")
			run.last_note = "The last sea. The Company's home waters."
			if not earned.is_empty():
				run.last_note += " Word of how far you've come reaches home: the %s will be waiting there." % ", ".join(earned)
		else:
			SaveSystem.save_run(run)
			change_screen(Screen.SEA_CHART)  # choose the next sea
			return
	if run.morale < Morale.MUTINY and run.days - run.last_mutiny >= Morale.MUTINY_GAP:
		# The crew have had enough.
		run.last_mutiny = run.days
		run.forced_event = "mutiny"
		SaveSystem.save_run(run)
		change_screen(Screen.EVENT)
		return
	SaveSystem.save_run(run)
	change_screen(Screen.SHIP)  # look the ship over before choosing where next


## A battle is won: choose the plunder, then sail on. `kind` is "battle" or
## "elite"; `faction` is whose ship she was.
func take_plunder(kind: String, faction := "") -> void:
	run.loot_pending = kind
	run.loot_faction = faction
	SaveSystem.save_run(run)
	change_screen(Screen.LOOT)


## Back to the map after something that happened between nodes (a mutiny).
func resume_map() -> void:
	SaveSystem.save_run(run)
	change_screen(Screen.SEA_MAP)


func end_run(won: bool) -> void:
	var doubloons := run.battles_won + (25 if won else 0)
	last_run_summary = {
		"won": won,
		"epilogue": Voyage.EPILOGUE if won else "",
		"sea_number": mini(run.sea_number, RunState.SEAS_PER_RUN),
		"battles_won": run.battles_won,
		"doubloons": doubloons,
	}
	SaveSystem.add_meta("doubloons", doubloons)
	if won:
		last_run_summary["unlocked"] = Hub.mark("victories")
	SaveSystem.save_meta()
	SaveSystem.delete_run()
	run = null
	change_screen(Screen.GAME_OVER)


## Back to the menu without saving (leaving a fight: the voyage on disk is
## as it was when the fight began).
func leave_to_menu() -> void:
	run = null
	change_screen(Screen.MENU)


func save_and_quit_to_menu() -> void:
	if run != null:
		SaveSystem.save_run(run)
	run = null
	change_screen(Screen.MENU)


# Save if the window is closed mid-run.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and run != null and current_screen != Screen.BATTLE:
		SaveSystem.save_run(run)
