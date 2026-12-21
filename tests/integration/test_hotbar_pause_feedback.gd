extends GutTest

const HUD_SCENE = preload("res://Stages/UI/main_ui/ui.tscn")
const PLACEMENT_SCENE := preload("res://Utilities/Placement/building_placement/building_placement.tscn")
const CRATES := preload("res://Config/Buildings/wall.tres")

var viewport: SubViewport
var hud: MainUI
var hotbar: UI_Hotbar
var buildings: Array[Resource_BuildingType] = []
var previous_buildings: Array[Resource_BuildingType]
var previous_state: GameManager.GameState
var previous_paused: bool
var previous_speed: float
var played_sounds: Array[int] = []

func before_each() -> void:
  previous_buildings = BuildingRegistry.available_building_types.duplicate()
  previous_state = GameManager.current_state
  previous_paused = get_tree().paused
  previous_speed = GameManager.get_game_speed()
  GameManager.resume_game()
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.set_game_speed(1.0)

  buildings.clear()
  for i in range(6):
    var building = Resource_BuildingType.new()
    building.id = "hotbar_test_%d" % i
    building.name = "Test building %d" % i
    building.icon = preload("res://Assets/Icons/resume.svg")
    building.cost = 15 + i
    building.description = "Description for Building %d" % i
    buildings.append(building)
  BuildingRegistry.available_building_types = buildings.duplicate()

  # Exercise the real HUD's layout/process modes and Godot's GUI input routing.
  viewport = SubViewport.new()
  viewport.size = Vector2i(1280, 720)
  viewport.gui_embed_subwindows = true
  add_child_autofree(viewport)
  hud = HUD_SCENE.instantiate()
  hud.process_mode = Node.PROCESS_MODE_ALWAYS # As instanced in the gameplay scene.
  viewport.add_child(hud)
  hotbar = hud.hotbar
  watch_signals(hotbar)
  watch_signals(hud)
  played_sounds.clear()
  AudioManager.sound_played.connect(_on_sound_played)
  await wait_process_frames(2)

func after_each() -> void:
  AudioManager.sound_played.disconnect(_on_sound_played)
  BuildingRegistry.available_building_types = previous_buildings
  GameManager.set_game_speed(previous_speed)
  GameManager.set_game_state(previous_state)
  get_tree().paused = previous_paused

func _on_sound_played(effect: Resource_SoundEffect.SoundEffect) -> void:
  played_sounds.append(effect)

