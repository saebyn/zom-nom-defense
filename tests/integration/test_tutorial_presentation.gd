extends GutTest

const TIMELINE := "res://Dialogic/Timelines/scenario_1_tut_welcome.dtl"
const BYPASS_TECH := "zom_nom_defense/debug/bypass_tech_requirements"
const SPRINTER := preload("res://Config/Enemies/sprinter_zombie.tres")
const TANK := preload("res://Config/Enemies/tank_zombie.tres")
# Visible but outside the Survivors' panic radius so they stay in their portraits.
const IN_VIEW := Vector3(0, 0, -20)

var initial_tutorial_enabled: bool
var initial_unlocked_techs: Array[String]
var initial_scrap: int
var initial_bypass_tech: bool
var settings_file_existed: bool
var initial_settings_file: PackedByteArray
var runner_gui: CanvasItem
var runner_gui_was_visible: bool


func before_each() -> void:
  process_mode = Node.PROCESS_MODE_ALWAYS
  # GUT draws above the game UI; hide its overlay so real GUI clicks reach Dialogic.
  runner_gui = get_tree().root.find_child("GutScene", true, false)
  if runner_gui:
    runner_gui_was_visible = runner_gui.visible
    runner_gui.hide()
  initial_tutorial_enabled = SettingsManager.tutorial_enabled
  settings_file_existed = FileAccess.file_exists(SettingsManager.SETTINGS_FILE)
  if settings_file_existed:
    initial_settings_file = FileAccess.get_file_as_bytes(SettingsManager.SETTINGS_FILE)
  initial_unlocked_techs = TechTreeManager.unlocked_tech_ids.duplicate()
  initial_scrap = CurrencyManager.get_scrap()
  initial_bypass_tech = TechTreeManager.are_requirements_bypassed()
  ProjectSettings.set_setting(BYPASS_TECH, false)
  SettingsManager.tutorial_enabled = true
  TechTreeManager.unlocked_tech_ids.clear()
  CurrencyManager.reset_scrap()
  GameManager.reset_tutorial_flags()
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()
  Dialogic.process_mode = Node.PROCESS_MODE_ALWAYS
  Dialogic.paused = false
  await Dialogic.clear()


func after_each() -> void:
  await Dialogic.end_timeline(true)
  await _settle()
  SettingsManager.tutorial_enabled = initial_tutorial_enabled
  # The opt-out branch saves settings; restore the user's exact original file.
  if settings_file_existed:
    var settings_file := FileAccess.open(SettingsManager.SETTINGS_FILE, FileAccess.WRITE)
    settings_file.store_buffer(initial_settings_file)
    settings_file.close()
  else:
    DirAccess.remove_absolute(SettingsManager.SETTINGS_FILE)
  TechTreeManager.unlocked_tech_ids = initial_unlocked_techs
  CurrencyManager.current_scrap = initial_scrap
  ProjectSettings.set_setting(BYPASS_TECH, initial_bypass_tech)
  GameManager.reset_tutorial_flags()
  GameManager.resume_game()
  GameManager.set_game_state(GameManager.GameState.MAIN_MENU)
  if runner_gui:
    runner_gui.visible = runner_gui_was_visible


func _settle() -> void:
  for frame in range(4):
    await get_tree().process_frame


func _start(timeline: Variant = TIMELINE) -> void:
  var layout: Node = Dialogic.start(timeline)
  layout.process_mode = Node.PROCESS_MODE_ALWAYS
  await _settle()


func _textbox() -> Control:
  return Dialogic.Styles.get_layout_node().get_node("TextboxWithSpeakerPortrait")


func _event() -> DialogicEvent:
  if Dialogic.current_event_idx < 0:
    return null
  return Dialogic.current_timeline_events[Dialogic.current_event_idx]


func _main_wait(signal_name: String) -> bool:
  var event := _event()
  return event is ZomNomWaitForMainSceneSignalEvent and event.signal_name == signal_name


func _advance() -> void:
  Dialogic.Text.skip_text_reveal()
  await _settle()
  Dialogic.Inputs.input_block_timer.stop()
  if Dialogic.Styles.get_current_style() == "Tutorial":
    _textbox().continue_button.pressed.emit()
  else:
    Dialogic.Inputs.handle_input()
  await _settle()


