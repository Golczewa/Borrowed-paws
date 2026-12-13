extends CanvasLayer

signal conversation_choice_selected(choice_id: StringName)

@onready var _body_label: Label = %BodyLabel
@onready var _status_label: Label = %StatusLabel
@onready var _notice_label: Label = %NoticeLabel
@onready var _social_prompt: Label = %SocialPrompt
@onready var _social_alert: Label = %SocialAlert
@onready var _controls: Label = %Controls
@onready var _conversation: PanelContainer = %Conversation
@onready var _conversation_speaker: Label = %ConversationSpeaker
@onready var _conversation_line: Label = %ConversationLine
@onready var _conversation_hint: Label = %ConversationHint
@onready var _conversation_choices: VBoxContainer = %ConversationChoices
var _shown_choices: Dictionary


func update_display(actor: String, status: String, notice: String) -> void:
	_body_label.text = actor
	_status_label.text = status
	_notice_label.text = notice
	_notice_label.visible = not notice.is_empty()


func set_debug_controls(enabled: bool) -> void:
	if enabled:
		_controls.text += "\nDebug · G Brama   ·   T Kontrola"


func set_social_status(prompt: String, alert: String) -> void:
	_social_prompt.text = prompt
	_social_prompt.visible = not prompt.is_empty()
	_social_alert.text = alert
	_social_alert.visible = not alert.is_empty()


func set_conversation_caption(speaker: String, line: String, hint: String, choices: Dictionary) -> void:
	_conversation.visible = not line.is_empty() or not choices.is_empty()
	if _conversation.visible:
		_conversation_speaker.text = speaker
		_conversation_speaker.visible = not speaker.is_empty()
		_conversation_line.text = line
		_conversation_line.visible = not line.is_empty()
		_conversation_hint.text = hint
		_conversation_hint.visible = not hint.is_empty()
	if choices != _shown_choices:
		_shown_choices = choices
		for previous in _conversation_choices.get_children():
			_conversation_choices.remove_child(previous)
			previous.queue_free()
		var shortcut := 1
		for id: StringName in choices:
			var button := Button.new()
			button.text = "%d. %s" % [shortcut, choices[id]] if shortcut <= 4 else choices[id]
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.pressed.connect(conversation_choice_selected.emit.bind(id))
			_conversation_choices.add_child(button)
			shortcut += 1
		_conversation_choices.visible = not choices.is_empty()


func is_pointer_on_conversation_choice() -> bool:
	var control := get_viewport().gui_get_hovered_control()
	return control is Button and control.get_parent() == _conversation_choices
