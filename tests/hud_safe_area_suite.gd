extends RefCounted

const SafeArea := preload("res://ui/hud_safe_area.gd")


func run(tree: SceneTree, check: Callable) -> void:
	var viewport := Rect2(0.0, 0.0, 1080.0, 1920.0)
	var desktop_scale := Transform2D(0.0, Vector2(0.5, 0.5), 0.0, Vector2.ZERO)
	var desktop_rect := SafeArea._to_viewport_rect(viewport, desktop_scale, Rect2())
	check.call(desktop_rect == viewport, "Unavailable safe area falls back to the full viewport")
	check.call(SafeArea._touch_size_for_transform(desktop_scale, 160.0) == Vector2(96.0, 96.0), "540x960 at default density preserves 48 physical pixels")

	var tall_viewport := Rect2(0.0, 0.0, 1080.0, 2400.0)
	var phone_safe_area := SafeArea._to_viewport_rect(tall_viewport, Transform2D.IDENTITY, Rect2(12.0, 92.0, 1044.0, 2244.0))
	check.call(phone_safe_area == Rect2(12.0, 92.0, 1044.0, 2244.0), "Tall portrait safe area keeps cutout, edge and bottom insets")
	check.call(SafeArea._touch_size_for_transform(Transform2D.IDENTITY, 440.0) == Vector2(132.0, 132.0), "Android 440 DPI needs 132 pixels for a 48 dp tap target")

	var offset_scale := Transform2D(0.0, Vector2(0.75, 0.75), 0.0, Vector2(10.0, 30.0))
	var inset_rect := SafeArea._to_viewport_rect(viewport, offset_scale, Rect2(0.0, 48.0, 830.0, 1422.0))
	check.call(inset_rect.is_equal_approx(Rect2(0.0, 24.0, 1080.0, 1896.0)), "Safe pixels convert through window stretch and letterboxing")
	check.call(SafeArea._touch_size_for_transform(offset_scale, 420.0) == Vector2(168.0, 168.0), "Window stretch and Android density both affect tap targets")

	var uneven_scale := Transform2D(0.0, Vector2(0.75, 0.8), 0.0, Vector2.ZERO)
	check.call(SafeArea._touch_size_for_transform(uneven_scale, 213.0) == Vector2(86.0, 80.0), "Fractional density and stretch round tap targets up independently on both axes")
	check.call(SafeArea._touch_size_for_transform(Transform2D.IDENTITY, 0.0) == Vector2(48.0, 48.0), "Unavailable screen density falls back to 160 DPI")

	if not OS.has_feature("android") and not OS.has_feature("ios"):
		check.call(SafeArea.get_safe_rect(tree.root) == tree.root.get_visible_rect(), "Desktop safe area uses the running window viewport")
		var touch_size := SafeArea.get_minimum_touch_size(tree.root)
		var screen_scale := tree.root.get_screen_transform().get_scale()
		var pixel_size := touch_size * screen_scale
		check.call(pixel_size.x >= 48.0 and pixel_size.y >= 48.0, "Desktop tap size accounts for the running window stretch")
