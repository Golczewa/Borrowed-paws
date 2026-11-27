extends CanvasLayer

@onready var _body_label: Label = %BodyLabel
@onready var _status_label: Label = %StatusLabel
@onready var _notice_label: Label = %NoticeLabel


func update_display(actor: String, status: String, notice: String) -> void:
	_body_label.text = actor
	_status_label.text = status
	_notice_label.text = notice
	_notice_label.visible = not notice.is_empty()
