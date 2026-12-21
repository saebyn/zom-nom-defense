extends GutTest

const ACTION := &"camera_move_left"
const SETTINGS := preload("res://Common/UI/settings_menu/settings_menu.tscn")
var menu: UI_SettingsMenu
var original: Array[InputEvent]

func before_each() -> void:
  original = InputMap.action_get_events(ACTION)
  InputMap.action_erase_events(ACTION)
  var key := InputEventKey.new()
  key.physical_keycode = KEY_A
  InputMap.action_add_event(ACTION, key)
  menu = add_child_autofree(SETTINGS.instantiate())
  menu.show_menu()

func after_each() -> void:
  InputMap.action_erase_events(ACTION)
  for event in original:
    InputMap.action_add_event(ACTION, event)

func _select(tab: String, action: StringName = ACTION) -> Button:
  var tabs := menu.tab_container
  for index in tabs.get_tab_count():
    if tabs.get_tab_title(index) != tab:
      continue
    tabs.current_tab = index
    for row in tabs.get_current_tab_control().find_children("*", "HBoxContainer", true, false):
      if row is UI_KeybindButton and row.action_name == action:
        return row.key_button
  fail_test("Missing %s binding for %s" % [tab, action])
  return null

func _pad(button: JoyButton, device := 2) -> InputEventJoypadButton:
  var event := InputEventJoypadButton.new()
  event.device = device
  event.button_index = button
  event.pressed = true
  return event

