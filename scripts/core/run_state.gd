class_name RunState
extends RefCounted
## Everything about the current voyage. Converted to and from a Dictionary
## for saving. When you add a field, add it to to_dict() and from_dict().

const SEAS_PER_RUN := 5
const NODES_PER_SEA := SeaMapGen.LAYERS  # columns across a sea's chart, entrance to exit
const START_HANDS := 0.8  # a run starts with this share of the ship's hands

var run_seed: int = 0
var ship_id: String = ""
var sea_number: int = 1  # which sea of the run we're in, 1-based
var node_index: int = 0  # how far across the current sea we are (chart column)
var gold: int = 0
var hull: int = 0
var max_hull: int = 0
var sails: int = 0
var max_sails: int = 0
var hands: int = 0  # general crew: a resource, not individuals
var max_hands: int = 0
var crew: Array[Dictionary] = []  # specialists, each { name, role, level, health, post? }
var ammo: Dictionary = {}  # ammo id -> rounds
var prisoners: int = 0  # held below for ransom at a trading post
var morale: int = Morale.START
var rum: int = Morale.START_RUM  # rations; the crew drinks one per node
var days: int = 0  # days at sea this run; one per node
var map: Dictionary = {}  # this sea's node map (SeaMapGen); empty until first shown
var elite_pending := false  # the next battle is the sea's exit fight
var last_note := ""  # a line to show on the map when we return to it
var sea_id := ""  # which sea we're in (data/seas)
var route: Array = []  # sea ids sailed so far, in order
var hunt: int = 0  # the Company's hunt for us, 0 to 100 (see Voyage)
var hunter_pending := false  # the next battle is a Company hunter
var forced_enemy := ""  # an event chose who we fight next (an enemy id)
var seen_events: Array = []  # event ids already met this run (no repeats)
var port_owner := ""  # set when attacking a port, so its fort fights for that faction
var port_taken := false  # we beat this sea's port fort and are ashore in the town
var forced_event := ""  # an event that happens before we sail on (a mutiny)
var last_mutiny := -99  # the day the crew last rose; they don't rise again for a while
var met_captains: Array = []  # elite captains already fought this run
var reputation: Dictionary = {}  # faction id -> -100..100 (see Reputation)
var relics: Array = []  # relic ids we carry (see Perks)
var upgrades: Dictionary = {}  # upgrade id -> level bought (see Perks)
var augments: Array = []  # augment ids fitted, at most Augments.MAX_SLOTS
var loaded_ammo := "round_shot"  # what the guns are loaded with when a fight starts (ship screen)
var cargo: Dictionary = {}  # cargo id -> count, to sell in port (see Augments)
var quests: Dictionary = {}  # quest id -> "active" or "done" this voyage (see Hub)
var boss_pending := false  # the next battle is the Company flagship
var blockade_left := 0  # blockade ships still to fight, one straight after another
var loot_pending := ""  # "battle" or "elite": we've won and are choosing our plunder
var loot_faction := ""  # whose ship it was (her faction's augments can turn up)
var battles_won: int = 0
var battle_pending := false  # a fight has started; continuing the voyage starts it again
var practice := false  # Stumps' practice battle: never saved (see GameState.start_practice)


static func new_run(ship: Dictionary) -> RunState:
	var run := RunState.new()
	run.run_seed = randi()
	run.ship_id = str(ship["id"])
	run.max_hull = int(ship["max_hull"]) + Hub.start_hull()  # the home port's carpenter
	run.hull = run.max_hull
	run.max_sails = int(ship.get("max_sails", 20))
	run.sails = run.max_sails
	run.gold = int(ship.get("starting_gold", 0))
	run.max_hands = int(ship.get("max_hands", 100)) + Hub.start_max_hands()  # the old captain's word
	run.hands = roundi(run.max_hands * minf(1.0, START_HANDS + Hub.start_crew_share()))
	var names: Array = Data.get_item("names", "crew_names").get("values", ["Sailor"])
	var rng := RandomNumberGenerator.new()
	rng.seed = run.run_seed
	for role: Variant in ship.get("starting_crew", []):
		run.crew.append({
			"name": str(names[rng.randi_range(0, names.size() - 1)]),
			"role": str(role),
			"level": 1,
			"health": 100,
		})
	var start_ammo: Dictionary = ship.get("starting_ammo", {})
	for ammo_id: Variant in start_ammo:
		run.ammo[str(ammo_id)] = int(start_ammo[ammo_id])
	Reputation.start(run, ship)
	Perks.give_relic(run, Perks.STARTING_RELIC)
	return run


