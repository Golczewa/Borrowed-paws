extends Control

signal launch_requested(heist_id: StringName, prep_id: StringName)

const PAPER := Color("#f0e1c1")
const BRASS := Color("#e4b871")
const LINE := Color("#596052")
const BUTTON := Color("#263534")
const BUTTON_ACTIVE := Color("#3d4f43")

var catalog: PawCatalog
var profile: CampaignState
var campaign_message := ""
var campaign_blocked := false
var show_result := false

@onready var _diorama = %Diorama
@onready var _map: VBoxContainer = %Map
@onready var _preparations: VBoxContainer = %Preparations
@onready var _description: Label = %Description
@onready var _launch: Button = %Launch
@onready var _cat: Button = %Talk
@onready var _collection: Button = %Collection
@onready var _note: PanelContainer = %Note
@onready var _note_title: Label = %NoteTitle
@onready var _note_body: Label = %NoteBody
@onready var _notice: Label = %CampaignNotice

var _selected: PawHeist
var _prep_id: StringName
var _heist_buttons: Dictionary[StringName, Button] = {}
var _prep_buttons: Dictionary[StringName, Button] = {}
var _map_choices := ButtonGroup.new()
var _prep_choices := ButtonGroup.new()
var _mode: StringName
var _requested := false


func _ready() -> void:
	if catalog == null:
		catalog = load("res://content/catalog.tres") as PawCatalog
	if profile == null:
		profile = CampaignState.new()
	_diorama.display_collection(catalog, profile)
	_notice.text = campaign_message
	_notice.visible = not campaign_message.is_empty()

	for heist in catalog.heists:
		if not profile.is_available(heist):
			continue
		var title := heist.display_name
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
		_show_cat()

	_launch.pressed.connect(_request_launch)
	_cat.pressed.connect(_toggle_note.bind(&"cat"))
	_collection.pressed.connect(_toggle_note.bind(&"collection"))
	var exhibit_count: int = _diorama.exhibited.size()
	_collection.text = "Kolekcja  ·  %d" % exhibit_count
	var bars := %WorldView as Control
	bars.gui_input.connect(_on_world_input)


func _select_heist(heist: PawHeist) -> void:
	if _selected == heist and not _prep_buttons.is_empty():
		return
	_selected = heist
	_heist_buttons[heist.id].set_pressed_no_signal(true)
	_description.text = heist.description
	_prep_id = &""
	for previous in _preparations.get_children():
		_preparations.remove_child(previous)
		previous.queue_free()
	_prep_buttons.clear()

	for id in heist.preparation_ids:
		var text := CampaignPreparation.title(id)
		var button := _choice(text, _prep_choices)
		button.tooltip_text = CampaignPreparation.description(id)
		button.pressed.connect(_select_preparation.bind(id))
		_prep_buttons[id] = button
		_preparations.add_child(button)
	%PrepDetail.text = "Wybierz jedną z pomocy Kota przed wyjściem."
	_update_launch()


func _select_preparation(id: StringName) -> void:
	_prep_id = id
	_prep_buttons[id].set_pressed_no_signal(true)
	%PrepDetail.text = CampaignPreparation.description(id)
	_update_launch()


func _request_launch() -> void:
	if _launch.disabled:
		return
	_requested = true
	_update_launch()
	launch_requested.emit(_selected.id, _prep_id)


func _update_launch() -> void:
	_launch.disabled = _selected == null or _prep_id == &"" or campaign_blocked or _requested
	var result := profile.latest_result()
	if _selected != null and show_result and not result.is_empty() and not result.success \
			and String(_selected.id) == result.heist_id and String(_prep_id) == result.prep_id:
		_launch.text = "Ponów próbę"
	else:
		_launch.text = "Ruszaj na napad"


func _toggle_note(mode: StringName) -> void:
	if _mode == mode:
		_mode = &""
		_note.hide()
	elif mode == &"cat":
		_show_cat()
	else:
		_show_collection()


func _show_cat() -> void:
	_mode = &"cat"
	_note.show()
	var result := profile.latest_result()
	var lines: PackedStringArray
	_note_title.text = "Kot"
	if not result.is_empty():
		var last_heist := catalog.find_heist(StringName(result.heist_id))
		if last_heist != null:
			_note_title.text = "%s  ·  %s" % [
				"Łup dostarczony" if result.success else "Próba zakończona",
				last_heist.display_name,
			]
		lines.append(_cat_result(result, last_heist))
	if profile.has_fact(&"story.returned_letters"):
		lines.append("Pieczęć otworzyła skrzynię z listami. Jeden był dla nas. „Czekałam całą zimę na wiadomość od brata. Dziś list wreszcie dotarł. Dziękuję. — Zosia z leśnej poczty”")
	elif profile.has_fact(&"story.postal_tip"):
		lines.append("Trop ze Składu prowadzi do nocnej sortowni. Zaznaczyłem ją na mapie.")
	elif profile.owns_loot(&"loot.bell"):
		lines.append("Znak na dzwonie prowadzi do nocnej sortowni. Zaznaczyłem ją na mapie.")
	else:
		lines.append("Szukam śladu zaginionych listów. Zacznij od wystawy albo sprawdź przesyłki w Składzie.")
	_note_body.text = "\n".join(lines)


func _cat_result(result: Dictionary, heist: PawHeist) -> String:
	var facts: Array = result.facts
	if not result.success:
		if "alarm" in facts:
			return "Po alarmie strażnik zamknął obchód. Możemy powtórzyć próbę z tą samą pomocą."
		return "Wróciłeś bez łupu. Jeśli chcesz, przygotuję tę samą pomoc na kolejną próbę."
	var loot := "Łup" if heist == null else heist.loot_name
	var lines := PackedStringArray()
	if "case_smashed" in facts:
		lines.append("Słyszałem ten zatrzask aż tutaj. Jak się wydostałeś po opuszczeniu kraty?")
	elif "case_opened_quietly" in facts:
		lines.append("Jeden przy pedale, drugi przy dzwonie. Zatrzask cały, a dzwon nasz.")
	if "recovered" in facts:
		lines.append("Odzyskałeś łup z depozytu straży.")
	if "seen_swap" in facts:
		lines.append("Ktoś widział zmianę ciała.")
	if "alarm" in facts:
		lines.append("Wyprowadziłeś łup mimo alarmu.")
	else:
		lines.append("Udało się bez alarmu.")
	if "exit.side" in facts or "delivered_side" in facts:
		lines.append("Spotkaliśmy się przy bocznym wyjściu.")
	elif "exit.main" in facts or "delivered_main" in facts:
		lines.append("Spotkaliśmy się przy głównym wyjściu.")
	lines.append("%s jest w kolekcji. Wybrano pomoc „%s”." % [loot, CampaignPreparation.title(StringName(result.prep_id))])
	return " ".join(lines)


func _show_collection() -> void:
	_mode = &"collection"
	_note.show()
	_note_title.text = "Kolekcja"
	var items := PackedStringArray()
	for heist in catalog.heists:
		if _diorama.exhibited.has(heist.loot_id):
			items.append(heist.loot_name)
	_note_body.text = "Na półce jest miejsce na łupy z napadów." if items.is_empty() else "  ·  ".join(items)


func _on_world_input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	var target: StringName = _diorama.pick(event.position)
	%WorldView.mouse_default_cursor_shape = Control.CURSOR_ARROW if target == &"" else Control.CURSOR_POINTING_HAND
	if target != &"" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_toggle_note(target)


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
