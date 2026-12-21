extends GutTest

const SETTINGS_MENU := preload("res://Common/UI/settings_menu/settings_menu.tscn")
const FIRST_RUN_SETUP := preload("res://Stages/UI/first_run_audio_setup/first_run_audio_setup.tscn")

var _previous_ambience: float
var _had_settings_file: bool
var _settings_file_contents: PackedByteArray


func before_each() -> void:
  _previous_ambience = SettingsManager.ambience_volume
  _had_settings_file = FileAccess.file_exists(SettingsManager.SETTINGS_FILE)
  if _had_settings_file:
    _settings_file_contents = FileAccess.get_file_as_bytes(SettingsManager.SETTINGS_FILE)


func after_each() -> void:
  if _had_settings_file:
    var file := FileAccess.open(SettingsManager.SETTINGS_FILE, FileAccess.WRITE)
    file.store_buffer(_settings_file_contents)
  elif FileAccess.file_exists(SettingsManager.SETTINGS_FILE):
    DirAccess.remove_absolute(SettingsManager.SETTINGS_FILE)
  SettingsManager.ambience_volume = _previous_ambience
  SettingsManager.apply_audio_settings()


func _add_screen(scene: PackedScene) -> Control:
  var viewport := SubViewport.new()
  viewport.size = Vector2i(1280, 720)
  add_child_autofree(viewport)
  var screen := scene.instantiate() as Control
  viewport.add_child(screen)
  return screen


func _press_key(viewport: Viewport, key: Key) -> void:
  for pressed in [true, false]:
    var event := InputEventKey.new()
    event.keycode = key
    event.pressed = pressed
    viewport.push_input(event, true)


func test_settings_previews_and_mutes_ambience_until_cancel() -> void:
  var menu := _add_screen(SETTINGS_MENU) as UI_SettingsMenu
  var slider := menu.find_child("AmbienceSlider") as HSlider
  assert_not_null(slider, "The Audio tab must offer an Ambience slider")
  if slider == null:
    return

  SettingsManager.ambience_volume = -6.02
  SettingsManager.apply_audio_settings()
  menu.show_menu()
  menu.tab_container.current_tab = 1
  assert_eq(slider.value, 50.0)
  var bus := AudioServer.get_bus_index(&"Ambience")
  var sfx_bus := AudioServer.get_bus_index(&"Sound Effects")
  var previous_sfx := AudioServer.get_bus_volume_db(sfx_bus)

  slider.value = 25.0
  assert_almost_eq(AudioServer.get_bus_volume_db(bus), -12.04, 0.01)
  var players := menu.find_children("*", "AudioStreamPlayer").filter(
    func(player: AudioStreamPlayer) -> bool: return player.playing
  )
  assert_eq(players.size(), 1, "Adjusting ambience must start a calibration preview")
  if players.size() == 1:
    assert_eq((players[0] as AudioStreamPlayer).bus, &"Ambience")

  slider.value = 0.0
  assert_true(AudioServer.is_bus_mute(bus), "Zero percent must mute ambience")
  assert_eq(AudioServer.get_bus_volume_db(sfx_bus), previous_sfx)

  menu.cancel_button.pressed.emit()
  assert_false(menu.visible)
  assert_false(AudioServer.is_bus_mute(bus))
  assert_almost_eq(AudioServer.get_bus_volume_db(bus), -6.02, 0.01)


func test_settings_apply_saves_ambience_for_the_next_launch() -> void:
  var menu := _add_screen(SETTINGS_MENU) as UI_SettingsMenu
  menu.show_menu()
  menu.tab_container.current_tab = 1
  var slider := menu.find_child("AmbienceSlider") as HSlider
  slider.value = 25.0
  menu.apply_button.pressed.emit()
  assert_false(menu.visible)

  SettingsManager.ambience_volume = 0.0
  SettingsManager.load_settings()
  SettingsManager.apply_audio_settings()
  menu.show_menu()
  assert_eq(slider.value, 25.0)
  var bus := AudioServer.get_bus_index(&"Ambience")
  assert_almost_eq(AudioServer.get_bus_volume_db(bus), -12.04, 0.01)


func test_first_run_unlocks_ambience_and_saves_it_on_continue() -> void:
  if _had_settings_file:
    assert_eq(DirAccess.remove_absolute(SettingsManager.SETTINGS_FILE), OK)
  var previous_master := SettingsManager.master_volume
  SettingsManager.master_volume = SettingsManager.AUDIO_SILENCE_DB
  SettingsManager.ambience_volume = SettingsManager.AUDIO_SILENCE_DB
  SettingsManager.apply_audio_settings()

  var screen := _add_screen(FIRST_RUN_SETUP)
  var slider := screen.get_node_or_null("%AmbienceSlider") as HSlider
  assert_not_null(slider, "First-run setup must offer an Ambience slider")
  if slider != null:
    await wait_process_frames(2)
    var viewport := screen.get_viewport()
    var master := screen.get_node("%MasterSlider") as HSlider
    var sfx := screen.get_node("%SFXSlider") as HSlider
    var continue_button := screen.get_node("%ContinueButton") as Button
    assert_eq(slider.value, 0.0)
    assert_false(slider.editable)
    assert_eq(slider.focus_mode, Control.FOCUS_NONE)
    assert_eq(viewport.gui_get_focus_owner(), master)
    _press_key(viewport, KEY_DOWN)
    assert_eq(viewport.gui_get_focus_owner(), continue_button)

    master.value = 50.0
    assert_true(slider.editable)
    sfx.grab_focus()
    _press_key(viewport, KEY_DOWN)
    assert_eq(viewport.gui_get_focus_owner(), slider)
    slider.value = 25.0
    var bus := AudioServer.get_bus_index(&"Ambience")
    assert_false(AudioServer.is_bus_mute(bus))
    assert_almost_eq(AudioServer.get_bus_volume_db(bus), -12.04, 0.01)
    var preview := screen.find_child("AudioStreamPlayer") as AudioStreamPlayer
    assert_true(preview.playing)
    assert_eq(preview.bus, &"Ambience")
    _press_key(viewport, KEY_DOWN)
    assert_eq(viewport.gui_get_focus_owner(), continue_button)

    # Let Continue reach the real Main Menu without creating or loading a Save Slot.
    var previous_slot := SaveManager.current_save_slot
    var previous_state := GameManager.current_state
    var previous_scenario := ScenarioManager.get_current_scenario_id()
    var previous_wave := ScenarioManager.get_current_wave()
    var was_paused := get_tree().paused
    var wanted_music := AudioManager.want_bg_music
    SaveManager.current_save_slot = SaveManager.DEFAULT_SLOT
    for pressed in [true, false]:
      var confirm := InputEventJoypadButton.new()
      confirm.button_index = JOY_BUTTON_A
      confirm.pressed = pressed
      viewport.push_input(confirm)
    await wait_process_frames(2)
    var config := ConfigFile.new()
    assert_eq(config.load(SettingsManager.SETTINGS_FILE), OK)
    assert_almost_eq(float(config.get_value("audio", "ambience_volume", 0.0)), -12.04, 0.01)

    if get_tree().current_scene is UI_MainMenu:
      get_tree().unload_current_scene()
    SaveManager.current_save_slot = previous_slot
    GameManager.set_game_state(previous_state)
    ScenarioManager.set_current_scenario_id(previous_scenario)
    ScenarioManager.set_current_wave(previous_wave)
    get_tree().paused = was_paused
    AudioManager.want_bg_music = wanted_music
  SettingsManager.master_volume = previous_master
