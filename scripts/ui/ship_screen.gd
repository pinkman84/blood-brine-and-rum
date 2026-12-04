extends Control
## The ship screen, FTL style: after every node (an empty stretch of sea, a
## battle, an event, a port) you see your own ship before choosing where to
## sail next (GameState.finish_node comes here; "Set sail" goes on to the map).
##
## What you can do here:
##   posts      click a specialist, then a room: where they stand when the
##              next fight starts (saved as the crew entry's "post")
##   guns       which shot the guns are loaded with when a fight starts
##              (run.loaded_ammo); only shot you have, and that works
##   repairs    patch the hull, mend sails, tend the wounded, for gold; dearer
##              than in port (SEA_* below)
##   augments   throw one over the side (click twice to be sure)
## The left side shows the ship, the middle the state of the ship and crew,
## the right a scrolling column of orders.

const BG_COLOR := Color("2f5a73")
const SHIP_POS := Vector2(92, 200)
const SHIP_HEIGHT := 300.0  # tall ships are drawn smaller to fit
const FONT_SIZE := 10
const REPAIR_LOT := 5  # hull or sails per purchase
const SEA_HULL_COST := 3  # gold per hull point at sea (cheaper in port)
const SEA_SAILS_COST := 1  # gold per sail point
const TEND_COST := 10  # gold for the surgeon's chest
const TEND_HEAL := 25  # health every specialist recovers

var _run: RunState
var _view: ShipView
var _crew: Array = []  # BattleCrew, for drawing and moving
var _selected: BattleCrew = null
var _info: Label
var _buttons: VBoxContainer
var _note := ""
var _drop := ""  # augment id waiting for a second click to throw over


func _ready() -> void:
	_run = GameState.run
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var theme_ := Theme.new()
	theme_.default_font_size = FONT_SIZE
	theme = theme_

	var bg := ColorRect.new()
	bg.color = BG_COLOR
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var ship_data := Data.get_item("ships", _run.ship_id)
	_view = ShipView.new()
	_view.setup(ship_data)
	_view.sails_ratio = float(_run.sails) / maxf(1.0, _run.max_sails)
	var layout := Data.get_item("layouts", str(ship_data.get("layout", "sloop")))
	var height := float(layout.get("rows", 8)) * ShipView.CELL + ShipView.BOW_LENGTH + ShipView.HULL_MARGIN * 2.0
	var fit := minf(1.0, SHIP_HEIGHT / height)
	_view.scale = Vector2(fit, fit)
	_view.position = SHIP_POS
	_view.base_position = SHIP_POS
	add_child(_view)
	_crew = BattleCrew.place_all(_view, _run.crew)
	_view.crew = _crew

	var title := Label.new()
	title.text = str(ship_data.get("name", "Your ship"))
	title.add_theme_font_size_override("font_size", 18)
	title.position = Vector2(12, 6)
	add_child(title)

	_info = Label.new()
	_info.position = Vector2(190, 36)
	_info.size = Vector2(210, 318)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_info)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(410, 36)
	scroll.size = Vector2(220, 318)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_buttons = VBoxContainer.new()
	_buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons.add_theme_constant_override("separation", 3)
	scroll.add_child(_buttons)
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hovered := _view.room_at(_view.get_local_mouse_position())
		_view.hover_room_id = str(hovered.get("id", "")) if _selected != null else ""
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		_select(null)
	elif click.button_index == MOUSE_BUTTON_LEFT:
		var point := _view.get_local_mouse_position()
		var who := _view.crew_at(point)
		if who != null:
			_select(who)
		elif _selected != null:
			_post(_selected, _view.room_at(point))
	get_viewport().set_input_as_handled()


func _select(c: BattleCrew) -> void:
	_selected = c
	_view.selected = c
	_view.hover_room_id = ""
	_view.queue_redraw()
	_refresh()


## Moves a specialist to a free spot in a room; that's where they'll start the next fight.
func _post(c: BattleCrew, room: Dictionary) -> void:
	if room.is_empty() or room["id"] == c.room_id:
		return
	var cell: Variant = BattleCrew.free_cell(_view, room, _crew, c)
	if cell == null:
		_note = "No room for anyone else in there."
	else:
		c.room_id = str(room["id"])
		c.pos = cell
		c.target = cell
		c.source["post"] = c.room_id
		_note = "%s will start the next fight at the %s." % [c.crew_name, _room_name(room)]
		SaveSystem.save_run(_run)
	_select(null)


