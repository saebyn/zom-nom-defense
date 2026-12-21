extends GutTest

const MAIN_SCENE := preload("res://Stages/Game/main/main.tscn")
const SCRAP_BOX_SCENE := preload("res://Entities/Scrap/pile_of_boxes.tscn")
const HEALTH_SCENE := preload("res://Common/Components/health/health.tscn")

var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _player_input: Main_PlayerInputController
var _enemy: StaticBody3D
var _scrap_box: Entity_Scrap
var _previous_state: GameManager.GameState
var _previous_pause: bool
var _previous_speed: float
var _previous_scrap: int
var _previous_clicks: int
var _previous_enemy_clicks: int
var _previous_total_scrap: int
var _previous_max_scrap: int
var _previous_removal_events: Array[InputEvent]


func before_each() -> void:
  _previous_state = GameManager.current_state
  _previous_pause = GameManager.is_paused()
  _previous_speed = GameManager.get_game_speed()
  _previous_scrap = CurrencyManager.get_scrap()
  _previous_clicks = StatsManager.clicks_performed
  _previous_enemy_clicks = StatsManager.enemy_clicks
  _previous_total_scrap = StatsManager.total_scrap_earned
  _previous_max_scrap = StatsManager.max_scrap_held
  _previous_removal_events = InputMap.action_get_events("remove_building")
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.set_game_speed(1.0)
  GameManager.resume_game()

  _viewport = add_child_autofree(SubViewport.new())
  _viewport.size = Vector2i(960, 540)
  _viewport.own_world_3d = true
  # Keep the gameplay scene's camera, input, and attack wiring without starting a Scenario.
  _world = MAIN_SCENE.instantiate()
  _world.set_script(null)
  _viewport.add_child(_world)
  _camera = _viewport.get_camera_3d()
  _player_input = _world.get_node("PlayerInputController")
  watch_signals(_player_input)
  _enemy = _add_enemy(Vector3(-8, 0, 0))
  _scrap_box = _add_scrap_box(Vector3(8, 0, 0))
  await wait_physics_frames(2)


func after_each() -> void:
  InputMap.action_erase_events("remove_building")
  for event in _previous_removal_events:
    InputMap.action_add_event("remove_building", event)
  GameManager.set_game_speed(_previous_speed)
  GameManager.set_game_state(_previous_state)
  get_tree().paused = _previous_pause
  CurrencyManager.current_scrap = _previous_scrap
  StatsManager.clicks_performed = _previous_clicks
  StatsManager.enemy_clicks = _previous_enemy_clicks
  StatsManager.total_scrap_earned = _previous_total_scrap
  StatsManager.max_scrap_held = _previous_max_scrap
  Input.set_custom_mouse_cursor(null)


func _bind_removal(shortcut: InputEvent) -> void:
  InputMap.action_erase_events("remove_building")
  InputMap.action_add_event("remove_building", shortcut.duplicate())


func _press_pad_at(point: Vector2, button := JOY_BUTTON_A) -> void:
  var motion := InputEventMouseMotion.new()
  motion.position = point
  _viewport.push_input(motion, true)
  for pressed in [true, false]:
    var event := InputEventJoypadButton.new()
    event.button_index = button
    event.pressed = pressed
    _viewport.push_input(event, true)


func test_controller_attacks_and_collects_at_the_pointer_with_separate_cooldowns() -> void:
  for i in 2:
    _press_pad_at(_camera.unproject_position(_enemy.global_position))
    _press_pad_at(_camera.unproject_position(_scrap_box.global_position))
  assert_eq(_hitpoints(_enemy), 90)
  assert_eq(_hitpoints(_scrap_box), 2)
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 10)
  assert_signal_emit_count(_player_input, "enemy_attacked", 1)
  var button := _player_input.ui.hotbar.slot_buttons[0]
  _press_pad_at(button.get_global_rect().get_center())
  assert_eq(StatsManager.clicks_performed, _previous_clicks + 4, "The Hotbar blocks world input")
  GameManager.pause_game()
  _press_pad_at(_camera.unproject_position(_enemy.global_position))
  assert_eq(StatsManager.clicks_performed, _previous_clicks + 4)


func test_rebinding_attack_moves_the_mouse_shortcut_and_keeps_the_controller() -> void:
  var previous := InputMap.action_get_events("attack_or_collect")
  var button := InputEventMouseButton.new()
  button.button_index = MOUSE_BUTTON_XBUTTON1
  for event in previous:
    if event is InputEventMouseButton:
      InputMap.action_erase_event("attack_or_collect", event)
  InputMap.action_add_event("attack_or_collect", button)
  _click(_enemy)
  assert_eq(_hitpoints(_enemy), 100)
  _press_pad_at(_camera.unproject_position(_enemy.global_position))
  assert_eq(_hitpoints(_enemy), 90)
  var mouse := button.duplicate() as InputEventMouseButton
  mouse.position = _camera.unproject_position(_scrap_box.global_position)
  mouse.pressed = true
  _viewport.push_input(mouse, true)
  assert_eq(_hitpoints(_scrap_box), 2)
  InputMap.action_erase_events("attack_or_collect")
  for event in previous:
    InputMap.action_add_event("attack_or_collect", event)


