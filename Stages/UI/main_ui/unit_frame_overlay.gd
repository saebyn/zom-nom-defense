extends Control

## One screen-space pass for compact Unit Frames. Detailed inspection remains
## on the entity, so holding the shortcut never duplicates a hovered frame.
const BAR_SIZE := Vector2(54, 7)
const TRACK := Color("#1a1f2e")
const CRITICAL := Color("#e4513a")

func _process(_delta: float) -> void:
  visible = Input.is_action_pressed(&"show_unit_frames")
  if visible:
    queue_redraw()


func _draw() -> void:
  var camera := get_viewport().get_camera_3d()
  if not camera:
    return

  var occupied: Array[Rect2] = []
  var to_local_canvas := get_global_transform_with_canvas().affine_inverse()
  for node in get_tree().get_nodes_in_group(&"unit_frames"):
    var health := node as Component_Health
    if not health or not health.can_show_unit_frame() or health.sprite.visible:
      continue
    var entity := health.get_parent() as Node3D
    if not entity or not health.is_visible_in_tree() or entity.get_world_3d() != camera.get_world_3d():
      continue
    var building := entity is Entity_Building or entity.is_in_group(&"buildings")
    var anchor: Vector3 = entity.global_position if building else health.sprite.global_position
    if camera.is_position_behind(anchor):
      continue
    var center := to_local_canvas * camera.unproject_position(anchor)
    if building:
      center.y += 12
    var rect := Rect2((center - BAR_SIZE / 2).round(), BAR_SIZE)
    if not Rect2(Vector2.ZERO, size).intersects(rect):
      continue
    rect = _place_bar(rect, occupied, building)
    occupied.append(rect)
    var ratio := clampf(float(health.hitpoints) / maxi(1, health.max_hitpoints), 0, 1)
    var color := CRITICAL if ratio <= 0.3 else health._get_effective_bar_color()
    draw_rect(rect, TRACK)
    var fill := rect.grow(-1)
    fill.size.x *= ratio
    draw_rect(fill, color)


## Keep adjacent bars readable without moving them far from their owner.
func _place_bar(rect: Rect2, occupied: Array[Rect2], building: bool) -> Rect2:
  for attempt in 3:
    var collision := false
    for other in occupied:
      if rect.grow(1).intersects(other):
        collision = true
        break
    if not collision:
      break
    rect.position.y += (BAR_SIZE.y + 2) * (1 if building else -1)
  return rect
