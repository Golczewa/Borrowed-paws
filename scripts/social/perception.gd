class_name PawPerception
extends RefCounted

const EYE_HEIGHT := 0.8

var headings: Dictionary[AnimalCharacter, Vector3]
var rays: Dictionary[AnimalCharacter, Array]
var _excluded: Array[RID] = []
var _settings: PawSecurity


func _init(settings: PawSecurity, actors: Array[AnimalCharacter]) -> void:
	_settings = settings
	for actor in actors:
		_excluded.append(actor.get_rid())
		var facing := -actor.global_basis.z
		headings[actor] = Vector3(facing.x, 0.0, facing.z).normalized()


func update_facing() -> void:
	for actor in headings:
		var motion := Vector3(actor.velocity.x, 0.0, actor.velocity.z)
		if motion.length_squared() > 0.07:
			headings[actor] = motion.normalized()


func sees(observer: AnimalCharacter, position: Vector3) -> bool:
	var offset := position - observer.global_position
	if offset.length_squared() > _settings.sight_range * _settings.sight_range:
		return false
	var horizontal := Vector3(offset.x, 0.0, offset.z).normalized()
	if not horizontal.is_zero_approx() and headings[observer].dot(horizontal) < cos(deg_to_rad(_settings.sight_half_angle)):
		return false
	var start := observer.global_position + Vector3.UP * EYE_HEIGHT
	var end := position + Vector3.UP * EYE_HEIGHT
	var hit := _trace(observer, start, end)
	# Preserve the recent clear and blocked segments for the inspection overlay.
	var samples: Array = rays.get(observer, [])
	samples.append([start, hit.get("position", end), end])
	if samples.size() > 5:
		samples.pop_front()
	rays[observer] = samples
	return hit.is_empty()


func clear_line(first: AnimalCharacter, second: AnimalCharacter) -> bool:
	var height := Vector3.UP * EYE_HEIGHT
	return _trace(first, first.global_position + height, second.global_position + height).is_empty()


func _trace(actor: AnimalCharacter, start: Vector3, end: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, _settings.obstruction_mask, _excluded)
	query.hit_from_inside = true
	return actor.get_world_3d().direct_space_state.intersect_ray(query)
