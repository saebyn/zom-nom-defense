extends GutTest

const SCRAP_PICKUP_SCENE := preload("res://Entities/Scrap/pile_of_boxes.tscn")
const HEALTH_SCENE := preload("res://Common/Components/health/health.tscn")
const BASIC_ENEMY := preload("res://Config/Enemies/basic_zombie.tres")
const TANK_ENEMY := preload("res://Config/Enemies/tank_zombie.tres")
const WALL_TYPE := preload("res://Config/Buildings/wall.tres")

var _world: Node3D
var _region: NavigationRegion3D
var _previous_speed: float
var _previous_pause: bool


func before_each() -> void:
  _previous_speed = GameManager.get_game_speed()
  _previous_pause = GameManager.is_paused()
  GameManager.set_game_speed(1.0)
  GameManager.resume_game()
  var viewport: SubViewport = add_child_autofree(SubViewport.new())
  viewport.own_world_3d = true
  _world = Node3D.new()
  viewport.add_child(_world)
  _region = NavigationRegion3D.new()
  var mesh := NavigationMesh.new()
  mesh.vertices = PackedVector3Array([
    Vector3(-20, 0, -20), Vector3(20, 0, -20),
    Vector3(20, 0, 20), Vector3(-20, 0, 20),
  ])
  mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
  _region.navigation_mesh = mesh
  _world.add_child(_region)
  await wait_physics_frames(4)


func after_each() -> void:
  GameManager.set_game_speed(_previous_speed)
  get_tree().paused = _previous_pause


func test_enemy_attacks_a_building_instead_of_a_nearer_scrap_pickup() -> void:
  var scrap_pickup := _add_scrap_pickup(Vector3(2, 0, 0))
  var building := _add_building(Vector3(-4, 0, 0))
  _add_survivor(Vector3(12, 0, 0))
  var attack := _spawn_enemy(BASIC_ENEMY)
  watch_signals(scrap_pickup.health)
  watch_signals(building.health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0), "An enemy should attack a Building in range")
  assert_signal_not_emitted(scrap_pickup.health, "damaged")
  assert_signal_emitted(building.health, "damaged")


func test_tank_enemy_splash_damages_buildings_but_not_scrap_pickups() -> void:
  var survivor_health := _add_survivor(Vector3(1, 0, 0))
  var scrap_pickup := _add_scrap_pickup(Vector3(2, 0, 1))
  var building := _add_building(Vector3(2, 0, -1))
  var attack := _spawn_enemy(TANK_ENEMY)
  watch_signals(survivor_health)
  watch_signals(scrap_pickup.health)
  watch_signals(building.health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0), "The Tank Zombie should attack the Survivor")
  assert_signal_emitted(survivor_health, "damaged")
  assert_signal_emitted(building.health, "damaged")
  assert_signal_not_emitted(scrap_pickup.health, "damaged")


func test_scrap_pickup_does_not_trap_an_enemy_on_its_way_to_a_survivor() -> void:
  var scrap_pickup := _add_scrap_pickup(Vector3.ZERO)
  var survivor_health := _add_survivor(Vector3(5, 0, 0))
  _spawn_enemy(BASIC_ENEMY, Vector3(-5, 0, 0), true)
  assert_true(await wait_for_signal(survivor_health.damaged, 5.0), "The Enemy should reach the Survivor")
  assert_eq(scrap_pickup.health.hitpoints, 3)


func _add_scrap_pickup(at: Vector3) -> Entity_Scrap:
  var scrap_pickup: Entity_Scrap = SCRAP_PICKUP_SCENE.instantiate()
  scrap_pickup.position = at
  _world.add_child(scrap_pickup)
  return scrap_pickup


func _add_building(at: Vector3) -> Entity_PlaceableBuilding:
  var building: Entity_PlaceableBuilding = WALL_TYPE.scene.instantiate()
  building.position = at
  _world.add_child(building)
  building.place(_region)
  return building


func _add_survivor(at: Vector3) -> Component_Health:
  var survivor := Node3D.new()
  survivor.position = at
  survivor.add_to_group("survivors")
  var health: Component_Health = HEALTH_SCENE.instantiate()
  survivor.add_child(health)
  _world.add_child(survivor)
  return health


func _spawn_enemy(enemy_type: Resource_EnemyType, at := Vector3.ZERO, moves := false) -> Component_Attack:
  var config: Resource_EnemyType = enemy_type.duplicate()
  config.damage_amount = 10.0
  var enemy := config.scene.instantiate()
  # The enemy swaps this model for the resource's model on ready.
  autofree(enemy.get_node("Zombie"))
  enemy.position = at
  enemy.movement_disabled = not moves
  enemy.max_path_steering_offset = 0.0
  enemy.load_resource(config)
  _world.add_child(enemy)
  return enemy.attack
