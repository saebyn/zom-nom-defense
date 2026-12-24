extends GutTest

const SCRAP_PICKUP_SCENE := preload("res://Entities/Scrap/pile_of_boxes.tscn")
const SURVIVOR_SCENE := preload("res://Entities/Survivors/Templates/base_survivor/survivor.tscn")
const BASIC_ENEMY := preload("res://Config/Enemies/basic_zombie.tres")
const SPRINTER_ENEMY := preload("res://Config/Enemies/sprinter_zombie.tres")
const TANK_ENEMY := preload("res://Config/Enemies/tank_zombie.tres")
const WALL_TYPE := preload("res://Config/Buildings/wall.tres")
const TURRET_TYPE := preload("res://Config/Buildings/turret.tres")

var _world: Node3D
var _region: NavigationRegion3D
var _previous_speed: float
var _previous_pause: bool
var _previous_profiles: Dictionary


func before_each() -> void:
  _previous_profiles = SurvivorNameManager.get_save_data()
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
  var map := _region.get_navigation_map()
  assert_true(await wait_until(func():
    return NavigationServer3D.map_get_iteration_id(map) > 0 \
      and NavigationServer3D.map_get_closest_point_owner(map, Vector3.ZERO) == _region.get_rid()
  , 1.0), "The test navigation mesh is ready")


func after_each() -> void:
  SurvivorNameManager.load_data(_previous_profiles)
  GameManager.set_game_speed(_previous_speed)
  get_tree().paused = _previous_pause


func test_sprinter_finishes_the_remaining_burst_after_pause(speed = use_parameters([1.0, 4.0])) -> void:
  _world.process_mode = Node.PROCESS_MODE_PAUSABLE
  GameManager.set_game_speed(speed)
  _add_survivor(Vector3(0, 0, 16))
  var attack := _spawn_enemy(SPRINTER_ENEMY, Vector3(0, 0, -16), true)
  var sprinter := attack.get_parent() as CharacterBody3D
  var sprint: Component_Sprint = sprinter.get_node("Component_Sprint")
  sprint.sprint_chance = 1.0
  assert_true(await wait_until(func(): return sprint.is_sprinting, 4.0))
  await wait_seconds(0.25)

  GameManager.pause_game()
  var paused_at := sprinter.position
  await get_tree().create_timer(1.0).timeout
  assert_eq(sprinter.position, paused_at)
  assert_true(sprint.is_sprinting, "The burst must not expire while paused")

  GameManager.resume_game()
  await wait_seconds(0.15)
  assert_almost_eq(sprinter.get_real_velocity().length(), 12.0, 0.01, "Resume at sprint speed")
  await wait_seconds(0.45)
  assert_almost_eq(sprinter.get_real_velocity().length(), 4.0, 0.01, "Finish the original burst")


func test_enemy_beside_the_car_hits_only_the_car(
  enemy_type = use_parameters([BASIC_ENEMY, TANK_ENEMY])
) -> void:
  var scenario := await _add_car_defense()
  var car: Node3D = scenario.car
  var car_health: Component_Health = car.get_node("Health")
  var survivor_health: Component_Health = scenario.survivor.health
  # Close enough to reach the roof over the door, even with the car intact.
  var attack := _spawn_enemy(enemy_type, car.to_global(Vector3(-1.5, 0.5, 0.35)))
  watch_signals(attack)
  watch_signals(car_health)
  watch_signals(survivor_health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0))
  assert_signal_emitted_with_parameters(attack, "attack_accepted", [car])
  assert_signal_emitted(car_health, "damaged")
  assert_signal_not_emitted(survivor_health, "damaged")


