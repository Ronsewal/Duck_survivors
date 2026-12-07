@tool
class_name AbilityGeometry
extends RefCounted


static func orbit_radius(inner: float, outer: float, phase: float) -> float:
	if outer <= 0.0:
		return inner
	var turn := fposmod(absf(phase), 2.0 * TAU)
	var extent := maxf(0.0, 1.0 - absf(turn - 1.5 * TAU) / PI)
	return lerpf(inner, outer, extent)


static func segment_distance(point: Vector2, start: Vector2, end: Vector2) -> float:
	if start.is_equal_approx(end):
		return point.distance_to(start)
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, start, end))


static func sector_intersects(point: Vector2, hit_radius: float, axis: Vector2, length: float, angle: float) -> bool:
	var distance := point.length()
	if distance <= hit_radius:
		return true
	if distance > length + hit_radius:
		return false
	var offset := axis.angle_to(point)
	if absf(offset) <= angle * 0.5:
		return true
	var edge := axis.rotated(clampf(offset, -angle * 0.5, angle * 0.5)) * length
	return segment_distance(point, Vector2.ZERO, edge) <= hit_radius


## The bound is the maximum relative travel over this interval. Subdivide only
## when the midpoint cannot prove a miss. This also handles crossing endpoints.
static func swept_segment_hits(
	from_a: Vector2, from_b: Vector2, to_a: Vector2, to_b: Vector2,
	from_target: Vector2, to_target: Vector2, radius: float,
) -> bool:
	var a0 := from_a - from_target
	var b0 := from_b - from_target
	var a1 := to_a - to_target
	var b1 := to_b - to_target
	return _swept_relative(a0, b0, a1, b1, radius)


static func _swept_relative(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2, radius: float) -> bool:
	var a := (a0 + a1) * 0.5
	var b := (b0 + b1) * 0.5
	var distance := segment_distance(Vector2.ZERO, a, b)
	var travel := maxf(a0.distance_to(a1), b0.distance_to(b1)) * 0.5
	if distance > radius + travel:
		return false
	if distance <= radius or travel <= 0.05:
		return true
	return _swept_relative(a0, b0, a, b, radius) or _swept_relative(a, b, a1, b1, radius)
