## Minimap
##
## A minimap UI component that shows an overhead view of the game area.
## Displays Enemy, Building, Scrap Pickup, and Survivor markers over a live view of the Scenario.
##
## The SubViewport inherits the game's World3D. The marker snapshot is drawn
## separately, so its refresh rate is independent of the overhead render.
##
## Usage:
## - Add as child to main UI scene
## - Automatically finds game components via groups
## - Configurable through exported properties
extends Control
class_name UI_Minimap

const DEFAULT_VIEW_SIZE := 400.0
const CAMERA_CLEARANCE := 50.0

@export var background_color: Color = Color(0.1, 0.1, 0.1) ## Fill outside the ground footprint
@export var enemy_color: Color = Color.RED ## Color for enemy dots
@export var building_color: Color = Color.GRAY ## Color for building markers
@export var survivor_color: Color = Color.GREEN ## Color for survivor markers
@export var enemy_dot_radius: float = 2.0 ## Radius of enemy dots on minimap
@export var update_interval: float = 0.2 ## How often to redraw the minimap
@export var building_half_size: Vector2 = Vector2(2, 2) ## Half-size of building markers
@export var survivor_half_size: Vector2 = Vector2(3, 3) ## Half-size of survivor markers

@onready var update_timer := $Timer
@onready var world_viewport: SubViewport = $WorldViewport
@onready var overhead_camera: Camera3D = $WorldViewport/OverheadCamera

var _ground_regions: Array[PackedVector3Array] = []
var _ground_masks: Array[PackedVector2Array] = [] # Polygons in normalized viewport coordinates
var _camera_right := Vector3.RIGHT
var _view_outline := PackedVector2Array()

# Cached references (lazily refreshed when null/invalid)
var _enemy_spawner: System_EnemySpawner = null

# Snapshot data built during _on_timer_timeout, consumed in _draw()
var _enemy_positions: Array[Vector2] = []
var _building_positions: Array[Vector2] = []
var _survivor_positions: Array[Vector2] = []


func _ready() -> void:
  update_timer.wait_time = update_interval
  _camera_right = _get_gameplay_camera_right()
  _frame_camera()
  resized.connect(_on_timer_timeout)


func _process(_delta: float) -> void:
  # Process after the gameplay camera rig applies this frame's turn.
  var camera_right := _get_gameplay_camera_right()
  if not camera_right.is_equal_approx(_camera_right):
    _camera_right = camera_right
    _frame_camera()
    # Reproject markers immediately instead of waiting for the next Timer tick.
    _on_timer_timeout()

  var outline := _project_gameplay_view()
  if outline != _view_outline:
    _view_outline = outline
    queue_redraw()


func _project_gameplay_view() -> PackedVector2Array:
  var camera := get_viewport().get_camera_3d()
  if not camera or _ground_masks.is_empty():
    return PackedVector2Array()

  var screen := get_viewport_rect().size
  var outline := PackedVector2Array()
  for corner in [Vector2.ZERO, Vector2(screen.x, 0), screen, Vector2(0, screen.y)]:
    var point = Main_CameraController.GROUND_PLANE.intersects_ray(
      camera.project_ray_origin(corner), camera.project_ray_normal(corner)
    )
    if point == null:
      return PackedVector2Array()
    outline.append(overhead_camera.unproject_position(point) * size / Vector2(world_viewport.size))
  outline.append(outline[0])
  return outline


## Set the Scenario's ground regions in world space.
func update_ground_regions(regions: Array[PackedVector3Array]) -> void:
  _ground_regions = regions
  _camera_right = _get_gameplay_camera_right()
  _frame_camera()
  _on_timer_timeout()


func _get_gameplay_camera_right() -> Vector3:
  # This Control belongs to the gameplay viewport, not the overhead SubViewport.
  var gameplay_camera := get_viewport().get_camera_3d()
  if gameplay_camera:
    var right := gameplay_camera.global_basis.x
    right.y = 0.0
    if not right.is_zero_approx():
      return right.normalized()
  return Vector3.RIGHT


