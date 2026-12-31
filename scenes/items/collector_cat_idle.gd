extends Node3D

const HALF_CLOSED := preload("res://assets/models/cat/poses/briefing_idle/blink_half.png")
const CLOSED := preload("res://assets/models/cat/poses/briefing_idle/blink_closed.png")
const BLINK_DURATION := 0.14
# Contact points on the soles of the painted wooden cutout, in model space.
const LEFT_SOLE := Vector3(-0.1523, 0.00096, 0.0)
const RIGHT_SOLE := Vector3(0.08732, 0.0, 0.0)

@export_range(0.0, 5.0, 0.1, "degrees") var sway_degrees := 3.4
@export_range(0.0, 18.0, 0.5, "degrees") var turn_degrees := 11.0
@export_node_path("MeshInstance3D") var blink_mesh_path := NodePath("Standee/Cat_briefing_idle")

@onready var standee: Node3D = $Standee
@onready var figure_mesh := get_node_or_null(blink_mesh_path) as MeshInstance3D

var _time := 0.0
var _next_blink := 1.6
var _paint: StandardMaterial3D
var _open_eyes: Texture2D
var in_conversation := false
var speech_accent := 0.0
var _idle_weight := 1.0
var _poses: Dictionary[PackedScene, Node3D] = {}
var _shown_pose: Node3D
var _facing := 0.0
var _gaze := 0.0
var _target_gaze := 0.0


func _ready() -> void:
	_shown_pose = standee
	if blink_mesh_path.is_empty():
		return
	var mesh := figure_mesh.mesh as ArrayMesh
	var surface := mesh.surface_find_by_name("Cat_briefing_idle_Paint")
	assert(surface >= 0, "The idle figurine needs its painted face surface.")
	_paint = figure_mesh.mesh.surface_get_material(surface).duplicate()
	_open_eyes = _paint.albedo_texture
	figure_mesh.set_surface_override_material(surface, _paint)
	_shown_pose = figure_mesh


func show_dialogue_pose(scene: PackedScene, listener: Vector3) -> void:
	var offset := to_local(listener)
	if absf(offset.x) > 0.25:
		_facing = PI if offset.x > 0.0 else 0.0
	in_conversation = true
	# Take one glance at the start of the line, then hold it even if the player moves.
	var depth := offset.z * cos(_facing)
	_target_gaze = clampf(atan2(depth, maxf(absf(offset.x), 0.1)), -0.24, 0.24)
	if not figure_mesh:
		return
	if not _poses.has(scene):
		var model := scene.instantiate() as Node3D
		standee.add_child(model)
		_poses[scene] = model
	_shown_pose.hide()
	_shown_pose = _poses[scene]
	_shown_pose.show()


func end_dialogue() -> void:
	if figure_mesh:
		_shown_pose.hide()
		_shown_pose = figure_mesh
		_shown_pose.show()
	in_conversation = false
	_facing = 0.0
	_target_gaze = 0.0


func _process(delta: float) -> void:
	_time += delta
	var sway := 0.78 * sin(TAU * _time / 3.6) + 0.22 * sin(TAU * _time / 7.2)
	var turn := sin(TAU * _time / 6.3)
	_idle_weight = move_toward(_idle_weight, 0.0 if in_conversation else 1.0, delta * 4.0)
	var lean := sway_degrees * sway * _idle_weight + 3.8 * speech_accent
	var tilt := Basis(Vector3.BACK, deg_to_rad(lean))
	_gaze = move_toward(_gaze, _target_gaze, delta * 1.4)
	var yaw := Basis(Vector3.UP, _facing + _gaze + deg_to_rad(turn_degrees * turn * _idle_weight + 7.0 * speech_accent))
	var sole := LEFT_SOLE if lean >= 0.0 else RIGHT_SOLE
	standee.transform = Transform3D(yaw * tilt, yaw * (sole - tilt * sole))

	if not _paint:
		return
	var blink_time := _time - _next_blink
	var eyes := _open_eyes
	if blink_time >= BLINK_DURATION:
		_next_blink = _time + randf_range(3.5, 6.0)
	elif blink_time >= 0.0:
		eyes = CLOSED if blink_time >= 0.035 and blink_time < 0.090 else HALF_CLOSED
	if _paint.albedo_texture != eyes:
		_paint.albedo_texture = eyes