func _rebuild() -> void:
	for b in _buttons.get_children():
		b.queue_free()
	_add_button("Set sail", _set_sail)
	_add_button("Guns loaded with: %s (change)" % _ammo_name(_run.loaded_ammo), _next_ammo)
	if _run.hull < _run.max_hull:
		_add_button("Patch the hull: +%d hull (%d gold)" % [REPAIR_LOT, REPAIR_LOT * SEA_HULL_COST], _repair.bind("hull"), _run.gold >= REPAIR_LOT * SEA_HULL_COST)
	if _run.sails < _run.max_sails:
		_add_button("Mend the sails: +%d sails (%d gold)" % [REPAIR_LOT, REPAIR_LOT * SEA_SAILS_COST], _repair.bind("sails"), _run.gold >= REPAIR_LOT * SEA_SAILS_COST)
	if _run.crew.any(func(m: Dictionary) -> bool: return int(m.get("health", 100)) < 100):
		_add_button("Tend the wounded: +%d health each (%d gold)" % [TEND_HEAL, TEND_COST], _tend, _run.gold >= TEND_COST)
	for id: Variant in _run.augments:
		var aug := str(id)
		var text := "Really throw %s over? Click again" % Augments.name_of(aug) if _drop == aug else "Throw %s over the side" % Augments.name_of(aug)
		_add_button(text, _throw_over.bind(aug))
	_refresh()


func _add_button(text: String, action: Callable, enabled := true) -> void:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	_buttons.add_child(b)


func _refresh() -> void:
	var lines: Array[String] = []
	if _note != "":
		lines.append(_note)
		lines.append("")
	lines.append("Hull %d/%d   Sails %d/%d   Gold %d" % [_run.hull, _run.max_hull, _run.sails, _run.max_sails, _run.gold])
	lines.append("Hands %d/%d   Morale %d (%s)   Rum %d" % [_run.hands, _run.max_hands, _run.morale, Morale.mood(_run.morale), _run.rum])
	lines.append("")
	lines.append("Crew (click one, then a room, to set where they start a fight):" if _selected == null
		else "Where should %s stand? Click a room (right-click to cancel)." % _selected.crew_name)
	for c: BattleCrew in _crew:
		var room := _view.room_by_id(c.room_id)
		lines.append("  %s, %s, %d%% at the %s" % [c.crew_name, Hub.specialist_title(c.source), roundi(c.health), _room_name(room)])
	if _crew.is_empty():
		lines.append("  none aboard")
	lines.append("")
	lines.append("Augments %d/%d: %s" % [_run.augments.size(), Augments.MAX_SLOTS, Augments.names(_run) if not _run.augments.is_empty() else "none"])
	var relics := Perks.relic_names(_run, false)
	lines.append("Relics: %s" % (relics if relics != "" else "none but the Horn"))
	var ammo: Array[String] = []
	for id: Variant in _run.ammo:
		if not BattleShip.is_free_ammo(str(id)):
			ammo.append("%d %s" % [int(_run.ammo[id]), _ammo_name(str(id)).to_lower()])
	lines.append("Shot: %s" % ", ".join(ammo))
	if not _run.cargo.is_empty():
		lines.append("Cargo: %s" % Augments.cargo_text(_run))
	_info.text = "\n".join(lines)


func _room_name(room: Dictionary) -> String:
	match str(room.get("type", "")):
		"guns":
			return "%s guns" % ("starboard" if room.get("side", "") == "starboard" else "port")
		"sickbay":
			return "sickbay"
		"helm":
			return "helm"
		"magazine":
			return "magazine"
		"sails":
			return "mainmast"
		"hold":
			return "hold"
	return str(room.get("type", "deck"))


func _ammo_name(id: String) -> String:
	return str(Data.get_item("ammo", id).get("name", id))


## Cycles the guns through the shot we have that works.
func _next_ammo() -> void:
	var options: Array[String] = []
	for id: Variant in _run.ammo:
		var a := str(id)
		if BattleShip.WORKING_AMMO.has(a) and (BattleShip.is_free_ammo(a) or int(_run.ammo[id]) > 0):
			options.append(a)
	if not options.has("round_shot"):
		options.push_front("round_shot")
	_run.loaded_ammo = options[(options.find(_run.loaded_ammo) + 1) % options.size()]
	_note = "The guns will be loaded with %s." % _ammo_name(_run.loaded_ammo).to_lower()
	SaveSystem.save_run(_run)
	_rebuild()


func _repair(what: String) -> void:
	if what == "hull":
		_run.gold -= REPAIR_LOT * SEA_HULL_COST
		_run.hull = mini(_run.max_hull, _run.hull + REPAIR_LOT)
		_note = "The carpenter's mates patch the worst of it."
	else:
		_run.gold -= REPAIR_LOT * SEA_SAILS_COST
		_run.sails = mini(_run.max_sails, _run.sails + REPAIR_LOT)
		_note = "New canvas bent on."
	SaveSystem.save_run(_run)
	_rebuild()


func _tend() -> void:
	_run.gold -= TEND_COST
	for m: Dictionary in _run.crew:
		m["health"] = mini(100, int(m.get("health", 100)) + TEND_HEAL)
	for c: BattleCrew in _crew:
		c.health = float(c.source["health"])
	_note = "Lint, laudanum and a stiff drink. The wounded mend."
	SaveSystem.save_run(_run)
	_rebuild()


func _throw_over(id: String) -> void:
	if _drop != id:
		_drop = id
		_rebuild()
		return
	_run.augments.erase(id)
	_drop = ""
	_note = "%s goes over the side." % Augments.name_of(id)
	SaveSystem.save_run(_run)
	_rebuild()


func _set_sail() -> void:
	SaveSystem.save_run(_run)
	GameState.change_screen(GameState.Screen.SEA_MAP)
