@tool
class_name FigurePoses
extends RefCounted

const CATALOG: FigurePoseCatalog = preload("res://scenes/actors/figure_poses.tres")


static func append_speech_beats(tween: Tween, accent: Callable, rise := 0.2, fall := 0.27) -> void:
	tween.tween_method(accent, 0.0, 1.0, rise)
	tween.tween_method(accent, 1.0, 0.0, fall)
	tween.tween_interval(0.17)
	tween.tween_method(accent, 0.0, 0.55, rise)
	tween.tween_method(accent, 0.55, 0.0, fall)


static func ids(actor_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	var library := CATALOG.libraries.get(actor_id) as FigurePoseLibrary
	if library:
		result.assign(library.models.keys())
		for pose in library.rotations:
			if not result.has(pose):
				result.append(pose)
	return result


static func title(pose_id: StringName) -> String:
	return CATALOG.titles.get(pose_id, String(pose_id))


static func scene(actor_id: StringName, pose_id: StringName) -> PackedScene:
	var library := CATALOG.libraries.get(actor_id) as FigurePoseLibrary
	if not library or pose_id not in ids(actor_id):
		return null
	return library.models.get(pose_id, library.models.get(&"neutral"))


static func transform_for(actor_id: StringName, pose_id: StringName) -> Transform3D:
	var library := CATALOG.libraries.get(actor_id) as FigurePoseLibrary
	var angles: Vector3 = library.rotations.get(pose_id, Vector3.ZERO) if library else Vector3.ZERO
	return Transform3D(Basis.from_euler(angles * PI / 180.0), Vector3.ZERO)


static func apply(actor: Node3D, pose_id: StringName, listener: Node3D, motion: String = "still") -> void:
	if actor == null or pose_id.is_empty():
		return
	if actor is AnimalCharacter:
		# A role-bound line can be delivered by any possessed species. Generic
		# stances tilt its own figure, including species without bespoke cutouts.
		var cast_id: StringName = actor.species_id if CATALOG.libraries.has(actor.species_id) else &"requester"
		var library: FigurePoseLibrary = CATALOG.libraries[cast_id]
		for figure in actor.visuals.get_children():
			if figure.has_method(&"set_dialogue_stance"):
				var model: PackedScene = library.models.get(pose_id) if pose_id != &"neutral" else null
				figure.set_dialogue_stance(transform_for(cast_id, pose_id), model, motion != "still")
	elif actor.has_method(&"show_dialogue_pose"):
		var model := scene(&"cat", pose_id)
		if model:
			actor.show_dialogue_pose(model, listener.global_position if listener else actor.global_position)


static func release(actor: Node3D) -> void:
	if not is_instance_valid(actor):
		return
	if actor is AnimalCharacter:
		for figure in actor.visuals.get_children():
			if figure.has_method(&"set_dialogue_stance"):
				figure.set_dialogue_stance(Transform3D.IDENTITY, null)
	elif actor.has_method(&"end_dialogue") and actor.in_conversation:
		actor.end_dialogue()
