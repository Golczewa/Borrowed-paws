extends Node3D

@export_node_path("AnimalCharacter") var raccoon_path: NodePath
@export_node_path("Node3D") var cat_figure_path: NodePath
@export var interaction_radius := 1.65
@export var conversation_leave_radius := 2.65

@onready var _raccoon: AnimalCharacter = get_node(raccoon_path)
@onready var _cat_figure = get_node(cat_figure_path)
@onready var _visuals_rest := _raccoon.visuals.transform
@onready var _dialogue_choices: VBoxContainer = %DialogueChoices

const CAT := &"cat"
const RACCOON := &"raccoon"
const REPLY_ACTIONS := [&"dialogue_reply_1", &"dialogue_reply_2", &"dialogue_reply_3", &"dialogue_reply_4"]

var _dialogue: DioramaTimeline
var _pending_dialogue: Array[DialogicTimeline] = []
var _context := {}
var _speech: Tween


func _ready() -> void:
	%NextLine.pressed.connect(_advance_line)
	%EndDialogue.pressed.connect(_close_station)


func _start_dialogue(context: Dictionary) -> void:
	_context = context
	_dialogue = DioramaTimeline.new()
	add_child(_dialogue)
	_dialogue.presented.connect(_show_line)
	_dialogue.timeline_ended.connect(_continue_dialogue)
	%Prompt.hide()
	%DialoguePanel.show()
	_continue_dialogue()


func _close_station() -> void:
	if _dialogue != null:
		_stop_speech()
		_dialogue.queue_free()
		_dialogue = null
		_pending_dialogue.clear()
		_clear_dialogue_choices()
		FigurePoses.release(_cat_figure)
		FigurePoses.release(_raccoon)
	%DialoguePanel.hide()
	%Prompt.show()


func _advance_line() -> void:
	if _dialogue != null:
		_dialogue.advance_line()


func _update_dialogue_distance(station: Node3D) -> bool:
	if _dialogue == null:
		return false
	var offset := _raccoon.global_position - station.global_position
	var nearby := Vector2(offset.x, offset.z).length_squared() <= conversation_leave_radius ** 2
	if %DialoguePanel.visible != nearby:
		%DialoguePanel.visible = nearby
		%Prompt.visible = not nearby
		if nearby and _dialogue.showing:
			_show_line()
		elif not nearby:
			_stop_speech()
			FigurePoses.release(_cat_figure)
			FigurePoses.release(_raccoon)
	return nearby


func _continue_dialogue() -> void:
	if _pending_dialogue.is_empty():
		_close_station()
	else:
		_dialogue.play(_pending_dialogue.pop_front(), _context)


func _show_line() -> void:
	if not %DialoguePanel.visible:
		return
	_stop_speech()
	_clear_dialogue_choices()
	var line := _dialogue
	var speaker := _dialogue_actor(line.speaker)
	var listener := _dialogue_actor(line.listener)
	var cat_speaks := line.speaker == CAT
	if speaker != null:
		var faces: Node3D = listener if listener != null else (_raccoon if cat_speaks else _cat_figure)
		FigurePoses.apply(speaker, line.pose, faces)
		%DialogueSpeaker.text = "Kot" if cat_speaks else "Szop"
	if listener != null and not line.listener_pose.is_empty():
		var faces: Node3D = speaker if speaker != null else (_raccoon if line.listener == CAT else _cat_figure)
		FigurePoses.apply(listener, line.listener_pose, faces, "still")
	if not line.words.is_empty():
		%DialogueWords.text = line.words
	var is_choice := line.awaiting_choice
	%NextLine.visible = not is_choice and (not line.last_line or not _pending_dialogue.is_empty())
	%EndKey.text = "Esc" if is_choice or %NextLine.visible else "X"
	if is_choice:
		_show_dialogue_choices()

	if speaker == null or line.motion == "still":
		return
	_speech = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var accent := _accent_cat if cat_speaks else _accent_raccoon
	var rise := 0.2 if cat_speaks else 0.12
	var fall := 0.27 if cat_speaks else 0.16
	FigurePoses.append_speech_beats(_speech, accent, rise, fall)


func _show_dialogue_choices() -> void:
	var options := _dialogue.choices()
	for index in options.size():
		var option: Dictionary = options[index]
		var button := Button.new()
		button.text = option.text
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.y = 28
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pressed.connect(_choose_dialogue_reply.bind(_dialogue.option_key(option)))
		_dialogue_choices.add_child(button)
		if index < REPLY_ACTIONS.size():
			_add_reply_keycap(button, str(index + 1))
	_dialogue_choices.show()


func _add_reply_keycap(button: Button, title: String) -> void:
	var key := Label.new()
	key.text = title
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_stylebox_override("normal", %EndKey.get_theme_stylebox("normal"))
	button.add_child(key)
	key.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	key.offset_left = 8.0
	key.offset_right = 30.0
	key.offset_top = -9.0
	key.offset_bottom = 9.0


func _read_reply_key() -> void:
	var options := _dialogue.choices()
	for index in mini(options.size(), REPLY_ACTIONS.size()):
		if Input.is_action_just_pressed(REPLY_ACTIONS[index]):
			_choose_dialogue_reply(_dialogue.option_key(options[index]))
			return


func _clear_dialogue_choices() -> void:
	_dialogue_choices.hide()
	for button in _dialogue_choices.get_children():
		_dialogue_choices.remove_child(button)
		button.queue_free()


func _choose_dialogue_reply(id: StringName) -> void:
	if _dialogue == null or not _dialogue.awaiting_choice:
		return
	_dialogue.choose(id)


func _dialogue_actor(actor_id: StringName) -> Node3D:
	match actor_id:
		CAT:
			return _cat_figure
		RACCOON:
			return _raccoon
	return null


func _accent_cat(amount: float) -> void:
	_cat_figure.speech_accent = amount


func _accent_raccoon(amount: float) -> void:
	_raccoon.visuals.transform = _visuals_rest.translated(Vector3.UP * 0.11 * amount)


func _stop_speech() -> void:
	if _speech != null:
		_speech.kill()
	_accent_cat(0.0)
	_accent_raccoon(0.0)
