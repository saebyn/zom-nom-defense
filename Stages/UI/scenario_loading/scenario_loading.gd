extends ColorRect

const IntroPlayer := preload("res://Stages/Game/main/scenario_intro_player.gd")
const MainMenuTips := preload("res://Stages/UI/main_menu/main_menu_tips.gd")
const GAME_SCENE := "res://Stages/Game/main/main.tscn"

var play_intro := true

@onready var status: Label = %Status
@onready var progress: ProgressBar = %Progress
@onready var main_menu_button: Button = %MainMenuButton


func _ready() -> void:
  main_menu_button.pressed.connect(GameManager.return_to_main_menu)
  var scenario_id := ScenarioManager.get_current_scenario_id()
  var metadata := ScenarioManager.get_scenario_metadata(scenario_id)
  %ScenarioTitle.text = metadata.get("name", "Scenario")
  var artwork: TextureRect = %ScenarioArt
  var art_path: String = metadata.get("loading_art_path", "")
  if not art_path.is_empty():
    artwork.texture = load(art_path)
  %Placeholder.visible = artwork.texture == null

  var tip: String
  if scenario_id == ScenarioManager.DEFAULT_SCENARIO_ID and not ScenarioManager.is_scenario_completed(scenario_id):
    tip = MainMenuTips.CLICK_TO_ATTACK
  else:
    tip = MainMenuTips.TIPS.pick_random()
  %Tip.text = "Tip: " + tip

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

  # Transfer this same screen to Main so it covers the first rendered frames,
  # with the same artwork and tip. The tree must no longer own it as current_scene.
  var tree := get_tree()
  var cover := CanvasLayer.new()
  cover.name = "LoadingCover"
  cover.layer = 100
  cover.process_mode = Node.PROCESS_MODE_ALWAYS
  game.add_child(cover)
  tree.current_scene = null
  reparent(cover, false)
  var error := tree.change_scene_to_node(game)
  if error != OK:
    reparent(tree.root, false)
    tree.current_scene = self
    game.free()
    _show_error(GAME_SCENE)
    return

  tree.paused = true
  status.text = "Preparing paths…"
  if not await game.startup_finished:
    _show_error(scenario_id)
    return

  var intro: Resource_ScenarioCameraIntro = metadata.get("camera_intro")
  var player: IntroPlayer
  if play_intro and intro:
    game.ui.hide()
    player = IntroPlayer.new()
    cover.add_child(player)
    player.prepare(game.camera_controller, intro)

  # Headless runs never present a frame.
  if DisplayServer.get_name() == "headless":
    await tree.process_frame
  else:
    await RenderingServer.frame_post_draw
  if not is_inside_tree() or tree.current_scene != game:
    return
  cover.hide()
  if player:
    player.play()
    await player.finished
    if not is_inside_tree() or tree.current_scene != game:
      return
    game.ui.show()
  cover.queue_free()
  tree.paused = false
  GameManager.set_game_state(GameManager.GameState.PLAYING)
  ScenarioManager.notify_scenario_started()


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
