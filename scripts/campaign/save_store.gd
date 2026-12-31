class_name CampaignSaveStore
extends RefCounted

const DEFAULT_PATH := "user://campaign.json"

var _path: String


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


func load_profile() -> Dictionary:
	var primary := _read(_path)
	if primary.status == &"valid":
		return {"profile": primary.profile, "message": "", "blocked": false}
	if primary.status == &"future":
		return _blocked("Zapis kampanii pochodzi z nowszej wersji gry.")
	return _load_backup(primary.status)


func _load_backup(primary_status: StringName) -> Dictionary:
	var backup := _read(_path + ".bak")
	if backup.status == &"valid":
		return {"profile": backup.profile, "message": "Wczytano kopię zapisu kampanii.", "blocked": false}
	if backup.status == &"future":
		return _blocked("Kopia zapisu kampanii pochodzi z nowszej wersji gry.")
	if primary_status == &"missing" and backup.status == &"missing":
		return {"profile": CampaignState.new(), "message": "", "blocked": false}
	return _blocked("Zapis kampanii jest uszkodzony i gra nie może odczytać jego kopii.")


func save_profile(profile: CampaignState) -> Error:
	var primary := _read(_path)
	if primary.status == &"future" or (primary.status != &"valid" and _load_backup(primary.status).blocked):
		return ERR_FILE_CANT_WRITE

	var temp := _path + ".tmp"
	var payload := JSON.stringify(profile.to_dict(), "\t")
	var error := _write_verified(temp, payload)
	if error != OK:
		return error

	if primary.status == &"valid":
		var backup := _path + ".bak"
		var backup_temp := backup + ".tmp"
		error = _write_verified(backup_temp, primary.payload)
		if error != OK:
			return error
		error = _replace(backup_temp, backup)
		if error != OK:
			return error
	return _replace(temp, _path)


func _blocked(message: String) -> Dictionary:
	return {"profile": CampaignState.new(), "message": message, "blocked": true}


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var status := &"missing" if FileAccess.get_open_error() == ERR_FILE_NOT_FOUND else &"invalid"
		return {"status": status}
	var payload := file.get_as_text()
	var json := JSON.new()
	if json.parse(payload) != OK or not json.data is Dictionary:
		return {"status": &"invalid"}
	var parsed: Dictionary = json.data
	var version: Variant = parsed.get("schema_version")
	if (version is int or version is float) and version > CampaignState.SCHEMA_VERSION:
		return {"status": &"future"}
	var profile := CampaignState.from_dict(parsed)
	if profile == null:
		return {"status": &"invalid"}
	return {"status": &"valid", "profile": profile, "payload": payload}


func _write_verified(path: String, payload: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(payload)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	var written := _read(path)
	if written.status != &"valid" or written.payload != payload:
		return ERR_FILE_CORRUPT
	return OK


func _replace(source: String, destination: String) -> Error:
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(destination))
