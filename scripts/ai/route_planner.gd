class_name PawRoutePlanner
extends RefCounted

const SNAP_DISTANCE := 0.95
const ENDPOINT_DISTANCE := 0.20

class Route:
	var origin: Vector3
	var requested: Vector3
	var destination: Vector3
	var path: PackedVector3Array
	var layers: int
	var reason: String

	func is_legal() -> bool:
		return reason.is_empty() and not path.is_empty()


var map: RID
var gates: Array[PawNavigationGate] = []
var access_regions: Array[PawAccessRegion] = []

var _public_layers: int
var _all_layers: int
var _access_by_region: Dictionary[RID, PawAccessRegion]


func _init(board: Node3D) -> void:
	map = board.get_world_3d().get_navigation_map()
	for node in board.find_children("*", "", true, false):
		if node is NavigationRegion3D:
			_all_layers |= node.navigation_layers
			if node is PawAccessRegion:
				access_regions.append(node)
				_access_by_region[node.get_rid()] = node
			else:
				_public_layers |= node.navigation_layers
		elif node is PawNavigationGate:
			gates.append(node)


func plan(origin: Vector3, requested: Vector3, role_id: StringName) -> Route:
	var route := Route.new()
	route.origin = origin
	route.requested = requested
	route.destination = requested
	route.layers = layers_for(role_id)
	if NavigationServer3D.map_get_iteration_id(map) == 0 or _all_layers == 0:
		route.reason = "Nawigacja planszy jest niedostępna."
		return route

	var target := NavigationServer3D.map_get_closest_point(map, requested)
	var source := NavigationServer3D.map_get_closest_point(map, origin)
	if target.distance_to(requested) > SNAP_DISTANCE:
		route.reason = "Wybrany punkt jest poza przejściem."
		return route
	if _flat_distance(source, origin) > SNAP_DISTANCE:
		route.reason = "Wykonawca jest poza przejściem."
		return route

	var source_access := _access_at(origin)
	if source_access != null and not source_access.allows(role_id):
		route.reason = "Brak dostępu do miejsca wykonawcy (%s)." % source_access.display_name
		return route

	route.destination = target
	route.path = _path(origin, target, route.layers)
	var target_access := _access_at(requested)
	if target_access != null and not target_access.allows(role_id):
		route.reason = "Brak dostępu (%s)." % target_access.display_name
	elif not _reaches(route.path, target):
		route.reason = _route_block_reason(origin, target, role_id, route.layers)
	return route


func layers_for(role_id: StringName) -> int:
	var layers := _public_layers
	for region in access_regions:
		if region.allows(role_id):
			layers |= region.navigation_layers
	return layers


func can_enter(position: Vector3, role_id: StringName) -> bool:
	var region := _access_at(position)
	return region == null or region.allows(role_id)


func _access_at(position: Vector3) -> PawAccessRegion:
	return _access_by_region.get(NavigationServer3D.map_get_closest_point_owner(map, position))


func _route_block_reason(origin: Vector3, target: Vector3, role_id: StringName, layers: int) -> String:
	var open_path := _path(origin, target, _all_layers)
	if layers != _all_layers and _reaches(open_path, target):
		for region in access_regions:
			if not region.allows(role_id) and _passes_region(open_path, region):
				return "Brak dostępu (%s)." % region.display_name
		return "Trasa prowadzi przez niedostępną strefę."

	for gate in gates:
		if not gate.is_open and _gate_connects(gate, origin, target, layers):
			return "Zamknięte przejście (%s)." % gate.display_name
	return "Brak dostępnej trasy do celu."


func _passes_region(path: PackedVector3Array, region: PawAccessRegion) -> bool:
	for index in range(1, path.size()):
		var start := path[index - 1]
		var end := path[index]
		var steps := maxi(1, ceili(start.distance_to(end) / 0.35))
		for step in range(steps + 1):
			if _access_at(start.lerp(end, float(step) / steps)) == region:
				return true
	return false


func _gate_connects(gate: PawNavigationGate, origin: Vector3, target: Vector3, layers: int) -> bool:
	for link in gate.links:
		if (link.navigation_layers & layers) == 0:
			continue
		var start := link.get_global_start_position()
		var end := link.get_global_end_position()
		if _connected_to_link(origin, target, start, end, layers):
			return true
		if link.bidirectional and _connected_to_link(origin, target, end, start, layers):
			return true
	return false


func _connected_to_link(origin: Vector3, target: Vector3, start: Vector3, end: Vector3, layers: int) -> bool:
	return _reaches(_path(origin, start, layers), start) and _reaches(_path(end, target, layers), target)


func _path(origin: Vector3, target: Vector3, layers: int) -> PackedVector3Array:
	return NavigationServer3D.map_get_path(map, origin, target, true, layers)


func _reaches(path: PackedVector3Array, target: Vector3) -> bool:
	return not path.is_empty() and path[-1].distance_to(target) <= ENDPOINT_DISTANCE


func _flat_distance(first: Vector3, second: Vector3) -> float:
	return Vector2(first.x - second.x, first.z - second.z).length()