func _advance_until(condition: Callable) -> bool:
  for step in range(80):
    if condition.call():
      return true
    if _event() is DialogicTextEvent:
      await _advance()
    else:
      await wait_seconds(0.05)
  var event := _event()
  fail_test("Tutorial stopped at event %s: %s" % [Dialogic.current_event_idx, event.event_node_as_text if event else "(none)"])
  return false


func _choose_tutorial(choice: int = 1) -> void:
  await _start()
  if not await _advance_until(func(): return Dialogic.current_state == Dialogic.States.AWAITING_CHOICE):
    return
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial", "Opt-in uses the tutorial panel")
  assert_true(GameManager.is_paused())
  assert_false(_textbox().continue_button.visible, "Choices hide Continue")
  await wait_seconds(0.25)
  var button: DialogicNode_ChoiceButton = Dialogic.Choices.get_choice_button(choice)
  assert_true(button.is_visible_in_tree())
  assert_false(button.disabled)
  button.choice_selected.emit()
  await _settle()


func test_scenario_one_styles_pauses_and_all_gameplay_waits() -> void:
  await _choose_tutorial()
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial")
  assert_true(_textbox().continue_button.is_visible_in_tree())
  assert_true(GameManager.is_paused(), "Instructions still pause gameplay")
  assert_eq(Dialogic.Styles.get_layout_node().process_mode, Node.PROCESS_MODE_ALWAYS)

  for signal_name in ["enemy_appeared", "enemy_attacked", "wave_cleared"]:
    if not await _advance_until(func(): return _main_wait(signal_name)):
      return
    assert_false(GameManager.is_paused(), "Gameplay runs during %s" % signal_name)
    assert_false(Dialogic.Text.is_textbox_visible(), "Waits keep their existing hide/show behavior")
    var waiting_index: int = Dialogic.current_event_idx
    Dialogic.Inputs.input_block_timer.stop()
    Dialogic.Inputs.handle_input()
    assert_eq(Dialogic.current_event_idx, waiting_index, "Continue cannot bypass a gameplay wait")
    GameManager.emit_signal(signal_name)
    await _settle()

  for camera_action in ["camera_move_left", "camera_rotate_left"]:
    if not await _advance_until(func():
      var event := _event()
      return event is DialogicTextEvent and event.event_node_as_text.contains(camera_action)
    ):
      return

  if not await _advance_until(func(): return _main_wait("scrap_changed")):
    return
  assert_false(GameManager.is_paused(), "Harvesting remains available")
  CurrencyManager.earn_scrap(8 + 5 * 12) # First kill and five hits on the boxes.
  await _settle()
  assert_true(_main_wait("scrap_changed"), "Research costs 75 Scrap")
  CurrencyManager.earn_scrap(12)

  if not await _advance_until(func(): return _event() is ZomNomWaitForTechUnlockedEvent):
    return
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial", "System speaker must not override the tutorial style")
  assert_false(GameManager.is_paused())
  var tech_wait_index: int = Dialogic.current_event_idx
  TechTreeManager.tech_unlocked.emit("unrelated_tech")
  await _settle()
  assert_eq(Dialogic.current_event_idx, tech_wait_index)
  assert_true(TechTreeManager.unlock_tech("tur_scrap_shooter"))
  assert_eq(CurrencyManager.get_scrap(), 5, "The player has 5 Scrap left after research")
  await _settle()

  if not await _advance_until(func(): return _main_wait("scrap_changed")):
    return
  assert_false(GameManager.is_paused(), "The next enemies can arrive while the player waits for Scrap")
  CurrencyManager.earn_scrap(8)
  await _settle()
  assert_true(_main_wait("scrap_changed"), "One kill doesn't pay for the Blueprint")
  CurrencyManager.earn_scrap(8)

  if not await _advance_until(func(): return _main_wait("scrap_shooter_placed")):
    return
  assert_false(GameManager.is_paused())
  assert_false(Dialogic.Text.is_textbox_visible())
  GameManager.building_placed.emit()
  await _settle()
  assert_true(_main_wait("scrap_shooter_placed"), "An unrelated Building does not advance the tutorial")
  GameManager.scrap_shooter_placed.emit()
  await _settle()
  assert_true(GameManager.is_paused())
  if not await _advance_until(func(): return Dialogic.Styles.get_current_style() == "BaseStyle"):
    return
  assert_false(_textbox().tutorial_side_panel, "Closing conversation restores the bottom textbox")
  assert_false(_textbox().is_in_group("dialogic_input"))
  assert_false(_textbox().get_node("Anchor/Panel/HBox").vertical)
  assert_eq(_textbox().box_size, Vector2(600, 160))
  await _advance_until(func(): return Dialogic.current_timeline == null)
  assert_false(GameManager.is_paused(), "The encounter resumes after the closing message")


