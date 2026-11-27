class_name PawRequestResolver
extends RefCounted

class Decision:
	var variant: PawRequestVariant
	var details: String


static func resolve(
	request: PawRequest,
	requester_role: StringName,
	trust: int,
	alarm: bool,
	suspected: bool,
	busy: bool,
	can_access: Callable,
) -> Decision:
	var decision := Decision.new()
	var rejected := PackedStringArray()
	for variant in request.variants:
		if variant == null:
			continue
		var reason := ""
		if not variant.requester_role_ids.is_empty() and requester_role not in variant.requester_role_ids:
			reason = "rola"
		elif trust < variant.minimum_trust:
			reason = "zaufanie"
		elif (variant.requires_alarm == PawRequestVariant.Alarm.QUIET and alarm) \
				or (variant.requires_alarm == PawRequestVariant.Alarm.ALARM and not alarm):
			reason = "alarm"
		elif (variant.requires_clear_record and suspected) or (variant.requires_suspect and not suspected):
			reason = "pamięć"
		elif variant.requires_no_delivery_order and busy:
			reason = "zajęty"
		elif variant.requires_access_marker_id != &"" and not can_access.call(variant.requires_access_marker_id):
			reason = "dostęp"
		if reason.is_empty():
			decision.variant = variant
			break
		rejected.append("%s (%s)" % [variant.id, reason])
	var accepted := String(decision.variant.id) if decision.variant != null else "brak"
	decision.details = "%s → %s | rola %s · zaufanie %d · alarm %s · podejrzenie %s · zajęty %s" % [
		request.id, accepted, requester_role, trust, alarm, suspected, busy,
	]
	if not rejected.is_empty():
		decision.details += "\nPominięte: " + ", ".join(rejected)
	return decision
