@tool
class_name WeaponArt
extends Resource
## A right-facing weapon. Offset locates its image center relative to the mount.

@export var texture: Texture2D
@export var offset := Vector2.ZERO
@export_range(0.01, 10.0, 0.01, "or_greater") var sprite_scale := 1.0


func attach(pivot: Node2D) -> Sprite2D:
	if texture == null:
		return null
	var sprite := Sprite2D.new()
	sprite.name = "WeaponSprite"
	sprite.texture = texture
	sprite.position = offset
	sprite.scale = Vector2.ONE * sprite_scale
	pivot.add_child(sprite)
	return sprite
