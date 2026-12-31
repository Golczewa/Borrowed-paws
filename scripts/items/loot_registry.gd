class_name PawLootRegistry
extends RefCounted

signal moved(loot_id: StringName, previous: Location, current: Location)

enum Place { WORLD, BODY, CONTAINER, DELIVERED }

class Location:
	extends RefCounted

	var place: Place
	var owner: StringName
	var world_transform: Transform3D

	func _init(
		kind: Place,
		holder: StringName = &"",
		pose: Transform3D = Transform3D.IDENTITY,
	) -> void:
		place = kind
		owner = holder
		world_transform = pose


var _locations: Dictionary[StringName, Location]
var _occupants: Dictionary[String, StringName]


func register_world(id: StringName, pose: Transform3D) -> bool:
	if id == &"" or _locations.has(id):
		return false
	_locations[id] = Location.new(Place.WORLD, &"", pose)
	return true


func location_of(id: StringName) -> Location:
	return _locations.get(id)


func held_by(place: Place, owner: StringName) -> StringName:
	return _occupants.get(_slot(place, owner), &"")


func transfer(id: StringName, expected: Location, next: Location) -> bool:
	if expected == null or next == null or _locations.get(id) != expected or expected.place == Place.DELIVERED:
		return false
	if next.place != Place.WORLD and next.owner == &"":
		return false
	if next.place in [Place.BODY, Place.CONTAINER] and held_by(next.place, next.owner) != &"":
		return false

	if expected.place in [Place.BODY, Place.CONTAINER]:
		_occupants.erase(_slot(expected.place, expected.owner))
	if next.place in [Place.BODY, Place.CONTAINER]:
		_occupants[_slot(next.place, next.owner)] = id
	_locations[id] = next
	moved.emit(id, expected, next)
	return true


func _slot(place: Place, owner: StringName) -> String:
	return "%d:%s" % [place, owner]
