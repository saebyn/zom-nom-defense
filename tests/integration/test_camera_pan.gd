extends GutTest

const MAIN_SCENE := preload("res://Stages/Game/main/main.tscn")

var viewport: SubViewport
var rig: Main_CameraController


func before_each() -> void:
  viewport = add_child_autofree(SubViewport.new())
  viewport.size = Vector2i(1920, 1080)
  # Use the gameplay camera's actual projection and pivots without starting a Scenario.
  var main := MAIN_SCENE.instantiate()
  rig = main.get_node("CameraRig")
  main.remove_child(rig)
  main.free()
  viewport.add_child(rig)
  rig.input_enabled = true
  rig.enable_edge_scroll = false
  rig.set_process(false)


func test_keyboard_pan_keeps_starting_screen_speed_at_each_zoom() -> void:
  Input.action_press("camera_move_right")
  _assert_right_pan_speed(rig.camera_move_speed)
  Input.action_release("camera_move_right")


func test_edge_scroll_keeps_starting_screen_speed_at_each_zoom() -> void:
  rig.enable_edge_scroll = true
  var motion := InputEventMouseMotion.new()
  motion.position = Vector2(viewport.size.x - 1, viewport.size.y * 0.5)
  viewport.push_input(motion, true)
  _assert_right_pan_speed(rig.edge_scroll_speed)


func _assert_right_pan_speed(speed: float) -> void:
  var step := 1.0 / 60.0
  var expected_pixels := speed * step * viewport.size.y / rig.camera.size
  for zoom: float in [rig.camera.size, rig.camera_min_size, rig.camera_max_size]:
    rig.camera.size = zoom
    var marker := rig.global_position
    var before := rig.camera.unproject_position(marker)
    rig._process(step)
    var offset := rig.camera.unproject_position(marker) - before
    assert_almost_eq(offset, Vector2.LEFT * expected_pixels, Vector2.ONE * 0.01)


func test_middle_drag_keeps_ground_under_cursor_at_each_zoom_and_rotation() -> void:
  var grab := InputEventMouseButton.new()
  grab.button_index = MOUSE_BUTTON_MIDDLE
  var drag := InputEventMouseMotion.new()
  drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
  drag.relative = Vector2(8, -4)
  var starting_yaw := rig.yaw_pivot.rotation.y
  for zoom: float in [rig.camera.size, rig.camera_min_size, rig.camera_max_size]:
    rig.camera.size = zoom
    for quarter_turn in 4:
      rig.yaw_pivot.rotation.y = starting_yaw + quarter_turn * PI / 2.0
      var marker := rig.global_position
      grab.position = rig.camera.unproject_position(marker)
      grab.pressed = true
      grab.button_mask = MOUSE_BUTTON_MASK_MIDDLE
      viewport.push_input(grab, true)
      drag.position = grab.position + drag.relative
      viewport.push_input(drag, true)
      assert_almost_eq(rig.camera.unproject_position(marker), drag.position, Vector2.ONE * 0.01)
      assert_eq(rig.global_position.y, marker.y)
      grab.position = drag.position
      grab.pressed = false
      grab.button_mask = 0
      viewport.push_input(grab, true)
