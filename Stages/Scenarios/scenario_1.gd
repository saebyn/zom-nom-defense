extends Stage_Scenario

@onready var car: Node3D = $MuscleCar
@onready var car_animation_player: AnimationPlayer = $MuscleCar/AnimationPlayer
@onready var survivor: Node3D = $Survivor1
@onready var scrap_box_cue: Label3D = $ScrapBoxCue

@export var survivor_fall_y: float = -3.278 ## Relative Y position the survivor will fall to when the car is destroyed
@export var survivor_fall_duration: float = 0.5

## Dialogic timeline path
const TIMELINE := "res://Dialogic/Timelines/scenario_1_tut_welcome.dtl"
const FINAL_WAVE_TIMELINE := "res://Dialogic/Timelines/scenario_1_final_wave.dtl"

var _final_enemy: Node3D


func _ready() -> void:
  super._ready()
  survivor.add_to_group(Component_Targeting.SHELTERED_SURVIVORS)
  $System_EnemySpawner/Wave3.enemy_spawned.connect(_watch_final_enemy)
  # Defer so the full scene tree (including Main and BuildingPlacement) is ready
  call_deferred("_start_intro_dialog")


func _start_intro_dialog() -> void:
  if GameManager.current_state == GameManager.GameState.LOADING_SCENARIO:
    await ScenarioManager.scenario_started
  if Dialogic == null:
    MyLogger.warn("Scenario1", "Dialogic autoload not found — skipping dialog")
    return

  Dialogic.process_mode = Node.PROCESS_MODE_ALWAYS
  Dialogic.signal_event.connect(_on_tutorial_signal)
  survivor.get_node("Marker3D").add_to_group("dialogic_portrait_Survivor1")
  Dialogic.VAR.set_variable("intro_survivor_name", survivor.survivor_name)
  _start_dialog(TIMELINE)


func _start_dialog(timeline: String) -> void:
  var layout: Node = Dialogic.start(timeline)
  if layout:
    layout.process_mode = Node.PROCESS_MODE_ALWAYS


func _on_tutorial_signal(argument: Variant) -> void:
  match argument:
    "show_scrap_boxes":
      scrap_box_cue.show()
    "hide_scrap_boxes":
      scrap_box_cue.hide()


func _watch_final_enemy(enemy: Node3D, _wave: System_Wave) -> void:
  _final_enemy = enemy


func _process(delta: float) -> void:
  super._process(delta)
  if not is_instance_valid(_final_enemy) or not GameManager.is_playing():
    return
  var camera := get_viewport().get_camera_3d()
  if camera and camera.is_position_in_frustum(_final_enemy.global_position):
    _final_enemy = null
    _show_final_wave_dialog()


func _show_final_wave_dialog() -> void:
  scrap_box_cue.hide()
  # The encounter can reach Wave 3 even if the player never researches or builds.
  if Dialogic.current_timeline:
    await Dialogic.end_timeline(true)
  if is_inside_tree() and GameManager.is_playing():
    _start_dialog(FINAL_WAVE_TIMELINE)


func car_damaged(_amount, _hitpoints, _damage_source):
  car_animation_player.play("damage")


func car_destroyed(damage_source: String):
  if not is_instance_valid(car) or car.is_queued_for_deletion():
    return
  MyLogger.info("Scenario1", "Car destroyed by " + damage_source)
  car.queue_free()
  var tween := survivor.create_tween()
  tween.tween_property(
    survivor,
    "position:y",
    survivor_fall_y,
    survivor_fall_duration
  ).as_relative().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
  tween.tween_callback(survivor.remove_from_group.bind(Component_Targeting.SHELTERED_SURVIVORS))
