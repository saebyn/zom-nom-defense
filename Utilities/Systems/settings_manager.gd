extends Node

## SettingsManager - Manages game settings and persistence
##
## Handles video, audio, and input settings with automatic save/load functionality

signal video_settings_changed()
signal audio_settings_changed()

const SETTINGS_FILE = "user://settings.cfg"
const AUDIO_SILENCE_DB := -80.0

# Video settings
var fullscreen: bool = false
var vsync_enabled: bool = true
var resolution_index: int = 2 # Default to 1920x1080
var ui_scale_index: int = 1 # Default to 100%

# Audio settings (in dB, range -80 to 0)
# Default master volume is -6.02 dB (50% volume)
var master_volume: float = -6.02
var music_volume: float = 0.0
var sfx_volume: float = 0.0
var ambience_volume: float = 0.0
var music_pause: bool = false

# Twitch settings
var twitch_enabled: bool = false
var twitch_welcome_message: String = ""
var viewer_names_enabled: bool = true

# Gameplay settings
var tutorial_enabled: bool = true

# Available resolutions
const RESOLUTIONS: Array[Vector2i] = [
  Vector2i(1280, 720),
  Vector2i(1600, 900),
  Vector2i(1920, 1080),
  Vector2i(2560, 1440),
  Vector2i(3840, 2160)
]

# Available UI scale multipliers (index 1 = 100% default)
const UI_SCALES: Array[float] = [0.75, 1.0, 1.25, 1.5, 2.0]

func _ready() -> void:
  if needs_first_run_audio_setup():
    master_volume = AUDIO_SILENCE_DB
    music_volume = AUDIO_SILENCE_DB
    sfx_volume = AUDIO_SILENCE_DB
    ambience_volume = AUDIO_SILENCE_DB
  else:
    load_settings()
  apply_audio_settings()
  apply_video_settings()
  MyLogger.info("SettingsManager", "Settings Manager initialized")


func needs_first_run_audio_setup() -> bool:
  return not FileAccess.file_exists(SETTINGS_FILE)


## Load settings from file
func load_settings() -> void:
  var config = ConfigFile.new()
  var err = config.load(SETTINGS_FILE)
  
  if err != OK:
    MyLogger.warn("SettingsManager", "Could not load settings (%d), using defaults" % err)
    return
  
  # Load video settings
  fullscreen = config.get_value("video", "fullscreen", fullscreen)
  vsync_enabled = config.get_value("video", "vsync_enabled", vsync_enabled)
  resolution_index = config.get_value("video", "resolution_index", resolution_index)
  ui_scale_index = config.get_value("video", "ui_scale_index", ui_scale_index)
  if UI_SCALES.is_empty():
    ui_scale_index = 1
  else:
    ui_scale_index = clampi(ui_scale_index, 0, UI_SCALES.size() - 1)
  
  # Load audio settings
  master_volume = config.get_value("audio", "master_volume", master_volume)
  music_volume = config.get_value("audio", "music_volume", music_volume)
  sfx_volume = config.get_value("audio", "sfx_volume", sfx_volume)
  ambience_volume = config.get_value("audio", "ambience_volume", ambience_volume)
  music_pause = config.get_value("audio", "music_pause", music_pause)

  # Twitch settings
  twitch_enabled = config.get_value("twitch", "enabled", twitch_enabled)
  twitch_welcome_message = config.get_value("twitch", "welcome_message", twitch_welcome_message)
  viewer_names_enabled = config.get_value("twitch", "viewer_names_enabled", viewer_names_enabled)
  
  # Load keybind settings
  _load_keybinds(config)

  # Load gameplay settings
  tutorial_enabled = config.get_value("gameplay", "tutorial_enabled", tutorial_enabled)
  
  MyLogger.info("SettingsManager", "Settings loaded from file")

