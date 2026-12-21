extends GutTest

const ENEMY := preload("res://Config/Enemies/basic_zombie.tres")

var spawner: System_EnemySpawner
var wave: System_Wave

func before_each() -> void:
  spawner = System_EnemySpawner.new()
  var area := MeshInstance3D.new()
  area.mesh = PlaneMesh.new()
  spawner.add_child(area)
  spawner.spawn_areas = [area]
  wave = System_Wave.new()
  wave.enemy_types = [ENEMY]
  wave.enemy_counts = [1]
  wave.spawn_rate_curve = Curve.new()
  wave.spawn_rate_curve.max_value = 10.0
  wave.spawn_rate_curve.add_point(Vector2(0, 10))
  spawner.add_child(wave)

func test_one_spawn_notifies_each_listener_once() -> void:
  watch_signals(spawner)
  watch_signals(wave)
  add_child_autofree(spawner)
  await wait_for_signal(wave.enemy_spawned, 2.0)

  assert_eq(spawner.get_spawned_enemy_count(), 1)
  assert_signal_emit_count(wave, "enemy_spawned", 1)
  assert_signal_emit_count(spawner, "enemy_spawned", 1)

func test_enemy_spawns_inside_a_transformed_spawn_area() -> void:
  spawner.position = Vector3(30, 3, 50)
  spawner.rotation.y = PI / 2
  var area := spawner.spawn_areas[0]
  area.position = Vector3(4, 2, 6)
  area.rotation.y = PI / 2
  area.scale = Vector3(2, 1, 0.5)
  # Offset the mesh so ignoring its rotation or scale always misses the surface.
  (area.mesh as PlaneMesh).center_offset = Vector3(6, 0, 0)
  add_child_autofree(spawner)

  var enemy: Node3D = spawner.spawn_enemy(ENEMY)
  var local_point := area.to_local(enemy.global_position)
  assert_true(area.get_aabb().grow(0.001).has_point(local_point),
    "Enemy must spawn on the selected surface, got local point %s" % local_point)

func test_half_second_interval_spawns_twice_before_wave_cutoff() -> void:
  wave.spawn_rate_curve = null
  wave.spawn_interval = 0.5
  wave.duration = 1.25
  wave.allow_overlap = true
  wave.enemy_counts = [4]
  watch_signals(wave)
  add_child_autofree(spawner)
  assert_true(await wait_for_signal(wave.wave_completed, 3.0))

  assert_signal_emit_count(wave, "enemy_spawned", 2)

func test_wave_indicator_counts_only_defeated_enemies_at_timeout() -> void:
  var stats := StatsManager.get_save_data().duplicate(true)
  var achievements := AchievementManager.get_save_data()
  var indicator: UI_SpawnIndicator = add_child_autofree(
    preload("res://Common/UI/spawn_indicator/spawn_indicator.tscn").instantiate()
  )
  wave.enemy_counts = [20]
  wave.allow_overlap = true
  wave.duration = 0.4
  # The first Enemy dies immediately, the second after both spawn signals.
  spawner.enemy_spawned.connect(func(enemy):
    enemy.health.take_damage(enemy.health.hitpoints)
  , CONNECT_ONE_SHOT)
  wave.enemy_spawned.connect(func(enemy, _wave):
    if spawner.get_spawned_enemy_count() == 2:
      enemy.health.take_damage(enemy.health.hitpoints)
  )
  add_child_autofree(spawner)
  await wait_for_signal(wave.wave_completed, 2.0)
  assert_true(wave.is_completed())
  assert_gt(wave.get_remaining_enemies(), 0, "The time limit cut off spawning")

  indicator.show_wave_completed(wave, 3)
  assert_string_contains(indicator.label.text, "\n2 enemies defeated")
  StatsManager.load_data(stats)
  AchievementManager.load_data(achievements)

func test_wave_uses_its_own_spawn_areas_without_changing_the_default() -> void:
  var selected := MeshInstance3D.new()
  selected.mesh = PlaneMesh.new()
  selected.position = Vector3(25, 0, 0)
  spawner.add_child(selected)
  wave.spawn_areas = [selected]
  add_child_autofree(spawner)
  assert_true(await wait_for_signal(wave.enemy_spawned, 2.0))
  var enemy := spawner.current_enemies[0]
  assert_almost_eq(enemy.global_position.x, 25.0, 1.01)
  var next_enemy: Node3D = spawner.spawn_enemy(ENEMY)
  assert_almost_eq(next_enemy.global_position.x, 0.0, 1.01)

func test_missing_spawn_area_leaves_no_orphaned_enemy() -> void:
  spawner.spawn_areas.clear()
  add_child_autofree(spawner)
  watch_signals(spawner)
  assert_null(spawner.spawn_enemy(ENEMY))
  assert_signal_not_emitted(spawner, "enemy_spawned")
  assert_eq(spawner.get_spawned_enemy_count(), 0)
  assert_no_new_orphans()

func test_spawning_and_freeing_enemies_leaves_no_orphaned_models() -> void:
  add_child_autofree(spawner)
  for i in 3:
    var enemy: Node3D = spawner.spawn_enemy(ENEMY)
    assert_not_null(enemy)
    enemy.free()
  assert_no_new_orphans()
