extends Node

## Lives on the loading cover, which processes while the Scenario is paused.
signal finished

var _intro: Resource_ScenarioCameraIntro
var _rig: Main_CameraController
var _pitch: Node3D
var _focus: Vector3
var _yaw_transform: Transform3D
var _pitch_transform: Transform3D
var _size: float
var _tween: Tween
var _previous_speed := 1.0
var _cosmetic_nodes: Dictionary[Node, int] = {}


## Apply the first pose before the loading screen reveals the Scene.
func prepare(rig: Main_CameraController, intro: Resource_ScenarioCameraIntro) -> void:
  _intro = intro
  _rig = rig
  _pitch = rig.camera.get_parent()
  _focus = rig.global_position
  _yaw_transform = rig.yaw_pivot.transform
  _pitch_transform = _pitch.transform
  _size = rig.camera.size
  _apply_pose(0.0)

  # A previous Scenario may have ended at 4x. Play ambient effects at normal speed.
  _previous_speed = Engine.time_scale
  Engine.time_scale = 1.0
  # Let the fire and idle animations run without waking combat or the Wave clock.
  for node in get_tree().get_nodes_in_group("scenario_intro_effects"):
    _cosmetic_nodes[node] = node.process_mode
    node.process_mode = Node.PROCESS_MODE_ALWAYS


func play() -> void:
  _tween = create_tween()
  _tween.tween_method(_apply_pose, 0.0, _intro.duration, _intro.duration)
  _tween.finished.connect(_finish)


func _apply_pose(seconds: float) -> void:
  var turn := smoothstep(_intro.rotation.x, _intro.rotation.y, seconds)
  _rig.global_position = _intro.focus_at(seconds, _focus)
  _rig.yaw_pivot.rotation.y = lerp_angle(deg_to_rad(_intro.yaw_degrees), _yaw_transform.basis.get_euler().y, turn)
  _pitch.rotation.x = lerp_angle(deg_to_rad(_intro.pitch_degrees), _pitch_transform.basis.get_euler().x, turn)
  _rig.camera.size = _intro.size_at(seconds, _size)


func _input(event: InputEvent) -> void:
  if not _tween:
    return
  if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel") \
      or event.is_action_pressed("attack_or_collect") or event.is_action_pressed("toggle_in_game_menu"):
    # Release play after input dispatch so this press can't also attack or advance dialogue.
    get_viewport().set_input_as_handled()
    _finish.call_deferred()


func _finish() -> void:
  if not _tween:
    return
  _tween.kill()
  _tween = null
  _rig.global_position = _focus
  _rig.yaw_pivot.transform = _yaw_transform
  _pitch.transform = _pitch_transform
  _rig.camera.size = _size
  _restore_effects()
  finished.emit()


func _exit_tree() -> void:
  # A scene change can interrupt playback before the normal handoff.
  if _intro:
    _restore_effects()


func _restore_effects() -> void:
  Engine.time_scale = _previous_speed
  for node in _cosmetic_nodes:
    if is_instance_valid(node):
      node.process_mode = _cosmetic_nodes[node]
  _intro = null
