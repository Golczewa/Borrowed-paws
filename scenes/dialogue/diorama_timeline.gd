class_name DioramaTimeline
extends DialogicGameHandler
## A scene-owned Dialogic player. Text and choices use the figurines' world-space UI.
## Independent handlers let delegated conversations run alongside the player's.

signal presented

var speaker: StringName
var listener: StringName
var pose: StringName
var listener_pose: StringName
var motion := "normal"
var words := ""
var awaiting_choice := false
var last_line := false
var showing := false
var ended := false
var _stage_pending := false


func _ready() -> void:
	super()
	Inputs.set_process_input(false)
	Inputs.set_process_unhandled_input(false)
	signal_event.connect(_stage_figures)
	Text.text_started.connect(_display_words)
	Choices.question_shown.connect(_display_choices)


func add_subsystem(subsystem_name: String, script_path: String) -> DialogicSubsystem:
	if subsystem_name == "Choices":
		script_path = "res://scenes/dialogue/diorama_choices.gd"
	return super.add_subsystem(subsystem_name, script_path)


func play(source: DialogicTimeline, context: Dictionary) -> void:
	set_context(context)
	# Dialogic events keep their current handler. Give simultaneous plays separate events.
	var instance := DialogicTimeline.new()
	instance.from_text(source.as_text())
	ended = false
	start_timeline(instance)


func set_context(values: Dictionary) -> void:
	for key in values:
		VAR.var_storage[String(key).replace(".", "_")] = values[key]


func _stage_figures(argument: Variant) -> void:
	if argument is not String or not argument.begins_with("stage|"):
		return
	var fields: PackedStringArray = argument.split("|")
	if fields.size() != 6:
		return
	speaker = fields[1]
	listener = fields[2]
	listener_pose = fields[3]
	motion = fields[4]
	last_line = Expressions.execute_condition(fields[5])
	pose = &""
	words = ""
	_stage_pending = true


func _display_words(info: Dictionary) -> void:
	if not _stage_pending:
		listener = &""
		listener_pose = &""
		motion = "normal"
		last_line = current_event_idx + 1 == current_timeline_events.size()
	_stage_pending = false
	var character: DialogicCharacter = info.character
	speaker = character.get_identifier() if character else ""
	pose = info.portrait
	words = info.text
	# The diorama renders a complete line in one frame. A standard Dialogic layout
	# emits this acknowledgement when its typewriter finishes.
	Text.text_finished.emit.call_deferred(info)
	if not Choices.is_question(current_event_idx):
		showing = true
		presented.emit()


func _display_choices(_info: Dictionary) -> void:
	_stage_pending = false
	awaiting_choice = true
	showing = true
	presented.emit()


func choices() -> Array:
	if not showing or not awaiting_choice:
		return []
	return Choices.get_current_question_info().choices.filter(func(option: Dictionary) -> bool:
		return option.visible and not option.disabled)


func choose(id: StringName) -> void:
	for option: Dictionary in choices():
		if option_key(option) == id:
			awaiting_choice = false
			showing = false
			Choices.call("choose_option", option)
			return


func option_key(option: Dictionary) -> StringName:
	return StringName(str(option.get("id", option.event_index)))


func advance_line() -> void:
	if showing and not awaiting_choice:
		showing = false
		Inputs.dialogic_action.emit()


func end_timeline(_skip_ending := false) -> void:
	_cleanup_previous_event()
	current_timeline = null
	current_timeline_events = []
	showing = false
	awaiting_choice = false
	ended = true
	timeline_ended.emit()
