class_name CampaignPreparation
extends RefCounted

const OPTIONS := {
	&"info": ["Informacja o dostawie", "Notatka od Kota podpowie, czego szukać przy dostawie."],
	&"crate": ["Podstawiona skrzynia", "Kot udostępni skrytkę do ukrycia łupu na trasie."],
	&"side": ["Boczny odbiór", "Kot poczeka na szopa przy bocznym wyjściu."],
}


static func title(id: StringName) -> String:
	var option: Array = OPTIONS.get(id, [])
	return option[0] if not option.is_empty() else String(id)


static func description(id: StringName) -> String:
	var option: Array = OPTIONS.get(id, [])
	return option[1] if not option.is_empty() else ""