func click_slot(slot: int, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
  click_at(hotbar.slot_buttons[slot].get_global_rect().get_center(), button_index)

func click_at(point: Vector2, button_index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
  move_mouse(point)
  send_mouse_button(point, button_index, true)
  send_mouse_button(point, button_index, false)

func move_mouse(point: Vector2, button_mask: int = 0) -> void:
  var motion = InputEventMouseMotion.new()
  motion.position = point
  motion.relative = point - viewport.get_mouse_position()
  motion.button_mask = button_mask
  viewport.push_input(motion, true)

func send_mouse_button(point: Vector2, button_index: MouseButton, pressed: bool) -> void:
  var event = InputEventMouseButton.new()
  event.position = point
  event.button_index = button_index
  event.pressed = pressed
  viewport.push_input(event, true)

func start_drag(from: Vector2, to: Vector2) -> void:
  move_mouse(from)
  send_mouse_button(from, MOUSE_BUTTON_LEFT, true)
  move_mouse(to, MOUSE_BUTTON_MASK_LEFT)

func drag(from: Vector2, to: Vector2) -> void:
  start_drag(from, to)
  send_mouse_button(to, MOUSE_BUTTON_LEFT, false)

func slot_point(slot: int) -> Vector2:
  return hotbar.slot_buttons[slot].get_global_rect().get_center()

func picker_entry(index: int) -> Control:
  return (hotbar.customizer.find_child("Buildings") as VBoxContainer).get_child(index) as Control

func slot_icon(slot: int) -> TextureRect:
  return hotbar.slot_buttons[slot].find_child("BuildingIcon") as TextureRect

func press_slot_key(slot: int, echo: bool = false) -> void:
  press_key_action("hotbar_slot_%d" % (slot + 1), echo)

func press_key_action(action: StringName, echo: bool = false) -> void:
  var event: InputEventKey = InputMap.action_get_events(action)[0].duplicate()
  event.pressed = true
  event.echo = echo
  viewport.push_input(event, true)
  event = event.duplicate()
  event.pressed = false
  viewport.push_input(event, true)

func test_paused_mouse_click_shows_feedback_without_selecting() -> void:
  GameManager.pause_game()
  click_slot(0)
  assert_true(hotbar.pause_feedback.visible)
  assert_signal_not_emitted(hotbar, "building_selected")
  assert_true(GameManager.is_paused(), "Feedback must not resume gameplay")
  assert_eq(hotbar.get_slot_building(0), buildings[0], "Selection must not reconfigure the slot")
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 1)
  assert_does_not_have(played_sounds, Resource_SoundEffect.SoundEffect.UI_CONFIRM,
    "The automatic button sound must not overwrite rejection with a success cue")
  assert_true(hotbar.rejection_audio.can_process(), "Error audio must run while paused")
  assert_true(hotbar.rejection_audio.playing)
  assert_false(hotbar.rejection_audio.stream_paused)
  assert_eq(hotbar.rejection_audio.bus, &"Sound Effects")
  assert_false(hotbar.slot_buttons[0]._tooltip_panel.visible,
    "The hovered building tooltip must not cover the explanation")

func test_all_paused_shortcuts_show_feedback_without_selecting() -> void:
  GameManager.pause_game()
  hotbar.slot_buttons[5]._on_mouse_entered()
  for slot in range(6):
    hotbar._hide_pause_feedback()
    press_slot_key(slot)
    assert_true(hotbar.pause_feedback.visible, "Shortcut %d must work while paused" % (slot + 1))
    assert_false(hotbar.slot_buttons[5]._tooltip_panel.visible)
  assert_signal_not_emitted(hotbar, "building_selected")

func test_controller_cycles_occupied_slots_and_honors_direct_bindings() -> void:
  for slot in [0, 2, 3, 5]:
    hotbar.clear_slot(slot)
  var shortcut := InputEventJoypadButton.new()
  shortcut.button_index = JOY_BUTTON_PADDLE1
  InputMap.action_add_event("hotbar_slot_5", shortcut)
  for button in [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_RIGHT,
      JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_PADDLE1]:
    var event := InputEventJoypadButton.new()
    event.button_index = button
    event.pressed = true
    viewport.push_input(event, true)
  InputMap.action_erase_event("hotbar_slot_5", shortcut)
  assert_signal_emit_count(hotbar, "building_selected", 5)
  var expected := [1, 4, 1, 4, 4]
  for i in expected.size():
    assert_signal_emitted_with_parameters(hotbar, "building_selected", [buildings[expected[i]]], i)

func test_unpaused_mouse_and_shortcuts_select_the_requested_building() -> void:
  click_slot(0)
  assert_signal_emitted_with_parameters(hotbar, "building_selected", [buildings[0]])
  for slot in range(6):
    press_slot_key(slot)
    assert_signal_emitted_with_parameters(hotbar, "building_selected", [buildings[slot]], slot + 1)
  assert_signal_emit_count(hotbar, "building_selected", 7)
  assert_false(hotbar.pause_feedback.visible)
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.UI_CONFIRM), 7)
  assert_does_not_have(played_sounds, Resource_SoundEffect.SoundEffect.ERROR)

func test_successful_mouse_and_keyboard_selection_press_the_whole_slot_and_return() -> void:
  GameManager.set_game_speed(4.0)
  var original_position = hotbar.slot_buttons[0].position
  click_slot(0)
  press_slot_key(1)
  await get_tree().create_timer(0.06, true, false, true).timeout
  for slot in [0, 1]:
    assert_lt(hotbar.slot_buttons[slot].scale.x, 1.0,
      "Both input paths must press the frame, icon and labels inward even at 4x speed")
    assert_eq(hotbar.slot_buttons[slot].rotation, 0.0, "Successful selection must not shake")
  assert_eq(hotbar.slot_buttons[2].scale, Vector2.ONE, "Other slots must stay still")
  assert_eq(hotbar.slot_buttons[0].position, original_position, "Do not shift the container layout")
  await get_tree().create_timer(0.2, true, false, true).timeout
  for slot in [0, 1]:
    assert_eq(hotbar.slot_buttons[slot].scale, Vector2.ONE)