func test_enemy_can_only_start_a_swing_at_the_survivor_after_landing() -> void:
  var scenario := await _add_car_defense()
  var survivor: Node3D = scenario.survivor
  var car_health: Component_Health = scenario.car.get_node("Health")
  car_health.take_damage(car_health.hitpoints, BASIC_ENEMY.enemy_type)
  # A fresh Enemy is ready to swing as soon as the car disappears.
  var landing := Vector3(survivor.position.x, 0.0, survivor.position.z)
  var attack := _spawn_enemy(BASIC_ENEMY, landing + Vector3.FORWARD)
  assert_true(await wait_for_signal(attack.attack_accepted, 1.5))
  assert_almost_eq(survivor.position.y, 0.0, 0.01, "The Survivor must land before the first swing")
  assert_true(await wait_for_signal(survivor.health.damaged, 2.0))


func test_enemy_cannot_swing_through_the_house_wall() -> void:
  var house := preload("res://Stages/Scenarios/scenario_3/main_house.tscn").instantiate()
  _world.add_child(house)
  var wall: Node3D = house.get_node("House/StaticBody3D/CollisionShape3D40")
  var survivor_health := _add_survivor(wall.global_position + Vector3.BACK * 0.9)
  var attack := _spawn_enemy(BASIC_ENEMY, wall.global_position + Vector3.FORWARD * 0.9)
  watch_signals(attack)

  await wait_physics_frames(5)
  assert_signal_not_emitted(attack, "attack_accepted")
  house.queue_free()
  assert_true(await wait_for_signal(survivor_health.damaged, 2.0), "Clear path to the Survivor")


func test_wall_blocks_both_direct_hits_and_tank_splash(
  enemy_type = use_parameters([BASIC_ENEMY, TANK_ENEMY])
) -> void:
  var wall := _add_building(Vector3(0, 0, 1))
  var survivor_health := _add_survivor(Vector3(0, 0, 2))
  var attack := _spawn_enemy(enemy_type)
  watch_signals(wall.health)
  watch_signals(survivor_health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0))
  assert_signal_emitted(wall.health, "damaged")
  assert_signal_not_emitted(survivor_health, "damaged")


func test_a_wall_added_during_startup_blocks_damage_and_the_swing_finishes() -> void:
  var survivor_health := _add_survivor(Vector3(0, 0, 2))
  var attack := _spawn_enemy(BASIC_ENEMY)
  assert_true(await wait_for_signal(attack.attack_accepted, 1.0))
  var wall := _add_building(Vector3(0, 0, 1))
  watch_signals(survivor_health)
  watch_signals(wall.health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0))
  assert_signal_not_emitted(survivor_health, "damaged")
  assert_signal_not_emitted(wall.health, "damaged", "The swing stays committed to the Survivor")
  assert_true(await wait_for_signal(attack.attack_finished, 2.0))


func test_swing_misses_when_the_survivor_dies_and_the_next_swing_can_hit() -> void:
  var first := _add_survivor(Vector3(0, 0, 1))
  var attack := _spawn_enemy(BASIC_ENEMY)
  assert_true(await wait_for_signal(attack.attack_accepted, 1.0))

  var next := _add_survivor(Vector3(0, 0, 1.5))
  watch_signals(next)
  first.take_damage(first.hitpoints, BASIC_ENEMY.enemy_type)

  assert_true(await wait_for_signal(attack.attack_released, 2.0))
  assert_signal_not_emitted(next, "damaged", "The swing must not transfer to another Survivor")
  assert_true(await wait_for_signal(next.damaged, 3.0), "The Enemy can attack again after the miss")


func test_enemy_turns_before_swinging_at_a_survivor_behind_it_even_when_stopped() -> void:
  var survivor_health := _add_survivor(Vector3(0, 0, -0.9))
  var attack := _spawn_enemy(TANK_ENEMY)
  var enemy := attack.get_parent() as Node3D
  assert_true(await wait_for_signal(attack.attack_accepted, 2.5))
  assert_lt(enemy.global_basis.z.z, 0.0, "The Enemy must face towards -Z before starting the swing")
  assert_true(await wait_for_signal(survivor_health.damaged, 2.0))