func test_declining_keeps_tutorial_style_and_resumes_gameplay() -> void:
  await _choose_tutorial(2)
  assert_false(SettingsManager.tutorial_enabled)
  assert_false(GameManager.is_paused())
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial", "The decline response stays in the tutorial panel")
  await _advance()
  assert_null(Dialogic.current_timeline)


func test_only_the_car_defense_survivor_speaks_and_skip_stops_the_line() -> void:
  var saved_profiles := SurvivorNameManager.get_save_data()
  var scenario := preload("res://Stages/Scenarios/scenario_1.tscn").instantiate()
  var speaker := scenario.get_node("Survivor1")
  scenario.remove_child(speaker)
  scenario.free()
  add_child_autofree(speaker)
  SurvivorNameManager.load_data(saved_profiles)
  var dialogue: MumblishPlayer = speaker.dialogue_voice
  assert_not_null(dialogue, "Car Defense binds its Survivor to Dialogic")
  if not dialogue:
    return

  var timeline := DialogicTimeline.new()
  timeline.events = [
    "do GameManager.pause_game()",
    "Survivor1: Another [b]day[/b], another horde of the undead...",
    "Survivor1: They just keep coming.",
    "system: Tutorial instructions."
  ]
  watch_signals(dialogue)
  speaker.health.take_damage(1)
  assert_true(await wait_for_signal(speaker.voice.started, 1.0))
  var display: UI_SoundEffectDisplay = add_child_autofree(
    preload("res://Common/UI/sound_effect_display/sound_effect_display.tscn").instantiate()
  )
  display.toggle_display()
  await _start(timeline)
  await wait_until(func(): return dialogue.current_score != null, 1.5)
  assert_true(GameManager.is_paused())
  assert_not_null(dialogue.current_score, "The Survivor speaks while gameplay is paused")
  assert_true(display.container.get_children().any(func(label): return label.text == "%s is speaking" % speaker.survivor_name),
    "F11 identifies the speaker without repeating the dialogue")
  assert_false(speaker.reaction_bubble.is_visible_in_tree(), "Dialogue clears an interrupted reaction")
  if dialogue.current_score:
    assert_eq("".join(dialogue.current_score.chars), "Another day, another horde of the undead...")
  speaker.health.take_damage(1)
  assert_null(dialogue.current_score, "The Survivor cannot talk and cry out at the same time")
  await _advance()
  await wait_until(func(): return dialogue.current_score != null, 1.5)
  assert_not_null(dialogue.current_score, "The next line can start after an interruption")
  Dialogic.Inputs.input_block_timer.stop()
  Dialogic.Inputs.handle_input()
  assert_null(dialogue.current_score, "Skip stops the voice")
  await _advance()
  await wait_seconds(0.35)
  assert_eq(Dialogic.Text.speaker_identifier, "system")
  assert_signal_emit_count(dialogue, "started", 2, "The Tutorial is silent")


func _start_campfire() -> Stage_Scenario:
  var saved_profiles := SurvivorNameManager.get_save_data()
  var scenario: Stage_Scenario = add_child_autofree(
    preload("res://Stages/Scenarios/scenario_2.tscn").instantiate()
  )
  SurvivorNameManager.load_data(saved_profiles)
  var camera := Camera3D.new()
  scenario.add_child(camera)
  camera.position = Vector3(0, 2, 10)
  camera.make_current()
  await _settle()
  return scenario


