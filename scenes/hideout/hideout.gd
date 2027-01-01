extends "res://scenes/dialogue/two_actor_dialogue.gd"

signal launch_requested(heist_id: StringName, prep_id: StringName)

const PAPER := Color("#f0e1c1")
const BRASS := Color("#e4b871")
const LINE := Color("#596052")
const BUTTON := Color("#263534")
const BUTTON_ACTIVE := Color("#3d4f43")
const WALK_HINT := "WASD  Ruch     Spacja  Skok     Podejdź do kota lub mapy"
const BRIEFING := preload("res://content/conversations/hideout/briefing.dtl")
const MARKET_REPORT := preload("res://content/conversations/hideout/market_report.dtl")
const MARKET := &"founders_bell"
const FAILED_ATTEMPT := preload("res://content/conversations/hideout/failed_attempt.dtl")
const REPORT_AFTERMATH := preload("res://content/conversations/hideout/report_aftermath.dtl")
const CAMPAIGN_CLUES := preload("res://content/conversations/hideout/campaign_clues.dtl")

const STATION_PROMPTS := {
	&"Map": "X   Rozwiń mapę napadów",
	&"Cat": "X   Porozmawiaj z kotem",
	&"Collection": "X   Obejrzyj kolekcję",
}

var catalog: PawCatalog
var profile: CampaignState
var campaign_message := ""
var campaign_blocked := false
var show_result := false

@onready var _diorama = %Diorama
@onready var _stations: Node3D = %Diorama/Stations
@onready var _map_panel: PanelContainer = %MapPanel
@onready var _map: VBoxContainer = %Map
@onready var _preparations: VBoxContainer = %Preparations
@onready var _description: Label = %Description
@onready var _launch: Button = %Launch
@onready var _note: PanelContainer = %Note
@onready var _note_title: Label = %NoteTitle
@onready var _note_body: Label = %NoteBody
@onready var _notice: Label = %CampaignNotice
@onready var _cat_station: Marker3D = %Diorama/Stations/Cat

var _selected: PawHeist
var _prep_id: StringName
var _heist_buttons: Dictionary[StringName, Button] = {}
var _prep_buttons: Dictionary[StringName, Button] = {}
var _map_choices := ButtonGroup.new()
var _prep_choices := ButtonGroup.new()
var _requested := false
var _explore_hint := WALK_HINT


func _ready() -> void:
	# F6 needs the campaign owner to handle launch requests and saves.
	if get_parent() == get_tree().root:
		get_tree().change_scene_to_file.call_deferred("res://scenes/game.tscn")
		return
	super()
	if catalog == null:
		catalog = load("res://content/catalog.tres") as PawCatalog
	if profile == null:
		profile = CampaignState.new()
	_diorama.display_collection(catalog, profile)
	_notice.text = campaign_message
	_notice.visible = not campaign_message.is_empty()

	for heist in catalog.map_entries():
		if not profile.is_available(heist):
			continue
		var title := heist.display_name
		if heist.id == MARKET:
			title = "1 · " + title
		if profile.completed(heist.id):
			title += "  ·  ukończony"
		var button := _choice(title, _map_choices)
		button.pressed.connect(_select_heist.bind(heist))
		_heist_buttons[heist.id] = button
		_map.add_child(button)
		if _selected == null:
			_selected = heist

	var result := profile.latest_result()
	if not result.is_empty():
		var latest := catalog.find_heist(StringName(result.heist_id))
		if latest != null and _heist_buttons.has(latest.id):
			_selected = latest
	if _selected != null:
		_select_heist(_selected)
	if show_result and not result.is_empty():
		var previous_prep := StringName(result.prep_id)
		if _prep_buttons.has(previous_prep):
			_select_preparation(previous_prep)
		_explore_hint = "WASD  Ruch     Kot czeka na wieści z napadu"

	_launch.pressed.connect(_request_launch)
	%CloseMap.pressed.connect(_close_station)
	%CloseNote.pressed.connect(_close_station)
	%PromptText.text = _explore_hint
	if show_result and not result.is_empty() and result.heist_id == MARKET and result.success:
		_raccoon.global_position = _cat_station.global_position + Vector3(-1.25, 0.06, -0.35)
		_raccoon.reset_physics_interpolation()
		_show_cat()


func _physics_process(_delta: float) -> void:
	if _requested:
		return
	if _map_panel.visible or _note.visible:
		if Input.is_action_just_pressed(&"ui_cancel") or Input.is_action_just_pressed(&"interact_item"):
			_close_station()
		return
	if _update_dialogue_distance(_cat_station):
		if Input.is_action_just_pressed(&"ui_cancel"):
			_close_station()
		elif _dialogue.awaiting_choice:
			_read_reply_key()
		elif Input.is_action_just_pressed(&"interact_item"):
			_advance_line()
		return
	var nearest: StringName = &""
	var best := interaction_radius * interaction_radius
	for station: Marker3D in _stations.get_children():
		var offset := station.global_position - _raccoon.global_position
		var distance := Vector2(offset.x, offset.z).length_squared()
		if distance <= best:
			nearest = station.name
			best = distance
	%PromptText.text = STATION_PROMPTS.get(nearest, _explore_hint)
	if nearest != &"" and Input.is_action_just_pressed(&"interact_item"):
		if nearest != &"Cat":
			_raccoon.is_active_player = false
		%Prompt.hide()
		match nearest:
			&"Map":
				_map_panel.show()
				if _selected != null:
					_heist_buttons[_selected.id].grab_focus()
				else:
					%CloseMap.grab_focus()
			&"Cat":
				_show_cat()
			&"Collection":
				_show_collection()
				%CloseNote.grab_focus()