## Save settings to file
func save_settings() -> Error:
  var config = ConfigFile.new()
  
  # Save video settings
  config.set_value("video", "fullscreen", fullscreen)
  config.set_value("video", "vsync_enabled", vsync_enabled)
  config.set_value("video", "resolution_index", resolution_index)
  config.set_value("video", "ui_scale_index", ui_scale_index)
  
  # Save audio settings
  config.set_value("audio", "master_volume", master_volume)
  config.set_value("audio", "music_volume", music_volume)
  config.set_value("audio", "sfx_volume", sfx_volume)
  config.set_value("audio", "ambience_volume", ambience_volume)
  config.set_value("audio", "music_pause", music_pause)

  # Save Twitch settings
  config.set_value("twitch", "enabled", twitch_enabled)
  config.set_value("twitch", "welcome_message", twitch_welcome_message)
  config.set_value("twitch", "viewer_names_enabled", viewer_names_enabled)
  
  # Save keybind settings
  _save_keybinds(config)
  
  # Save gameplay settings
  config.set_value("gameplay", "tutorial_enabled", tutorial_enabled)
  
  var err = config.save(SETTINGS_FILE)
  if err != OK:
    MyLogger.error("SettingsManager", "Failed to save settings: %d" % err)
  else:
    MyLogger.info("SettingsManager", "Settings saved to file")
  return err

## Apply all current settings
func apply_settings() -> void:
  apply_video_settings()
  apply_audio_settings()

## Apply video settings
func apply_video_settings() -> void:
  var window = get_tree().root
  
  # Apply vsync
  if vsync_enabled:
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
  else:
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

  # Skip window size/position changes when running in the editor's embedded window
  # The editor manages the embedded window size, and changing it causes layout issues
  if Engine.is_embedded_in_editor():
    MyLogger.debug("SettingsManager", "Running in editor - skipping window size/position changes")
  else:
    # Apply fullscreen
    if fullscreen:
      window.mode = Window.MODE_FULLSCREEN
    else:
      window.mode = Window.MODE_WINDOWED

    
    # Apply resolution (only for windowed mode)
    if not fullscreen and resolution_index >= 0 and resolution_index < RESOLUTIONS.size():
      var res = RESOLUTIONS[resolution_index]
      window.size = res
      # Center window
      var screen_size = DisplayServer.screen_get_size()
      var window_size = window.size
      window.position = (screen_size - window_size) / 2

    MyLogger.debug("SettingsManager", "Video settings applied")

  # Apply UI scale to the root window's content_scale_factor.
  # This is done outside the editor-embedded check because UI scale should be
  # applied in all contexts, whereas window size/position changes are skipped
  # when running inside the Godot editor's embedded player.
  if ui_scale_index >= 0 and ui_scale_index < UI_SCALES.size():
    get_tree().root.content_scale_factor = UI_SCALES[ui_scale_index]

  video_settings_changed.emit()


## Apply audio settings
func apply_audio_settings() -> void:
  _apply_bus_volume(&"Master", master_volume)
  _apply_bus_volume(&"Music", music_volume)
  _apply_bus_volume(&"Sound Effects", sfx_volume)
  _apply_bus_volume(&"Ambience", ambience_volume)

  audio_settings_changed.emit()
  MyLogger.debug("SettingsManager", "Audio settings applied")


func _apply_bus_volume(bus: StringName, volume: float) -> void:
  var index := AudioServer.get_bus_index(bus)
  AudioServer.set_bus_volume_db(index, volume)
  # The saved floor stays finite, but 0% must be completely silent.
  AudioServer.set_bus_mute(index, volume <= AUDIO_SILENCE_DB)


## Get resolution string for display
func get_resolution_string(index: int) -> String:
  if index >= 0 and index < RESOLUTIONS.size():
    var res = RESOLUTIONS[index]
    return "%dx%d" % [res.x, res.y]
  return "Unknown"

## Get UI scale string for display
func get_ui_scale_string(index: int) -> String:
  if index >= 0 and index < UI_SCALES.size():
    return "%d%%" % [int(UI_SCALES[index] * 100)]
  return "Unknown"