func test_campfire_opens_with_one_optional_tip_before_wave_one(
  enabled = use_parameters([true, false])
) -> void:
  SettingsManager.tutorial_enabled = enabled
  var scenario := await _start_campfire()
  assert_false(scenario.timer_started, "Give the player the preparation time to harvest and build")
  assert_false(GameManager.is_paused())
  if enabled:
    assert_true(Dialogic.Text.is_textbox_visible())
    if not Dialogic.current_timeline:
      return
    assert_eq(Dialogic.Styles.get_current_style(), "Tutorial")
    for topic in ["Scrap", "Stacked Crates", "Turret"]:
      assert_string_contains(Dialogic.Text.dialog_text_parsed, topic)
    await _advance()
  assert_null(Dialogic.current_timeline)


func _assert_campfire_speaker(speaker: Node3D) -> void:
  var character := Dialogic.Text.get_current_speaker()
  assert_eq(Dialogic.Text.get_character_name_parsed(character), speaker.survivor_name)
  assert_true(await wait_until(func(): return speaker.dialogue_voice.current_score != null, 1.5),
    "The named Survivor voices the line")
  var portraits := _textbox().find_children("*", "SubViewport", true, false)
  assert_true(portraits.any(func(view: SubViewport) -> bool:
    var camera := view.get_camera_3d()
    return camera and camera.is_position_in_frustum(speaker.global_position + Vector3.UP * 1.5)
  ), "The portrait frames the speaker")


func test_campfire_first_visible_sprinter_gets_one_warning_and_interception_tip() -> void:
  var scenario := await _start_campfire()
  await _advance()
  var first: Node3D = scenario.enemy_spawner.spawn_enemy(SPRINTER)
  first.position = Vector3(0, 0, 30)
  await _settle()
  assert_null(Dialogic.current_timeline, "Spawning behind the camera isn't a sighting")

  var second: Node3D = scenario.enemy_spawner.spawn_enemy(SPRINTER)
  second.position = IN_VIEW
  await _settle()
  assert_not_null(Dialogic.current_timeline, "React to the first Sprinter in view, even if it spawned second")
  if not Dialogic.current_timeline:
    return
  assert_eq(Dialogic.Styles.get_current_style(), "BaseStyle")
  await _assert_campfire_speaker(scenario.get_node("Survivor1"))
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Sprinter")
  await _advance()
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial")
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Intercept")
  assert_false(GameManager.is_paused())
  await _advance()
  first.position = IN_VIEW
  await _settle()
  assert_null(Dialogic.current_timeline, "A second Sprinter cannot repeat the lesson")


func test_campfire_first_visible_tank_warns_about_building_spacing() -> void:
  var scenario := await _start_campfire()
  await _advance()
  var tank: Node3D = scenario.enemy_spawner.spawn_enemy(TANK)
  tank.position = Vector3(0, 0, 30)
  await _settle()
  assert_null(Dialogic.current_timeline)
  tank.position = IN_VIEW
  await _settle()
  assert_not_null(Dialogic.current_timeline, "A Logger in view should get a reaction")
  if not Dialogic.current_timeline:
    return
  await _assert_campfire_speaker(scenario.get_node("Survivor2"))
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Logger")
  await _advance()
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial")
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Buildings")
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "apart")
  await _advance()
  assert_null(Dialogic.current_timeline, "The Logger is still in view")


func test_campfire_a_dying_sprinter_does_not_consume_the_sighting() -> void:
  var scenario := await _start_campfire()
  var first: Node3D = scenario.enemy_spawner.spawn_enemy(SPRINTER)
  first.position = IN_VIEW
  var stats := StatsManager.get_save_data().duplicate(true)
  var achievements := AchievementManager.get_save_data()
  first.health.take_damage(SPRINTER.hitpoints)
  StatsManager.load_data(stats)
  AchievementManager.load_data(achievements)
  await _advance()
  assert_null(Dialogic.current_timeline, "Ignore a death animation even inside the camera view")
  var next: Node3D = scenario.enemy_spawner.spawn_enemy(SPRINTER)
  next.position = IN_VIEW
  await _settle()
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Sprinter")


