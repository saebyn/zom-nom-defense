extends GutTest

var original_state: GameManager.GameState
var original_pause: bool
var original_mouse: Vector2
var runner: Node
var runner_visible: bool

func before_each() -> void:
  process_mode = Node.PROCESS_MODE_ALWAYS
  original_state = GameManager.current_state
  original_pause = get_tree().paused
  original_mouse = get_viewport().get_mouse_position()
  runner = get_tree().root.find_child("GutScene", true, false)
  if runner:
    runner_visible = runner.visible
    runner.hide()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)

func after_each() -> void:
  await _stick(0.0)
  _mouse(original_mouse)
  GameManager.set_game_state(original_state)
  get_tree().paused = original_pause
  if runner:
    runner.visible = runner_visible

func _mouse(point: Vector2) -> void:
  var event := InputEventMouseMotion.new()
  event.position = point
  event.relative = point - get_viewport().get_mouse_position()
  get_viewport().push_input(event, true)

func _stick(value: float) -> void:
  var event := InputEventJoypadMotion.new()
  event.axis = JOY_AXIS_RIGHT_X
  event.axis_value = value
  Input.parse_input_event(event)
  Input.flush_buffered_events()
  await wait_process_frames(5)

func _press(button: JoyButton) -> void:
  for pressed in [true, false]:
    var event := InputEventJoypadButton.new()
    event.button_index = button
    event.pressed = pressed
    Input.parse_input_event(event)
    Input.flush_buffered_events()
    await wait_process_frames(2)

func test_stick_drives_the_ui_pointer_while_paused_and_mouse_takes_over() -> void:
  get_tree().paused = true
  var center := get_viewport().get_visible_rect().size / 2.0
  _mouse(center)
  await _stick(0.08)
  assert_eq(ControllerPointer.position_for(get_viewport()), get_viewport().get_mouse_position())
  await _stick(0.9)
  await _stick(0.0)
  var point := ControllerPointer.position_for(get_viewport())
  assert_gt(point.x, center.x)
  var button := Button.new()
  button.size = Vector2(80, 60)
  button.position = point - button.size / 2.0
  add_child_autofree(button)
  watch_signals(button)
  await _press(JOY_BUTTON_A)
  assert_signal_emit_count(button, "pressed", 1)
  _mouse(Vector2(30, 40))
  await wait_process_frames(2)
  assert_eq(ControllerPointer.position_for(get_viewport()), get_viewport().get_mouse_position())
  assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

func test_menu_focus_reaches_achievements_and_settings_and_returns_on_back() -> void:
  var previous := SaveManager.current_save_slot
  SaveManager.current_save_slot = 1
  var menu := preload("res://Stages/UI/main_menu/main_menu.tscn").instantiate()
  add_child_autofree(menu)
  SaveManager.current_save_slot = previous
  await wait_process_frames(3)
  assert_true(menu.play_button.has_focus())
  await _press(JOY_BUTTON_DPAD_DOWN)
  var achievements := menu.find_child("AchievementsButton") as Button
  assert_true(achievements.has_focus())
  await _press(JOY_BUTTON_A)
  assert_not_null(menu.achievement_list_ui)
  await _press(JOY_BUTTON_B)
  assert_null(menu.achievement_list_ui)
  assert_true(achievements.has_focus())
  await _press(JOY_BUTTON_DPAD_DOWN)
  var settings := menu.find_child("SettingsButton") as Button
  assert_true(settings.has_focus())
  if not settings.has_focus():
    return # Don't activate Exit when focus is wrong.
  await _press(JOY_BUTTON_A)
  assert_true(menu.settings_menu.visible)
  await _press(JOY_BUTTON_RIGHT_SHOULDER)
  assert_eq(menu.settings_menu.tab_container.current_tab, 1)
  await _press(JOY_BUTTON_B)
  assert_false(menu.settings_menu.visible)
  assert_true(settings.has_focus())

func test_dpad_selects_then_rotates_and_cancel_returns_to_cycling() -> void:
  var original_buildings := BuildingRegistry.available_building_types.duplicate()
  var crates := preload("res://Config/Buildings/wall.tres")
  BuildingRegistry.available_building_types.assign([crates])
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()
  var world := preload("res://Stages/Game/main/main.tscn").instantiate()
  world.set_script(null)
  add_child_autofree(world)
  var ui: MainUI = world.get_node("UI")
  var placement: Utility_BuildingPlacement = world.get_node("BuildingPlacement")
  ui.hotbar.placement = placement
  ui.building_spawn_requested.connect(placement._on_building_spawn_requested)
  watch_signals(placement)
  await _press(JOY_BUTTON_DPAD_RIGHT)
  assert_true(placement.busy)
  var preview: Node3D
  for child in placement.get_children():
    if child.scene_file_path == crates.preview.resource_path:
      preview = child
  assert_not_null(preview)
  if preview:
    assert_almost_eq(preview.rotation.y, 0.0, 0.001, "Opening a slot does not also rotate it")
    await _press(JOY_BUTTON_DPAD_RIGHT)
    assert_almost_eq(preview.rotation.y, PI / 2.0, 0.001)
    assert_signal_emit_count(placement, "placement_mode_entered", 1)
    await _press(JOY_BUTTON_B)
    assert_false(placement.busy)
    await _press(JOY_BUTTON_DPAD_LEFT)
    assert_signal_emit_count(placement, "placement_mode_entered", 2)
  BuildingRegistry.available_building_types = original_buildings