func test_only_the_enemy_near_a_survivor_leaves_the_turret_after_its_swing() -> void:
  var turret := _add_turret(Vector3(0, 0, 1.8))
  var near_attack := _spawn_enemy(BASIC_ENEMY, Vector3(-1.5, 0, 0), true)
  var far_attack := _spawn_enemy(BASIC_ENEMY, Vector3(1.5, 0, 0))
  watch_signals(turret.health)
  watch_signals(near_attack)
  watch_signals(far_attack)
  await wait_physics_frames(4)
  assert_signal_emitted_with_parameters(near_attack, "attack_accepted", [turret])
  assert_signal_emitted_with_parameters(far_attack, "attack_accepted", [turret])

  var survivor := _add_survivor(Vector3(-1.5, 0, -3))
  assert_true(await wait_for_signal(near_attack.attack_finished, 3.0))
  assert_signal_emit_count(turret.health, "damaged", 2, "Both swings were already committed")
  assert_true(await wait_for_signal(survivor.damaged, 3.0), "The nearby Enemy turns and closes the gap")
  assert_signal_emitted_with_parameters(near_attack, "attack_accepted", [survivor.get_parent()], 1)
  assert_signal_emitted_with_parameters(far_attack, "attack_accepted", [turret], 1)


func test_enemy_turns_away_from_a_turret_to_bite_the_nearest_survivor() -> void:
  var turret := _add_turret(Vector3(0, 0, 2))
  _add_survivor(Vector3(1.5, 0, 0))
  var nearest := _add_survivor(Vector3(0, 0, -1))
  var attack := _spawn_enemy(BASIC_ENEMY)
  var enemy := attack.get_parent() as Node3D
  watch_signals(attack)
  watch_signals(turret.health)
  await wait_physics_frames(4)
  assert_signal_not_emitted(attack, "attack_accepted", "Turn before swinging")
  assert_true(await wait_for_signal(attack.attack_accepted, 2.5))
  assert_lt(enemy.global_basis.z.z, 0.0)
  assert_true(await wait_for_signal(nearest.damaged, 2.0))
  assert_signal_not_emitted(turret.health, "damaged")


func test_survivor_in_melee_reach_wins_even_as_the_enemy_reaches_a_turret() -> void:
  var turret := _add_turret(Vector3(0, 0, 2.9))
  var attack := _spawn_enemy(BASIC_ENEMY, Vector3.ZERO, true)
  watch_signals(attack)
  await wait_physics_frames(4)
  var survivor := _add_survivor(Vector3(0, 0, -1))
  assert_true(await wait_for_signal(attack.attack_accepted, 2.5))
  assert_signal_emitted_with_parameters(attack, "attack_accepted", [survivor.get_parent()])
  assert_true(await wait_for_signal(survivor.damaged, 2.0))
  assert_eq(turret.health.hitpoints, turret.health.max_hitpoints)


func test_enemy_walks_past_a_turret_until_the_survivor_leaves_hunger_radius() -> void:
  var turret := _add_turret(Vector3(0, 0, 2))
  var survivor := _add_survivor(Vector3(4, 0, 0))
  var attack := _spawn_enemy(BASIC_ENEMY, Vector3.ZERO, true)
  var enemy := attack.get_parent() as Node3D
  watch_signals(attack)
  assert_true(await wait_until(func(): return enemy.position.x > 0.5, 1.0))
  assert_signal_not_emitted(attack, "attack_accepted", "The Turret isn't in the way")
  survivor.get_parent().position = Vector3(12, 0, 0)
  assert_true(await wait_for_signal(turret.health.damaged, 3.0), "Resume attacking the Turret")


func test_enemy_type_can_sense_a_survivor_beyond_the_default_radius() -> void:
  var hungry: Resource_EnemyType = BASIC_ENEMY.duplicate()
  hungry.hunger_radius = 6.0
  var survivor := _add_survivor(Vector3.ZERO)
  var turret := _add_turret(Vector3(5, 0, 2))
  watch_signals(turret.health)
  _spawn_enemy(hungry, Vector3(5, 0, 0), true)
  assert_true(await wait_for_signal(survivor.damaged, 4.0))
  assert_signal_not_emitted(turret.health, "damaged")