func test_campfire_uses_a_living_speaker_or_just_the_tip(
  remaining = use_parameters(["Survivor2", "Survivor1", ""])
) -> void:
  var scenario := await _start_campfire()
  for speaker in ["Survivor1", "Survivor2"]:
    if speaker != remaining:
      scenario.get_node(speaker).queue_free()
  await _advance()
  var enemy_type := TANK if remaining == "Survivor1" else SPRINTER
  var enemy: Node3D = scenario.enemy_spawner.spawn_enemy(enemy_type)
  enemy.position = IN_VIEW
  await _settle()
  if not remaining.is_empty():
    assert_eq(Dialogic.Text.speaker_identifier, remaining)
    await _assert_campfire_speaker(scenario.get_node(remaining))
    await _advance()
  assert_eq(Dialogic.Text.speaker_identifier, "system")
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Buildings" if remaining == "Survivor1" else "Intercept")


func test_campfire_reminders_follow_the_mixed_and_boss_waves_once() -> void:
  var scenario := await _start_campfire()
  var spawner := scenario.enemy_spawner
  await _advance()
  spawner.wave_started.emit(spawner.get_node("Wave3_5"))
  await _settle()
  assert_null(Dialogic.current_timeline, "Wait for the mixed Wave, not the fourth spawn group")
  var topics := {"Wave4": ["Minimap", "Enemy Indicators"], "BossWave": ["Boss", "interrupt"]}
  for wave_name in topics:
    var wave: System_Wave = spawner.get_node(wave_name)
    spawner.wave_started.emit(wave)
    await _settle()
    assert_not_null(Dialogic.current_timeline, wave_name)
    if not Dialogic.current_timeline:
      return
    for topic in topics[wave_name]:
      assert_string_contains(Dialogic.Text.dialog_text_parsed, topic)
    await _advance()
    spawner.wave_started.emit(wave)
    await _settle()
    assert_null(Dialogic.current_timeline, "Only one reminder for %s" % wave_name)


func test_campfire_a_sighting_waits_for_the_wave_reminder() -> void:
  var scenario := await _start_campfire()
  var spawner := scenario.enemy_spawner
  await _advance()
  spawner.wave_started.emit(spawner.get_node("Wave4"))
  var enemy: Node3D = spawner.spawn_enemy(SPRINTER)
  enemy.position = IN_VIEW
  await _settle()
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Minimap")
  await _advance()
  assert_string_contains(Dialogic.Text.dialog_text_parsed, "Sprinter")


func test_campfire_turning_off_tutorials_dismisses_the_tip_and_silences_later_triggers() -> void:
  var scenario := await _start_campfire()
  SettingsManager.tutorial_enabled = false
  await _settle()
  assert_null(Dialogic.current_timeline)
  for encounter in ["Wave2", "Wave3", "Wave4", "BossWave"]:
    var wave: System_Wave = scenario.enemy_spawner.get_node(encounter)
    scenario.enemy_spawner.wave_started.emit(wave)
    var enemy: Node3D = scenario.enemy_spawner.spawn_enemy(wave.enemy_types[0])
    enemy.position = IN_VIEW
    await _settle()
    assert_null(Dialogic.current_timeline, encounter)


func test_campfire_dismisses_dialogue_on_outcome_but_keeps_it_through_the_menu(
  result = use_parameters([GameManager.GameState.GAME_OVER, GameManager.GameState.VICTORY])
) -> void:
  await _start_campfire()
  GameManager.toggle_in_game_menu()
  await _settle()
  assert_true(Dialogic.Text.is_textbox_visible())
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()
  GameManager.set_game_state(result)
  await _settle()
  assert_null(Dialogic.current_timeline)
  assert_false(Dialogic.Text.is_textbox_visible())