func test_save_slots_and_scenario_selection_focus_the_first_playable_action() -> void:
  var previous := SaveManager.current_save_slot
  SaveManager.current_save_slot = 1
  var slots := preload("res://Stages/UI/save_slot_selection/save_slot_selection.tscn").instantiate()
  add_child_autofree(slots)
  assert_true(slots.slot_container.get_child(0).action_button.has_focus())
  slots.hide()
  var scenarios := preload("res://Stages/UI/scenario_select/scenario_select.tscn").instantiate()
  add_child_autofree(scenarios)
  assert_true(scenarios.scenario_container.get_child(0).play_button.has_focus())
  SaveManager.current_save_slot = previous

func test_back_closes_only_the_active_gameplay_overlay() -> void:
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  var ui := preload("res://Stages/UI/main_ui/ui.tscn").instantiate()
  ui.process_mode = Node.PROCESS_MODE_ALWAYS
  add_child_autofree(ui)
  await _press(JOY_BUTTON_Y)
  assert_eq(GameManager.current_state, GameManager.GameState.IN_TECH_TREE)
  await _press(JOY_BUTTON_B)
  assert_true(GameManager.is_playing())
  if not GameManager.is_playing():
    GameManager.close_tech_tree()
  await _press(JOY_BUTTON_START)
  assert_true(ui.pause_menu.visible)
  await _press(JOY_BUTTON_B)
  assert_true(GameManager.is_playing())
  assert_false(ui.pause_menu.visible)

func test_controller_hints_follow_gameplay_and_mouse_handoff() -> void:
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  var ui := preload("res://Stages/UI/main_ui/ui.tscn").instantiate()
  add_child_autofree(ui)
  await _stick(0.75)
  await _stick(0.0)
  var hint := ui.find_child("ControllerHint") as Label
  assert_not_null(hint)
  if hint:
    assert_true(hint.is_visible_in_tree())
    assert_string_contains(hint.text, "Hotbar")
    _mouse(Vector2(20, 20))
    await wait_process_frames(2)
    assert_false(hint.is_visible_in_tree())

func test_right_stick_aims_an_attack_then_places_a_blueprint_at_the_same_point() -> void:
  var old_stats := StatsManager.get_save_data().duplicate(true)
  var old_achievements := AchievementManager.get_save_data()
  var old_scrap := CurrencyManager.get_scrap()
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()
  var world := preload("res://Stages/Game/main/main.tscn").instantiate()
  world.set_script(null)
  add_child_autofree(world)
  var camera := get_viewport().get_camera_3d()
  var placement: Utility_BuildingPlacement = world.get_node("BuildingPlacement")
  var ground := StaticBody3D.new()
  ground.collision_layer = 16
  var surface := CollisionShape3D.new()
  surface.shape = WorldBoundaryShape3D.new()
  ground.add_child(surface)
  world.add_child(ground)
  await _stick(0.8)
  await _stick(0.0)
  var aim := ControllerPointer.position_for(get_viewport())
  var enemy := StaticBody3D.new()
  enemy.collision_layer = 4
  enemy.add_to_group("enemies")
  var collider := CollisionShape3D.new()
  collider.shape = BoxShape3D.new()
  enemy.add_child(collider)
  var health := preload("res://Common/Components/health/health.tscn").instantiate()
  health.hitpoints = 100
  enemy.add_child(health)
  world.add_child(enemy)
  enemy.global_position = Main_CameraController.project_ground_position(camera, aim)
  await wait_physics_frames(2)
  await _press(JOY_BUTTON_A)
  assert_eq(health.hitpoints, 90)
  enemy.queue_free()
  var crates := preload("res://Config/Buildings/wall.tres")
  CurrencyManager.current_scrap = crates.cost
  var ui: MainUI = world.get_node("UI")
  ui.building_spawn_requested.connect(placement._on_building_spawn_requested)
  ui.request_building_spawn(crates)
  await wait_physics_frames(2)
  await _press(JOY_BUTTON_A)
  var blueprint := get_tree().get_first_node_in_group(Entity_BuildingBlueprint.GROUP) as Entity_BuildingBlueprint
  assert_not_null(blueprint)
  if blueprint:
    assert_almost_eq(camera.unproject_position(blueprint.global_position), aim, Vector2.ONE)
    assert_eq(CurrencyManager.get_scrap(), 0)
  StatsManager.load_data(old_stats)
  AchievementManager.load_data(old_achievements)
  CurrencyManager.current_scrap = old_scrap
