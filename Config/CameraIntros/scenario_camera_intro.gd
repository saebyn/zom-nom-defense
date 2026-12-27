class_name Resource_ScenarioCameraIntro
extends Resource

## Opening composition in world space. The destination comes from the live CameraRig.
@export_range(0.1, 30.0, 0.05, "suffix:s") var duration := 5.0
@export var focus: Vector3
@export var yaw_degrees := -45.0
@export var pitch_degrees := -45.0
@export_range(0.1, 100.0, 0.05) var size := 8.0

@export_group("Start and end times in seconds")
@export var pan := Vector2(0.0, 5.0)
@export var rotation := Vector2(0.0, 5.0)
@export var zoom := Vector2(0.0, 5.0)

@export_group("Tracking move")
## An extra sideways move, e.g. along the fence or toward the eastern trees.
@export var offset := Vector3.ZERO
## Seconds to reach the offset, then return. Equal start and peak times start at full offset.
@export var offset_start := 0.0
@export var offset_peak := 0.0
@export var offset_end := 1.0


func focus_at(seconds: float, destination: Vector3) -> Vector3:
  var weight := 1.0 - smoothstep(offset_peak, offset_end, seconds)
  if offset_peak > offset_start:
    weight *= smoothstep(offset_start, offset_peak, seconds)
    # The clearing drifts sideways during the pullback.
    return focus.lerp(destination, smoothstep(pan.x, pan.y, seconds)) + offset * weight
  return (focus + offset * weight).lerp(destination, smoothstep(pan.x, pan.y, seconds))


func size_at(seconds: float, destination: float) -> float:
  # Constant ratios make the long pullback feel even at both ends.
  return size * pow(destination / size, smoothstep(zoom.x, zoom.y, seconds))