func test_empty_mouse_and_keyboard_selection_shake_without_selecting_or_pause_notice() -> void:
  hotbar.clear_slot(0)
  hotbar.clear_slot(1)
  for paused in [false, true]:
    get_tree().paused = paused
    click_slot(0)
    press_slot_key(1)
    await get_tree().create_timer(0.07, true, false, true).timeout
    for slot in [0, 1]:
      assert_ne(hotbar.slot_buttons[slot].rotation, 0.0,
        "Empty slots must shake for clicks and shortcuts, paused or unpaused")
      assert_eq(hotbar.slot_buttons[slot].scale, Vector2.ONE)
      assert_null(hotbar.get_slot_building(slot))
    assert_eq(hotbar.slot_buttons[2].rotation, 0.0)
    assert_false(hotbar.pause_feedback.visible, "An empty slot must not show the pause explanation")
    await get_tree().create_timer(0.35, true, false, true).timeout
    for slot in [0, 1]:
      assert_eq(hotbar.slot_buttons[slot].rotation, 0.0)
  assert_signal_not_emitted(hotbar, "building_selected")
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 2,
    "Empty attempts share the rejection sound cooldown")
  assert_does_not_have(played_sounds, Resource_SoundEffect.SoundEffect.UI_CONFIRM)

func test_empty_right_click_configures_without_shake_or_press() -> void:
  hotbar.clear_slot(0)
  for paused in [false, true]:
    get_tree().paused = paused
    click_slot(0, MOUSE_BUTTON_RIGHT)
    await get_tree().create_timer(0.07, true, false, true).timeout
    assert_true(get_tree().paused, "Right-clicking an empty slot must pause the Scenario")
    assert_eq(hotbar.slot_buttons[0].rotation, 0.0)
    assert_eq(hotbar.slot_buttons[0].scale, Vector2.ONE)
    assert_false(hotbar.pause_feedback.visible)
    press_key_action("toggle_in_game_menu")
    await wait_process_frames(2)
  assert_signal_not_emitted(hotbar, "building_selected")
  assert_does_not_have(played_sounds, Resource_SoundEffect.SoundEffect.ERROR)
  assert_does_not_have(played_sounds, Resource_SoundEffect.SoundEffect.UI_CONFIRM)

func test_opening_customizer_does_not_remove_a_building_behind_the_hotbar() -> void:
  var camera := Camera3D.new()
  viewport.add_child(camera)
  var building := CRATES.scene.instantiate() as Entity_PlaceableBuilding
  building.building_type = CRATES
  viewport.add_child(building)
  building.global_position = camera.project_position(slot_point(0), 8.0) - Vector3(0.08, 1.2, 0.2)
  var placement := PLACEMENT_SCENE.instantiate() as Utility_BuildingPlacement
  viewport.add_child(placement)
  var player_input := Main_PlayerInputController.new()
  player_input.camera = camera
  player_input.building_placement = placement
  player_input.ui = hud
  viewport.add_child(player_input)
  await wait_physics_frames(2)

  click_slot(0, MOUSE_BUTTON_RIGHT)
  assert_true(hotbar.customizer.visible)
  assert_false(building.is_queued_for_deletion(), "Opening the customizer must not also remove the Building")

func test_customizer_restores_four_times_speed_or_player_pause() -> void:
  GameManager.set_game_speed(4.0)
  var original_position := slot_point(0)
  for was_paused in [false, true]:
    if was_paused:
      GameManager.pause_game()
    click_slot(0, MOUSE_BUTTON_RIGHT)
    assert_true(GameManager.is_paused(), "The customizer pauses gameplay even at 4×")
    press_slot_key(0)
    assert_signal_not_emitted(hotbar, "building_selected")
    press_key_action("toggle_in_game_menu")
    assert_eq(GameManager.current_state, GameManager.GameState.PLAYING, "Escape closes only the customizer")
    assert_eq(GameManager.is_paused(), was_paused)
    assert_eq(GameManager.get_game_speed(), 4.0)
    assert_eq(slot_point(0), original_position, "The same slot returns to its gameplay location")

func test_speed_shortcuts_do_not_resume_gameplay_in_the_customizer() -> void:
  GameManager.set_game_speed(4.0)
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  var speed_up: InputEventKey = InputMap.action_get_events("game_speed_increase")[0].duplicate()
  speed_up.pressed = true
  Input.parse_input_event(speed_up)
  viewport.push_input(speed_up, true)
  await wait_process_frames(2)
  speed_up = speed_up.duplicate()
  speed_up.pressed = false
  Input.parse_input_event(speed_up)
  assert_true(GameManager.is_paused())
  click_at(hotbar.customizer.close_button.get_global_rect().get_center())
  assert_false(hotbar.customizer.visible, "Done closes the customizer")
  assert_false(GameManager.is_paused())
  assert_eq(GameManager.get_game_speed(), 4.0)

