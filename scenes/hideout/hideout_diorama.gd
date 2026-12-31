extends Node3D

const WOOD := preload("res://scenes/hideout/exhibit_wood.tres")
const FELT := Color("#34524a")
const THREAD := Color("#c2a171")

var exhibited: Dictionary[StringName, Node3D] = {}

@onready var raccoon: AnimalCharacter = $Raccoon
@onready var camera_rig: CameraRig = $CameraRig
@onready var _exhibits: Node3D = $Exhibits


func _ready() -> void:
	raccoon.heist_controlled = true
	raccoon.is_active_player = true
	raccoon.global_position = $Spawn.global_position
	raccoon.reset_physics_interpolation()
	camera_rig.follow(raccoon)
	_stitch_rug()


func display_collection(catalog: PawCatalog, profile: CampaignState) -> void:
	for slot in _exhibits.get_children():
		_exhibits.remove_child(slot)
		slot.queue_free()
	exhibited.clear()

	var heists: Dictionary[StringName, PawHeist] = {}
	for heist in catalog.heists:
		if heist.loot_id != &"" and not heists.has(heist.loot_id):
			heists[heist.loot_id] = heist
	if heists.is_empty():
		return
	var spacing := minf(1.05, 3.12 / heists.size())
	var entries := heists.values()
	for index in entries.size():
		var heist: PawHeist = entries[index]
		var x := (index - (entries.size() - 1) / 2.0) * spacing
		var slot := _display_slot(Vector3(x, 0, 0), spacing / 1.05)
		slot.name = String(heist.loot_id).replace(".", "_")
		if heist.loot_scene == null or not profile.owns_loot(heist.loot_id):
			continue
		var exhibit := heist.loot_scene.instantiate() as Node3D
		exhibit.position.y = 0.13
		exhibit.scale *= Vector3.ONE * minf(spacing / 1.05, 0.78)
		slot.add_child(exhibit)
		exhibited[heist.loot_id] = exhibit


func _display_slot(center: Vector3, width: float) -> Node3D:
	var slot := Node3D.new()
	slot.position = center
	_exhibits.add_child(slot)
	var rim := _disc(0.46 * width, 0.12, WOOD)
	rim.position.y = 0.06
	slot.add_child(rim)
	var felt := _disc(0.41 * width, 0.022, _material(FELT))
	felt.position.y = 0.125
	slot.add_child(felt)
	return slot


func _disc(radius: float, thickness: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = thickness
	mesh.radial_segments = 28
	mesh.material = material
	var disc := MeshInstance3D.new()
	disc.mesh = mesh
	return disc


func _stitch_rug() -> void:
	var thread := BoxMesh.new()
	thread.size = Vector3(0.108, 0.013, 0.024)
	thread.material = _material(THREAD)
	var stitches := MultiMesh.new()
	stitches.transform_format = MultiMesh.TRANSFORM_3D
	stitches.mesh = thread
	stitches.instance_count = 146
	var index := 0
	var turn := Basis(Vector3.UP, PI / 2.0)
	for side in [-1.0, 1.0]:
		for step in 44:
			var x := (step - 21.5) * 0.139
			stitches.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(x, 0.022, -1.19 + side * 2.13)))
			index += 1
		for step in 29:
			var z := -1.19 + (step - 14) * 0.142
			stitches.set_instance_transform(index, Transform3D(turn, Vector3(side * 3.08, 0.022, z)))
			index += 1
	$Rug/Stitches.multimesh = stitches


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.91
	return mat
