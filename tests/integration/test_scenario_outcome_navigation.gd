extends GutTest

const VictoryMenu := preload("res://Stages/UI/victory/victory_menu.tscn")
const GameOverMenu := preload("res://Stages/UI/game_over/game_over_menu.tscn")
const GAME_SCENE := "res://Stages/Game/main/main.tscn"
const SCENARIO_SELECTION_SCENE := "res://Stages/UI/scenario_select/scenario_select.tscn"
const MAIN_MENU_SCENE := "res://Stages/UI/main_menu/main_menu.tscn"
const TEST_SLOT := 9
const UNLOCK_ALL_SCENARIOS := "zom_nom_defense/debug/unlock_all_scenarios"

var _previous_scene: Node
var _previous_unlock_all: bool


func before_each() -> void:
  # Dialogic persists between scenes, including timelines from other suites.
  await Dialogic.clear()
  # Keep GUT alive while the outcome buttons replace the current scene.
  _previous_scene = get_tree().current_scene
  get_tree().current_scene = null
  _previous_unlock_all = ProjectSettings.get_setting(UNLOCK_ALL_SCENARIOS, false)
  ProjectSettings.set_setting(UNLOCK_ALL_SCENARIOS, false)
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  ScenarioManager.clear_current_scenario()
  SaveManager.delete_save_slot(TEST_SLOT)
  SaveManager.create_new_game(TEST_SLOT)


func after_each() -> void:
  await Dialogic.end_timeline(true)
  ProjectSettings.set_setting(UNLOCK_ALL_SCENARIOS, _previous_unlock_all)
  GameManager.abandon_scenario_attempt()
  GameManager.resume_game()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  ScenarioManager.clear_current_scenario()
  var tree := get_tree()
  if tree.current_scene:
    tree.current_scene.queue_free()
  tree.current_scene = _previous_scene
  SaveManager.delete_save_slot(TEST_SLOT)
  for system in SaveManager.managed_systems:
    system.reset_data()


func _show_victory(scenario_id: String, xp_reward: int = 0) -> Control:
  var menu := VictoryMenu.instantiate() as Control
  add_child_autofree(menu)
  ScenarioManager.set_current_scenario_id(scenario_id)
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.begin_scenario_attempt()
  ScenarioManager.set_current_wave(3)
  CurrencyManager.earn_xp(xp_reward)
  ScenarioManager.mark_scenario_complete(scenario_id, 60.0)
  ScenarioManager.last_scenario_stats = {"scenario_id": scenario_id, "completion_time": 60.0}
  GameManager.finish_scenario_attempt(GameManager.GameState.VICTORY)
  return menu


func _find_visible_button(menu: Control, caption: String) -> Button:
  for child in menu.find_children("*", "Button", true, false):
    var button := child as Button
    if button.is_visible_in_tree() and button.text.begins_with(caption):
      return button
  return null


func _show_game_over() -> Control:
  var menu := GameOverMenu.instantiate() as Control
  add_child_autofree(menu)
  ScenarioManager.mark_scenario_complete("scenario_1", 60.0)
  ScenarioManager.set_current_scenario_id("scenario_2")
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  CurrencyManager.earn_xp(50)
  SaveManager.save_current_slot()
  GameManager.begin_scenario_attempt()
  ScenarioManager.set_current_wave(3)
  CurrencyManager.earn_scrap(20)
  ScenarioManager.last_scenario_stats = {"scenario_id": "scenario_2", "elapsed_time": 30.0}
  GameManager.finish_scenario_attempt(GameManager.GameState.GAME_OVER)
  return menu


func test_skipping_car_defense_restores_the_camera_before_the_first_line() -> void:
  var tree := get_tree()
  watch_signals(ScenarioManager)
  GameManager.start_scenario("scenario_1")
  await tree.scene_changed
  await tree.scene_changed
  var game := tree.current_scene
  var camera: Camera3D = game.camera
  game.camera_controller.enable_edge_scroll = false
  var transform := camera.global_transform
  var size := camera.size
  var cover := game.get_node("LoadingCover") as CanvasLayer
  assert_true(await wait_for_signal(cover.visibility_changed, 10.0))
  assert_false(game.ui.visible)
  assert_true(tree.paused)
  assert_null(Dialogic.current_timeline)
  assert_false(game.current_scenario.timer_started)
  assert_lt(camera.size, size)
  var click := InputEventMouseButton.new()
  click.button_index = MOUSE_BUTTON_LEFT
  click.pressed = true
  get_viewport().push_input(click)
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 1.0))
  await wait_process_frames(4)
  assert_signal_emit_count(ScenarioManager, "scenario_started", 1)
  assert_eq(camera.global_transform, transform)
  assert_eq(camera.size, size)
  assert_true(game.ui.visible)
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Another day")
  assert_false(GameManager.was_enemy_attacked)


