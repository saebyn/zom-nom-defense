extends CanvasLayer

## Software pointer: OS cursor warping isn't available on every display driver.
## Send GUI events in viewport coordinates, including press/drag/release.
var _cursor := Control.new()
var _sending := false
var _held := MOUSE_BUTTON_NONE
var _hid_mouse := false
var using_controller := false

func _ready() -> void:
  process_mode = Node.PROCESS_MODE_ALWAYS
  # Keep the platform's keyboard defaults, including keypad Enter.
  for action in ["ui_accept", "ui_cancel"]:
    var event := InputEventJoypadButton.new()
    event.device = -1
    event.button_index = JOY_BUTTON_A if action == "ui_accept" else JOY_BUTTON_B
    if not InputMap.action_has_event(action, event):
      InputMap.action_add_event(action, event)
  layer = 120
  _cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
  _cursor.draw.connect(_draw_pointer)
  add_child(_cursor)
  _cursor.hide()
  Input.joy_connection_changed.connect(_on_connection_changed)

func position_for(viewport: Viewport) -> Vector2:
  if _cursor.visible and viewport == get_viewport():
    return _cursor.position
  return viewport.get_mouse_position()

func _draw_pointer() -> void:
  _cursor.draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 32, Color.BLACK, 5.0, true)
  _cursor.draw_arc(Vector2.ZERO, 9.0, 0.0, TAU, 32, Color.WHITE, 2.5, true)
  _cursor.draw_circle(Vector2.ZERO, 3.0, Color.BLACK)
  _cursor.draw_circle(Vector2.ZERO, 2.0, Color.WHITE)

func _process(delta: float) -> void:
  var direction := Input.get_vector("pointer_left", "pointer_right", "pointer_up", "pointer_down")
  if direction.is_zero_approx():
    return
  using_controller = true
  var viewport := get_viewport()
  var size := viewport.get_visible_rect().size
  if not _cursor.visible:
    _cursor.position = viewport.get_mouse_position()
    if _cursor.position == Vector2.ZERO or not viewport.get_visible_rect().has_point(_cursor.position):
      _cursor.position = size / 2.0
    _cursor.show()
    _hid_mouse = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
    if _hid_mouse:
      Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
  var previous := _cursor.position
  # Preserve precision near the deadzone and move at the same speed at 1x and 4x.
  var seconds := minf(delta / maxf(Engine.time_scale, 0.001), 0.05)
  var offset := direction * direction.length() * size.y * seconds
  _cursor.position = (previous + offset).clamp(Vector2.ZERO, size - Vector2.ONE)
  var motion := InputEventMouseMotion.new()
  motion.relative = _cursor.position - previous
  if _held == MOUSE_BUTTON_LEFT:
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
  _send(motion)

func _input(event: InputEvent) -> void:
  if _sending:
    return
  if event is InputEventMouse or event is InputEventKey:
    using_controller = false
    _release_pointer()
    return
  if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.4):
    using_controller = true
    if GameManager.is_playing() and not Dialogic.Text.is_textbox_visible():
      # Don't activate the last HUD button clicked by the mouse.
      get_viewport().gui_release_focus()
    elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") \
        or event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
      _release_pointer()
  if not _cursor.visible or not event is InputEventJoypadButton:
    return
  var button := MOUSE_BUTTON_NONE
  if event.button_index == JOY_BUTTON_A:
    button = MOUSE_BUTTON_LEFT
  elif event.button_index == JOY_BUTTON_X:
    button = MOUSE_BUTTON_RIGHT
  else:
    return
  if event.pressed:
    # A nested push_input can consume the press before gameplay's _unhandled_input.
    # Only refresh hover here when a menu can open under the stationary pointer.
    if not GameManager.is_playing():
      _send(InputEventMouseMotion.new())
    var hovered := get_viewport().gui_get_hovered_control()
    if not hovered or hovered is MainUI or _held != MOUSE_BUTTON_NONE:
      return
    _held = button
  elif button == _held:
    _held = MOUSE_BUTTON_NONE
  else:
    return
  _click(button, event.pressed)
  get_viewport().set_input_as_handled()

func _click(button: MouseButton, pressed: bool, canceled := false) -> void:
  var event := InputEventMouseButton.new()
  event.button_index = button
  event.pressed = pressed
  event.canceled = canceled
  _send(event)

func _send(event: InputEventMouse) -> void:
  event.position = _cursor.position
  event.global_position = event.position
  _sending = true
  get_viewport().push_input(event, true)
  _sending = false

func _release_pointer() -> void:
  if _held != MOUSE_BUTTON_NONE:
    _click(_held, false, true)
    _held = MOUSE_BUTTON_NONE
  _cursor.hide()
  if _hid_mouse and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
  _hid_mouse = false

func _on_connection_changed(_device: int, connected: bool) -> void:
  if not connected:
    using_controller = false
    _release_pointer()
