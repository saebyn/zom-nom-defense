extends Node

const TIMELINE := "res://Dialogic/Timelines/campfire.dtl"

@onready var spawner: System_EnemySpawner = get_parent().enemy_spawner
var pending_tip := "opening"
var wave_tips := {"Wave4": "mixed", "BossWave": "boss"}
var watching := {"sprinter_zombie": "Survivor1", "tank_zombie": "Survivor2"}


func _ready() -> void:
  spawner.wave_started.connect(_on_wave_started)
  GameManager.game_state_changed.connect(_on_game_state_changed)


func _exit_tree() -> void:
  _stop_tutorial()


func _on_game_state_changed(state: GameManager.GameState) -> void:
  if state in [GameManager.GameState.VICTORY, GameManager.GameState.GAME_OVER]:
    _stop_tutorial()


func _on_wave_started(wave: System_Wave) -> void:
  # Wave3_5 puts the mixed and Boss encounters one past their authored numbers.
  if wave.name in wave_tips:
    pending_tip = wave_tips[wave.name]
    wave_tips.erase(wave.name)


func _process(_delta: float) -> void:
  if not GameManager.is_playing():
    return
  if not SettingsManager.tutorial_enabled:
    pending_tip = ""
    _stop_tutorial()
    return
  if Dialogic.current_timeline:
    return
  # Wave 1 has a preparation delay. Show the tip as soon as the player can build.
  if not pending_tip.is_empty():
    Dialogic.start(TIMELINE, pending_tip)
    pending_tip = ""
    return

  var camera := get_viewport().get_camera_3d()
  if not camera or watching.is_empty():
    return
  for enemy in spawner.current_enemies:
    # The spawner keeps a Zombie until its death animation finishes.
    if enemy.is_dead or enemy.is_queued_for_deletion():
      continue
    if enemy.enemy_type in watching and camera.is_position_in_frustum(enemy.global_position):
      Dialogic.VAR.set_variable("campfire_speaker", _choose_speaker(watching[enemy.enemy_type]))
      watching.erase(enemy.enemy_type)
      Dialogic.start(TIMELINE, enemy.enemy_type)
      return


func _choose_speaker(preferred: String) -> String:
  var fallback := "Survivor2" if preferred == "Survivor1" else "Survivor1"
  for id in [preferred, fallback]:
    var speaker := get_parent().get_node_or_null(id)
    if speaker and not speaker.is_queued_for_deletion():
      var variable := "intro_survivor_name" if id == "Survivor1" else "campfire_survivor_name"
      Dialogic.VAR.set_variable(variable, speaker.survivor_name)
      return id
  return ""


func _stop_tutorial() -> void:
  if Dialogic.current_timeline and Dialogic.current_timeline.resource_path == TIMELINE:
    Dialogic.end_timeline(true)