func test_picker_drag_assigns_only_on_a_slot_and_leaves_building_available() -> void:
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  var entry := picker_entry(1)
  var point := entry.get_global_rect().get_center()
  drag(point, Vector2(10, 10))
  assert_eq(hotbar.get_slot_building(0), buildings[0], "Dragging off the Hotbar does not count as a click")
  drag(point, slot_point(3))
  assert_eq(hotbar.get_slot_building(3), buildings[1])
  assert_eq(hotbar.get_slot_building(0), buildings[0], "The drop slot receives the Building, not the click-to-assign slot")
  assert_eq(picker_entry(1), entry, "The Building is still available in the picker")

func test_slot_drag_swaps_moves_and_clears_without_locking_buildings() -> void:
  hotbar.clear_slot(3)
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  drag(slot_point(0), slot_point(1))
  assert_eq(hotbar.get_slot_building(0), buildings[1])
  assert_eq(hotbar.get_slot_building(1), buildings[0])
  drag(slot_point(1), slot_point(3))
  assert_null(hotbar.get_slot_building(1))
  assert_eq(hotbar.get_slot_building(3), buildings[0])
  start_drag(slot_point(3), Vector2(10, 10))
  var hint := hotbar.customizer.find_child("SlotHint") as Label
  assert_eq(hint.text, "Release to clear slot 4.")
  assert_eq(hotbar.get_slot_building(3), buildings[0], "Do not clear before release")
  move_mouse(slot_point(3), MOUSE_BUTTON_MASK_LEFT)
  send_mouse_button(slot_point(3), MOUSE_BUTTON_LEFT, false)
  assert_eq(hotbar.get_slot_building(3), buildings[0], "Dropping back on the source is a no-op")
  drag(slot_point(3), Vector2(10, 10))
  assert_null(hotbar.get_slot_building(3))
  assert_has(BuildingRegistry.available_building_types, buildings[0])
  assert_not_null(picker_entry(0))

func test_escape_cancels_drag_before_closing_and_blocks_placement() -> void:
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  start_drag(slot_point(0), Vector2(10, 10))
  press_key_action("toggle_in_game_menu")
  send_mouse_button(Vector2(10, 10), MOUSE_BUTTON_LEFT, false)
  press_key_action("toggle_in_game_menu", true)
  assert_true(hotbar.customizer.visible, "Escape and its key echo cancel the drag without closing")
  assert_eq(hotbar.get_slot_building(0), buildings[0])
  press_key_action("toggle_tech_tree")
  press_slot_key(1)
  click_slot(1)
  click_at(picker_entry(4).get_global_rect().get_center())
  assert_signal_not_emitted(hud, "building_spawn_requested")
  assert_eq(hotbar.get_slot_building(1), buildings[4])
  press_key_action("toggle_in_game_menu")
  press_key_action("toggle_in_game_menu", true)
  assert_false(hotbar.customizer.visible)
  assert_eq(GameManager.current_state, GameManager.GameState.PLAYING, "Holding Escape must not open the in-game menu")
  press_slot_key(1)
  assert_signal_emitted_with_parameters(hud, "building_spawn_requested", [buildings[4]])

func test_escape_to_close_does_not_cancel_an_active_placement_preview() -> void:
  var camera := Camera3D.new()
  viewport.add_child(camera)
  var audio := AudioStreamPlayer.new()
  viewport.add_child(audio)
  var placement := PLACEMENT_SCENE.instantiate() as Utility_BuildingPlacement
  placement.process_mode = Node.PROCESS_MODE_PAUSABLE
  placement.camera = camera
  placement.audio_player = audio
  viewport.add_child(placement)
  hud.building_spawn_requested.connect(placement._on_building_spawn_requested)
  buildings[0].preview = CRATES.preview
  press_slot_key(0)
  assert_true(placement.busy)
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)

  # The placement system polls Input, even when the viewport consumed the event.
  var escape: InputEventKey = InputMap.action_get_events("toggle_in_game_menu")[0].duplicate()
  escape.pressed = true
  Input.parse_input_event(escape)
  viewport.push_input(escape, true)
  await wait_process_frames(2)
  escape = escape.duplicate()
  escape.pressed = false
  Input.parse_input_event(escape)
  assert_eq(GameManager.current_state, GameManager.GameState.PLAYING)
  assert_true(placement.busy, "Closing the customizer must not cancel the existing placement preview")

