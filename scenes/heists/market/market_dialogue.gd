extends RefCounted

signal completed(topic: StringName, heard_last_line: bool)

const TIMELINES := {
	&"cat_main": preload("res://content/conversations/market/briefing.dtl"),
	&"rumour": preload("res://content/conversations/market/rumour.dtl"),
	&"den": preload("res://content/conversations/market/den.dtl"),
	&"tavern": preload("res://content/conversations/market/tavern.dtl"),
	&"secretary_chat": preload("res://content/conversations/market/secretary_chat.dtl"),
	&"audience": preload("res://content/conversations/market/audience.dtl"),
}

var cast: Dictionary
var topic: StringName
var anchor: Node3D
var speaker: Node3D
var listener: Node3D
var speaker_id: StringName
var line := ""
var seconds_left := 0.0
var awaiting_choice := false
var heard_line := false
var participants := {}
var player: DioramaTimeline
var resting: Dictionary[Node3D, Vector3] = {}
var original_flip: Dictionary[AnimalCharacter, bool] = {}
var table_tweens: Array[Tween] = []


func _init() -> void:
	for id in TIMELINES:
		var timeline: DialogicTimeline = TIMELINES[id]
		timeline.process()
		var actors: Array[StringName] = []
		for event in timeline.events:
			if event is DialogicTextEvent and not actors.has(event.character_identifier):
				actors.append(event.character_identifier)
		participants[id] = actors


func start(id: StringName, station: Node3D, facts: Dictionary) -> void:
	cancel()
	topic = id
	anchor = station
	player = DioramaTimeline.new()
	station.add_child(player)
	player.presented.connect(_show_line)
	player.timeline_ended.connect(_finished)
	player.play(TIMELINES[id], facts)


func advance() -> void:
	if player:
		player.advance_line()


func choose(index: int) -> void:
	var options := player.choices()
	if awaiting_choice and index >= 0 and index < options.size():
		player.choose(player.option_key(options[index]))


func _finished() -> void:
	var finished_topic := topic
	var heard := heard_line
	cancel()
	completed.emit(finished_topic, heard)


func tick(delta: float) -> void:
	# Use the conversation clock so the gestures also freeze when the journal opens.
	for tween in table_tweens:
		if tween.is_valid():
			tween.custom_step(delta)
	if awaiting_choice:
		return
	seconds_left -= delta
	if seconds_left <= 0:
		advance()


func _show_line() -> void:
	var at_table := topic in [&"tavern", &"secretary_chat"]
	if at_table:
		_stop_table_tweens()
	else:
		_release()
	heard_line = false
	speaker_id = player.speaker
	speaker = cast.get(speaker_id)
	listener = cast.get(player.listener)
	line = player.words
	awaiting_choice = player.awaiting_choice
	if awaiting_choice:
		var options := player.choices()
		var entries := PackedStringArray()
		for index in options.size():
			entries.append("%d   %s" % [index + 1, options[index].text])
		line = "\n".join(entries)
	seconds_left = clampf(1.1 + line.length() / 17.0, 2.4, 6.0)
	if speaker and listener:
		if at_table:
			_turn_at_table(speaker, listener, player.pose, player.motion != "still" and not awaiting_choice)
			_turn_at_table(listener, speaker, &"look", false)
		else:
			_pose(speaker, listener, player.pose, player.motion)
			_pose(listener, speaker, &"look", "still")


func _turn_at_table(actor: Node3D, other: Node3D, pose: StringName, speaking: bool) -> void:
	var animal := actor as AnimalCharacter
	var figure := animal.visuals if animal else actor
	if not resting.has(figure):
		resting[figure] = figure.rotation
	var rest := resting[figure]
	var direction := figure.get_parent_node_3d().global_basis.inverse() * (other.global_position - actor.global_position)
	var side := 1.0
	if animal:
		if not original_flip.has(animal):
			original_flip[animal] = animal.sprite.flip_h
		animal.set_ai_direction(Vector3.ZERO)
		animal.sprite.flip_h = direction.x < 0.0
		# The wooden animal already turns its inner cutout half a turn when flipped.
		side = -1.0 if animal.sprite.flip_h else 1.0
		FigurePoses.apply(actor, pose, other, "still")
	var yaw := atan2(-direction.z * side, direction.x * side)
	yaw = figure.rotation.y + angle_difference(figure.rotation.y, yaw)
	var tween := player.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.pause()
	table_tweens.append(tween)
	tween.tween_property(figure, "rotation:y", yaw, 0.23)
	tween.parallel().tween_property(figure, "rotation:z", rest.z, 0.23)
	if speaking:
		var accent := _rock_at_table.bind(figure, yaw, rest.z, side)
		for beat_pair in ceili(seconds_left / 1.86):
			if beat_pair > 0:
				tween.tween_interval(0.75)
			FigurePoses.append_speech_beats(tween, accent)


func _rock_at_table(amount: float, figure: Node3D, yaw: float, rest_roll: float, side: float) -> void:
	figure.rotation.y = yaw + deg_to_rad(7.0) * amount
	figure.rotation.z = rest_roll - deg_to_rad(3.8) * side * amount


func _stop_table_tweens() -> void:
	for tween in table_tweens:
		tween.kill()
	table_tweens.clear()


func _pose(actor: Node3D, other: Node3D, pose: StringName, motion: String) -> void:
	if actor is AnimalCharacter and not actor.is_active_player:
		actor.sprite.flip_h = other.global_position.x < actor.global_position.x
		actor.set_ai_direction(Vector3.ZERO)
	if actor.is_in_group(&"market_bystander"):
		resting[actor] = actor.rotation
		actor.rotation.y += 0.23 * signf(other.global_position.x - actor.global_position.x)
		actor.rotation.z += 0.06 if motion == "accent" else 0.0
	else:
		FigurePoses.apply(actor, pose, other, motion)


func _release() -> void:
	_stop_table_tweens()
	for actor in [speaker, listener]:
		if is_instance_valid(actor):
			FigurePoses.release(actor)
	for figure in resting:
		figure.rotation = resting[figure]
	resting.clear()
	for animal in original_flip:
		animal.sprite.flip_h = original_flip[animal]
	original_flip.clear()


func cancel() -> void:
	if is_instance_valid(player):
		player.queue_free()
	player = null
	_release()
	topic = &""
	anchor = null
	speaker = null
	listener = null
	speaker_id = &""
	awaiting_choice = false
	heard_line = false
	line = ""