func to_dict() -> Dictionary:
	return {
		"run_seed": run_seed,
		"ship_id": ship_id,
		"sea_number": sea_number,
		"node_index": node_index,
		"gold": gold,
		"hull": hull,
		"max_hull": max_hull,
		"sails": sails,
		"max_sails": max_sails,
		"hands": hands,
		"max_hands": max_hands,
		"crew": crew,
		"ammo": ammo,
		"prisoners": prisoners,
		"morale": morale,
		"rum": rum,
		"days": days,
		"map": map,
		"elite_pending": elite_pending,
		"sea_id": sea_id,
		"route": route,
		"hunt": hunt,
		"hunter_pending": hunter_pending,
		"forced_enemy": forced_enemy,
		"seen_events": seen_events,
		"port_owner": port_owner,
		"port_taken": port_taken,
		"forced_event": forced_event,
		"last_mutiny": last_mutiny,
		"met_captains": met_captains,
		"reputation": reputation,
		"relics": relics,
		"upgrades": upgrades,
		"augments": augments,
		"cargo": cargo,
		"loaded_ammo": loaded_ammo,
		"loot_pending": loot_pending,
		"loot_faction": loot_faction,
		"quests": quests,
		"boss_pending": boss_pending,
		"blockade_left": blockade_left,
		"battles_won": battles_won,
		"battle_pending": battle_pending,
	}


static func from_dict(data: Dictionary) -> RunState:
	var run := RunState.new()
	run.run_seed = int(data.get("run_seed", 0))
	run.ship_id = str(data.get("ship_id", ""))
	run.sea_number = int(data.get("sea_number", 1))
	run.node_index = int(data.get("node_index", 0))
	run.gold = int(data.get("gold", 0))
	run.hull = int(data.get("hull", 0))
	run.max_hull = int(data.get("max_hull", run.hull))
	run.max_sails = int(data.get("max_sails", 20))
	run.sails = int(data.get("sails", run.max_sails))
	run.max_hands = int(data.get("max_hands", 100))
	run.hands = int(data.get("hands", run.max_hands))
	for member: Variant in data.get("crew", []):
		var m: Dictionary = member
		run.crew.append({
			"name": str(m.get("name", "")),
			"role": str(m.get("role", "")),
			"level": int(m.get("level", 1)),
			"health": int(m.get("health", 100)),
			"post": str(m.get("post", "")),
		})
	var saved_ammo: Dictionary = data.get("ammo", {})
	for ammo_id: Variant in saved_ammo:
		run.ammo[str(ammo_id)] = int(saved_ammo[ammo_id])
	run.battles_won = int(data.get("battles_won", 0))
	run.battle_pending = bool(data.get("battle_pending", false))
	run.prisoners = int(data.get("prisoners", 0))
	run.morale = int(data.get("morale", Morale.START))
	run.rum = int(data.get("rum", Morale.START_RUM))
	run.days = int(data.get("days", 0))
	run.map = data.get("map", {})
	run.elite_pending = bool(data.get("elite_pending", false))
	run.sea_id = str(data.get("sea_id", ""))
	run.route = data.get("route", [])
	run.hunt = int(data.get("hunt", 0))
	run.hunter_pending = bool(data.get("hunter_pending", false))
	run.forced_enemy = str(data.get("forced_enemy", ""))
	run.seen_events = data.get("seen_events", [])
	run.port_owner = str(data.get("port_owner", ""))
	run.port_taken = bool(data.get("port_taken", false))
	run.forced_event = str(data.get("forced_event", ""))
	run.last_mutiny = int(data.get("last_mutiny", -99))
	run.met_captains = data.get("met_captains", [])
	var rep: Dictionary = data.get("reputation", {})
	if rep.is_empty():  # saves from before reputation
		Reputation.start(run, Data.get_item("ships", run.ship_id))
	else:
		for f: Variant in rep:
			run.reputation[str(f)] = int(rep[f])
	run.relics = data.get("relics", [Perks.STARTING_RELIC])
	var ups: Dictionary = data.get("upgrades", {})
	for u: Variant in ups:
		run.upgrades[str(u)] = int(ups[u])
	for a: Variant in data.get("augments", []):
		run.augments.append(str(a))
	run.loaded_ammo = str(data.get("loaded_ammo", "round_shot"))
	var saved_cargo: Dictionary = data.get("cargo", {})
	for c: Variant in saved_cargo:
		run.cargo[str(c)] = int(saved_cargo[c])
	run.loot_pending = str(data.get("loot_pending", ""))
	run.loot_faction = str(data.get("loot_faction", ""))
	run.boss_pending = bool(data.get("boss_pending", false))
	run.blockade_left = int(data.get("blockade_left", 0))
	var saved_quests: Dictionary = data.get("quests", {})
	for q: Variant in saved_quests:
		run.quests[str(q)] = str(saved_quests[q])
	if run.sea_id == "":  # saves from before the sea chart
		run.sea_id = Voyage.START_SEA
		run.route = [Voyage.START_SEA]
	return run


func is_last_node_of_sea() -> bool:
	return node_index >= NODES_PER_SEA - 1
