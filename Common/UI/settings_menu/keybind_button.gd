extends HBoxContainer
class_name UI_KeybindButton

## Keybind Button - Displays and allows rebinding of input actions

const AXIS_CAPTURE_THRESHOLD := 0.65

@onready var action_label: Label = $ActionLabel
@onready var key_button: Button = $KeyButton

var controller := false
var action_name: String = "":
  set(value):
    action_name = value
    if is_node_ready():
      _update_display()

var is_remapping: bool = false
var modifier_wait_timer: float = 0.0
var pending_modifier_event: InputEventKey = null

func _ready() -> void:
  _update_display()
  key_button.pressed.connect(_on_key_button_pressed)
  if controller:
    key_button.gui_input.connect(_on_controller_gui_input)
  key_button.focus_exited.connect(_stop_capture)
  visibility_changed.connect(_stop_capture)
  set_process_input(false)
  set_process(false) # Disable process by default

func _update_display() -> void:
  if not action_label or not key_button:
    return
  
  # Format action name for display
  var display_name = action_name.replace("_", " ").capitalize()
  action_label.text = display_name
  
  key_button.text = "Unbound"
  for event in InputMap.action_get_events(action_name):
    if _matches_device(event):
      key_button.text = _format_binding(event)
      break

func _matches_device(event: InputEvent) -> bool:
  if controller:
    return event is InputEventJoypadButton or event is InputEventJoypadMotion
  return event is InputEventKey or event is InputEventMouseButton

func _format_binding(event: InputEvent) -> String:
  if event is InputEventJoypadButton:
    return _controller_button_name(event.button_index)
  if event is InputEventJoypadMotion:
    var negative: bool = event.axis_value < 0
    match event.axis:
      JOY_AXIS_LEFT_X: return "Left Stick Left" if negative else "Left Stick Right"
      JOY_AXIS_LEFT_Y: return "Left Stick Up" if negative else "Left Stick Down"
      JOY_AXIS_RIGHT_X: return "Right Stick Left" if negative else "Right Stick Right"
      JOY_AXIS_RIGHT_Y: return "Right Stick Up" if negative else "Right Stick Down"
      JOY_AXIS_TRIGGER_LEFT: return "Left Trigger"
      JOY_AXIS_TRIGGER_RIGHT: return "Right Trigger"
      _: return event.as_text()

  var parts: Array[String] = []
  # Godot resolves Command-or-Control to the platform's modifier.
  if event.ctrl_pressed:
    parts.append("Ctrl")
  if event.alt_pressed:
    parts.append("Alt")
  if event.shift_pressed:
    parts.append("Shift")
  if event.meta_pressed:
    parts.append("Meta")
  
  if event is InputEventKey:
    parts.append(OS.get_keycode_string(event.physical_keycode))
  else:
    parts.append(_get_mouse_button_name(event.button_index))
  return "+".join(parts)

func _controller_button_name(index: JoyButton) -> String:
  match index:
    JOY_BUTTON_A: return "A / Cross"
    JOY_BUTTON_B: return "B / Circle"
    JOY_BUTTON_X: return "X / Square"
    JOY_BUTTON_Y: return "Y / Triangle"
    JOY_BUTTON_BACK: return "Back"
    JOY_BUTTON_GUIDE: return "Guide"
    JOY_BUTTON_START: return "Start"
    JOY_BUTTON_LEFT_STICK: return "Left Stick Click"
    JOY_BUTTON_RIGHT_STICK: return "Right Stick Click"
    JOY_BUTTON_LEFT_SHOULDER: return "Left Shoulder"
    JOY_BUTTON_RIGHT_SHOULDER: return "Right Shoulder"
    JOY_BUTTON_DPAD_UP: return "D-pad Up"
    JOY_BUTTON_DPAD_DOWN: return "D-pad Down"
    JOY_BUTTON_DPAD_LEFT: return "D-pad Left"
    JOY_BUTTON_DPAD_RIGHT: return "D-pad Right"
    _: return "Button %d" % index

