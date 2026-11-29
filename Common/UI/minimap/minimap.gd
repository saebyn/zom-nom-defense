## Minimap
##
## A minimap UI component that shows an overhead view of the game area.
## Displays enemy, Building, and Survivor markers over a live view of the Scenario.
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

const DEFAULT_WORLD_BOUNDS := AABB(Vector3(-200, 0, -200), Vector3(400, 10, 400))
const CAMERA_CLEARANCE := 50.0

@export var background_color: Color = Color(0.1, 0.1, 0.1) ## Fill where the overhead view has no geometry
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

var world_bounds: AABB = DEFAULT_WORLD_BOUNDS
var _camera_right := Vector3.RIGHT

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


## Called by the Scenario/Stage to set the visible world area.
func update_world_bounds(new_bounds: AABB) -> void:
  MyLogger.info("Minimap", "Updating world bounds: position=%s, size=%s" % [new_bounds.position, new_bounds.size])
  world_bounds = new_bounds if new_bounds.size.x > 0.0 and new_bounds.size.z > 0.0 else DEFAULT_WORLD_BOUNDS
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
  var center := world_bounds.get_center()
  var camera_position := Vector3(center.x, world_bounds.end.y + CAMERA_CLEARANCE, center.z)
  var map_up := Vector3.UP.cross(_camera_right)
  overhead_camera.look_at_from_position(camera_position, center, map_up)
  # Fit both projected spans so turning cannot cut off the Scenario corners.
  var ground_size := Vector3(world_bounds.size.x, 0.0, world_bounds.size.z)
  overhead_camera.size = maxf(ground_size.dot(_camera_right.abs()), ground_size.dot(map_up.abs()))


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

  # --- Buildings ---
  for building in get_tree().get_nodes_in_group("buildings"):
    if building is Node3D:
      _building_positions.append(_world_to_minimap(building.global_position))

  # --- Survivors ---
  for survivor in get_tree().get_nodes_in_group("survivors"):
    if survivor is Node3D:
      _survivor_positions.append(_world_to_minimap(survivor.global_position))


## Draw the live overhead view with the marker snapshot on top.
func _draw() -> void:
  var rect := Rect2(Vector2.ZERO, size)
  draw_rect(rect, background_color)
  draw_texture_rect(world_viewport.get_texture(), rect, false)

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


func _minimap_to_world(minimap_pos: Vector2) -> Vector3:
  var viewport_pos := minimap_pos * Vector2(world_viewport.size) / size
  var world_pos := overhead_camera.project_ray_origin(viewport_pos)
  return Vector3(world_pos.x, 0.0, world_pos.z)
