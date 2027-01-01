extends Control

signal journal_requested

@onready var bubble: PanelContainer = $Bubble
@onready var speech_text: Label = $Bubble/Lines/Text
@onready var tail: Polygon2D = $Tail
@onready var listener_tag: Label = $ListenerTag
@onready var addressee: Label = $Bubble/Lines/Header/Addressee
@onready var journal: Control = $Journal
@onready var action_card: PanelContainer = $Action
@onready var swap_card: PanelContainer = $Swap
@onready var risk: Label = $Watch/Row/Risk
@onready var timer: Label = $Watch/Row/Timer
@onready var alert: Label = $Alert

var last_notice := ""
var notice_left := 0.0
var pips: Array[ColorRect] = []


func _ready() -> void:
	for index in 3:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(13, 7)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		$Watch/Row.add_child(pip)
		pips.append(pip)
	$Watch/Row.move_child(timer, -1)
	$NotesButton.pressed.connect(func(): journal_requested.emit())
	$Journal/Paper/Pages/Close.pressed.connect(func(): journal_requested.emit())
	$Journal/Paper/Pages/Goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var entries: Label = $Journal/Paper/Pages/Scroll/Entries
	entries.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speech_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	resized.connect(_size_journal)
	_size_journal()


func _size_journal() -> void:
	alert.custom_minimum_size.x = minf(530, size.x - 32)
	alert.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var page: Control = $Journal/Paper
	page.size = Vector2(minf(510, size.x - 32), minf(440, size.y - 28))
	page.position = ((size - page.size) / 2).round()


func notice(message: String) -> void:
	last_notice = message
	notice_left = 3.2


func watch(points: int, zone: String, countdown: String, delta: float) -> void:
	notice_left = maxf(0, notice_left - delta)
	risk.text = "Podejrzenie  %d/3" % points
	var color := Color("#ff8074") if points == 3 else Color("#ffca65")
	risk.modulate = color if points == 3 else Color.WHITE
	for index in pips.size():
		pips[index].color = color if index < points else Color("#536768")
	timer.visible = not countdown.is_empty()
	timer.text = "   " + countdown
	$Watch.reset_size()
	alert.text = last_notice if notice_left > 0 else zone
	alert.visible = not alert.text.is_empty()


func show_journal(open: bool, objective: String, clues: Dictionary) -> void:
	journal.visible = open
	if open:
		$Journal/Paper/Pages/Goal.text = objective
		var entries := PackedStringArray()
		for clue in clues.values():
			entries.append("•  " + str(clue))
		$Journal/Paper/Pages/Scroll/Entries.text = "\n\n".join(entries) if not entries.is_empty() else "Tu zapiszę to, czego dowiem się na rynku."
		_size_journal()
		$Journal/Paper/Pages/Close.grab_focus()


func identity(role: String, tint: Color, items: String, borrowed: bool) -> void:
	$Identity/Row/Role.text = role
	$Identity/Row/Swatch.color = tint
	$Identity/Row/Items.text = items
	$Identity/Row/Items.visible = not items.is_empty()
	$Identity/Row/ReturnHint.visible = borrowed
	$Identity.reset_size()


func _project(camera: Camera3D, node: Node3D, height: float) -> Vector2:
	if not is_instance_valid(node) or not node.is_visible_in_tree():
		return Vector2.INF
	var point := node.get_global_transform_interpolated().origin + Vector3.UP * height
	if camera.is_position_behind(point):
		return Vector2.INF
	var screen := camera.unproject_position(point)
	return screen if Rect2(Vector2.ZERO, size).has_point(screen) else Vector2.INF


func _fit(card: Control, position_on_screen: Vector2) -> void:
	card.position = position_on_screen.clamp(Vector2(6, 6), (size - card.size - Vector2(6, 6)).max(Vector2(6, 6))).round()


func speaker_in_frame(camera: Camera3D, node: Node3D) -> bool:
	return _speech_tip(camera, node).is_finite()


func _speech_tip(camera: Camera3D, node: Node3D) -> Vector2:
	var head := _project(camera, node, 1.9)
	if head.is_finite():
		return head
	return _project(camera, node, 0.7)


