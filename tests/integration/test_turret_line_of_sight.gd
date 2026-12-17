extends GutTest

const TURRET := preload("res://Config/Buildings/turret.tres")
const ENEMY := preload("res://Entities/Enemies/Templates/base_enemy/enemy.tscn")

var _world: Node3D
var _turret: Entity_BasicTurret


func before_each() -> void:
  _world = add_child_autofree(Node3D.new())
  _turret = TURRET.scene.instantiate()
  _turret.building_type = TURRET
  _world.add_child(_turret)


func _add_enemy(at: Vector3) -> Node3D:
  var enemy := ENEMY.instantiate()
  enemy.position = at
  enemy.movement_disabled = true
  _world.add_child(enemy)
  return enemy


func _add_wall(width := 4.0, height := 2.0) -> void:
  var wall := StaticBody3D.new()
  wall.collision_layer = 17
  wall.position = Vector3(3, height / 2, 0)
  var collision := CollisionShape3D.new()
  var box := BoxShape3D.new()
  box.size = Vector3(0.5, height, width)
  collision.shape = box
  wall.add_child(collision)
  _world.add_child(wall)


func test_tracks_nearest_visible_enemy_and_stops_as_soon_as_it_hides() -> void:
  _add_wall()
  _add_enemy(Vector3(5, 0, 0))
  var visible := _add_enemy(Vector3(0, 0, 8))
  _add_enemy(Vector3(-12, 0, 0))
  await wait_physics_frames(2)
  assert_true(await wait_for_signal(_turret.detection_timer.timeout, 1.0))
  assert_eq(_turret.current_target, visible)

  visible.position = Vector3(8, 0, 0)
  await wait_physics_frames(2)
  assert_null(_turret.current_target, "Don't track through cover until the next scan")
  assert_false(_turret.can_attack_current_target)


func test_enemy_taking_cover_during_animation_avoids_damage() -> void:
  _add_wall()
  var enemy := _add_enemy(Vector3(0, 0, -5))
  var health := enemy.get_node("Health") as Component_Health
  watch_signals(health)
  assert_true(await wait_for_signal(_turret.attack.attack_accepted, 2.0))
  enemy.position = Vector3(5, 0, 0)
  assert_true(await wait_for_signal(_turret.attack.attack_finished, 1.0))
  assert_signal_not_emitted(health, "damaged")


func test_visible_body_center_allows_damage_even_when_feet_are_hidden() -> void:
  _add_wall(4.0, 0.75)
  var enemy := _add_enemy(Vector3(6, 0, 0))
  var health := enemy.get_node("Health") as Component_Health
  health.hitpoints = 1000
  assert_true(await wait_for_signal(health.damaged, 2.5))


func test_turret_stays_idle_if_only_visible_enemy_is_out_of_range() -> void:
  _add_wall()
  _add_enemy(Vector3(5, 0, 0))
  _add_enemy(Vector3(0, 0, 16))
  watch_signals(_turret.attack)
  assert_true(await wait_for_signal(_turret.detection_timer.timeout, 1.0))
  assert_null(_turret.current_target)
  assert_signal_not_emitted(_turret.attack, "attack_accepted")


func test_house_wall_blocks_sight_but_stacked_crates_do_not() -> void:
  var house := preload("res://Stages/Scenarios/scenario_3/main_house.tscn").instantiate()
  _world.add_child(house)
  var wall := house.get_node("House/StaticBody3D/CollisionShape3D40") as CollisionShape3D
  var center := wall.global_position
  _turret.position = center + Vector3.FORWARD * 3.0
  var enemy := _add_enemy(center + Vector3.BACK * 3.0)
  await wait_physics_frames(2)
  assert_false(_turret.can_hit_target(enemy), "The house wall hides the Enemy")

  house.queue_free()
  var crates := preload("res://Config/Buildings/wall.tres").scene.instantiate()
  crates.position = center
  _world.add_child(crates)
  await wait_physics_frames(2)
  assert_true(_turret.can_hit_target(enemy), "A placed Building should not hide the Enemy")


func test_forest_trunk_blocks_sight_but_its_canopy_does_not() -> void:
  var forest := preload("res://Stages/Scenarios/scenario_2.tscn").instantiate()
  var landscape := forest.get_node("landscape")
  forest.remove_child(landscape)
  forest.free()
  _world.add_child(landscape)
  # One of the visible trees near the northern edge of the forest.
  var trunk := Vector3(-24.5, 0, -82.12)
  _turret.position = trunk + Vector3.LEFT * 3
  var enemy := _add_enemy(trunk + Vector3.RIGHT * 3)
  await wait_physics_frames(2)
  assert_false(_turret.can_hit_target(enemy))
  _turret.position.z += 2.0
  enemy.position.z += 2.0
  assert_true(_turret.can_hit_target(enemy))


func test_hover_coverage_stops_at_wall_even_with_a_range_buff() -> void:
  _add_wall(100.0)
  _turret.rotation.y = PI / 2
  _turret.on_mouse_enter()
  await wait_physics_frames(2)
  var indicator := _turret.effect_range_indicator
  var coverage := indicator.global_transform * indicator.get_aabb()
  assert_almost_eq(coverage.end.x, 2.75, 0.05, "The wall clips the east side")
  assert_almost_eq(coverage.position.x, -15.0, 0.05, "The west side is clear")

  _turret.receive_buff(Entity_BuffBuilding.BuffType.RANGE, 1.5, 1, 5.0)
  await wait_physics_frames(2)
  coverage = indicator.global_transform * indicator.get_aabb()
  assert_almost_eq(coverage.end.x, 2.75, 0.05, "Extra range cannot extend through walls")
  assert_lt(coverage.position.x, -15.0)