func test_landing_animates_only_arriving_icons_while_paused() -> void:
  GameManager.set_game_speed(4.0)
  hotbar.clear_slot(3)
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  var resting_position := Vector2.ZERO
  if slot_icon(0):
    resting_position = slot_icon(0).position
  var frame_position := hotbar.slot_buttons[0].position
  var label_position := (hotbar.slot_buttons[0].get_node("SlotLabel") as Control).position
  click_at(picker_entry(4).get_global_rect().get_center())
  assert_not_null(slot_icon(0), "The icon animates independently of the slot frame")
  if not slot_icon(0):
    return
  assert_gt(slot_icon(0).scale.x, 1.0, "Click assignment starts a landing")
  assert_lt(slot_icon(0).position.y, resting_position.y)
  assert_eq(slot_icon(1).scale, Vector2.ONE)
  assert_eq(hotbar.slot_buttons[0].scale, Vector2.ONE)
  assert_eq(hotbar.slot_buttons[0].position, frame_position)
  assert_eq((hotbar.slot_buttons[0].get_node("SlotLabel") as Control).position, label_position)
  await get_tree().create_timer(0.08, true, false, true).timeout
  assert_gt(slot_icon(0).scale.x, 1.0, "At 4× the landing still uses real time")
  await get_tree().create_timer(0.18, true, false, true).timeout
  assert_eq(slot_icon(0).position, resting_position)
  assert_eq(slot_icon(0).scale, Vector2.ONE, "The icon settles while the game is paused")
  click_at(picker_entry(4).get_global_rect().get_center())
  assert_eq(slot_icon(0).scale, Vector2.ONE, "Reassigning the same Building does not restart the landing")
  drag(slot_point(0), slot_point(1))
  assert_gt(slot_icon(0).scale.x, 1.0)
  assert_gt(slot_icon(1).scale.x, 1.0, "Both icons land after a swap")
  drag(slot_point(1), slot_point(3))
  assert_eq(slot_icon(1).scale, Vector2.ONE, "Clearing the source resets its animation")
  assert_gt(slot_icon(3).scale.x, 1.0, "Only the destination receives an icon after a move")
  drag(picker_entry(5).get_global_rect().get_center(), slot_point(2))
  assert_gt(slot_icon(2).scale.x, 1.0, "Picker drops use the same landing")

func test_research_autofill_lands_once_after_tech_tree_closes() -> void:
  GameManager.pause_game()
  hotbar.clear_slot(2)
  press_key_action("toggle_tech_tree")
  assert_eq(GameManager.current_state, GameManager.GameState.IN_TECH_TREE)
  var researched := buildings[0].duplicate() as Resource_BuildingType
  researched.id = "hotbar_test_researched"
  BuildingRegistry.available_building_types.append(researched)
  var added: Array[Resource_BuildingType] = [researched]
  var unchanged: Array[Resource_BuildingType] = []
  BuildingRegistry.building_types_updated.emit(added, unchanged)
  assert_eq(hotbar.get_slot_building(2), researched, "The assignment is immediate")
  assert_eq(slot_icon(2).texture, researched.icon)
  assert_eq(slot_icon(2).scale, Vector2.ONE, "The landing must not start behind the tech tree")
  await get_tree().create_timer(0.25, true, false, true).timeout
  press_key_action("toggle_tech_tree")
  assert_true(GameManager.is_paused(), "The landing plays even if research was opened during a player pause")
  for i in range(6):
    if i == 2:
      assert_gt(slot_icon(i).scale.x, 1.0)
    else:
      assert_eq(slot_icon(i).scale, Vector2.ONE, "The other icons do not reland after research")
  await get_tree().create_timer(0.25, true, false, true).timeout
  BuildingRegistry.building_types_updated.emit(unchanged, unchanged)
  press_key_action("toggle_tech_tree")
  press_key_action("toggle_tech_tree")
  assert_eq(slot_icon(2).scale, Vector2.ONE, "Redraw and reopening the tech tree do not replay the landing")