func _frame_camera() -> void:
  var map_up := Vector3.UP.cross(_camera_right)
  # Fit all ground in camera-aligned space. Its third axis is world elevation.
  var basis := Basis(_camera_right, map_up, Vector3.UP)
  var to_view := basis.transposed()
  var bounds := AABB()
  if not _ground_regions.is_empty():
    bounds.position = to_view * _ground_regions[0][0]
    for region in _ground_regions:
      for point in region:
        bounds = bounds.expand(to_view * point)

  var center := basis * bounds.get_center()
  var camera_position := center + Vector3.UP * (bounds.size.z * 0.5 + CAMERA_CLEARANCE)
  overhead_camera.look_at_from_position(camera_position, center, map_up)
  var span := maxf(bounds.size.x, bounds.size.y)
  overhead_camera.size = span if span > 0.0 else DEFAULT_VIEW_SIZE
  _project_ground_masks()


func _project_ground_masks() -> void:
  _ground_masks.clear()
  for region in _ground_regions:
    var points := PackedVector2Array()
    for point in region:
      points.append(overhead_camera.unproject_position(point) / Vector2(world_viewport.size))
    var mask := Geometry2D.convex_hull(points)
    if mask.size() > 3:
      mask.resize(mask.size() - 1) # The hull repeats its first vertex at the end.
      _ground_masks.append(mask)


## Timer callback: refresh data snapshot then request a redraw.
func _on_timer_timeout() -> void:
  _refresh_snapshot()
  queue_redraw()


## Collect current world-space positions and project them to minimap space.
func _refresh_snapshot() -> void:
  _enemy_positions.clear()
  _building_positions.clear()
  _survivor_positions.clear()

  # --- Enemies ---
  if not _enemy_spawner or not is_instance_valid(_enemy_spawner):
    _enemy_spawner = get_tree().get_first_node_in_group("enemy_spawner") as System_EnemySpawner
  if _enemy_spawner:
    for enemy in _enemy_spawner.current_enemies:
      if enemy and is_instance_valid(enemy):
        _enemy_positions.append(_world_to_minimap(enemy.global_position))

  # Scrap Pickups use the same marker as Buildings without being attackable by Enemies.
  for group in ["buildings", "scrap"]:
    for entity in get_tree().get_nodes_in_group(group):
      if entity is Node3D:
        _building_positions.append(_world_to_minimap(entity.global_position))

  # --- Survivors ---
  for survivor in get_tree().get_nodes_in_group("survivors"):
    if survivor is Node3D:
      _survivor_positions.append(_world_to_minimap(survivor.global_position))


## Draw the live overhead view with the marker snapshot on top.
func _draw() -> void:
  var rect := Rect2(Vector2.ZERO, size)
  draw_rect(rect, background_color)
  var texture := world_viewport.get_texture()
  for mask in _ground_masks:
    var polygon := PackedVector2Array()
    for uv in mask:
      polygon.append(uv * size)
    draw_polygon(polygon, PackedColorArray([Color.WHITE]), mask, texture)

    # Clip the view edges, so separate ground regions don't get artificial borders.
    if not _view_outline.is_empty():
      for edge in Geometry2D.intersect_polyline_with_polygon(_view_outline, polygon):
        draw_polyline(edge, Color(0, 0, 0, 0.6), 3.5, true)
        draw_polyline(edge, Color.WHITE, 1.5, true)

  # Buildings (filled rectangles)
  for pos in _building_positions:
    draw_rect(Rect2(pos - building_half_size, building_half_size * 2), building_color)

  # Survivors (filled rectangles)
  for pos in _survivor_positions:
    draw_rect(Rect2(pos - survivor_half_size, survivor_half_size * 2), survivor_color)

  # Enemies (filled circles)
  for pos in _enemy_positions:
    draw_circle(pos, enemy_dot_radius, enemy_color)


func _world_to_minimap(world_pos: Vector3) -> Vector2:
  var viewport_pos := overhead_camera.unproject_position(world_pos)
  var minimap_pos := viewport_pos * size / Vector2(world_viewport.size)
  return minimap_pos.clamp(Vector2.ZERO, size)
