extends RefCounted

const MINIMUM_TOUCH_DP := 48.0
const BASE_DENSITY_DPI := 160.0


static func get_safe_rect(window: Window) -> Rect2:
	var viewport_rect := window.get_visible_rect()
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		return viewport_rect
	var safe_window_pixels := Rect2(DisplayServer.get_display_safe_area())
	safe_window_pixels.position -= Vector2(window.position)
	return _to_viewport_rect(viewport_rect, window.get_screen_transform(), safe_window_pixels)


static func get_minimum_touch_size(window: Window) -> Vector2:
	var density_dpi := BASE_DENSITY_DPI
	if OS.has_feature("android"):
		# Android reports its logical density DPI here, including the user's display size setting.
		density_dpi = float(DisplayServer.screen_get_dpi(window.current_screen))
	return _touch_size_for_transform(window.get_screen_transform(), density_dpi)


static func _to_viewport_rect(viewport_rect: Rect2, to_pixels: Transform2D, safe_pixels: Rect2) -> Rect2:
	if not safe_pixels.has_area() or is_zero_approx(to_pixels.determinant()):
		return viewport_rect
	var safe_viewport_rect := viewport_rect.intersection(to_pixels.affine_inverse() * safe_pixels)
	return safe_viewport_rect if safe_viewport_rect.has_area() else viewport_rect


static func _touch_size_for_transform(to_pixels: Transform2D, density_dpi: float) -> Vector2:
	if density_dpi <= 0.0:
		density_dpi = BASE_DENSITY_DPI
	var minimum_pixels := ceilf(MINIMUM_TOUCH_DP * density_dpi / BASE_DENSITY_DPI)
	var pixels_per_unit := Vector2(to_pixels.x.length(), to_pixels.y.length())
	if is_zero_approx(pixels_per_unit.x) or is_zero_approx(pixels_per_unit.y):
		return Vector2.ONE * minimum_pixels
	return (Vector2.ONE * minimum_pixels / pixels_per_unit).ceil()