func speech(camera: Camera3D, node: Node3D, who: String, line: String, can_advance: bool, active: Node3D, listener: Node3D, listener_name: String) -> void:
	var tip := _speech_tip(camera, node)
	bubble.visible = tip.is_finite() and not line.is_empty()
	tail.visible = bubble.visible
	listener_tag.hide()
	addressee.visible = bubble.visible and not listener_name.is_empty()
	if not bubble.visible:
		return
	addressee.text = "→  " + listener_name
	var font := speech_text.get_theme_font("font")
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, speech_text.get_theme_font_size("font_size")).x
	speech_text.custom_minimum_size.x = minf(width + 2, minf(246, maxf(1, size.x - 28)))
	$Bubble/Lines/Header/Name.text = who
	$Bubble/Lines/Header/Advance.visible = can_advance
	speech_text.text = line
	bubble.reset_size()
	var below := tip.y < bubble.size.y + 16
	var top := tip.y + 10 if below else tip.y - bubble.size.y - 10
	var left := tip.x - bubble.size.x / 2
	var listener_tip := _speech_tip(camera, listener)
	if listener_tip.is_finite():
		# Leave the space between the two figures open across both speakers' turns.
		left = tip.x - 24.0 if listener_tip.x < tip.x else tip.x - bubble.size.x + 24.0
	_fit(bubble, Vector2(left, top))
	var player_head := _project(camera, active, 1.6)
	if not listener_tip.is_finite() and node != active and player_head.is_finite() and bubble.get_rect().grow(16).has_point(player_head):
		left = tip.x - bubble.size.x + 18.0 if player_head.x >= tip.x else tip.x - 18.0
		_fit(bubble, Vector2(left, bubble.position.y))
	var edge := bubble.position.y + 1 if below else bubble.position.y + bubble.size.y - 1
	var x := clampf(tip.x, bubble.position.x + 12, bubble.position.x + bubble.size.x - 12)
	tail.polygon = PackedVector2Array([Vector2(x - 5, edge), Vector2(x + 5, edge), tip])
	if listener_tip.is_finite() and addressee.visible:
		listener_tag.text = "Słucha · " + listener_name
		listener_tag.reset_size()
		_fit(listener_tag, listener_tip - Vector2(listener_tag.size.x / 2, listener_tag.size.y + 4))
		if listener_tag.get_rect().intersects(bubble.get_rect()):
			var side := bubble.get_rect().end.x + 5 if listener_tip.x >= tip.x else bubble.position.x - listener_tag.size.x - 5
			_fit(listener_tag, Vector2(side, listener_tag.position.y))
			if listener_tag.get_rect().intersects(bubble.get_rect()):
				_fit(listener_tag, Vector2(listener_tip.x - listener_tag.size.x / 2, bubble.get_rect().end.y + 5))
		listener_tag.show()


func _hint(card: PanelContainer, text: String, point: Vector2, avoid: Array[Rect2], below := false) -> void:
	card.visible = point.is_finite() and not text.is_empty()
	if not card.visible:
		return
	card.get_node("Text").text = text
	card.reset_size()
	var offset_y := 8.0 if below else -card.size.y - 4.0
	_fit(card, point + Vector2(-card.size.x / 2, offset_y))
	for rect in avoid:
		if rect.grow(3).intersects(card.get_rect()):
			_fit(card, Vector2(card.position.x, rect.end.y + 5))


func hints(camera: Camera3D, target: Node3D, verb: String, swap: AnimalCharacter, swap_text: String) -> void:
	var avoid: Array[Rect2] = [$Identity.get_rect(), $Watch.get_rect(), $NotesButton.get_rect()]
	if bubble.visible:
		avoid.append(bubble.get_rect())
	if listener_tag.visible:
		avoid.append(listener_tag.get_rect())
	if target != null and target == swap and not verb.is_empty():
		verb += "     " + swap_text
		swap = null
	_hint(action_card, verb, _project(camera, target, 1.1), avoid)
	if action_card.visible:
		avoid.append(action_card.get_rect())
	var feet := _project(camera, swap, 0.0)
	var below := bubble.visible and feet.is_finite()
	_hint(swap_card, swap_text, feet if below else _project(camera, swap, 2.0), avoid, below)
