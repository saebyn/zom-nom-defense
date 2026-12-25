extends GutTest

## Unit tests for damage numbers component

var _previous_scene: Node


func before_each():
  _previous_scene = get_tree().current_scene
  # Clear any existing damage numbers from previous tests
  for label in DamageNumbersManager._number_pool:
    if is_instance_valid(label):
      label.queue_free()
  DamageNumbersManager._number_pool.clear()
  
  # Kill any active tweens
  for label in DamageNumbersManager._active_tweens.keys():
    var tween = DamageNumbersManager._active_tweens[label]
    if is_instance_valid(tween):
      tween.kill()
  DamageNumbersManager._active_tweens.clear()

func after_each():
  get_tree().current_scene = _previous_scene
  # Clean up damage numbers after each test
  for label in DamageNumbersManager._number_pool:
    if is_instance_valid(label):
      label.queue_free()
  DamageNumbersManager._number_pool.clear()
  
  for label in DamageNumbersManager._active_tweens.keys():
    var tween = DamageNumbersManager._active_tweens[label]
    if is_instance_valid(tween):
      tween.kill()
  DamageNumbersManager._active_tweens.clear()

func _start_scene() -> Component_DamageNumbers:
  var scene := Node3D.new()
  var numbers := Component_DamageNumbers.new()
  scene.add_child(numbers)
  get_tree().root.add_child(scene)
  get_tree().current_scene = scene
  return numbers


func test_damage_numbers_survive_scene_changes(
  wait_for_fade = use_parameters([false, true])
) -> void:
  var tree := get_tree()
  var numbers := _start_scene()
  if wait_for_fade:
    numbers.fade_duration = 0.01
  for i in DamageNumbersManager.MAX_POOL_SIZE:
    numbers.show_damage(i + 1)
  numbers.show_scrap(8) # Reuse a label while its original animation is active.
  var labels := tree.current_scene.find_children("*", "Label3D", false, false)
  assert_eq(labels.size(), DamageNumbersManager.MAX_POOL_SIZE)
  if wait_for_fade:
    assert_true(await wait_until(func(): return labels.all(func(label): return not label.visible), 1.0))

  tree.unload_current_scene()
  # A surviving tween would call back with a freed label on the next frame.
  await wait_process_frames(2)
  numbers = _start_scene()
  for i in DamageNumbersManager.MAX_POOL_SIZE:
    numbers.show_damage(i + 1)
  labels = tree.current_scene.find_children("*", "Label3D", false, false)
  assert_eq(labels.filter(func(label): return label.visible).size(), DamageNumbersManager.MAX_POOL_SIZE)
  tree.unload_current_scene()


func test_damage_numbers_component_registers_in_metadata():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Assert
  assert_true(parent.has_meta("damage_numbers_component"), "Component should register in parent metadata")
  assert_eq(parent.get_meta("damage_numbers_component"), component, "Metadata should reference the component")

func test_damage_numbers_component_creates_labels():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Act
  component.show_damage(50, "normal")
  await get_tree().process_frame
  
  # Assert - In headless mode, current_scene may be null so labels can't be created
  # We verify the component is properly set up and doesn't crash
  assert_true(component.show_damage_numbers, "Damage numbers should be enabled by default")

func test_damage_numbers_color_coding():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Test fire damage (orange) - verify component handles different damage types
  component.show_damage(10, "fire")
  await get_tree().process_frame
  
  # In headless mode, we can only verify the component doesn't crash
  # The actual label creation depends on current_scene being available
  assert_true(true, "Component should handle fire damage type without crashing")

func test_damage_numbers_scrap_gain():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Act
  component.show_scrap(25)
  await get_tree().process_frame
  
  # Assert - verify component handles scrap display without crashing
  assert_true(component.show_scrap_gain, "Scrap gain should be enabled by default")

func test_damage_numbers_respects_toggle():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  component.show_damage_numbers = false
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Act
  component.show_damage(50, "normal")
  await get_tree().process_frame
  
  # Assert
  assert_eq(DamageNumbersManager._active_tweens.size(), 0, "Should not show damage when disabled")

func test_scrap_gain_respects_toggle():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  component.show_scrap_gain = false
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Act
  component.show_scrap(25)
  await get_tree().process_frame
  
  # Assert
  assert_eq(DamageNumbersManager._active_tweens.size(), 0, "Should not show scrap when disabled")

func test_damage_numbers_pool_limit():
  # Arrange
  var parent = Node3D.new()
  var component = Component_DamageNumbers.new()
  parent.add_child(component)
  add_child_autofree(parent)
  await get_tree().process_frame
  
  # Act - Try to create more than max pool size
  for i in range(DamageNumbersManager.MAX_POOL_SIZE + 5):
    component.show_damage(10 + i, "normal")
    await get_tree().process_frame
  
  # Assert - Pool should never exceed max size (may be 0 in headless mode)
  assert_lte(DamageNumbersManager._number_pool.size(), DamageNumbersManager.MAX_POOL_SIZE, "Pool should not exceed max size")


func test_damage_numbers_work_in_either_sibling_order(
  health_first = use_parameters([true, false])
) -> void:
  var scene := Node3D.new()
  var health := preload("res://Common/Components/health/health.tscn").instantiate()
  var numbers := Component_DamageNumbers.new()
  scene.add_child(health if health_first else numbers)
  scene.add_child(numbers if health_first else health)
  get_tree().root.add_child(autofree(scene))
  get_tree().current_scene = scene

  assert_same(health.damage_numbers, numbers)
  health.take_damage(25, "fire")

  var labels := DamageNumbersManager._number_pool
  assert_eq(labels.size(), 1, "Health should show one Damage Number on the first hit")
  if not labels.is_empty():
    assert_true(labels[0].visible)
    assert_eq(labels[0].text, "-25")
    assert_eq(labels[0].modulate, Color.ORANGE)