func _add_crates_under_pointer() -> Entity_PlaceableBuilding:
  var crates := preload("res://Config/Buildings/wall.tres")
  var building: Entity_PlaceableBuilding = crates.scene.instantiate()
  building.building_type = crates
  _world.add_child(building)
  await wait_physics_frames(2)
  var motion := InputEventMouseMotion.new()
  motion.position = _camera.unproject_position(building.global_position + Vector3.UP * 0.5)
  _viewport.push_input(motion, true)
  return building


func test_removing_a_building_uses_the_rebound_shortcut(
  keyboard = use_parameters([true, false])
) -> void:
  var building := await _add_crates_under_pointer()
  var shortcut: InputEvent
  if keyboard:
    shortcut = InputEventKey.new()
    shortcut.physical_keycode = KEY_R
  else:
    shortcut = InputEventMouseButton.new()
    shortcut.position = _viewport.get_mouse_position()
    shortcut.button_index = MOUSE_BUTTON_XBUTTON1
  _bind_removal(shortcut)
  var old_click := InputEventMouseButton.new()
  old_click.button_index = MOUSE_BUTTON_RIGHT
  old_click.position = _viewport.get_mouse_position()
  old_click.pressed = true
  _viewport.push_input(old_click, true)
  assert_false(building.is_queued_for_deletion(), "Right-click is no longer bound")
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap)

  shortcut.pressed = true
  _viewport.push_input(shortcut, true)
  assert_true(building.is_queued_for_deletion())
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + building.building_type.cost)


func test_camera_rotation_does_not_trigger_plain_q_removal() -> void:
  var building := await _add_crates_under_pointer()
  var key := InputEventKey.new()
  key.physical_keycode = KEY_Q
  _bind_removal(key)
  key.shift_pressed = true
  key.pressed = true
  assert_true(key.is_action_pressed("camera_rotate_left"))
  _viewport.push_input(key, true)
  assert_false(building.is_queued_for_deletion(), "Shift+Q only rotates the camera")
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap)


func test_shift_click_removal_requires_shift() -> void:
  var building := await _add_crates_under_pointer()
  var click := InputEventMouseButton.new()
  click.button_index = MOUSE_BUTTON_LEFT
  click.shift_pressed = true
  _bind_removal(click)

  _click(building)
  assert_false(building.is_queued_for_deletion())
  click.position = _viewport.get_mouse_position()
  click.pressed = true
  _viewport.push_input(click, true)
  assert_true(building.is_queued_for_deletion())


func test_left_click_removal_still_allows_attacks_and_harvesting() -> void:
  var building := await _add_crates_under_pointer()
  var left := InputEventMouseButton.new()
  left.button_index = MOUSE_BUTTON_LEFT
  _bind_removal(left)

  _click(_enemy)
  _click(_scrap_box)
  assert_eq(_hitpoints(_enemy), 90)
  assert_eq(_hitpoints(_scrap_box), 2)
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 10)

  _click(building)
  assert_true(building.is_queued_for_deletion())
  assert_eq(StatsManager.clicks_performed, _previous_clicks + 2, "Removal consumes the click")


func test_cursor_returns_to_arrow_when_an_enemy_moves_out_from_under_it() -> void:
  var motion := InputEventMouseMotion.new()
  motion.position = _camera.unproject_position(_enemy.global_position)
  _viewport.push_input(motion, true)
  await wait_physics_frames(2)
  var ui := _player_input.ui
  var ready_cursor := ui.get_cursor_shape(motion.position)
  assert_ne(ready_cursor, Control.CURSOR_ARROW, "An Enemy offers the attack cursor")

  GameManager.pause_game()
  assert_eq(ui.get_cursor_shape(motion.position), Control.CURSOR_ARROW, "Pause restores the pointer")
  GameManager.resume_game()
  assert_eq(ui.get_cursor_shape(motion.position), ready_cursor)

  _click(_enemy)
  await wait_physics_frames(2)
  assert_ne(ui.get_cursor_shape(motion.position), ready_cursor)
  assert_ne(ui.get_cursor_shape(motion.position), Control.CURSOR_ARROW, "Show cooldown over the Enemy")

  _enemy.position += Vector3.RIGHT * 5
  await wait_physics_frames(2)
  assert_eq(ui.get_cursor_shape(motion.position), Control.CURSOR_ARROW, "No mouse movement required")