func _motion(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
  var event := InputEventJoypadMotion.new()
  event.device = 2
  event.axis = axis
  event.axis_value = value
  return event

func _reset_current_tab(use_controller := false) -> void:
  for button in menu.tab_container.get_current_tab_control().find_children("*", "Button", true, false):
    if button.text == "Reset to Defaults":
      if use_controller:
        button.grab_focus()
        _accept()
      else:
        button.pressed.emit()
      return
  fail_test("Missing Reset to Defaults button")

func _accept() -> void:
  var event := _pad(JOY_BUTTON_A)
  get_viewport().push_input(event)
  event.pressed = false
  get_viewport().push_input(event)

func test_reset_only_changes_the_selected_tab_and_cancel_undoes_both() -> void:
  var key := _select("Keybindings")
  var mouse := InputEventMouseButton.new()
  mouse.button_index = MOUSE_BUTTON_MIDDLE
  mouse.pressed = true
  key.pressed.emit()
  get_viewport().push_input(mouse)
  var pad := _select("Controller")
  pad.pressed.emit()
  get_viewport().push_input(_pad(JOY_BUTTON_Y))
  menu.show_menu() # Take the custom bindings as the starting point for Cancel.

  _select("Keybindings")
  _reset_current_tab()
  assert_eq(key.text, "A")
  assert_false(mouse.is_action_pressed(ACTION))
  assert_true(_pad(JOY_BUTTON_Y).is_action_pressed(ACTION))
  assert_eq(_select("Controller").text, "Y / Triangle")
  _reset_current_tab()
  assert_eq(pad.text, "Left Stick Left")
  assert_true(_motion(JOY_AXIS_LEFT_X, -1.0).is_action_pressed(ACTION))
  assert_false(_pad(JOY_BUTTON_Y).is_action_pressed(ACTION))

  menu.cancel()
  assert_true(mouse.is_action_pressed(ACTION))
  assert_true(_pad(JOY_BUTTON_Y).is_action_pressed(ACTION))
  assert_eq(key.text, "Middle Mouse")
  assert_eq(pad.text, "Y / Triangle")

func test_apply_controller_reset_clears_actions_without_a_default() -> void:
  var unbound := _select("Controller", &"toggle_fps")
  unbound.pressed.emit()
  get_viewport().push_input(_pad(JOY_BUTTON_X))
  assert_eq(unbound.text, "X / Square")
  _reset_current_tab(true)
  assert_eq(unbound.text, "Unbound")
  var path := SettingsManager.SETTINGS_FILE
  var had_file := FileAccess.file_exists(path)
  var previous := FileAccess.get_file_as_bytes(path) if had_file else PackedByteArray()
  menu.apply_button.grab_focus()
  _accept()
  assert_false(menu.visible)
  InputMap.action_erase_events(ACTION)
  SettingsManager.load_settings()
  if had_file:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_buffer(previous)
  else:
    DirAccess.remove_absolute(path)
  assert_true(_motion(JOY_AXIS_LEFT_X, -1.0).is_action_pressed(ACTION))
  assert_false(_pad(JOY_BUTTON_X).is_action_pressed("toggle_fps"))
  menu.cancel()

func test_dpad_binds_without_moving_focus_or_replacing_the_key() -> void:
  var button := _select("Controller")
  if not button:
    return
  assert_eq(button.text, "Unbound")
  button.grab_focus()
  var select := _pad(JOY_BUTTON_A)
  get_viewport().push_input(select)
  select.pressed = false
  get_viewport().push_input(select)
  get_viewport().push_input(_pad(JOY_BUTTON_DPAD_DOWN))
  assert_true(button.has_focus())
  assert_eq(button.text, "D-pad Down")
  assert_true(_pad(JOY_BUTTON_DPAD_DOWN, 0).is_action_pressed(ACTION))
  assert_eq(_select("Keybindings").text, "A")

func test_sticks_and_triggers_ignore_drift_and_bind_one_direction(
  example = use_parameters([
    [JOY_AXIS_LEFT_X, -0.8, "Left Stick Left"],
    [JOY_AXIS_RIGHT_Y, 0.9, "Right Stick Down"],
    [JOY_AXIS_TRIGGER_RIGHT, 0.75, "Right Trigger"],
  ])
) -> void:
  var button := _select("Controller")
  button.grab_focus()
  button.pressed.emit()
  get_viewport().push_input(_motion(JOY_AXIS_LEFT_Y, 0.2))
  get_viewport().push_input(_motion(example[0], example[1]))
  assert_true(button.has_focus())
  assert_eq(button.text, example[2])
  assert_true(_motion(example[0], example[1]).is_action_pressed(ACTION, false, true))
  assert_false(_motion(example[0], -example[1]).is_action_pressed(ACTION, false, true))

func test_cancel_restores_both_tabs_and_stops_listening() -> void:
  var pad := _select("Controller")
  pad.pressed.emit()
  get_viewport().push_input(_pad(JOY_BUTTON_A))
  assert_eq(pad.text, "A / Cross")
  var key := _select("Keybindings")
  key.pressed.emit()
  var next_key := InputEventKey.new()
  next_key.physical_keycode = KEY_J
  next_key.pressed = true
  get_viewport().push_input(next_key)
  assert_true(next_key.is_action_pressed(ACTION))
  assert_true(_pad(JOY_BUTTON_A).is_action_pressed(ACTION))

  _select("Controller").pressed.emit()
  menu.cancel()
  get_viewport().push_input(_pad(JOY_BUTTON_X))
  menu.show_menu()
  assert_eq(_select("Controller").text, "Unbound")
  assert_eq(_select("Keybindings").text, "A")
  assert_false(_pad(JOY_BUTTON_X).is_action_pressed(ACTION))

func test_apply_keeps_mouse_and_stick_after_replacing_a_controller_button() -> void:
  var path := SettingsManager.SETTINGS_FILE
  var had_file := FileAccess.file_exists(path)
  var previous := FileAccess.get_file_as_bytes(path) if had_file else PackedByteArray()
  var pad := _select("Controller")
  pad.pressed.emit()
  get_viewport().push_input(_pad(JOY_BUTTON_Y))
  _select("Keybindings").pressed.emit()
  var mouse := InputEventMouseButton.new()
  mouse.button_index = MOUSE_BUTTON_MIDDLE
  mouse.pressed = true
  get_viewport().push_input(mouse)
  _select("Controller").pressed.emit()
  get_viewport().push_input(_motion(JOY_AXIS_LEFT_X, -0.8))
  menu.apply_button.pressed.emit()
  assert_false(menu.visible)
  InputMap.action_erase_events(ACTION)
  SettingsManager.load_settings()
  if had_file:
    var file := FileAccess.open(path, FileAccess.WRITE)
    file.store_buffer(previous)
  else:
    DirAccess.remove_absolute(path)

  assert_true(mouse.is_action_pressed(ACTION))
  assert_true(_motion(JOY_AXIS_LEFT_X, -1.0).is_action_pressed(ACTION))
  assert_false(_pad(JOY_BUTTON_Y).is_action_pressed(ACTION))
  menu.hide_menu()
  menu = add_child_autofree(SETTINGS.instantiate())
  menu.show_menu()
  assert_eq(_select("Controller").text, "Left Stick Left")
  assert_eq(_select("Keybindings").text, "Middle Mouse")

func test_escape_stops_controller_capture_without_changing_the_binding() -> void:
  var button := _select("Controller")
  button.pressed.emit()
  var escape := InputEventKey.new()
  escape.keycode = KEY_ESCAPE
  escape.pressed = true
  get_viewport().push_input(escape)
  get_viewport().push_input(_pad(JOY_BUTTON_B))
  assert_eq(button.text, "Unbound")
  assert_false(_pad(JOY_BUTTON_B).is_action_pressed(ACTION))