func test_pool_party_support_tip_is_optional_and_leaves_time_to_build(
  enabled = use_parameters([true, false])
) -> void:
  SettingsManager.tutorial_enabled = enabled
  var saved_profiles := SurvivorNameManager.get_save_data()
  var scenario: Stage_Scenario = add_child_autofree(
    preload("res://Stages/Scenarios/scenario_pool_party.tscn").instantiate()
  )
  SurvivorNameManager.load_data(saved_profiles)
  await _settle()
  assert_gt(scenario.get_elapsed_time(), 0.0, "Wave 1 runs while the tip is on screen")
  assert_false(GameManager.is_paused())
  assert_eq(get_tree().get_nodes_in_group("scrap").size(), 4)
  if not enabled:
    assert_null(Dialogic.current_timeline)
    return

  assert_true(Dialogic.Text.is_textbox_visible())
  if not Dialogic.current_timeline:
    return
  assert_eq(Dialogic.Styles.get_current_style(), "Tutorial")
  assert_string_contains(_event().event_node_as_text, "Overcharger")
  assert_string_contains(_event().event_node_as_text, "Scrap Shooters")
  await _advance()
  assert_null(Dialogic.current_timeline, "Continue dismisses the tip without requiring a Building")
  assert_false(GameManager.is_paused())


func test_disabled_tutorial_only_plays_the_existing_intro() -> void:
  SettingsManager.tutorial_enabled = false
  await _start()
  var has_survivor_portrait := func() -> bool:
    return _textbox().find_children("*", "", true, false).any(
      func(portrait: Node) -> bool:
        return portrait.scene_file_path == "res://Dialogic/character_portrait.tscn"
    )
  await wait_until(has_survivor_portrait, 1.0)
  assert_true(has_survivor_portrait.call(), "The survivor's custom portrait loads for the intro")
  for line in range(3):
    assert_eq(Dialogic.Styles.get_current_style(), "BaseStyle")
    await _advance()
  assert_null(Dialogic.current_timeline)
  assert_false(GameManager.is_paused(), "The encounter starts with tutorials disabled")


func _click(position: Vector2) -> void:
  # Control rects are in viewport coordinates, even when the window scales the UI.
  var viewport := get_viewport()
  var motion := InputEventMouseMotion.new()
  motion.position = position
  motion.global_position = position
  viewport.push_input(motion, true)
  await _settle()
  for pressed in [true, false]:
    var event := InputEventMouseButton.new()
    event.position = position
    event.global_position = position
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = pressed
    viewport.push_input(event, true)
    await _settle()


func _key(keycode: Key) -> void:
  for pressed in [true, false]:
    var event := InputEventKey.new()
    event.physical_keycode = keycode
    event.keycode = keycode
    event.pressed = pressed
    Input.parse_input_event(event)
    Input.flush_buffered_events()
    await _settle()


func _pad(button: JoyButton) -> void:
  for pressed in [true, false]:
    var event := InputEventJoypadButton.new()
    event.button_index = button
    event.pressed = pressed
    Input.parse_input_event(event)
    Input.flush_buffered_events()
    await _settle()


func test_controller_advances_the_welcome_and_tutorial_but_not_through_menus() -> void:
  await _start()
  Dialogic.Text.skip_text_reveal()
  Dialogic.Inputs.input_block_timer.stop()
  var index: int = Dialogic.current_event_idx
  await _pad(JOY_BUTTON_A)
  assert_eq(Dialogic.current_event_idx, index + 1, "Advance one line of the opening conversation")

  if not await _advance_until(func(): return Dialogic.current_state == Dialogic.States.AWAITING_CHOICE):
    return
  await wait_seconds(0.25)
  await _pad(JOY_BUTTON_DPAD_DOWN)
  assert_true(Dialogic.Choices.get_choice_button(2).has_focus())
  await _pad(JOY_BUTTON_DPAD_UP)
  assert_true(Dialogic.Choices.get_choice_button(1).has_focus())
  await _pad(JOY_BUTTON_A)
  assert_true(_textbox().continue_button.is_visible_in_tree())
  Dialogic.Text.skip_text_reveal()
  Dialogic.Inputs.input_block_timer.stop()
  index = Dialogic.current_event_idx
  GameManager.set_game_state(GameManager.GameState.IN_GAME_MENU)
  await _pad(JOY_BUTTON_A)
  assert_eq(Dialogic.current_event_idx, index)
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  await _pad(JOY_BUTTON_A)
  assert_gt(Dialogic.current_event_idx, index, "Resume tutorial dialogue")


