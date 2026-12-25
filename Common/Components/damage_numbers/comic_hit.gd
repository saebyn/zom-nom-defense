extends Node2D

## A screen-space Damage Number anchored to the point of impact.
const DURATION := 0.55
const INK := Color("#252633")
const GOLD := Color("#ffb31a")
const PAPER := Color("#fffdeb")

var _anchor: Vector3
var _caption: String
var _damage_text: String
var _critical: bool
var _age := 0.0
var _prefer_right := false
var _side := -1.0
var _lettering := FontVariation.new()
var _digits := FontVariation.new()


func _ready() -> void:
  z_index = -1 # Under the HUD. Node2D never intercepts clicks.
  _lettering.base_font = ThemeDB.fallback_font
  _lettering.variation_embolden = 1.5
  _lettering.variation_transform = Transform2D(Vector2.RIGHT, Vector2(-0.2, 1), Vector2.ZERO)
  _digits.base_font = ThemeDB.fallback_font
  _digits.variation_embolden = 0.88


func play(
  entity: Node3D, caption: String, damage_text: String, critical: bool, attacker: Node3D
) -> void:
  # Put NOM! on the side away from the attacking Enemy.
  var camera := get_viewport().get_camera_3d()
  if attacker and camera:
    var offset := attacker.global_position - entity.global_position
    _prefer_right = camera.global_basis.x.dot(offset) < 0
  _anchor = entity.to_global(Vector3.UP * (0.7 if attacker else 0.95))
  _caption = caption
  _damage_text = damage_text
  _critical = critical
  _age = 0.0
  _update_pose()


func _process(delta: float) -> void:
  # Stay readable at 2x and 4x while respecting the Scenario pause.
  _age += delta / maxf(Engine.time_scale, 0.001)
  if _age >= DURATION:
    queue_free()
    return

  _update_pose()


func _update_pose() -> void:
  var camera := get_viewport().get_camera_3d()
  visible = camera != null and camera.is_position_in_frustum(_anchor)
  if not visible:
    return

  var viewport := get_viewport_rect()
  position = camera.unproject_position(_anchor)
  var pop := 0.7 + 0.4 * smoothstep(0.0, 0.08, _age) - 0.1 * smoothstep(0.08, 0.16, _age)
  var base_scale := maxf(viewport.size.y / 1440.0, 0.5) * (1.15 if _critical else 1.0)
  scale = Vector2.ONE * base_scale * pop
  # Reserve space for the burst at peak size so it won't flip sides as it grows.
  var margin := 370.0 * base_scale
  var right := position.x < margin or (_prefer_right and position.x < viewport.size.x - margin)
  _side = 1.0 if right else -1.0
  modulate.a = 1.0 - smoothstep(0.28, DURATION, _age)
  queue_redraw()


func _draw() -> void:
  # Keep the rays on the impact while the lettering floats away.
  for i in 5:
    var direction := Vector2.RIGHT.rotated(deg_to_rad(-185 + i * 40))
    var start := direction * 34.0
    var end := direction * (76.0 if i == 2 else 61.0)
    _stroke(start, end, 18.0, INK)
    _stroke(start, end, 8.0, GOLD)

  var center := Vector2(_side * 184.0, -48.0 * _age / DURATION)
  draw_set_transform(center + Vector2(0, -24), -0.19)
  _text(_lettering, _caption, 67, GOLD)
  draw_set_transform(center + Vector2(0, 54))
  _text(_digits, _damage_text, 74, Color.TOMATO if _critical else PAPER)


func _text(font: Font, text: String, size: int, color: Color) -> void:
  var origin := Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2.0, 0)
  draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 20, INK)
  draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _stroke(start: Vector2, end: Vector2, width: float, color: Color) -> void:
  draw_line(start, end, color, width, true)
  draw_circle(start, width / 2, color, true, -1, true)
  draw_circle(end, width / 2, color, true, -1, true)
