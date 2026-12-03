class_name Effect_ConstructionComplete
extends Node3D

const DURATION := 0.45

var footprint_size := Vector2.ONE


func _ready() -> void:
  var tween := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
  var width := clampf(maxf(footprint_size.x, footprint_size.y) * 0.55, 0.9, 2.2)
  for child in get_children():
    var puff := child as Sprite3D
    if not puff:
      continue

    var direction := Vector3(puff.position.x, 0.0, puff.position.z).normalized()
    var edge := direction * Vector3(footprint_size.x, 0.0, footprint_size.y) * 0.5
    puff.position = edge * 0.9 + Vector3.UP * (puff.position.y + 0.18)
    puff.pixel_size = width / puff.texture.get_width()
    var end := puff.position + direction * 0.55 + Vector3.UP * 0.35
    tween.tween_property(puff, "position", end, DURATION)
    tween.tween_property(puff, "scale", puff.scale * 1.6, DURATION)
    tween.tween_property(puff, "modulate:a", 0.0, DURATION).set_ease(Tween.EASE_IN)

  tween.chain().tween_callback(queue_free)