func test_side_panel_input_and_menu_blocking() -> void:
  await _choose_tutorial()
  Dialogic.Text.skip_text_reveal()
  Dialogic.Inputs.input_block_timer.stop()
  var current_index: int = Dialogic.current_event_idx
  await _click(Vector2(10, 10))
  assert_eq(Dialogic.current_event_idx, current_index, "World clicks do not advance tutorial text")
  await _click(_textbox().continue_button.get_global_rect().get_center())
  assert_gt(Dialogic.current_event_idx, current_index, "Continue advances while gameplay is paused")

  for keycode in [KEY_ENTER, KEY_SPACE]:
    Dialogic.Text.skip_text_reveal()
    Dialogic.Inputs.input_block_timer.stop()
    current_index = Dialogic.current_event_idx
    await _key(keycode)
    assert_gt(Dialogic.current_event_idx, current_index, "Keyboard advance is preserved")

  for state in [GameManager.GameState.IN_GAME_MENU, GameManager.GameState.IN_TECH_TREE]:
    GameManager.set_game_state(state)
    assert_true(Dialogic.paused)
    current_index = Dialogic.current_event_idx
    _textbox().continue_button.pressed.emit()
    await _key(KEY_ENTER)
    assert_eq(Dialogic.current_event_idx, current_index, "Menus block dialogue input")
    GameManager.set_game_state(GameManager.GameState.PLAYING)
    assert_false(Dialogic.paused)


func test_style_round_trip_keeps_choices_and_resets_geometry() -> void:
  var timeline := DialogicTimeline.new()
  timeline.events = [
    '[style name="Tutorial"]',
    'system: Tutorial question?',
    '- Continue the test',
    '\t[style name="BaseStyle"]',
    '\tsystem: Back to conversation.',
  ]
  await _start(timeline)
  await _advance()
  assert_eq(Dialogic.current_state, Dialogic.States.AWAITING_CHOICE)
  assert_false(_textbox().continue_button.visible)
  await wait_seconds(0.25)
  Dialogic.Choices.select_choice(1)
  await _settle()
  assert_eq(Dialogic.Styles.get_current_style(), "BaseStyle")
  assert_eq(_textbox().box_size, Vector2(600, 160))
  assert_false(_textbox().get_node("Anchor/Panel/HBox").vertical)
  assert_true(_textbox().continue_button.visible)


func test_side_panel_fits_small_viewports_and_ui_scaling() -> void:
  await _choose_tutorial()
  var window := get_tree().root
  var initial_size := window.size
  var initial_scale := window.content_scale_factor
  for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
    for ui_scale in [1.0, 2.0]:
      window.size = resolution
      window.content_scale_factor = ui_scale
      await _settle()
      var panel: PanelContainer = _textbox().get_node("Anchor/Panel")
      var panel_rect := panel.get_global_rect()
      var viewport_rect := window.get_visible_rect()
      assert_true(viewport_rect.encloses(panel_rect), "%s at %s UI scale: %s inside %s" % [resolution, ui_scale, panel_rect, viewport_rect])
      assert_gt(panel_rect.position.x, viewport_rect.size.x / 2.0 - 50.0, "Panel leaves the left and central play area clear")
      assert_true(panel_rect.encloses(_textbox().continue_button.get_global_rect()), "Continue stays inside the panel")
  window.size = initial_size
  window.content_scale_factor = initial_scale
  await _settle()


func test_mouse_continue_then_keyboard_after_style_switch() -> void:
  var timeline := DialogicTimeline.new()
  timeline.events = [
    '[style name="Tutorial"]',
    'system: Last tutorial instruction.',
    '[style name="BaseStyle"]',
    'Survivor1: Back to conversation.',
    'Survivor1: Next conversation line.',
  ]
  await _start(timeline)
  Dialogic.Text.skip_text_reveal()
  Dialogic.Inputs.input_block_timer.stop()
  await _click(_textbox().continue_button.get_global_rect().get_center())
  assert_eq(Dialogic.Styles.get_current_style(), "BaseStyle")
  Dialogic.Text.skip_text_reveal()
  Dialogic.Inputs.input_block_timer.stop()
  var current_index: int = Dialogic.current_event_idx
  await _key(KEY_ENTER)
  assert_gt(Dialogic.current_event_idx, current_index, "Tutorial button focus must not swallow conversation keyboard input")
