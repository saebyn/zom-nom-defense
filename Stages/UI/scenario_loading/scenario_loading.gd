extends ColorRect

const GAME_SCENE := "res://Stages/Game/main/main.tscn"

@onready var status: Label = %Status
@onready var progress: ProgressBar = %Progress
@onready var main_menu_button: Button = %MainMenuButton


func _ready() -> void:
  main_menu_button.pressed.connect(GameManager.return_to_main_menu)
  var scenario_id := ScenarioManager.get_current_scenario_id()
  var metadata := ScenarioManager.get_scenario_metadata(scenario_id)
  status.text = "Loading %s…" % metadata.get("name", "Scenario")

  # Leave a full frame for the loading screen to draw, including on a warm cache.
  await get_tree().process_frame
  await get_tree().process_frame

  var scenario_path: String = metadata.get("scene_path", "")
  var scenario_scene := await _load_scene(scenario_path)
  if not scenario_scene:
    _show_error(scenario_id)
    return
  var game_scene := await _load_scene(GAME_SCENE)
  if not game_scene:
    _show_error(GAME_SCENE)
    return

  var game := game_scene.instantiate()
  if not game:
    _show_error(GAME_SCENE)
    return
  game.scenario_scene = scenario_scene
  var error := get_tree().change_scene_to_node(game)
  if error != OK:
    game.free()
    _show_error(GAME_SCENE)
    return
  GameManager.set_game_state(GameManager.GameState.PLAYING)


func _load_scene(path: String) -> PackedScene:
  if path.is_empty() or ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
    return null
  while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
    await get_tree().process_frame
  # Collect failed requests too so a later attempt can request the path again.
  return ResourceLoader.load_threaded_get(path) as PackedScene


func _show_error(resource_name: String) -> void:
  MyLogger.error("ScenarioLoading", "Failed to load %s" % resource_name)
  status.text = "Couldn’t load this Scenario."
  progress.hide()
  main_menu_button.show()
  main_menu_button.grab_focus()
