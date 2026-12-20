extends HBoxContainer
class_name UI_KeybindButton

## Keybind Button - Displays and allows rebinding of input actions

@onready var action_label: Label = $ActionLabel
@onready var key_button: Button = $KeyButton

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
  set_process(false) # Disable process by default

func _update_display() -> void:
  if not action_label or not key_button:
    return
  
  # Format action name for display
  var display_name = action_name.replace("_", " ").capitalize()
  action_label.text = display_name
  
  # Get current key binding
  var events := InputMap.action_get_events(action_name)
  key_button.text = "Unbound" if events.is_empty() else _format_binding(events[0])

func _format_binding(event: InputEvent) -> String:
  if not (event is InputEventKey or event is InputEventMouseButton):
    return "Unbound"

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

func _on_key_button_pressed() -> void:
  if not is_remapping:
    is_remapping = true
    key_button.text = "Press any key..."
    set_process_input(true)
    set_process(true)
    modifier_wait_timer = 0.0
    pending_modifier_event = null

func _process(delta: float) -> void:
  # Handle timeout for modifier-only key binding
  if is_remapping and pending_modifier_event != null:
    modifier_wait_timer += delta
    # After 0.5 seconds, accept the modifier-only binding
    if modifier_wait_timer >= 0.5:
      _rebind_action(pending_modifier_event)
      is_remapping = false
      set_process_input(false)
      set_process(false)
      pending_modifier_event = null

func _input(event: InputEvent) -> void:
  if not is_remapping:
    return
  
  if event is InputEventKey and event.pressed:
    # Check if this is a modifier-only key
    if _is_modifier_key(event.physical_keycode):
      # Store the modifier event and start waiting
      pending_modifier_event = event
      modifier_wait_timer = 0.0
      return
    
    # If we had a pending modifier and now got a real key, use the combination
    pending_modifier_event = null
    modifier_wait_timer = 0.0
    
    # Rebind the action to keyboard key (with or without modifiers)
    _rebind_action(event)
    is_remapping = false
    set_process_input(false)
    set_process(false)
    get_viewport().set_input_as_handled()
  elif event is InputEventMouseButton and event.pressed:
    # Clear any pending modifier
    pending_modifier_event = null
    modifier_wait_timer = 0.0
    
    # Rebind the action to mouse button
    _rebind_action(event)
    is_remapping = false
    set_process_input(false)
    set_process(false)
    get_viewport().set_input_as_handled()

func _rebind_action(event: InputEvent) -> void:
  # Clear existing bindings for this action
  InputMap.action_erase_events(action_name)
  
  # Add new binding
  InputMap.action_add_event(action_name, event)
  
  # Update display
  _update_display()
  
  MyLogger.info("KeybindButton", "Rebound '%s' to %s" % [action_name, key_button.text])
