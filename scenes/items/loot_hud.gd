extends CanvasLayer

@onready var _lines: Array[Label] = [%Title, %Status, %Goal, %Prompt, %Notice]


func update_display(display: PackedStringArray) -> void:
	for index in _lines.size():
		_lines[index].text = display[index]
		_lines[index].visible = not display[index].is_empty()
