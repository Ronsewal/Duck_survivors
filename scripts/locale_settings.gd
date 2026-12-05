class_name LocaleSettings
extends RefCounted


static func initialize(tree: SceneTree) -> void:
	if not tree.has_meta(&"locale_initialized"):
		TranslationServer.set_locale("ru")
		tree.set_meta(&"locale_initialized", true)