func _close_station() -> void:
	if _map_panel.visible or _note.visible:
		%Prompt.show()
	else:
		super()
	_map_panel.hide()
	_note.hide()
	_raccoon.is_active_player = true


func _select_heist(heist: PawHeist) -> void:
	if _selected == heist and not _prep_buttons.is_empty():
		return
	_selected = heist
	_heist_buttons[heist.id].set_pressed_no_signal(true)
	_description.text = heist.description
	%PreparationTitle.visible = heist.board != null
	%PrepDetail.visible = heist.board != null
	_prep_id = &""
	for previous in _preparations.get_children():
		_preparations.remove_child(previous)
		previous.queue_free()
	_prep_buttons.clear()

	for id in heist.preparation_ids:
		var text := CampaignPreparation.title(id)
		var detail := CampaignPreparation.description(id)
		if heist.id == MARKET and id == &"info":
			text = "Wskazówka z rynku"
			detail = heist.delivery_tip
		var button := _choice(text, _prep_choices)
		button.tooltip_text = detail
		button.pressed.connect(_select_preparation.bind(id))
		_prep_buttons[id] = button
		_preparations.add_child(button)
	%PrepDetail.text = "Wybierz jedną z pomocy Kota przed wyjściem."
	_update_launch()


func _select_preparation(id: StringName) -> void:
	_prep_id = id
	_prep_buttons[id].set_pressed_no_signal(true)
	%PrepDetail.text = _prep_buttons[id].tooltip_text
	_update_launch()


func _request_launch() -> void:
	if not _map_panel.visible or _launch.disabled:
		return
	_requested = true
	_update_launch()
	launch_requested.emit(_selected.id, _prep_id)


func _update_launch() -> void:
	if _selected != null and _selected.board == null:
		_launch.disabled = true
		_launch.text = "Cel odblokowany · poziom w przygotowaniu"
		return
	_launch.disabled = _selected == null or _prep_id == &"" or campaign_blocked or _requested
	var result := profile.latest_result()
	if _selected != null and show_result and not result.is_empty() and not result.success \
			and String(_selected.id) == result.heist_id and String(_prep_id) == result.prep_id:
		_launch.text = "Ponów próbę"
	else:
		_launch.text = "Ruszaj na napad"


func _show_cat() -> void:
	_explore_hint = WALK_HINT
	%AceOfSpades.hide()
	var result := profile.latest_result()
	var context := {"report.present": not result.is_empty()}
	var last_heist: PawHeist
	%DialogueContext.text = ""
	if not result.is_empty():
		last_heist = catalog.find_heist(StringName(result.heist_id))
		if last_heist != null:
			%DialogueContext.text = "%s  ·  %s" % [
				"Łup dostarczony" if result.success else "Próba zakończona",
				last_heist.display_name,
			]
		context["report.success"] = result.success
		context["loot"] = "Łup" if last_heist == null else last_heist.loot_name
		context["preparation"] = CampaignPreparation.title(StringName(result.prep_id))
		var facts: Array = result.facts
		for fact in facts:
			context["attempt." + String(fact)] = true
		context["report.exit_side"] = "exit.side" in facts or "delivered_side" in facts
		context["report.exit_main"] = "exit.main" in facts or "delivered_main" in facts
		context["report.exit_known"] = context["report.exit_side"] or context["report.exit_main"]

	if result.is_empty():
		_pending_dialogue.append(BRIEFING)
	elif result.heist_id == MARKET:
		_pending_dialogue.append(MARKET_REPORT)
	else:
		if not result.success:
			_pending_dialogue.append(FAILED_ATTEMPT)
		else:
			if last_heist != null and last_heist.report_dialogue != null:
				_pending_dialogue.append(last_heist.report_dialogue)
			_pending_dialogue.append(REPORT_AFTERMATH)
		_pending_dialogue.append(CAMPAIGN_CLUES)
	var saved := profile.to_dict()
	for group in ["loot_ids", "discovery_ids", "known_tip_ids", "fact_ids"]:
		for fact in saved[group]:
			context[fact] = true
	for heist_id in saved.completed_heist_ids:
		context["completed." + str(heist_id)] = true
	_start_dialogue(context)
	_dialogue.signal_event.connect(_on_story_cue)


func _on_story_cue(cue: Variant) -> void:
	if cue == "market_ace":
		%AceOfSpades.show()


func _show_collection() -> void:
	_note.show()
	%CloseNote.text = "Zamknij (Esc)"
	_note_title.text = "Kolekcja"
	var items := PackedStringArray()
	for heist in catalog.heists:
		if _diorama.exhibited.has(heist.loot_id):
			items.append("Szklany diament i as pik" if heist.id == MARKET else heist.loot_name)
	_note_body.text = "Na półce jest miejsce na łupy z napadów." if items.is_empty() else "  ·  ".join(items)


func _choice(title: String, group: ButtonGroup) -> Button:
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.button_group = group
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 35
	button.add_theme_color_override("font_color", PAPER)
	button.add_theme_color_override("font_pressed_color", BRASS)
	button.add_theme_color_override("font_hover_color", PAPER)
	button.add_theme_color_override("font_focus_color", PAPER)
	button.add_theme_stylebox_override("normal", _tile(BUTTON, LINE))
	button.add_theme_stylebox_override("hover", _tile(BUTTON_ACTIVE, LINE))
	button.add_theme_stylebox_override("pressed", _tile(BUTTON_ACTIVE, BRASS))
	var focus := _tile(Color.TRANSPARENT, BRASS)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	return button


func _tile(fill: Color, edge: Color) -> StyleBoxFlat:
	var tile := StyleBoxFlat.new()
	tile.bg_color = fill
	tile.border_color = edge
	tile.set_border_width_all(1)
	tile.set_corner_radius_all(5)
	tile.content_margin_left = 11.0
	tile.content_margin_right = 11.0
	return tile