func test_campfire_intro_keeps_fire_moving_and_restores_speed_on_controller_skip() -> void:
  var previous_speed := GameManager.get_game_speed()
  GameManager.set_game_speed(4.0)
  GameManager.start_scenario("scenario_2")
  await get_tree().scene_changed
  await get_tree().scene_changed
  var game := get_tree().current_scene
  var cover := game.get_node("LoadingCover") as CanvasLayer
  assert_true(await wait_for_signal(cover.visibility_changed, 10.0))
  var fire := game.current_scenario.get_node("campfire/AnimatedSprite3D") as AnimatedSprite3D
  assert_true(fire.can_process())
  assert_false(game.current_scenario.can_process())
  assert_eq(Engine.time_scale, 1.0)
  _confirm_with_controller()
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 1.5))
  assert_eq(Engine.time_scale, 4.0)
  GameManager.set_game_speed(previous_speed)
  assert_eq(fire.get_parent().process_mode, Node.PROCESS_MODE_INHERIT)
  assert_true(game.ui.visible)


func test_restarting_a_scenario_announces_each_wave_clear_once() -> void:
  GameManager.start_scenario("scenario_2")
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))
  watch_signals(GameManager)
  ScenarioManager.set_current_wave(1)
  assert_signal_emit_count(GameManager, "wave_cleared", 1)

  GameManager.restart_scenario()
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))
  ScenarioManager.set_current_wave(1)
  assert_signal_emit_count(GameManager, "wave_cleared", 2)


func _confirm_with_controller() -> void:
  for pressed in [true, false]:
    var event := InputEventJoypadButton.new()
    event.button_index = JOY_BUTTON_A
    event.pressed = pressed
    get_viewport().push_input(event)

func test_victory_names_and_opens_the_next_scenario_after_unlocking_it() -> void:
  ScenarioManager.mark_scenario_complete("scenario_1")
  assert_false(ScenarioManager.is_scenario_unlocked("scenario_4"))
  var menu := _show_victory("scenario_2")
  assert_false(menu.get_node("%DemoPanel").is_visible_in_tree())
  var next_button := _find_visible_button(menu, "Next Scenario")
  assert_not_null(next_button, "Victory offers Next Scenario")
  if next_button == null:
    return
  assert_string_contains(next_button.text, "Pool Party")
  assert_false(next_button.disabled)
  assert_true(next_button.can_process(), "Next Scenario works while the game is paused")
  assert_true(next_button.has_focus(), "Next Scenario is the primary action")
  assert_not_null(_find_visible_button(menu, "Scenario Selection"))

  _confirm_with_controller()
  var tree := get_tree()
  await tree.scene_changed # Loading screen
  await tree.scene_changed # Main, still covered while paused
  assert_eq(tree.current_scene.scene_file_path, GAME_SCENE)
  var game := tree.current_scene
  if not game or game.scene_file_path != GAME_SCENE:
    return
  var cover := game.get_node_or_null("LoadingCover") as CanvasLayer
  assert_not_null(cover)
  if not cover:
    return
  assert_true(cover.visible)
  assert_true(tree.paused)
  assert_eq(GameManager.current_state, GameManager.GameState.LOADING_SCENARIO)
  assert_false(game.camera_controller.input_enabled)
  assert_false(game.current_scenario.timer_started)
  game.camera_controller.enable_edge_scroll = false
  var gameplay_view: Transform3D = game.camera.global_transform
  var gameplay_size: float = game.camera.size
  assert_true(await wait_for_signal(cover.visibility_changed, 10.0))
  assert_false(game.ui.visible)
  assert_false(game.current_scenario.timer_started)
  assert_false(game.camera_controller.input_enabled)
  assert_lt(game.camera.size, gameplay_size)
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 10.0))
  assert_true(game.ui.visible)
  assert_eq(game.camera.global_transform, gameplay_view, "Pool Party returns to the pool")
  assert_eq(game.camera.size, gameplay_size)

  # Godot warns once when parsing the pool's runtime CSG for navigation.
  for error in get_errors():
    if error.contains_text("Source geometry parsing"):
      assert_engine_error("Source geometry parsing")
  assert_false(is_instance_valid(cover) and cover.visible)
  assert_true(game.camera_controller.input_enabled)
  assert_true(game.current_scenario.timer_started)
  var region := game.get_node("NavigationRegion3D") as NavigationRegion3D
  assert_false(region.is_baking())
  var map := region.get_navigation_map()
  var step: Vector3 = game.current_scenario.get_node("MainHouseYard/PoolSteps/step1").global_position
  assert_eq(NavigationServer3D.map_get_closest_point_owner(map, step), region.get_rid())
  assert_gt(NavigationServer3D.map_get_closest_point(map, step).y, 0.9,
    "The initial bake includes the pool steps after deferred CSG assembly")

  assert_not_null(get_tree().current_scene, "A fresh gameplay scene is loaded")
  if get_tree().current_scene:
    assert_eq(get_tree().current_scene.scene_file_path, GAME_SCENE)
  assert_eq(ScenarioManager.get_current_scenario_id(), "scenario_4")
  assert_true(GameManager.is_playing())
  assert_false(GameManager.is_paused())