func test_switching_between_selection_and_rejection_leaves_no_transform_behind() -> void:
  press_slot_key(0)
  await get_tree().create_timer(0.05, true, false, true).timeout
  GameManager.pause_game()
  press_slot_key(0)
  assert_eq(hotbar.slot_buttons[0].scale, Vector2.ONE, "Rejection cancels an active press")
  await get_tree().create_timer(0.06, true, false, true).timeout
  GameManager.resume_game()
  press_slot_key(0)
  assert_eq(hotbar.slot_buttons[0].rotation, 0.0, "Selection cancels an active shake")
  await get_tree().create_timer(0.05, true, false, true).timeout
  assert_lt(hotbar.slot_buttons[0].scale.x, 1.0)
  press_slot_key(0)
  await get_tree().create_timer(0.25, true, false, true).timeout
  assert_eq(hotbar.slot_buttons[0].scale, Vector2.ONE, "Repeated presses must not accumulate scaling")
  assert_eq(hotbar.slot_buttons[0].rotation, 0.0)
  assert_signal_emit_count(hotbar, "building_selected", 3)

func test_repeated_attempts_reuse_notice_and_ignore_key_echo() -> void:
  GameManager.pause_game()
  hotbar.clear_slot(2)
  var child_count = hotbar.get_child_count()
  click_slot(0)
  press_slot_key(1)
  click_slot(2)
  assert_eq(hotbar.get_child_count(), child_count, "Feedback must not create queued notices")
  assert_true(hotbar.pause_feedback.visible)
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 1,
    "Rapid attempts must not spam error sounds")
  hotbar._hide_pause_feedback()
  press_slot_key(0, true)
  assert_false(hotbar.pause_feedback.visible, "Holding a shortcut must not keep reopening feedback")
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 1)
  assert_signal_not_emitted(hotbar, "building_selected")

func test_only_rejected_slot_shakes_and_returns_to_rest_while_paused() -> void:
  GameManager.set_game_speed(4.0)
  GameManager.pause_game()
  press_slot_key(2)
  await get_tree().create_timer(0.07, true, false, true).timeout
  assert_ne(hotbar.slot_buttons[2].rotation, 0.0)
  assert_eq(hotbar.slot_buttons[1].rotation, 0.0)
  await get_tree().create_timer(0.2, true, false, true).timeout
  assert_eq(hotbar.slot_buttons[2].rotation, 0.0)

func test_error_sound_can_repeat_after_cooldown() -> void:
  GameManager.pause_game()
  press_slot_key(0)
  await get_tree().create_timer(0.4, true, false, true).timeout
  press_slot_key(1)
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 2)

func test_feedback_expires_while_paused_at_four_times_speed() -> void:
  GameManager.set_game_speed(4.0)
  GameManager.pause_game()
  hotbar.pause_feedback_timer.wait_time = 0.3
  press_slot_key(0)
  await get_tree().create_timer(0.12, true, false, true).timeout
  assert_true(hotbar.pause_feedback.visible, "Game speed must not shorten the notice")
  await get_tree().create_timer(0.25, true, false, true).timeout
  assert_false(hotbar.pause_feedback.visible, "Notice must expire even while paused")

func test_resume_clears_feedback_and_allows_selection() -> void:
  GameManager.pause_game()
  press_slot_key(0)
  GameManager.resume_game()
  await wait_process_frames(2)
  assert_false(hotbar.pause_feedback.visible)
  assert_true(hotbar.pause_feedback_timer.is_stopped())
  assert_false(hotbar.rejection_audio.playing)
  assert_eq(hotbar.slot_buttons[0].rotation, 0.0)
  press_slot_key(0)
  assert_signal_emitted_with_parameters(hotbar, "building_selected", [buildings[0]])

func test_menus_clear_and_suppress_feedback() -> void:
  GameManager.pause_game()
  hotbar.clear_slot(5)
  for state in [GameManager.GameState.IN_GAME_MENU, GameManager.GameState.IN_TECH_TREE]:
    GameManager.set_game_state(GameManager.GameState.PLAYING)
    press_slot_key(0)
    assert_true(hotbar.pause_feedback.visible)
    GameManager.set_game_state(state)
    await wait_process_frames(2)
    assert_false(hotbar.pause_feedback.visible)
    var sound_count = played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR)
    press_slot_key(0)
    press_slot_key(5)
    assert_false(hotbar.pause_feedback.visible)
    assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), sound_count,
      "Menu shortcuts must stay silent")
  assert_signal_not_emitted(hotbar, "building_selected")