func test_enemy_senses_a_survivor_through_a_wall_and_attacks_the_blocker() -> void:
  var turret := _add_turret(Vector3(0, 0, 2))
  var wall := _add_building(Vector3(0, 0, -1))
  var survivor := _add_survivor(Vector3(0, 0, -2))
  _spawn_enemy(BASIC_ENEMY)
  watch_signals(turret.health)
  watch_signals(survivor)
  assert_true(await wait_for_signal(wall.health.damaged, 4.0))
  assert_signal_not_emitted(turret.health, "damaged")
  assert_signal_not_emitted(survivor, "damaged")

  wall.queue_free()
  assert_true(await wait_for_signal(survivor.damaged, 3.0), "Bite the Survivor when the way opens")


func test_enemy_takes_an_open_route_around_a_wall_to_a_nearby_survivor() -> void:
  var wall := _add_building(Vector3(0, 0, 2))
  var survivor := _add_survivor(Vector3(0, 0, 4))
  # Join the two sides of the wall with a passage on its right.
  var mesh := NavigationMesh.new()
  mesh.vertices = PackedVector3Array([
    Vector3(-4, 0, -3), Vector3(6, 0, -3), Vector3(6, 0, 7), Vector3(-4, 0, 7),
    Vector3(-4, 0, 0.8), Vector3(2, 0, 0.8), Vector3(2, 0, 3.2), Vector3(-4, 0, 3.2),
  ])
  mesh.add_polygon(PackedInt32Array([0, 1, 5, 4]))
  mesh.add_polygon(PackedInt32Array([1, 2, 6, 5]))
  mesh.add_polygon(PackedInt32Array([2, 3, 7, 6]))
  _region.navigation_mesh = mesh
  var map := _region.get_navigation_map()
  assert_true(await wait_until(func():
    return NavigationServer3D.map_get_closest_point(map, wall.position).distance_to(wall.position) > 1.0
  , 1.0))

  watch_signals(wall.health)
  _spawn_enemy(BASIC_ENEMY, Vector3.ZERO, true)
  assert_true(await wait_for_signal(survivor.damaged, 5.0))
  assert_signal_not_emitted(wall.health, "damaged")


func test_survivor_can_escape_a_swing_during_startup(
  escape_position = use_parameters([Vector3(0, 0, 2.1), Vector3(0, 0, -1)])
) -> void:
  var survivor_health := _add_survivor(Vector3(0, 0, 1))
  var attack := _spawn_enemy(BASIC_ENEMY, Vector3.ZERO, true)
  assert_true(await wait_for_signal(attack.attack_accepted, 1.0))
  survivor_health.get_parent().position = escape_position
  watch_signals(survivor_health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0))
  assert_signal_not_emitted(survivor_health, "damaged")


func test_enemy_closes_to_melee_reach_before_starting_a_swing() -> void:
  var survivor_health := _add_survivor(Vector3(0, 0, 3))
  var attack := _spawn_enemy(TANK_ENEMY, Vector3.ZERO, true)
  assert_true(await wait_for_signal(attack.attack_accepted, 1.0))
  var enemy := attack.get_parent() as Node3D
  assert_lte(enemy.global_position.distance_to(survivor_health.global_position), 2.0)
  assert_true(await wait_for_signal(survivor_health.damaged, 2.0))


func test_enemy_cannot_start_a_swing_at_a_distant_building() -> void:
  var wall := _add_building(Vector3(0, 0, 3))
  _add_survivor(Vector3(0, 0, 12))
  var attack := _spawn_enemy(BASIC_ENEMY)
  watch_signals(attack)
  await wait_physics_frames(5)
  assert_signal_not_emitted(attack, "attack_accepted")

  attack.get_parent().position.z = 0.5
  assert_true(await wait_for_signal(wall.health.damaged, 2.0))