## Save keybind settings into an existing ConfigFile object
func _save_keybinds(config: ConfigFile) -> void:
  # get_actions() is called once per save; this is acceptable since save_settings()
  # is only invoked on explicit user action (Apply button, video confirmation, etc.)
  var actions = InputMap.get_actions()
  for action in actions:
    if action.begins_with("ui_") or action.begins_with("spatial_editor"):
      continue
    var events = InputMap.action_get_events(action)
    if events.size() == 0:
      continue
    var bindings: Array = []
    for event in events:
      var binding: Dictionary
      if event is InputEventKey:
        binding = {"type": "key", "physical_keycode": event.physical_keycode}
      elif event is InputEventMouseButton:
        binding = {"type": "mouse", "button_index": int(event.button_index)}
      elif event is InputEventJoypadButton:
        bindings.append({"type": "joy_button", "button_index": int(event.button_index), "device": event.device})
        continue
      elif event is InputEventJoypadMotion:
        bindings.append({"type": "joy_axis", "axis": int(event.axis), "axis_value": event.axis_value, "device": event.device})
        continue
      else:
        continue
      binding.ctrl_pressed = event.ctrl_pressed
      binding.alt_pressed = event.alt_pressed
      binding.shift_pressed = event.shift_pressed
      binding.meta_pressed = event.meta_pressed
      binding.command_or_control_autoremap = event.command_or_control_autoremap
      bindings.append(binding)
    if not bindings.is_empty():
      config.set_value("keybinds", action, bindings)

## Load keybind settings from a ConfigFile object and apply them to InputMap
func _load_keybinds(config: ConfigFile) -> void:
  if not config.has_section("keybinds"):
    return
  for action in config.get_section_keys("keybinds"):
    if not InputMap.has_action(action):
      continue
    var bindings: Array = config.get_value("keybinds", action, [])
    if bindings.is_empty():
      continue
    InputMap.action_erase_events(action)
    for binding_data in bindings:
      var event: InputEventWithModifiers
      if binding_data.get("type") == "key":
        event = InputEventKey.new()
        event.physical_keycode = binding_data.get("physical_keycode", 0)
      elif binding_data.get("type") == "mouse":
        event = InputEventMouseButton.new()
        event.button_index = binding_data.get("button_index", MOUSE_BUTTON_LEFT)
      elif binding_data.get("type") == "joy_button":
        var button := InputEventJoypadButton.new()
        button.button_index = binding_data.button_index
        button.device = binding_data.get("device", -1)
        InputMap.action_add_event(action, button)
        continue
      elif binding_data.get("type") == "joy_axis":
        var motion := InputEventJoypadMotion.new()
        motion.axis = binding_data.axis
        motion.axis_value = binding_data.axis_value
        motion.device = binding_data.get("device", -1)
        InputMap.action_add_event(action, motion)
        continue
      else:
        continue
      event.ctrl_pressed = binding_data.get("ctrl_pressed", false)
      event.alt_pressed = binding_data.get("alt_pressed", false)
      event.shift_pressed = binding_data.get("shift_pressed", false)
      event.meta_pressed = binding_data.get("meta_pressed", false)
      event.command_or_control_autoremap = binding_data.get("command_or_control_autoremap", false)
      InputMap.action_add_event(action, event)

    # Older settings saved only keyboard and mouse shortcuts for each action.
    if not bindings.any(func(binding): return binding.get("type") in ["joy_button", "joy_axis"]):
      var defaults: Dictionary = ProjectSettings.get_setting("input/" + action, {})
      for default_event in defaults.get("events", []):
        if default_event is InputEventJoypadButton or default_event is InputEventJoypadMotion:
          InputMap.action_add_event(action, default_event)
  MyLogger.info("SettingsManager", "Keybinds loaded from file")


func get_keybind(action: String) -> String:
  var first_event = InputMap.action_get_events(action)[0]

  if first_event is InputEventKey:
    var key_event := first_event as InputEventKey
    var output: String = ""

    if key_event.ctrl_pressed:
      output += "Ctrl + "
    elif key_event.alt_pressed:
      output += "Alt + "
    elif key_event.shift_pressed:
      output += "Shift + "
    elif key_event.meta_pressed:
      output += "Meta + "

    output += OS.get_keycode_string(key_event.physical_keycode)

    return output
  else:
    return first_event.as_text()
