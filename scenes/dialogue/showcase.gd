extends "res://scenes/dialogue/two_actor_dialogue.gd"

const DEMO := preload("res://content/conversations/showcase.dtl")
const MOVEMENT_HINT := "WASD  Ruch     Spacja  Skok"


func _ready() -> void:
	super()
	_raccoon.heist_controlled = true
	$Camera.follow(_raccoon)
	%DialogueContext.text = MOVEMENT_HINT
	_play()


func _physics_process(_delta: float) -> void:
	var offset: Vector3 = _raccoon.global_position - _cat_figure.global_position
	var distance_squared := Vector2(offset.x, offset.z).length_squared()
	if _dialogue == null:
		var nearby := distance_squared <= interaction_radius ** 2
		%PromptText.text = "X   Porozmawiaj z kotem" if nearby else MOVEMENT_HINT + "     Podejdź do kota"
		if nearby and Input.is_action_just_pressed(&"interact_item"):
			_play()
	elif not _update_dialogue_distance(_cat_figure):
		%PromptText.text = MOVEMENT_HINT + "     Wróć do kota"
	elif Input.is_action_just_pressed(&"ui_cancel"):
		_close_station()
	elif _dialogue.awaiting_choice:
		_read_reply_key()
	elif Input.is_action_just_pressed(&"interact_item"):
		_advance_line()


func _play() -> void:
	_pending_dialogue.append(DEMO)
	_start_dialogue({})