func test_pool_party_replay_shows_demo_links_and_returns_to_main_menu() -> void:
  ScenarioManager.mark_scenario_complete("scenario_4", 45.0)
  var menu := _show_victory("scenario_4")
  menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
  menu.size = Vector2(1280, 720)
  await wait_process_frames(3)
  var demo := menu.get_node("%DemoPanel") as PanelContainer
  var results := menu.get_node("%Panel") as PanelContainer
  assert_true(demo.is_visible_in_tree())
  assert_eq(menu.get_node("%ScenarioName").text, "Pool Party")
  assert_lt(results.get_global_rect().end.x, demo.global_position.x)
  assert_eq(results.size.y, demo.size.y)
  assert_false(menu.get_node("%WishlistButton").is_visible_in_tree())
  var links := demo.find_children("*", "LinkButton")
  assert_eq(links.size(), 4)
  for link in links:
    assert_true(link.is_visible_in_tree())
    assert_true(link.uri.begins_with("https://"))
    assert_true(link.can_process())
    assert_true(demo.get_global_rect().encloses(link.get_global_rect()))

  menu.size = Vector2(640, 360)
  await wait_process_frames(3)
  assert_lt(results.get_global_rect().end.y, demo.global_position.y)
  var main_menu := _find_visible_button(menu, "Main Menu")
  assert_not_null(main_menu)
  if main_menu == null:
    return
  main_menu.pressed.emit()
  await wait_process_frames(2)
  assert_eq(get_tree().current_scene.scene_file_path, MAIN_MENU_SCENE)
  assert_false(GameManager.is_paused())
  assert_eq(ScenarioManager.get_best_time("scenario_4"), 45.0)


func test_final_victory_offers_scenario_selection_instead_of_next_scenario() -> void:
  # Completing only the final Scenario leaves just Car Defense unlocked. The
  # list action must still go directly to Scenario Selection, not auto-start it.
  var menu := _show_victory("scenario_4")
  assert_null(_find_visible_button(menu, "Next Scenario"))
  assert_not_null(_find_visible_button(menu, "Replay Scenario"))
  var selection_button := _find_visible_button(menu, "Scenario Selection")
  assert_not_null(selection_button, "Final Victory offers Scenario Selection")
  if selection_button == null:
    return
  assert_true(selection_button.has_focus(), "Scenario Selection is the primary action")

  selection_button.pressed.emit()
  await wait_process_frames(2)

  assert_not_null(get_tree().current_scene, "Scenario Selection is loaded")
  if get_tree().current_scene:
    assert_eq(get_tree().current_scene.scene_file_path, SCENARIO_SELECTION_SCENE)
  assert_eq(GameManager.current_state, GameManager.GameState.MAIN_MENU)
  assert_false(GameManager.is_paused())
  assert_eq(ScenarioManager.get_current_scenario_id(), "")
  assert_eq(ScenarioManager.get_best_time("scenario_4"), 60.0)


