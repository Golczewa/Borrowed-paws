extends Node

const FOREST_SCENE_PATH := "res://scenes/legacy/forest_prototype.tscn"
const HEIST_SCENE_PATH := "res://scenes/heists/heist_session.tscn"
const HIDEOUT_SCENE_PATH := "res://scenes/hideout/hideout.tscn"
const SHOWCASE_SCENE_PATH := "res://scenes/dialogue/showcase.tscn"
const CATALOG_PATH := "res://content/catalog.tres"

@export var start_in_showcase := true
@export var opening_heist: StringName
var campaign_path := CampaignSaveStore.DEFAULT_PATH
var profile: CampaignState
var catalog: PawCatalog

@onready var _scene_slot: Node = $SceneSlot

var _store: CampaignSaveStore
var _load_message := ""
var _campaign_blocked := false
var _session: Node
var _attempt_id := ""
var _heist_id: StringName
var _prep_id: StringName
var _pending_result: Dictionary = {}
var _save_error: CanvasLayer


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--forest" in args:
		set_scene(load(FOREST_SCENE_PATH) as PackedScene)
		return
	get_window().title = "Borrowed Paws"
	if start_in_showcase and "--heist" not in args and "--hideout" not in args and "--market" not in args:
		set_scene(load(SHOWCASE_SCENE_PATH) as PackedScene)
		return
	catalog = load(CATALOG_PATH) as PawCatalog
	_store = CampaignSaveStore.new(campaign_path)
	var loaded := _store.load_profile()
	profile = loaded.profile
	_load_message = loaded.message
	_campaign_blocked = loaded.blocked
	if "--market" in args and not _campaign_blocked:
		_start_heist(&"founders_bell", &"info")
	elif "--heist" in args and not _campaign_blocked:
		_start_heist(&"night_exhibition", &"info")
	elif opening_heist != &"" and "--hideout" not in args and not _campaign_blocked:
		_request_launch(opening_heist, &"info")
		if _session == null:
			_open_hideout()
	else:
		_open_hideout()


func set_scene(scene: PackedScene) -> void:
	var next_scene: Node = scene.instantiate() if scene != null else null
	_replace_scene(next_scene)


func _replace_scene(next_scene: Node) -> void:
	if _scene_slot.get_child_count() > 0:
		var previous_scene := _scene_slot.get_child(0)
		_scene_slot.remove_child(previous_scene)
		previous_scene.queue_free()
	if next_scene != null:
		_scene_slot.add_child(next_scene)


func _open_hideout(show_result: bool = false) -> void:
	_session = null
	var scene := load(HIDEOUT_SCENE_PATH) as PackedScene
	var hideout = scene.instantiate()
	hideout.catalog = catalog
	hideout.profile = profile
	hideout.campaign_message = _load_message
	hideout.campaign_blocked = _campaign_blocked
	hideout.show_result = show_result
	hideout.launch_requested.connect(_request_launch, CONNECT_DEFERRED)
	_replace_scene(hideout)


func _request_launch(heist_id: StringName, prep_id: StringName) -> void:
	if _campaign_blocked or is_instance_valid(_session):
		return
	var heist := catalog.find_heist(heist_id)
	if heist == null or not profile.is_available(heist) or not heist.preparation_ids.has(prep_id):
		return
	_start_heist(heist_id, prep_id)


func _start_heist(heist_id: StringName, prep_id: StringName) -> void:
	var scene := load(HEIST_SCENE_PATH) as PackedScene
	var session = scene.instantiate()
	_heist_id = heist_id
	_prep_id = prep_id
	_attempt_id = Crypto.new().generate_random_bytes(16).hex_encode()
	session.catalog = catalog
	session.heist_id = _heist_id
	session.prep_id = _prep_id
	session.attempt_id = _attempt_id
	session.attempt_finished.connect(_on_attempt_finished.bind(session))
	session.leave_requested.connect(_on_leave_requested.bind(session))
	session.restart_requested.connect(_on_restart_requested.bind(session))
	_session = session
	_replace_scene(session)


func _on_leave_requested(session: Node) -> void:
	if _session == session and _pending_result.is_empty():
		_leave_heist.call_deferred(session)


func _leave_heist(session: Node) -> void:
	if _session == session and _pending_result.is_empty():
		_open_hideout()


func _on_restart_requested(session: Node) -> void:
	if _session == session and _pending_result.is_empty():
		_restart_heist.call_deferred(session)


func _restart_heist(session: Node) -> void:
	if _session == session and _pending_result.is_empty():
		_start_heist(_heist_id, _prep_id)


func _on_attempt_finished(result: Dictionary, session: Node) -> void:
	if _session != session or not _pending_result.is_empty():
		return
	var record := CampaignState.normalize_result(result)
	if record.is_empty() or record.attempt_id != _attempt_id or record.heist_id != String(_heist_id) or record.prep_id != String(_prep_id):
		push_error("Wynik nie odpowiada bieżącej próbie.")
		return
	_pending_result = record
	_commit_result.call_deferred()


func _commit_result() -> void:
	if _pending_result.is_empty():
		return
	var heist := catalog.find_heist(_heist_id)
	var next := profile.after_attempt(_pending_result, heist)
	if next == null:
		push_error("Nieprawidłowy łup w wyniku próby.")
		return
	if next != profile:
		var error := _store.save_profile(next)
		if error != OK:
			_show_save_error(error)
			return
		profile = next
	var market_won := _heist_id == &"founders_bell" and bool(_pending_result.success)
	_load_message = ""
	_pending_result = {}
	if is_instance_valid(_save_error):
		_save_error.queue_free()
		_save_error = null
	if market_won:
		get_tree().quit()
	else:
		_open_hideout(true)


func _show_save_error(error: Error) -> void:
	if is_instance_valid(_save_error):
		return
	push_warning("Nie udało się zastąpić zapisu kampanii (%s)." % error_string(error))
	_save_error = CanvasLayer.new()
	_save_error.name = "SaveError"
	_save_error.layer = 100
	_save_error.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_save_error)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.08, 0.08, 0.92)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_save_error.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size.x = 300
	stack.add_theme_constant_override("separation", 12)
	center.add_child(stack)
	var notice := Label.new()
	notice.text = "Zapis kampanii się nie powiódł"
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.add_theme_font_size_override("font_size", 22)
	stack.add_child(notice)
	var retry := Button.new()
	retry.name = "RetrySave"
	retry.text = "Ponów zapis wyniku"
	retry.pressed.connect(_commit_result)
	stack.add_child(retry)
	retry.grab_focus()