func _is_modifier_key(keycode: int) -> bool:
  # Check if the key is a modifier key (Shift, Ctrl, Alt, Meta, etc.)
  return keycode in [
    KEY_SHIFT,
    KEY_CTRL,
    KEY_ALT,
    KEY_META,
    KEY_CAPSLOCK,
    KEY_NUMLOCK,
    KEY_SCROLLLOCK
  ]

func _get_mouse_button_name(button_index: int) -> String:
  match button_index:
    MOUSE_BUTTON_LEFT:
      return "Left Mouse"
    MOUSE_BUTTON_RIGHT:
      return "Right Mouse"
    MOUSE_BUTTON_MIDDLE:
      return "Middle Mouse"
    MOUSE_BUTTON_WHEEL_UP:
      return "Mouse Wheel Up"
    MOUSE_BUTTON_WHEEL_DOWN:
      return "Mouse Wheel Down"
    MOUSE_BUTTON_WHEEL_LEFT:
      return "Mouse Wheel Left"
    MOUSE_BUTTON_WHEEL_RIGHT:
      return "Mouse Wheel Right"
    MOUSE_BUTTON_XBUTTON1:
      return "Mouse X1"
    MOUSE_BUTTON_XBUTTON2:
      return "Mouse X2"
    _:
      return "Mouse Button %d" % button_index

# ui_accept only has keyboard bindings. Let A / Cross start capture on a focused row.
func _on_controller_gui_input(event: InputEvent) -> void:
  if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
    key_button.accept_event()
    _on_key_button_pressed()

func _on_key_button_pressed() -> void:
  if is_remapping:
    _stop_capture()
    return
  is_remapping = true
  key_button.text = "Button, stick or trigger (Esc to cancel)" if controller else "Press any key..."
  set_process_input(true)

func _stop_capture() -> void:
  if not is_remapping:
    return
  is_remapping = false
  set_process_input(false)
  set_process(false)
  pending_modifier_event = null
  _update_display()

func _process(delta: float) -> void:
  # Handle timeout for modifier-only key binding
  if is_remapping and pending_modifier_event != null:
    modifier_wait_timer += delta
    # After 0.5 seconds, accept the modifier-only binding
    if modifier_wait_timer >= 0.5:
      _rebind_action(pending_modifier_event)

func _input(event: InputEvent) -> void:
  if not is_remapping:
    return
  if controller:
    if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
      get_viewport().set_input_as_handled()
      _stop_capture()
      return
    if not _matches_device(event):
      return
    # Consume even small motions so the UI can't move focus during capture.
    get_viewport().set_input_as_handled()
    if event is InputEventJoypadButton and event.pressed:
      var button := InputEventJoypadButton.new()
      button.device = -1
      button.button_index = event.button_index
      _rebind_action(button)
    elif event is InputEventJoypadMotion and absf(event.axis_value) >= AXIS_CAPTURE_THRESHOLD:
      var motion := InputEventJoypadMotion.new()
      motion.device = -1
      motion.axis = event.axis
      motion.axis_value = signf(event.axis_value)
      _rebind_action(motion)
    return
  
  if event is InputEventKey and event.pressed:
    # Check if this is a modifier-only key
    if _is_modifier_key(event.physical_keycode):
      # Store the modifier event and start waiting
      pending_modifier_event = event
      modifier_wait_timer = 0.0
      set_process(true)
      return
  if _matches_device(event) and event.pressed:
    get_viewport().set_input_as_handled()
    _rebind_action(event)

func reset_to_defaults() -> void:
  var defaults: Dictionary = ProjectSettings.get_setting("input/" + action_name, {})
  if defaults.is_empty():
    return
  _stop_capture()
  _clear_device_bindings()
  for event in defaults.events:
    if _matches_device(event):
      InputMap.action_add_event(action_name, event)
  _update_display()

func _clear_device_bindings() -> void:
  for previous in InputMap.action_get_events(action_name):
    if _matches_device(previous):
      InputMap.action_erase_event(action_name, previous)

func _rebind_action(event: InputEvent) -> void:
  _clear_device_bindings()
  InputMap.action_add_event(action_name, event)
  _stop_capture()

  MyLogger.info("KeybindButton", "Rebound '%s' to %s" % [action_name, key_button.text])
