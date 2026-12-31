class_name PawDisplayCase
extends StaticBody3D

signal latch_broken(body: AnimalCharacter)

const PEDAL_HALF_WIDTH := 0.80
const APPROACH_EDGE := 0.68

@export var pedal: Node3D
@export var return_gate: PawNavigationGate

@onready var item_rest: Marker3D = $ItemRest
@onready var pickup_approach: Marker3D = $PickupApproach
@onready var _door: Node3D = $Door
@onready var _left_shutter: Node3D = $LeftShutter
@onready var _right_shutter: Node3D = $RightShutter
@onready var _indicator: Node3D = $OpenIndicator
@onready var _pedal_tread: Node3D = pedal.get_node("Tread") if pedal != null else null
@onready var _pedal_indicator: Node3D = pedal.get_node("ActiveIndicator") if pedal != null else null

var is_open: bool:
	get:
		return is_broken or _empty or _pedal_pressed()

var is_broken := false
var _bodies: Array[AnimalCharacter] = []
var _empty := false


func configure(bodies: Dictionary[StringName, AnimalCharacter]) -> void:
	_bodies.assign(bodies.values())


func pickup_denial(body: AnimalCharacter) -> String:
	if not is_open:
		return "Gablota zamknięta. Przytrzymaj pedał ciężkim dzikiem."
	if to_local(body.global_position).z < APPROACH_EDGE:
		return "Obejdź gablotę i podejdź od strony otwartej osłony."
	return ""


func remove_exhibit() -> void:
	_empty = true


func receive_boar_charge(body: AnimalCharacter, collision_normal: Vector3) -> bool:
	if is_broken or _empty or body.species_id != &"boar" or body.detained or not body.is_active_player:
		return false
	if collision_normal.dot(-global_basis.z.normalized()) < 0.65:
		return false
	is_broken = true
	$LatchShape.set_deferred(&"disabled", true)
	$Latch.hide()
	$BrokenLatch.show()
	if return_gate != null:
		return_gate.set_open(false)
	latch_broken.emit(body)
	return true


func _physics_process(delta: float) -> void:
	var pressed := _pedal_pressed()
	var open := is_broken or _empty or pressed
	var angle := move_toward(_door.rotation.x, PI / 2.0 if open else 0.0, delta * 8.5)
	_door.rotation.x = angle
	_left_shutter.rotation.z = angle
	_right_shutter.rotation.z = -angle
	_indicator.visible = open
	if _pedal_tread != null:
		_pedal_tread.position.y = move_toward(_pedal_tread.position.y, 0.038 if pressed else 0.107, delta * 0.85)
		_pedal_indicator.visible = pressed


func _pedal_pressed() -> bool:
	if pedal == null:
		return false
	for body in _bodies:
		if body.detained or body.species_id != &"boar" or body.weight_class != "high" or not body.is_on_floor():
			continue
		var feet := pedal.to_local(body.global_position)
		if absf(feet.x) <= PEDAL_HALF_WIDTH and absf(feet.z) <= PEDAL_HALF_WIDTH and absf(feet.y) <= 0.34:
			return true
	return false
