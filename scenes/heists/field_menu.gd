extends CanvasLayer

var session
var overlay := ColorRect.new()
var notes := Label.new()
var resume_button: Button

func configure(active_session: Node, control_help := "") -> void:
	session = active_session
	process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.color = Color("#101722e8")
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.hide()
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 360
	column.add_theme_constant_override("separation", 12)
	center.add_child(column)
	var title := Label.new()
	title.text = session.definition.display_name
	title.add_theme_font_size_override("font_size", 30)
	column.add_child(title)
	var objective := Label.new()
	objective.text = "Dostarcz kotu: %s. Wróć do ciała szopa." % session.definition.loot_name
	column.add_child(objective)
	var help := Label.new()
	help.text = "WASD  Ruch     Spacja  Skok     E  Przejęcie     Z  Wróć do szopa\nLPM  Zdolność gatunku (szarża dzika, wspinaczka wiewiórki)\nPPM  Rozkaz     Q  Odwołaj     B  Transport\nF  Rozmowa     Tab  Prośba     R  Zleć rozmowę\nX  Podnieś / schowaj / oddaj     C  Odłóż     V  Przekaż"
	if not control_help.is_empty():
		help.text = control_help
	column.add_child(help)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes.custom_minimum_size.x = 410
	column.add_child(notes)
	for entry in [["Wróć do gry", _resume], ["Zacznij napad od nowa", _restart], ["Wróć do kryjówki", _leave]]:
		var button := Button.new()
		button.text = entry[0]
		button.pressed.connect(entry[1])
		column.add_child(button)
		if resume_button == null:
			resume_button = button
	if not session.attempt_finished.has_connections():
		session.attempt_finished.connect(_standalone_result)

func _input(event: InputEvent) -> void:
	if session == null or session.finished:
		return
	if session.board.has_method("toggle_journal") and not overlay.visible:
		if event.is_action_pressed("market_journal") or (event.is_action_pressed("ui_cancel") and session.board.hud.journal.visible):
			session.board.toggle_journal()
			get_viewport().set_input_as_handled()
			return
	if not event.is_action_pressed("ui_cancel"):
		return
	if overlay.visible:
		_resume()
	else:
		session.process_mode = Node.PROCESS_MODE_DISABLED
		_refresh_notes()
		overlay.show()
		resume_button.grab_focus()
	get_viewport().set_input_as_handled()

func _refresh_notes() -> void:
	if session.board.has_method("toggle_journal"):
		notes.hide()
		return
	var known := PackedStringArray()
	if session.prep_id == &"info":
		known.append(session.definition.delivery_tip)
	for request: PawRequest in session.definition.requests:
		for reply in request.variants:
			if reply.effect == PawRequestVariant.Effect.CLUE and String(reply.fact_id) in session.facts:
				known.append(reply.text)
	notes.text = "\n".join(known)
	notes.visible = not known.is_empty()

func _standalone_result(result: Dictionary) -> void:
	notes.text = "Kot odebrał zdobycz." if result.success else "Straż zakończyła napad."
	notes.show()
	resume_button.hide()
	overlay.show()

func _resume() -> void:
	overlay.hide()
	session.process_mode = Node.PROCESS_MODE_INHERIT

func _restart() -> void:
	if session.restart_requested.has_connections():
		session.restart_requested.emit()
	else:
		get_tree().reload_current_scene()

func _leave() -> void:
	if session.leave_requested.has_connections():
		session.leave_requested.emit()
	else:
		get_tree().change_scene_to_file("res://scenes/game.tscn")
