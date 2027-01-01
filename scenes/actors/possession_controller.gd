class_name PossessionController
extends Node

signal body_changed(previous: AnimalCharacter, current: AnimalCharacter)
signal switch_rejected(reason: StringName)

@export_flags_3d_physics var obstruction_mask: int = 1
var show_target_marker := true
var switch_target: AnimalCharacter:
	get:
		return _switch_target

var active_body: AnimalCharacter:
	get:
		return _active_body
var active_body_id: StringName:
	get:
		return _active_body.body_id if is_instance_valid(_active_body) else &""

var _bodies: Array[AnimalCharacter] = []
var _home_body: AnimalCharacter
var _active_body: AnimalCharacter
var _switch_target: AnimalCharacter
var _target_marker: Label3D

func _ready() -> void:
	# Resolve ownership before any body reads its movement input.
	process_physics_priority = -1
	_target_marker = Label3D.new()
	_target_marker.name = "SwitchTargetMarker"
	_target_marker.text = "[ E ]"
	_target_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_target_marker.font_size = 48
	_target_marker.outline_size = 10
	_target_marker.modulate = Color("#ffd889")
	_target_marker.outline_modulate = Color("#211d24")
	_target_marker.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_target_marker.hide()
	add_child(_target_marker)

func setup(bodies: Array[AnimalCharacter], starting: AnimalCharacter) -> void:
	_bodies = bodies.duplicate()
	_home_body = starting if _bodies.has(starting) else null
	for body in _bodies:
		body.heist_controlled = true
		body.is_active_player = false
		body.set_ai_direction(Vector3.ZERO)

	if is_instance_valid(starting) and _bodies.has(starting) and starting.can_be_possessed and not starting.detained:
		_set_active_body(starting)
	else:
		_set_active_body(null)

func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed(&"return_to_raccoon") and is_instance_valid(_active_body):
		return_home()
		return
	var rejection := _select_switch_target()
	if Input.is_action_just_pressed(&"switch_character"):
		if _switch_target != null:
			_set_active_body(_switch_target)
			_switch_target = null
		else:
			switch_rejected.emit(rejection)

func return_home() -> void:
	if not is_instance_valid(_home_body) or _home_body == _active_body:
		return
	if not _home_body.can_be_possessed or _home_body.detained:
		switch_rejected.emit(&"target_ineligible")
		return
	_switch_target = null
	_set_active_body(_home_body)

func _process(_delta: float) -> void:
	_target_marker.visible = show_target_marker and is_instance_valid(_switch_target)
	if _target_marker.visible:
		_target_marker.global_position = _switch_target.get_global_transform_interpolated().origin + Vector3.UP * 2.45

func _select_switch_target() -> StringName:
	_switch_target = null
	var source := _active_body
	if not is_instance_valid(source) or not source.is_active_player:
		return &"no_active_body"
	if source.detained:
		return &"source_detained"

	var candidates: Array[AnimalCharacter] = []
	for overlap in source.swap_area.get_overlapping_bodies():
		var body := overlap as AnimalCharacter
		if body != null and body != source and _bodies.has(body):
			candidates.append(body)

	candidates.sort_custom(func(a: AnimalCharacter, b: AnimalCharacter) -> bool:
		var distance_a := source.global_position.distance_squared_to(a.global_position)
		var distance_b := source.global_position.distance_squared_to(b.global_position)
		if distance_a == distance_b:
			return String(a.body_id) < String(b.body_id)
		return distance_a < distance_b
	)

	var rejection := &"no_target"
	for candidate in candidates:
		var reason := _rejection_reason(source, candidate)
		if reason == &"":
			_switch_target = candidate
			return &""
		if rejection == &"no_target":
			rejection = reason
	return rejection

func _rejection_reason(source: AnimalCharacter, candidate: AnimalCharacter) -> StringName:
	if not candidate.can_be_possessed:
		return &"target_ineligible"
	if candidate.detained:
		return &"target_detained"
	if not _has_clear_path(source, candidate):
		return &"obstructed"
	return &""

func _has_clear_path(source: AnimalCharacter, target: AnimalCharacter) -> bool:
	var offset := Vector3.UP * 0.65
	var query := PhysicsRayQueryParameters3D.create(
		source.global_position + offset, target.global_position + offset, obstruction_mask
	)
	var excluded: Array[RID] = []
	for body in _bodies:
		if is_instance_valid(body):
			excluded.append(body.get_rid())
	query.exclude = excluded
	query.hit_from_inside = true
	return source.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _set_active_body(body: AnimalCharacter) -> void:
	var previous := _active_body
	if is_instance_valid(previous) and previous != body:
		previous.is_active_player = false
	_active_body = body
	if is_instance_valid(_active_body):
		_active_body.set_ai_direction(Vector3.ZERO)
		_active_body.is_active_player = true
	if previous != _active_body:
		body_changed.emit(previous, _active_body)