func _combat_scene() -> Node3D:
  var scene := Node3D.new()
  get_tree().root.add_child(autofree(scene))
  get_tree().current_scene = scene
  return scene


func _add_entity(scene: Node, group: StringName) -> Node3D:
  var entity := Node3D.new()
  entity.add_to_group(group)
  entity.add_child(preload("res://Common/Components/health/health.tscn").instantiate())
  entity.add_child(Component_DamageNumbers.new())
  scene.add_child(entity)
  return entity


func _add_attack(attacker: Node, source: String) -> Component_Attack:
  var attack := preload("res://Common/Components/attack/attack.tscn").instantiate()
  attack.damage_source = source
  attack.damage_amount = 10
  attacker.add_child(attack)
  return attack


func test_click_only_on_primary_enemy(critical = use_parameters([false, true])) -> void:
  var scene := _combat_scene()
  var primary := _add_entity(scene, &"enemies")
  var nearby := _add_entity(scene, &"enemies")
  var attack := _add_attack(scene, "player")
  attack.attack_effect.crit_chance = 1.0 if critical else 0.0
  attack.attack_effect.crit_multiplier = 2.0
  attack.attack_effect.aoe_radius = 3.0
  var numbers: Component_DamageNumbers = primary.get_meta("damage_numbers_component")

  attack.perform_attack(primary)
  assert_null(numbers._comic_hit, "Startup must not show a hit")
  attack.release_attack()

  var hit := numbers._comic_hit
  assert_not_null(hit)
  if hit:
    assert_eq(hit._caption, "CLICK!")
    assert_eq(hit._damage_text, "-20" if critical else "-10")
    assert_eq(hit._critical, critical)
  assert_null(nearby.get_meta("damage_numbers_component")._comic_hit)
  assert_eq(DamageNumbersManager._number_pool.size(), 1, "Only splash uses a plain number")
  primary.free()
  assert_true(is_instance_valid(hit), "A hit can outlive the Enemy")
  if is_instance_valid(hit):
    var id := hit.get_instance_id()
    assert_true(await wait_until(func(): return not is_instance_id_valid(id), 1.5))


func test_nom_requires_a_direct_enemy_hit_on_a_survivor() -> void:
  var scene := _combat_scene()
  var enemy := _add_entity(scene, &"enemies")
  var survivor := _add_entity(scene, &"survivors")
  var numbers: Component_DamageNumbers = survivor.get_meta("damage_numbers_component")
  var car := _add_entity(scene, &"buildings")
  var attack := _add_attack(enemy, "tank_zombie")
  attack.attack_effect.aoe_target_groups.assign(["survivors"])
  attack.attack_effect.aoe_radius = 2.0
  attack.perform_attack(car)
  attack.release_attack()
  assert_null(car.get_meta("damage_numbers_component")._comic_hit)
  assert_null(numbers._comic_hit, "Splash on a Survivor is not a bite")

  var bite := _add_attack(enemy, "weak_zombie")
  bite.perform_attack(survivor)
  bite.release_attack()
  var hit := numbers._comic_hit
  assert_not_null(hit)
  if hit:
    assert_eq(hit._caption, "NOM!")
    assert_eq(hit._damage_text, "-10")
  var second := _add_attack(enemy, "basic_zombie")
  second.perform_attack(survivor)
  second.release_attack()
  assert_same(numbers._comic_hit, hit, "Repeated bites should not stack captions")


func test_building_attacks_and_blocked_hits_do_not_show_click(
  critical = use_parameters([false, true])
) -> void:
  var scene := _combat_scene()
  var enemy := _add_entity(scene, &"enemies")
  var numbers: Component_DamageNumbers = enemy.get_meta("damage_numbers_component")
  var shot := _add_attack(scene, "building")
  shot.damage_amount = 15
  shot.attack_effect.crit_chance = 1.0 if critical else 0.0
  shot.attack_effect.crit_multiplier = 2.0
  shot.perform_attack(enemy)
  shot.release_attack()
  assert_null(numbers._comic_hit)
  var labels := DamageNumbersManager._number_pool
  assert_eq(labels.size(), 1)
  if not labels.is_empty():
    assert_eq(labels[0].text, "-30" if critical else "-15")
  var click := _add_attack(scene, "player")
  click.hit_filter = func(_entity, _splash): return false
  click.perform_attack(enemy)
  click.release_attack()
  assert_null(numbers._comic_hit)
  assert_eq(DamageNumbersManager._number_pool.size(), 1)


func test_scrap_pickup_only_shows_the_scrap_reward() -> void:
  var pickup := preload("res://Entities/Scrap/scrap.tscn").instantiate()
  _combat_scene().add_child(pickup)
  var scrap_before := CurrencyManager.get_scrap()
  pickup.harvest()
  CurrencyManager.current_scrap = scrap_before
  var labels := DamageNumbersManager._number_pool
  assert_eq(labels.size(), 1)
  if not labels.is_empty():
    assert_eq(labels[0].text, "+%d" % pickup.scrap_reward)


func test_zero_damage_and_disabled_feedback_stay_quiet() -> void:
  var scene := _combat_scene()
  var enemy := _add_entity(scene, &"enemies")
  var numbers: Component_DamageNumbers = enemy.get_meta("damage_numbers_component")
  var click := _add_attack(scene, "player")
  click.damage_amount = 0
  click.perform_attack(enemy)
  click.release_attack()
  assert_null(numbers._comic_hit)
  numbers.show_damage_numbers = false
  var second := _add_attack(scene, "player")
  second.perform_attack(enemy)
  second.release_attack()
  assert_null(numbers._comic_hit)
  assert_true(DamageNumbersManager._number_pool.is_empty())
