class_name PawSocialDebug
extends Node3D

var enabled := false
var _lines := ImmediateMesh.new()
var _material := StandardMaterial3D.new()
var _geometry: MeshInstance3D
var _layer := CanvasLayer.new()
var _report := Label.new()


func _ready() -> void:
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_geometry = MeshInstance3D.new()
	_geometry.mesh = _lines
	_geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_geometry)
	_geometry.top_level = true
	_geometry.global_transform = Transform3D.IDENTITY
	add_child(_layer)
	var panel := PanelContainer.new()
	_layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 16
	panel.offset_right = 494
	panel.offset_top = -16
	panel.offset_bottom = -16
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.11, 0.94)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override(&"panel", style)
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_report.custom_minimum_size.x = 480
	_report.add_theme_font_size_override(&"font_size", 12)
	_report.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_report)
	_layer.hide()
	_geometry.hide()


func toggle() -> void:
	enabled = not enabled
	_layer.visible = enabled
	_geometry.visible = enabled


func update_debug(director: PawSecurityDirector, actors: Array[AnimalCharacter], active: AnimalCharacter, decision: String) -> void:
	var observer := _selected_actor(actors, director.guard)
	if observer == null:
		return
	var destination := String(director.target.body_id) if director.target != null else "brak"
	var memory: PawSecurityDirector.Memory = director.memories.get(observer)
	var observation := "brak"
	if memory != null and not memory.observations.is_empty():
		var entry: PawSecurityDirector.Observation = memory.observations.back()
		var source := "obserwacja" if entry.reporter == &"" else "meldunek od %s" % entry.reporter
		observation = "#%d · %s · %s · %.1fs · %s" % [entry.id, entry.kind, entry.body.body_id, entry.at, source]
		if entry.previous != null:
			observation += " · poprzednie ciało %s" % entry.previous.body_id
	var intent := "rutyna"
	if observer.detained:
		intent = "zatrzymanie"
	elif observer == active:
		intent = "gracz"
	elif director.has_security_assignment(observer):
		intent = "reakcja"
	_report.text = "F3 · wskaż figurkę kursorem\n%s · %s · rola %s · %s\nPamięć %s\nMeldunek %s\nStraż %s · cel %s · alarm %.1fs" % [
		observer.body_id, observer.species_id, observer.role_id, intent, observation,
		director.last_report, director.last_guard_source, destination, director.alarm_left,
	]
	if not decision.is_empty():
		_report.text += "\n" + decision
	_draw(director, observer)


func _selected_actor(actors: Array[AnimalCharacter], fallback: AnimalCharacter) -> AnimalCharacter:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return fallback
	var nearest := fallback
	var distance := 55.0
	var cursor := get_viewport().get_mouse_position()
	for actor in actors:
		var point := actor.global_position + Vector3.UP * 0.85
		if camera.is_position_behind(point):
			continue
		var candidate := cursor.distance_to(camera.unproject_position(point))
		if candidate < distance:
			nearest = actor
			distance = candidate
	return nearest


func _draw(director: PawSecurityDirector, observer: AnimalCharacter) -> void:
	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	var color := Color("a0e0c9")
	var origin := observer.global_position + Vector3.UP * 0.12
	var facing := director.perception.headings[observer]
	var aperture := deg_to_rad(director.settings.sight_half_angle)
	var range_end := facing * director.settings.sight_range
	var previous := origin + range_end.rotated(Vector3.UP, -aperture)
	_segment(origin, previous, color)
	for index in range(1, 13):
		var next := origin + range_end.rotated(Vector3.UP, lerpf(-aperture, aperture, index / 12.0))
		_segment(previous, next, color)
		previous = next
	_segment(origin, previous, color)
	for sample: Array in director.perception.rays.get(observer, []):
		_segment(sample[0], sample[1], Color("ffcb88"))
		if not sample[1].is_equal_approx(sample[2]):
			_segment(sample[1], sample[2], Color("ff796f"))
	var course: PawSecurityDirector.Course = director.courses.get(observer)
	if course != null and course.motion.route != null:
		var path := course.motion.agent.get_current_navigation_path()
		for index in range(1, path.size()):
			_segment(path[index - 1] + Vector3.UP * 0.16, path[index] + Vector3.UP * 0.16, Color("89bdff"))
	if director.target != null and observer == director.guard:
		var point := director.last_known_position + Vector3.UP * 0.2
		_segment(point - Vector3.RIGHT * 0.25, point + Vector3.RIGHT * 0.25, Color("ff796f"))
		_segment(point - Vector3.FORWARD * 0.25, point + Vector3.FORWARD * 0.25, Color("ff796f"))
	_lines.surface_end()


func _segment(start: Vector3, end: Vector3, color: Color) -> void:
	_lines.surface_set_color(color)
	_lines.surface_add_vertex(start)
	_lines.surface_set_color(color)
	_lines.surface_add_vertex(end)