func test_replay_starts_the_same_scenario_fresh_and_keeps_victory_rewards() -> void:
  ScenarioManager.mark_scenario_complete("scenario_1")
  var menu := _show_victory("scenario_2", 50)
  var replay_button := _find_visible_button(menu, "Replay Scenario")
  assert_not_null(replay_button, "Victory offers Replay Scenario")
  if replay_button == null:
    return

  replay_button.pressed.emit()
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))

  assert_not_null(get_tree().current_scene, "A fresh gameplay scene is loaded")
  if get_tree().current_scene:
    assert_eq(get_tree().current_scene.scene_file_path, GAME_SCENE)
  assert_eq(ScenarioManager.get_current_scenario_id(), "scenario_2")
  assert_eq(ScenarioManager.get_current_wave(), 0)
  assert_true(ScenarioManager.last_scenario_stats.is_empty())
  assert_false(GameManager.is_paused())
  assert_eq(CurrencyManager.get_xp(), 50)
  assert_eq(ScenarioManager.get_best_time("scenario_2"), 60.0)
  assert_true(ScenarioManager.is_scenario_unlocked("scenario_4"))


func test_game_over_retry_starts_the_same_scenario_fresh_and_keeps_prior_progress() -> void:
  var menu := _show_game_over()
  var retry_button := _find_visible_button(menu, "Retry")
  assert_not_null(retry_button, "Game Over offers Retry")
  if retry_button == null:
    return
  assert_true(retry_button.has_focus())
  assert_true(retry_button.can_process(), "Retry works while the game is paused")

  _confirm_with_controller()
  assert_true(await wait_for_signal(ScenarioManager.scenario_started, 20.0))

  assert_not_null(get_tree().current_scene, "A fresh gameplay scene is loaded")
  if get_tree().current_scene:
    assert_eq(get_tree().current_scene.scene_file_path, GAME_SCENE)
  assert_eq(ScenarioManager.get_current_scenario_id(), "scenario_2")
  assert_eq(ScenarioManager.get_current_wave(), 0)
  assert_true(ScenarioManager.last_scenario_stats.is_empty())
  assert_true(GameManager.is_playing())
  assert_false(GameManager.is_paused())
  assert_eq(CurrencyManager.get_scrap(), CurrencyManager.starting_scrap)
  assert_eq(CurrencyManager.get_xp(), 50)
  assert_eq(ScenarioManager.get_best_time("scenario_1"), 60.0)
  assert_false(ScenarioManager.is_scenario_completed("scenario_2"))


func test_game_over_main_menu_returns_to_the_title_screen() -> void:
  var menu := _show_game_over()
  var main_menu_button := _find_visible_button(menu, "Main Menu")
  assert_not_null(main_menu_button, "Game Over offers Main Menu")
  if main_menu_button == null:
    return

  main_menu_button.pressed.emit()
  await wait_process_frames(2)

  assert_not_null(get_tree().current_scene, "The Main Menu is loaded")
  if get_tree().current_scene:
    assert_eq(get_tree().current_scene.scene_file_path, MAIN_MENU_SCENE)
  assert_eq(GameManager.current_state, GameManager.GameState.MAIN_MENU)
  assert_false(GameManager.is_paused())
  assert_eq(ScenarioManager.get_current_scenario_id(), "")
  assert_eq(SaveManager.current_save_slot, TEST_SLOT)


func test_unavailable_scenario_offers_a_way_back_to_the_active_save_slot() -> void:
  GameManager.start_scenario("missing_scenario")
  assert_true(await wait_until(func(): return get_tree().current_scene != null, 5.0))
  var screen := get_tree().current_scene
  assert_eq(screen.scene_file_path, GameManager.SCENARIO_LOADING_SCREEN)
  var back_button := screen.get_node("%MainMenuButton") as Button
  assert_true(await wait_until(back_button.is_visible_in_tree, 5.0))
  assert_false(GameManager.is_playing())
  back_button.pressed.emit()
  assert_true(await wait_until(func(): return get_tree().current_scene != null, 5.0))
  assert_eq(get_tree().current_scene.scene_file_path, MAIN_MENU_SCENE)
  assert_eq(ScenarioManager.get_current_scenario_id(), "")
  assert_eq(SaveManager.current_save_slot, TEST_SLOT)
