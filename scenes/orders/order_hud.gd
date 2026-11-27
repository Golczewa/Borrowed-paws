extends CanvasLayer

@onready var _body_label: Label = %BodyLabel
@onready var _status_label: Label = %StatusLabel
@onready var _notice_label: Label = %NoticeLabel
@onready var _social_prompt: Label = %SocialPrompt
@onready var _social_alert: Label = %SocialAlert
@onready var _controls: Label = %Controls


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