func test_clicking_a_control_does_not_attack_an_enemy_behind_it(
  control = use_parameters(["Hotbar", "Tech Tree", "2x speed"])
) -> void:
  var ui := _player_input.ui
  var button: Button
  match control:
    "Hotbar": button = ui.hotbar.slot_buttons[0]
    "Tech Tree": button = ui.get_node("UtilityButtons/TechTreeButton")
    "2x speed": button = ui.get_node("SpeedControls").speed_2x_button
  var point := button.get_global_rect().get_center()
  _enemy.global_position = _camera.project_position(point, 150.0) - Vector3.UP * 0.25
  var motion := InputEventMouseMotion.new()
  motion.position = point
  _viewport.push_input(motion, true)
  await wait_physics_frames(2)
  assert_eq(_player_input.ui.get_cursor_shape(point), Control.CURSOR_ARROW)
  _click(_enemy)
  assert_eq(_hitpoints(_enemy), 100)
  assert_eq(StatsManager.clicks_performed, _previous_clicks)
  assert_signal_not_emitted(_player_input, "enemy_attacked")
  if control == "Tech Tree":
    assert_eq(GameManager.current_state, GameManager.GameState.IN_TECH_TREE)
  elif control == "2x speed":
    assert_eq(GameManager.get_game_speed(), 2.0)


func test_speed_button_does_not_place_a_blueprint_on_the_ground_behind_it() -> void:
  var ground := StaticBody3D.new()
  ground.collision_layer = 16
  var surface := CollisionShape3D.new()
  surface.shape = WorldBoundaryShape3D.new()
  ground.add_child(surface)
  _world.add_child(ground)
  var placement := _player_input.building_placement
  _player_input.ui.building_spawn_requested.connect(placement._on_building_spawn_requested)
  var crates := preload("res://Config/Buildings/wall.tres")
  CurrencyManager.current_scrap = crates.cost
  _player_input.ui.request_building_spawn(crates)
  watch_signals(placement)
  await wait_physics_frames(2)

  var speed: UI_SpeedControls = _player_input.ui.get_node("SpeedControls")
  await _click_during_placement(speed.speed_2x_button.get_global_rect().get_center())
  assert_eq(GameManager.get_game_speed(), 2.0)
  assert_true(placement.busy)
  assert_eq(CurrencyManager.get_scrap(), crates.cost)
  assert_signal_not_emitted(placement, "blueprint_placed")

  await _click_during_placement(Vector2(_viewport.size) / 2)
  assert_false(placement.busy)
  assert_eq(CurrencyManager.get_scrap(), 0)
  assert_signal_emit_count(placement, "blueprint_placed", 1)


func _click_during_placement(point: Vector2) -> void:
  var motion := InputEventMouseMotion.new()
  motion.position = point
  _viewport.push_input(motion, true)
  for pressed in [true, false]:
    var event := InputEventMouseButton.new()
    event.position = point
    event.button_index = MOUSE_BUTTON_LEFT
    event.pressed = pressed
    # SubViewport.push_input alone doesn't update the global Input action state.
    Input.parse_input_event(event)
    _viewport.push_input(event, true)
    await wait_process_frames(2)


func test_enemy_and_scrap_box_can_be_clicked_in_either_order(
  first = use_parameters(["enemy", "scrap box"])
) -> void:
  if first == "enemy":
    _click(_enemy)
    _click(_scrap_box)
  else:
    _click(_scrap_box)
    _click(_enemy)

  assert_eq(_hitpoints(_enemy), 90, "Enemy clicks should still deal damage")
  assert_eq(_hitpoints(_scrap_box), 2, "A scrap box should lose one hitpoint")
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 10)
  assert_eq(StatsManager.enemy_clicks, _previous_enemy_clicks + 1)
  assert_signal_emit_count(_player_input, "enemy_attacked", 1)


func test_switching_targets_does_not_bypass_either_cooldown() -> void:
  var other_enemy := _add_enemy(Vector3(-8, 0, 8))
  var other_scrap_box := _add_scrap_box(Vector3(8, 0, 8))
  await wait_physics_frames(2)
  _click(_enemy)
  _click(_scrap_box)

  await wait_seconds(0.25)
  _click(other_enemy)
  _click(other_scrap_box)
  assert_eq(_hitpoints(other_enemy), 100)
  assert_eq(_hitpoints(other_scrap_box), 3)
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 10)

  await wait_seconds(0.4)
  _click(other_enemy)
  _click(_scrap_box)
  assert_eq(_hitpoints(other_enemy), 100, "The enemy cooldown should outlast the 0.5 s harvest cooldown")
  assert_eq(_hitpoints(_scrap_box), 1)
  assert_signal_emit_count(_player_input, "enemy_attacked", 1)

  await wait_seconds(0.6)
  _click(_scrap_box)
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 30)
  await wait_physics_frames(2)
  assert_false(is_instance_valid(_scrap_box), "Three harvests should empty the box")

  await wait_seconds(1.0)
  _click(other_enemy)
  assert_eq(_hitpoints(other_enemy), 90, "The enemy cooldown should expire after 2 s")
  assert_signal_emit_count(_player_input, "enemy_attacked", 2)