func test_dialogue_clears_feedback_but_hidden_gameplay_wait_allows_it() -> void:
  var textbox = DialogicNode_DialogText.new()
  hud.add_child(textbox)
  GameManager.pause_game()
  hotbar.clear_slot(5)
  press_slot_key(0)
  assert_true(hotbar.pause_feedback.visible)
  textbox.show()
  await wait_process_frames(2)
  assert_false(hotbar.pause_feedback.visible)
  press_slot_key(0)
  press_slot_key(5)
  assert_false(hotbar.pause_feedback.visible, "Do not compete with tutorial text or choices")
  assert_true(textbox.visible, "Feedback must not dismiss dialogue")
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 1,
    "Tutorial text must not trigger error sounds")
  textbox.hide()
  press_slot_key(0)
  assert_true(hotbar.pause_feedback.visible, "A hidden tutorial gameplay wait must not suppress feedback")
  assert_signal_not_emitted(hotbar, "building_selected")

func test_configuration_remains_available_while_paused() -> void:
  GameManager.pause_game()
  press_slot_key(0)
  click_slot(0, MOUSE_BUTTON_RIGHT)
  await wait_process_frames(2)
  assert_false(hotbar.pause_feedback.visible)
  var picker := hotbar.customizer.find_child("Buildings") as VBoxContainer
  assert_eq(picker.get_child_count(), 6, "The picker lists all unlocked Buildings")
  if picker.get_child_count() < 2:
    return
  var entry := picker_entry(1)
  assert_eq((entry.find_child("BuildingIcon") as TextureRect).texture, buildings[1].icon)
  assert_eq((entry.find_child("BuildingName") as Label).text, buildings[1].name)
  assert_eq((entry.find_child("ScrapCost") as Label).text, "16 Scrap")
  assert_eq((entry.find_child("Description") as Label).text, buildings[1].description)
  click_at(entry.get_global_rect().get_center())
  assert_eq(hotbar.get_slot_building(0), buildings[1], "The opening slot receives the clicked Building")
  click_slot(2)
  click_at(entry.get_global_rect().get_center())
  assert_eq(hotbar.get_slot_building(2), buildings[1], "Another slot can be edited without reopening")
  assert_signal_not_emitted(hotbar, "building_selected")
  press_key_action("toggle_in_game_menu")
  assert_true(GameManager.is_paused())

func test_in_game_menu_still_blocks_configuration() -> void:
  GameManager.pause_game()
  GameManager.set_game_state(GameManager.GameState.IN_GAME_MENU)
  # Exercise the hotbar guard even if an event gets past the menu overlay.
  var event = InputEventMouseButton.new()
  event.button_index = MOUSE_BUTTON_RIGHT
  event.pressed = true
  hotbar._on_slot_gui_input(event, 0)
  assert_eq(GameManager.current_state, GameManager.GameState.IN_GAME_MENU)

func test_hidden_hotbar_does_not_show_feedback() -> void:
  GameManager.pause_game()
  hotbar.clear_slot(0)
  press_slot_key(1)
  hotbar.hide()
  await wait_process_frames(2)
  assert_false(hotbar.pause_feedback.visible)
  press_slot_key(0)
  press_slot_key(1)
  assert_false(hotbar.pause_feedback.visible)
  assert_eq(played_sounds.count(Resource_SoundEffect.SoundEffect.ERROR), 1)
  assert_signal_not_emitted(hotbar, "building_selected")

func test_notice_stays_above_slots_and_does_not_capture_mouse_input() -> void:
  GameManager.pause_game()
  press_slot_key(0)
  await wait_process_frames(2)
  var notice_rect = hotbar.pause_feedback.get_global_rect()
  assert_true(Rect2(Vector2.ZERO, Vector2(viewport.size)).encloses(notice_rect))
  assert_lte(notice_rect.end.y, hotbar.slots_container.global_position.y)
  assert_eq(hotbar.pause_feedback.mouse_filter, Control.MOUSE_FILTER_IGNORE)
  for control in hotbar.pause_feedback.find_children("*", "Control"):
    assert_eq(control.mouse_filter, Control.MOUSE_FILTER_IGNORE)
