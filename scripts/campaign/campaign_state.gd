class_name CampaignState
extends RefCounted

const SCHEMA_VERSION := 2
const ID_FIELDS := ["loot_ids", "completed_heist_ids", "discovery_ids", "known_tip_ids", "fact_ids"]
const LEGACY_IDS := {
	"heist.night_exhibition": "night_exhibition",
	"heist.depot": "depot",
	"heist.sorting_office": "sorting_office",
	"bell": "loot.bell",
	"postal_seal": "loot.postal_seal",
	"postal_tip": "story.postal_tip",
	"returned_letters": "story.returned_letters",
}

var _data: Dictionary = {
	"schema_version": SCHEMA_VERSION,
	"loot_ids": [],
	"completed_heist_ids": [],
	"discovery_ids": [],
	"known_tip_ids": [],
	"fact_ids": [],
	"attempts": [],
	"last_result": {},
}


static func from_dict(source: Dictionary) -> CampaignState:
	var data := source.duplicate(true)
	var version: Variant = data.get("schema_version")
	if not (version is int or version is float):
		return null
	if version == 1:
		data = _migrate_v1(data)
	elif version != SCHEMA_VERSION:
		return null

	for field in ID_FIELDS:
		var value: Variant = data.get(field)
		if not _valid_ids(value):
			return null
		var ids: Array = []
		for id in value:
			if not ids.has(id):
				ids.append(id)
		data[field] = ids

	var attempts: Variant = data.get("attempts")
	var summary: Variant = data.get("last_result")
	if not attempts is Array or not summary is Dictionary:
		return null
	var attempt_ids := {}
	for index in attempts.size():
		var result := normalize_result(attempts[index])
		if result.is_empty() or attempt_ids.has(result.attempt_id):
			return null
		attempt_ids[result.attempt_id] = true
		attempts[index] = result
	if attempts.is_empty():
		if not summary.is_empty():
			return null
	elif normalize_result(summary) != attempts.back():
		return null
	data["last_result"] = {} if attempts.is_empty() else attempts.back().duplicate(true)
	data["schema_version"] = SCHEMA_VERSION
	var profile := CampaignState.new()
	profile._data = data
	return profile


static func normalize_result(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	for field in ["attempt_id", "heist_id", "prep_id"]:
		if not _is_id(value.get(field)):
			return {}
	var loot_id: Variant = value.get("loot_id", "")
	var success: Variant = value.get("success")
	var facts: Variant = value.get("facts")
	if not success is bool or not (loot_id is String or loot_id is StringName):
		return {}
	if (success and not _is_id(loot_id)) or not _valid_ids(facts):
		return {}
	var fact_ids: Array[String] = []
	for fact in facts:
		if not fact_ids.has(String(fact)):
			fact_ids.append(String(fact))
	return {
		"attempt_id": String(value.attempt_id),
		"heist_id": String(value.heist_id),
		"prep_id": String(value.prep_id),
		"success": success,
		"loot_id": String(loot_id) if success else "",
		"facts": fact_ids,
	}


static func _migrate_v1(source: Dictionary) -> Dictionary:
	var data := source.duplicate(true)
	var old_fields := {
		"loot_ids": "loot",
		"completed_heist_ids": "completed",
		"discovery_ids": "discoveries",
		"known_tip_ids": "known_tips",
		"fact_ids": "facts",
		"attempts": "results",
	}
	for field in old_fields:
		var old_field: String = old_fields[field]
		data[field] = data.get(field, data.get(old_field, []))
		data.erase(old_field)
	for field in ID_FIELDS:
		if _valid_ids(data[field]):
			var ids: Array = data[field]
			for index in ids.size():
				ids[index] = LEGACY_IDS.get(ids[index], ids[index])
	var attempts: Variant = data.attempts
	if attempts is Array:
		var last: Variant = source.get("last_result", {})
		if attempts.is_empty() and last is Dictionary and not last.is_empty():
			attempts.append(last.duplicate(true))
		for value in attempts:
			if value is Dictionary:
				value["heist_id"] = LEGACY_IDS.get(value.get("heist_id", ""), value.get("heist_id", ""))
				value["loot_id"] = LEGACY_IDS.get(value.get("loot_id", ""), value.get("loot_id", ""))
				value["prep_id"] = value.get("prep_id", "info")
				value["facts"] = value.get("facts", [])
				if _valid_ids(value.facts):
					for index in value.facts.size():
						value.facts[index] = LEGACY_IDS.get(value.facts[index], value.facts[index])
		data["last_result"] = {} if attempts.is_empty() else attempts.back()
	data["schema_version"] = SCHEMA_VERSION
	return data


static func _is_id(value: Variant) -> bool:
	return (value is String or value is StringName) and not String(value).strip_edges().is_empty()


static func _valid_ids(value: Variant) -> bool:
	if not value is Array and not value is PackedStringArray:
		return false
	for id in value:
		if not _is_id(id):
			return false
	return true


func to_dict() -> Dictionary:
	return _data.duplicate(true)


func latest_result() -> Dictionary:
	return _data.last_result.duplicate(true)


func owns_loot(loot_id: StringName) -> bool:
	return _data.loot_ids.has(String(loot_id))


func completed(heist_id: StringName) -> bool:
	return _data.completed_heist_ids.has(String(heist_id))


func has_fact(fact_id: StringName) -> bool:
	var id := String(fact_id)
	return id in _data.loot_ids or id in _data.discovery_ids or id in _data.known_tip_ids \
		or id in _data.fact_ids or (id.begins_with("completed.") and id.trim_prefix("completed.") in _data.completed_heist_ids)


func is_available(heist: PawHeist) -> bool:
	if completed(heist.id):
		return true
	for fact in heist.unlock_all:
		if not has_fact(fact):
			return false
	if heist.unlock_any.is_empty():
		return true
	for fact in heist.unlock_any:
		if has_fact(fact):
			return true
	return false


func has_attempt(attempt_id: String) -> bool:
	for result in _data.attempts:
		if result.attempt_id == attempt_id:
			return true
	return false


func after_attempt(result: Dictionary, heist: PawHeist) -> CampaignState:
	var record := normalize_result(result)
	if record.is_empty() or record.heist_id != String(heist.id) or (record.success and record.loot_id != String(heist.loot_id)):
		return null
	if has_attempt(record.attempt_id):
		return self
	var next := CampaignState.new()
	next._data = _data.duplicate(true)
	next._data.attempts.append(record)
	next._data.last_result = record.duplicate(true)
	if record.success:
		next._record_id("loot_ids", record.loot_id)
		next._record_id("completed_heist_ids", record.heist_id)
		for discovery in heist.discoveries:
			next._record_id("discovery_ids", discovery)
		for fact: String in record.facts:
			if fact.begins_with("story."):
				next._record_id("discovery_ids", fact)
			elif fact.begins_with("tip."):
				next._record_id("known_tip_ids", fact)
			else:
				next._record_id("fact_ids", fact)
	return next


func _record_id(field: String, id: StringName) -> void:
	var ids: Array = _data[field]
	if not ids.has(String(id)):
		ids.append(String(id))
