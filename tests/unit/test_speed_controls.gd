extends GutTest

const SPEED_CONTROLS := preload("res://Common/UI/speed_controls/speed_controls.tscn")
const PAUSE_ICON := preload("res://Assets/Icons/pause.svg")
const RESUME_ICON := preload("res://Assets/Icons/resume.svg")

var _previous_state: GameManager.GameState
var _previous_speed: float
var _previous_paused: bool

func before_each() -> void:
  _previous_state = GameManager.current_state
  _previous_speed = GameManager.get_game_speed()
  _previous_paused = GameManager.is_paused()
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  GameManager.resume_game()

func after_each() -> void:
  GameManager.set_game_speed(_previous_speed)
  GameManager.set_game_state(_previous_state)
  get_tree().paused = _previous_paused

func test_pause_button_swaps_icons_and_retains_selected_speed() -> void:
  var controls: UI_SpeedControls = add_child_autofree(SPEED_CONTROLS.instantiate())
  var button := controls.pause_button
  controls.speed_4x_button.pressed.emit()
  assert_eq(button.icon, PAUSE_ICON)
  assert_eq(button.text, "")
  assert_eq(button.tooltip_text, "Pause Game")

  button.pressed.emit()
  assert_true(GameManager.is_paused())
  assert_eq(button.icon, RESUME_ICON)
  assert_eq(button.text, "")
  assert_eq(button.tooltip_text, "Resume Game")

  button.pressed.emit()
  assert_false(GameManager.is_paused())
  assert_eq(button.icon, PAUSE_ICON)
  assert_eq(button.tooltip_text, "Pause Game")
  assert_eq(GameManager.get_game_speed(), 4.0)
  assert_true(controls.speed_4x_button.button_pressed)

func test_initial_icon_reflects_an_already_paused_game() -> void:
  GameManager.pause_game()
  var controls: UI_SpeedControls = add_child_autofree(SPEED_CONTROLS.instantiate())
  assert_eq(controls.pause_button.icon, RESUME_ICON)
  GameManager.resume_game()
  assert_eq(controls.pause_button.icon, PAUSE_ICON)

func test_speed_shortcut_only_resumes_paused_gameplay() -> void:
  var controls: UI_SpeedControls = add_child_autofree(SPEED_CONTROLS.instantiate())
  controls.process_mode = Node.PROCESS_MODE_ALWAYS # Inherited from MainUI in gameplay.
  GameManager.set_game_speed(2.0)
  await wait_process_frames(1)
  GameManager.toggle_in_game_menu()
  await _increase_speed()
  assert_true(GameManager.is_paused(), "Keep gameplay paused behind the menu")

  GameManager.toggle_in_game_menu()
  await _increase_speed()
  assert_false(GameManager.is_paused(), "The same shortcut can resume after the menu closes")
  assert_eq(GameManager.get_game_speed(), 2.0)

  for state in [GameManager.GameState.GAME_OVER, GameManager.GameState.VICTORY]:
    GameManager.set_game_state(state)
    GameManager.pause_game()
    await _increase_speed()
    assert_true(GameManager.is_paused(), GameManager.GameState.keys()[state])

func _increase_speed() -> void:
  Input.action_press("game_speed_increase")
  await wait_process_frames(2)
  Input.action_release("game_speed_increase")
