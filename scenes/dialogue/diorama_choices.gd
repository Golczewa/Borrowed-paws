extends "res://addons/dialogic/Modules/Choice/subsystem_choices.gd"
## The scene supplies its own choice buttons (paper, world bubble, or order HUD).

func show_current_question(_instant := true) -> void:
	last_question_info = get_current_question_info()
	question_shown.emit(last_question_info)
	if last_question_info.invalid:
		invalid_question_reached.emit()
		if invalid_choice_behaviour == InvalidChoiceBehaviour.AUTO_SKIP:
			skip_question()


func choose_option(info: Dictionary) -> void:
	_on_choice_selected(info)