func test_enemy_attacks_a_building_instead_of_a_nearer_scrap_pickup() -> void:
  var scrap_pickup := _add_scrap_pickup(Vector3(1, 0, 0))
  var building := _add_building(Vector3(0, 0, 2.5))
  _add_survivor(Vector3(12, 0, 0))
  var attack := _spawn_enemy(BASIC_ENEMY)
  watch_signals(scrap_pickup.health)
  watch_signals(building.health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0), "An enemy should attack a Building in range")
  assert_signal_not_emitted(scrap_pickup.health, "damaged")
  assert_signal_emitted(building.health, "damaged")


func test_tank_splash_hits_exposed_buildings_but_not_rear_buildings_or_scrap_pickups() -> void:
  var survivor_health := _add_survivor(Vector3(1, 0, 0))
  var scrap_pickup := _add_scrap_pickup(Vector3(2, 0, 1))
  var building := _add_building(Vector3(2, 0, -1))
  var behind := _add_building(Vector3(-1, 0, -1))
  var attack := _spawn_enemy(TANK_ENEMY)
  watch_signals(survivor_health)
  watch_signals(scrap_pickup.health)
  watch_signals(building.health)
  watch_signals(behind.health)

  assert_true(await wait_for_signal(attack.attack_released, 2.0), "The Tank Zombie should attack the Survivor")
  assert_signal_emitted(survivor_health, "damaged")
  assert_signal_emitted(building.health, "damaged")
  assert_signal_not_emitted(behind.health, "damaged")
  assert_signal_not_emitted(scrap_pickup.health, "damaged")


func test_scrap_pickup_does_not_trap_an_enemy_on_its_way_to_a_survivor() -> void:
  var scrap_pickup := _add_scrap_pickup(Vector3.ZERO)
  var survivor_health := _add_survivor(Vector3(5, 0, 0))
  _spawn_enemy(BASIC_ENEMY, Vector3(-5, 0, 0), true)
  assert_true(await wait_for_signal(survivor_health.damaged, 6.0), "The Enemy should reach the Survivor")
  assert_eq(scrap_pickup.health.hitpoints, 3)


func _add_car_defense() -> Node3D:
  # Keep the tutorial and Waves waiting for scenario_started.
  var previous_state := GameManager.current_state
  GameManager.current_state = GameManager.GameState.LOADING_SCENARIO
  var scenario := preload("res://Stages/Scenarios/scenario_1.tscn").instantiate()
  _world.add_child(scenario)
  await wait_process_frames(2)
  GameManager.current_state = previous_state
  return scenario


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


func _add_turret(at: Vector3) -> Entity_BasicTurret:
  var turret: Entity_BasicTurret = TURRET_TYPE.scene.instantiate()
  turret.building_type = TURRET_TYPE
  turret.position = at
  _world.add_child(turret)
  turret.place(_region)
  # Keep the Turret a threat without interrupting the Enemy with hit reactions.
  turret.detection_timer.stop()
  return turret


func _add_survivor(at: Vector3) -> Component_Health:
  var survivor := SURVIVOR_SCENE.instantiate()
  survivor.position = at
  _world.add_child(survivor)
  survivor.panic_behavior.set_suspended(true)
  return survivor.health


func _spawn_enemy(enemy_type: Resource_EnemyType, at := Vector3.ZERO, moves := false) -> Component_Attack:
  var config: Resource_EnemyType = enemy_type.duplicate()
  config.damage_amount = 10.0
  if not moves:
    config.speed = 0.0
  var enemy := config.scene.instantiate()
  # The enemy swaps this model for the resource's model on ready.
  autofree(enemy.get_node("Zombie"))
  enemy.position = at
  enemy.max_path_steering_offset = 0.0
  enemy.load_resource(config)
  _world.add_child(enemy)
  return enemy.attack
