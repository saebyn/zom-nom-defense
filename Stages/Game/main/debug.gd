extends Node
class_name Main_Debug

@export var basic_enemy_type: Resource_EnemyType
@export var sprinter_enemy_type: Resource_EnemyType
@export var tank_enemy_type: Resource_EnemyType
@export var boss_enemy_type: Resource_EnemyType
@export var camera: Camera3D
@export var raycast_length: float = 1000.0

var raycast: RayCast3D

func _ready() -> void:
  raycast = RayCast3D.new()
  raycast.enabled = ProjectSettings.get_setting("zom_nom_defense/debug/enable_tools")
  raycast.set_collision_mask_value(5, true)
  add_child(raycast)

func _input(event: InputEvent) -> void:
  if not (event is InputEventKey and event.pressed and event.keycode == KEY_Z):
    return
  if not ProjectSettings.get_setting("zom_nom_defense/debug/enable_tools"):
    return

  match event.get_modifiers_mask():
    0:
      _spawn_enemy(basic_enemy_type)
    KEY_MASK_CTRL:
      _spawn_enemy(sprinter_enemy_type)
    KEY_MASK_SHIFT:
      _spawn_enemy(tank_enemy_type)
    KEY_MASK_ALT:
      _spawn_enemy(boss_enemy_type)


func _spawn_enemy(enemy_type: Resource_EnemyType) -> void:
  var scenario: Stage_Scenario = get_parent().current_scenario
  if not scenario:
    return
  var placement_position = _project_to_ground(get_viewport().get_mouse_position())
  if placement_position == null:
    return

  var enemy = enemy_type.scene.instantiate()
  enemy.load_resource(enemy_type)
  scenario.add_child(enemy)
  enemy.global_position = placement_position


func _project_to_ground(mouse_position: Vector2):
  var ray_origin = camera.project_ray_origin(mouse_position)
  var ray_direction = camera.project_ray_normal(mouse_position)
  raycast.target_position = ray_direction * raycast_length
  raycast.position = ray_origin
  raycast.force_raycast_update()
  if raycast.is_colliding():
    var collision_point = raycast.get_collision_point()
    MyLogger.info("Main_Debug", "Projected point on ground: %s" % collision_point)
    return collision_point
  else:
    MyLogger.warning("Main_Debug", "Raycast did not hit anything")
    return null