func test_final_harvest_sound_plays_after_the_scrap_pickup_disappears() -> void:
  _scrap_box.health.hitpoints = 1
  var at := _scrap_box.global_position
  _click(_scrap_box)
  await wait_physics_frames(2)
  assert_false(is_instance_valid(_scrap_box))
  assert_eq(CurrencyManager.get_scrap(), _previous_scrap + 10)

  var effect := AudioManager.get_effect_config(Resource_SoundEffect.SoundEffect.SCRAP_PICKUP)
  var playing: Array[AudioStreamPlayer3D] = []
  for player: AudioStreamPlayer3D in _world.find_children("*", "AudioStreamPlayer3D", true, false):
    if player.playing and player.stream in effect.samples:
      playing.append(player)
  assert_eq(playing.size(), 1, "The last harvest should still be audible")
  if playing.size() == 1:
    assert_eq(playing[0].global_position, at)
    var duration := playing[0].stream.get_length() / playing[0].pitch_scale
    assert_true(await wait_for_signal(playing[0].finished, duration + 1.0))
    await get_tree().process_frame
    assert_false(is_instance_valid(playing[0]), "Finished sounds should release their player")


func test_cooldowns_wait_for_gameplay_to_resume() -> void:
  _click(_scrap_box)
  _click(_enemy)
  GameManager.pause_game()
  await get_tree().create_timer(0.65, true, false, true).timeout
  _click(_scrap_box)
  _click(_enemy)
  assert_eq(StatsManager.clicks_performed, _previous_clicks + 2, "Paused input should be ignored")

  GameManager.resume_game()
  _click(_scrap_box)
  _click(_enemy)
  assert_eq(_hitpoints(_scrap_box), 2, "Pausing should not advance the harvest cooldown")
  assert_eq(_hitpoints(_enemy), 90)

  await wait_seconds(0.65)
  _click(_scrap_box)
  assert_eq(_hitpoints(_scrap_box), 1, "The harvest cooldown should advance after resuming")


func test_two_removal_clicks_in_one_frame_keep_the_first_refund_message(
  damaged = use_parameters([false, true])
) -> void:
  var crates := preload("res://Config/Buildings/wall.tres")
  var building: Entity_PlaceableBuilding = crates.scene.instantiate()
  building.building_type = crates
  _world.add_child(building)
  await wait_physics_frames(2)
  if damaged:
    # Stacked Crates with one hitpoint legitimately refund zero Scrap.
    building.health.hitpoints = 1
  var refund := 0 if damaged else crates.cost

  for i in 2:
    _click(building, MOUSE_BUTTON_RIGHT)
    assert_true(building.is_queued_for_deletion())
    assert_eq(CurrencyManager.get_scrap(), _previous_scrap + refund)
    assert_string_contains(_player_input.ui.spawn_indicator.label.text, "Refund: %d scrap" % refund)


func _add_enemy(at: Vector3) -> StaticBody3D:
  var enemy := StaticBody3D.new()
  enemy.position = at
  enemy.collision_layer = 4
  enemy.add_to_group("enemies")
  var collider := CollisionShape3D.new()
  collider.shape = BoxShape3D.new()
  enemy.add_child(collider)
  var health: Component_Health = HEALTH_SCENE.instantiate()
  health.hitpoints = 100
  enemy.add_child(health)
  _world.add_child(enemy)
  return enemy


func _add_scrap_box(at: Vector3) -> Entity_Scrap:
  var scrap_box: Entity_Scrap = SCRAP_BOX_SCENE.instantiate()
  scrap_box.position = at
  _world.add_child(scrap_box)
  return scrap_box


func _hitpoints(entity: Node3D) -> int:
  return (entity.get_meta("health_component") as Component_Health).hitpoints


func _click(entity: Node3D, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
  var point := _camera.unproject_position(entity.global_position + Vector3.UP * 0.25)
  for pressed: bool in [true, false]:
    var event := InputEventMouseButton.new()
    event.position = point
    event.button_index = button
    event.pressed = pressed
    _viewport.push_input(event, true)
