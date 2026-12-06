@tool
class_name GameData
extends Resource
## Immutable authoring template. Session state belongs in separate runtime objects.

@export_group("Identity")
@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if String(id).strip_edges().is_empty() or " " in String(id):
		errors.append("ID must be nonempty and contain no spaces")
	for property: Dictionary in get_property_list():
		if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var value: Variant = get(property.name)
			if value is float and not is_finite(value):
				errors.append("%s must be finite" % property.name)
	return errors
