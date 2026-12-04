extends CanvasLayer
## The pause menu and the sound menu. Autoloaded as `PauseMenu` (see
## project.godot), drawn on top of every screen.
##
## Esc during a voyage (any screen while there's a run, except the menus
## between voyages) opens the pause menu: Continue, Save, Sound, Main menu,
## Quit. The game is paused while it's open. Mid-battle there's no saving:
## the voyage was saved as the fight began (GameState.change_screen), so
## leaving a fight means it starts over when you continue.
##
## Sound: Master, SFX and BGM volume, 0-100%, kept in user://settings.cfg.
## SFX and BGM are audio buses created here (feeding Master); sounds added
## later should play on one of them (AudioStreamPlayer.bus = "SFX" or "BGM").
## The main menu opens the sound menu with open_sound().

const SETTINGS_PATH := "user://settings.cfg"
const BUSES: Array[String] = ["Master", "SFX", "BGM"]
const DEFAULT_VOLUME := 0.8  # 0 to 1
const DIM := Color(0, 0, 0, 0.6)
const PANEL_COLOR := Color("1b2633")
const FONT_SIZE := 12
const PANEL_WIDTH := 220.0
## Screens where Esc does nothing (no voyage under way there).
const NO_PAUSE := ["MENU", "HUB", "SHIP_SELECT", "GAME_OVER"]

var _root: Control
var _box: VBoxContainer
var _title: Label
var _was_paused := false
var _volumes := {}  # bus name -> 0..1


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	_load_settings()
	_build()
	_root.visible = false


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _root.visible:
		close()
	elif GameState.run != null and not NO_PAUSE.has(GameState.screen_name(GameState.current_screen)):
		open_pause()
	else:
		return
	get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _root.visible


func open_pause() -> void:
	_show()
	_title.text = "Paused"
	var run: RunState = GameState.run
	var in_battle := GameState.current_screen == GameState.Screen.BATTLE
	_add("Continue", close)
	if run.practice:
		_add("Save (practice isn't saved)", func() -> void: pass, false)
	elif in_battle:
		_add("Save (not in the middle of a fight)", func() -> void: pass, false)
	else:
		_add("Save", _save)
	_add("Sound", open_sound)
	_add("Main menu", _main_menu)
	_add("Quit", _quit)


func open_sound() -> void:
	var from_pause := _root.visible and GameState.run != null
	_show()
	_title.text = "Sound"
	for bus: String in BUSES:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = {"Master": "Master volume", "SFX": "SFX", "BGM": "BGM"}[bus]
		label.custom_minimum_size = Vector2(90, 0)
		row.add_child(label)
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.step = 5
		slider.value = float(_volumes.get(bus, DEFAULT_VOLUME)) * 100.0
		slider.custom_minimum_size = Vector2(100, 0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.focus_mode = Control.FOCUS_NONE
		row.add_child(slider)
		var pct := Label.new()
		pct.text = "%d%%" % int(slider.value)
		pct.custom_minimum_size = Vector2(36, 0)
		row.add_child(pct)
		slider.value_changed.connect(_on_volume.bind(bus, pct))
		_box.add_child(row)
	_add("Back", open_pause if from_pause else close)


func close() -> void:
	_root.visible = false
	get_tree().paused = _was_paused
	_save_settings()


# --- Actions --------------------------------------------------------------

func _save() -> void:
	SaveSystem.save_run(GameState.run)
	_title.text = "Saved"


func _main_menu() -> void:
	var in_battle := GameState.current_screen == GameState.Screen.BATTLE
	_root.visible = false
	get_tree().paused = false
	if in_battle:
		GameState.leave_to_menu()  # the fight isn't saved; the voyage on disk is from before it
	else:
		GameState.save_and_quit_to_menu()


func _quit() -> void:
	if GameState.run != null and GameState.current_screen != GameState.Screen.BATTLE:
		SaveSystem.save_run(GameState.run)
	_save_settings()
	get_tree().quit()


func _on_volume(value: float, bus: String, pct: Label) -> void:
	_volumes[bus] = value / 100.0
	pct.text = "%d%%" % int(value)
	_apply(bus)


# --- Building and settings ---------------------------------------------------

func _show() -> void:
	if not _root.visible:
		_was_paused = get_tree().paused
	get_tree().paused = true
	_root.visible = true
	for child in _box.get_children():
		if child != _title:
			child.queue_free()


func _add(text: String, action: Callable, enabled := true) -> void:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	_box.add_child(b)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var theme_ := Theme.new()
	theme_.default_font_size = FONT_SIZE
	_root.theme = theme_
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	panel.add_child(_box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_title)


func _make_buses() -> void:
	for bus: String in BUSES:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")


func _apply(bus: String) -> void:
	var i := AudioServer.get_bus_index(bus)
	var v := float(_volumes.get(bus, DEFAULT_VOLUME))
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(i, v <= 0.0)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # missing on first run: defaults
	for bus: String in BUSES:
		_volumes[bus] = float(cfg.get_value("sound", bus, DEFAULT_VOLUME))
		_apply(bus)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for bus: String in BUSES:
		cfg.set_value("sound", bus, _volumes[bus])
	cfg.save(SETTINGS_PATH)
