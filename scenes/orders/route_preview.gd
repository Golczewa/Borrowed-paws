class_name PawRoutePreview
extends MeshInstance3D

const LIFT := Vector3(0.0, 0.07, 0.0)
const LINE_WIDTH := 0.085

var _mesh := ImmediateMesh.new()
var _legal := _material(Color(0.94, 0.79, 0.48))
var _blocked := _material(Color(1.0, 0.39, 0.31))


func _ready() -> void:
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func display(route: PawRoutePlanner.Route) -> void:
	_mesh.clear_surfaces()
	if route == null:
		return

	var points := route.path
	if points.size() > 1:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _legal)
		for index in range(1, points.size()):
			_strip(points[index - 1] + LIFT, points[index] + LIFT, LINE_WIDTH)
		_mesh.surface_end()

	var valid := route.is_legal()
	var endpoint := route.destination if valid else route.requested
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _legal if valid else _blocked)
	if not valid:
		var blocked_from := route.origin if points.is_empty() else points[-1]
		_dashes(blocked_from + LIFT, endpoint + LIFT)
	_ring(endpoint + LIFT, 0.23)
	_mesh.surface_end()


func _dashes(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	const SPACING := 0.30
	for index in range(ceili(length / SPACING)):
		var offset := index * SPACING
		_strip(from.lerp(to, offset / length), from.lerp(to, minf(offset + 0.16, length) / length), LINE_WIDTH)


func _ring(center: Vector3, radius: float) -> void:
	const SIDES := 20
	for index in range(SIDES):
		var a := index * TAU / SIDES
		var b := (index + 1) * TAU / SIDES
		var start := center + Vector3(cos(a), 0.0, sin(a)) * radius
		var end := center + Vector3(cos(b), 0.0, sin(b)) * radius
		_strip(start, end, LINE_WIDTH)


func _strip(from: Vector3, to: Vector3, width: float) -> void:
	var right := (to - from).cross(Vector3.UP).normalized() * width * 0.5
	for vertex in [from + right, from - right, to + right, to + right, from - right, to - right]:
		_mesh.surface_add_vertex(vertex)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material
