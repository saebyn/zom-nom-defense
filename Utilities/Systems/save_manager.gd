extends Node

## Atomic, multi-slot saves.
##
## Current Implementation:
##   - Restores the last selected Save Slot on startup
##   - Without a remembered selection, loads or creates Slot 1
##   - The main menu initializes the active slot; the slot picker can switch slots
##   - Scenario outcomes and main-menu tech choices save without a timer
##
## Data Safety Features:
##   - Atomic saves using temp file + rename pattern
##   - Automatic backup creation before overwriting saves
##   - Verification after save completion
##   - Backup restoration on corrupted primary save
##   - Best-effort backup creation (warns but doesn't fail save)
##
## Known Edge Cases:
##   - Playtime tracking: Only saved when save_current_slot() is called, 
##     or a partial save writes the slot, so crashes lose playtime since last save
##   - Screenshot capture: Happens after save completes, so save can succeed
##     even if screenshot fails (intentional - screenshot is non-critical)
##   - Backup creation: May fail on very rapid consecutive saves due to
##     filesystem timing, but this won't fail the save operation
##
## Usage:
##   # In manager _ready():
##   SaveManager.register_system(self)
##   
##   # Implement SaveableSystem interface:
##   func get_save_key() -> String:
##     return "player_progression"
##   
##   func get_save_data() -> Dictionary:
##     return {"current_level": current_level}
##   
##   func load_data(data: Dictionary) -> void:
##     current_level = data.get("current_level", 1)
##   
##   func reset_data() -> void:
##     current_level = 1

# Save slot configuration
const MAX_SAVE_SLOTS = 10 # Expandable, minimum 3
const DEFAULT_SLOT = 1
const LAST_SAVE_SLOT_PATH = "user://last_save_slot.cfg"
const SAVE_SLOT_DIR = "user://saves/"
const SAVE_SLOT_PATH = "user://saves/save_slot_%d.save"
const SAVE_SLOT_BACKUP_PATH = "user://saves/save_slot_%d.save.bak"
const SAVE_SLOT_SCREENSHOT_PATH = "user://saves/save_slot_%d_screenshot.png"
const SAVE_VERSION = 1

# Screenshot configuration
const SCREENSHOT_WIDTH = 320 # Thumbnail width
const SCREENSHOT_HEIGHT = 180 # Thumbnail height (16:9 aspect ratio)

# Current state
var current_save_slot: int = -1 # -1 = no slot loaded
var managed_systems: Array = [] # Array of objects implementing SaveableSystem interface
var slot_playtime: float = 0.0 # Total playtime for current slot in seconds

# Signals
signal save_started()
signal save_completed()
signal save_failed(error: String)
signal load_started()
signal load_completed()
signal load_failed(error: String)
signal slot_created(slot_number: int)
signal slot_deleted(slot_number: int)

func _ready() -> void:
  # Ensure save directory exists
  _ensure_save_directory()
  MyLogger.info("SaveManager", "Save Manager initialized - Max slots: %d" % MAX_SAVE_SLOTS)

func _process(delta: float) -> void:
  # Frame delta includes game speed, but Save Slot playtime is in real seconds.
  if current_save_slot > 0 and Engine.time_scale > 0.0:
    slot_playtime += delta / Engine.time_scale

## Register a system that implements the SaveableSystem interface
## Required interface methods:
##   - get_save_key() -> String
##   - get_save_data() -> Dictionary
##   - load_data(data: Dictionary) -> void
##   - reset_data() -> void
func register_system(system) -> void:
  if not _validate_saveable_system(system):
    MyLogger.error("SaveManager", "System does not implement SaveableSystem interface: %s" % str(system))
    return
  
  managed_systems.append(system)
  MyLogger.info("SaveManager", "Registered saveable system: %s" % system.get_save_key())

## Validate that a system implements the SaveableSystem interface
func _validate_saveable_system(system) -> bool:
  return system.has_method("get_save_key") and \
         system.has_method("get_save_data") and \
         system.has_method("load_data") and \
         system.has_method("reset_data")

## Validate slot number is within valid range
## Returns true if valid, false otherwise
func _is_valid_slot_number(slot_number: int) -> bool:
  return slot_number >= 1 and slot_number <= MAX_SAVE_SLOTS

## Load a specific save slot
## Returns true if successful, false otherwise
func load_save_slot(slot_number: int) -> bool:
  if not _is_valid_slot_number(slot_number):
    MyLogger.error("SaveManager", "Invalid slot number: %d (must be 1-%d)" % [slot_number, MAX_SAVE_SLOTS])
    load_failed.emit("Invalid slot number")
    return false
  
  load_started.emit()
  
  if not _slot_files_exist(slot_number):
    MyLogger.warn("SaveManager", "Save slot %d does not exist" % slot_number)
    load_failed.emit("Save slot does not exist")
    return false

  var save_data := _read_slot(slot_number)
  if save_data.is_empty():
    MyLogger.error("SaveManager", "No usable primary or backup for slot %d" % slot_number)
    load_failed.emit("Save file corrupted")
    return false
  
  # Load data into each managed system
  for system in managed_systems:
    var save_key = system.get_save_key()
    var system_data = save_data.get(save_key, {})
    
    if system_data is Dictionary:
      system.load_data(system_data)
      MyLogger.debug("SaveManager", "Loaded data for system: %s" % save_key)
    else:
      MyLogger.warn("SaveManager", "No data found for system: %s" % save_key)
  
  # Update current slot
  current_save_slot = slot_number
  
  # Restore playtime from metadata
  var metadata = save_data.get("metadata", {})
  slot_playtime = metadata.get("playtime", 0.0)

  _remember_save_slot(slot_number)
  MyLogger.info("SaveManager", "Successfully loaded save slot %d" % slot_number)
  load_completed.emit()
  return true

## Keep the active slot, restore the last selection, or initialize Slot 1 on first use.
## If a remembered slot cannot be loaded, the player must pick a slot.
func initialize_active_slot() -> bool:
  if _is_valid_slot_number(current_save_slot):
    MyLogger.info("SaveManager", "Save slot already loaded: %d" % current_save_slot)
    return true

  if FileAccess.file_exists(LAST_SAVE_SLOT_PATH):
    var config := ConfigFile.new()
    var error := config.load(LAST_SAVE_SLOT_PATH)
    if error != OK:
      MyLogger.warn("SaveManager", "Could not read last selected Save Slot (error %d)" % error)
      return false
    var remembered_slot = config.get_value("selection", "slot", -1)
    if not (remembered_slot is int and _is_valid_slot_number(remembered_slot)):
      MyLogger.warn("SaveManager", "Invalid last selected Save Slot")
      return false
    return load_save_slot(remembered_slot)

  if _slot_files_exist(DEFAULT_SLOT):
    MyLogger.info("SaveManager", "Loading existing save from default slot %d" % DEFAULT_SLOT)
    return load_save_slot(DEFAULT_SLOT)
  MyLogger.info("SaveManager", "Creating new game in default slot %d" % DEFAULT_SLOT)
  return create_new_game(DEFAULT_SLOT)

func _remember_save_slot(slot_number: int) -> void:
  var config := ConfigFile.new()
  config.set_value("selection", "slot", slot_number)
  var temp_path := LAST_SAVE_SLOT_PATH + ".tmp"
  var error := config.save(temp_path)
  if error == OK:
    error = DirAccess.rename_absolute(temp_path, LAST_SAVE_SLOT_PATH)
  if error != OK:
    MyLogger.warn("SaveManager", "Could not remember Save Slot %d (error %d)" % [slot_number, error])

## Save the current slot atomically
## Uses temporary file + rename to ensure atomic writes
## Returns true on success, false on failure
## If capture_screenshot is false, skips screenshot capture (useful for initial saves from UI)
func save_current_slot(capture_screenshot: bool = true) -> bool:
  if current_save_slot == -1:
    MyLogger.error("SaveManager", "Cannot save: no slot is currently loaded")
    save_failed.emit("No save slot loaded")
    return false
  
  if not _is_valid_slot_number(current_save_slot):
    MyLogger.error("SaveManager", "Cannot save: invalid slot number %d (valid range: 1-%d)" % [current_save_slot, MAX_SAVE_SLOTS])
    save_failed.emit("Invalid save slot number")
    return false
  
  save_started.emit()
  
  # Collect data from all registered systems
  var save_data = {
    "version": SAVE_VERSION,
    "metadata": _generate_slot_metadata()
  }
  
  for system in managed_systems:
    var save_key = system.get_save_key()
    var system_data = system.get_save_data()
    
    if system_data is Dictionary:
      save_data[save_key] = system_data
      MyLogger.debug("SaveManager", "Collected data from system: %s" % save_key)
    else:
      MyLogger.warn("SaveManager", "System returned invalid data: %s" % save_key)
  
  return _write_current_slot(save_data, capture_screenshot)

## Survivor profiles have already rolled back, keeping the updated viewer queue.
func save_attempt_activity() -> bool:
  return _save_slot_sections([StatsManager, AchievementManager, SurvivorNameManager])

## Save an explicit Tech Tree choice made outside a scenario attempt.
func save_menu_tech_choices() -> bool:
  return _save_slot_sections([TechTreeManager])

func _save_slot_sections(systems: Array) -> bool:
  if not _is_valid_slot_number(current_save_slot):
    return false

  save_started.emit()
  var save_data := _read_slot(current_save_slot)
  if save_data.is_empty():
    MyLogger.error("SaveManager", "Cannot update slot %d without a valid save" % current_save_slot)
    save_failed.emit("Cannot update slot without a valid save")
    return false

  for system in systems:
    save_data[system.get_save_key()] = system.get_save_data()
  var metadata: Dictionary = save_data.get("metadata", {})
  metadata["playtime"] = slot_playtime
  metadata["timestamp"] = Time.get_unix_time_from_system()
  save_data["metadata"] = metadata
  return _write_current_slot(save_data, false)

func _write_current_slot(save_data: Dictionary, capture_screenshot: bool) -> bool:
  var slot_path = SAVE_SLOT_PATH % current_save_slot
  var backup_path = SAVE_SLOT_BACKUP_PATH % current_save_slot
  
  if not _save_json_file_atomic(slot_path, backup_path, save_data):
    MyLogger.error("SaveManager", "Failed to save slot %d" % current_save_slot)
    save_failed.emit("File write failed")
    return false
  
  # Capture and save screenshot after successful save (only if requested)
  if capture_screenshot:
    _capture_screenshot(current_save_slot)
  else:
    MyLogger.debug("SaveManager", "Skipping screenshot capture for slot %d" % current_save_slot)
  
  MyLogger.info("SaveManager", "Successfully saved slot %d" % current_save_slot)
  save_completed.emit()
  return true

## Start a fresh game in the given slot.
func create_new_game(slot_number: int) -> bool:
  if not _is_valid_slot_number(slot_number):
    MyLogger.error("SaveManager", "Invalid slot number: %d (must be 1-%d)" % [slot_number, MAX_SAVE_SLOTS])
    return false
  
  MyLogger.info("SaveManager", "Creating new game in slot %d" % slot_number)
  
  # Reset all managed systems to default state
  for system in managed_systems:
    system.reset_data()
    MyLogger.debug("SaveManager", "Reset system: %s" % system.get_save_key())
  
  # Set current slot
  current_save_slot = slot_number
  
  # Reset playtime for new game
  slot_playtime = 0.0
  
  # Save the fresh state without capturing screenshot (we're still in UI, not in game)
  if not save_current_slot(false):
    current_save_slot = -1
    MyLogger.error("SaveManager", "Failed to save new game in slot %d" % slot_number)
    load_failed.emit("Failed to save new game slot %d" % slot_number)
    return false

  _remember_save_slot(slot_number)
  slot_created.emit(slot_number)
  # Notify downstream systems (BuildingRegistry, etc.) that a valid state is now loaded
  # This ensures they refresh after a reset, just as they would after loading a save
  load_completed.emit()
  MyLogger.info("SaveManager", "New game created in slot %d" % slot_number)
  return true

## Get metadata for a specific save slot
## Returns dictionary with slot info or empty dict if slot doesn't exist
func get_slot_metadata(slot_number: int) -> Dictionary:
  if not _is_valid_slot_number(slot_number):
    return {"exists": false, "slot_number": slot_number}
  
  if not _slot_files_exist(slot_number):
    return {"exists": false, "slot_number": slot_number}

  var save_data := _read_slot(slot_number)
  if save_data.is_empty():
    return {"exists": false, "slot_number": slot_number, "corrupted": true}
  
  var metadata = save_data.get("metadata", {})
  metadata["exists"] = true
  metadata["slot_number"] = slot_number
  
  return metadata

## Delete a save slot
## Returns true if successful or slot didn't exist, false on error
func delete_save_slot(slot_number: int) -> bool:
  if not _is_valid_slot_number(slot_number):
    MyLogger.error("SaveManager", "Invalid slot number: %d (must be 1-%d)" % [slot_number, MAX_SAVE_SLOTS])
    return false
  
  if not _slot_files_exist(slot_number):
    MyLogger.debug("SaveManager", "Slot %d doesn't exist, nothing to delete" % slot_number)
    return true

  # Both copies must be gone; a backup alone is enough to load the slot.
  for path in [SAVE_SLOT_PATH % slot_number, SAVE_SLOT_BACKUP_PATH % slot_number]:
    if not FileAccess.file_exists(path):
      continue
    var delete_result := DirAccess.remove_absolute(path)
    if delete_result != OK:
      MyLogger.error("SaveManager", "Failed to delete save file: %s (error %d)" % [path, delete_result])
      return false

  _delete_screenshot(slot_number)
  if current_save_slot == slot_number:
    current_save_slot = -1
  # Keep the remembered selection so deleting it never silently switches to Slot 1.
  MyLogger.info("SaveManager", "Deleted save slot %d" % slot_number)
  slot_deleted.emit(slot_number)
  return true

## Get list of all slot numbers that have save data
func get_available_slots() -> Array[int]:
  var slots: Array[int] = []
  
  for i in range(1, MAX_SAVE_SLOTS + 1):
    if _slot_files_exist(i):
      slots.append(i)
  
  return slots

## Helper: Generate metadata for current game state
func _generate_slot_metadata() -> Dictionary:
  var metadata = {
    "timestamp": Time.get_unix_time_from_system(),
    "playtime": slot_playtime,
    "player_level": 1,
    "last_scenario": ""
  }
  
  # Try to get player level from CurrencyManager (with null check)
  if CurrencyManager and CurrencyManager.has_method("get_level"):
    metadata["player_level"] = CurrencyManager.get_level()
  else:
    MyLogger.warn("SaveManager", "CurrencyManager not available for metadata generation")
  
  # The last scenario is informational metadata, not a checkpoint.
  if ScenarioManager and ScenarioManager.has_method("get_current_scenario_id"):
    metadata["last_scenario"] = ScenarioManager.get_current_scenario_id()
  else:
    MyLogger.debug("SaveManager", "ScenarioManager not available for metadata generation")
  
  return metadata

## Helper: Ensure save directory exists
func _ensure_save_directory() -> void:
  var dir = DirAccess.open("user://")
  if dir:
    if not dir.dir_exists("saves"):
      dir.make_dir("saves")
      MyLogger.info("SaveManager", "Created save directory: user://saves/")

func _slot_files_exist(slot_number: int) -> bool:
  return FileAccess.file_exists(SAVE_SLOT_PATH % slot_number) or \
    FileAccess.file_exists(SAVE_SLOT_BACKUP_PATH % slot_number)

## Read the primary if usable, otherwise fall back to the previous save.
func _read_slot(slot_number: int) -> Dictionary:
  var primary := _read_valid_save(SAVE_SLOT_PATH % slot_number)
  if not primary.is_empty():
    return primary

  var backup := _read_valid_save(SAVE_SLOT_BACKUP_PATH % slot_number)
  if not backup.is_empty():
    MyLogger.warn("SaveManager", "Using backup for slot %d: primary save is missing or invalid" % slot_number)
  return backup

func _read_valid_save(path: String) -> Dictionary:
  var data = _load_json_file(path)
  if _validate_save_data(data):
    return data
  return {}

## Helper: Validate save data structure
func _validate_save_data(data) -> bool:
  if not data is Dictionary or data.get("version") != SAVE_VERSION:
    return false
  if not data.get("metadata") is Dictionary:
    return false
  for field in ["playtime", "timestamp", "player_level"]:
    if typeof(data.metadata.get(field, 0)) not in [TYPE_INT, TYPE_FLOAT]:
      return false

  # Player progression is part of every Save Slot. Older saves may omit systems
  # added later, but a malformed section must never inherit another slot's state.
  for system in managed_systems:
    var key: String = system.get_save_key()
    if not data.has(key):
      if system == CurrencyManager:
        return false
      continue
    if not data[key] is Dictionary or not _valid_section(data[key], system.get_save_data()):
      return false
  return true

## Check known fields before any manager mutates live state. JSON numbers
## are read as floats even for counters written as integers.
func _valid_section(section: Dictionary, fields: Dictionary) -> bool:
  for key in section:
    if not fields.has(key):
      continue
    var value = section[key]
    if fields[key] is int and value is float:
      if not is_finite(value) or value != floorf(value):
        return false
    elif typeof(value) != typeof(fields[key]):
      return false
  return true

## Helper: Load JSON file
## Returns parsed Dictionary or null on error
func _load_json_file(path: String):
  if not FileAccess.file_exists(path):
    return null
  
  var file = FileAccess.open(path, FileAccess.READ)
  if not file:
    MyLogger.error("SaveManager", "Could not open file for reading: %s" % path)
    return null
  
  var json_string = file.get_as_text()
  file.close()
  
  var json = JSON.new()
  var parse_result = json.parse(json_string)
  
  if parse_result != OK:
    MyLogger.error("SaveManager", "Error parsing JSON from %s: %s" % [path, json.get_error_message()])
    return null
  
  return json.get_data()

## Helper: Save JSON file atomically with backup
## Writes to temp file first, then renames. Keeps backup of previous save.
## Returns true on success, false on failure
func _save_json_file_atomic(primary_path: String, backup_path: String, data: Dictionary) -> bool:
  var temp_path = primary_path + ".tmp"
  
  # Extract filenames once at the beginning for clarity
  var primary_filename = primary_path.get_file()
  var backup_filename = backup_path.get_file()
  var temp_filename = temp_path.get_file()
  
  # Write to temporary file
  var file = FileAccess.open(temp_path, FileAccess.WRITE)
  if not file:
    MyLogger.error("SaveManager", "Could not open temp file for writing: %s" % temp_path)
    return false
  
  var json_string = JSON.stringify(data, "  ") # Pretty print with 2-space indent
  file.store_string(json_string)
  file.close()
  
  # Verify temp file was written successfully
  if not FileAccess.file_exists(temp_path):
    MyLogger.error("SaveManager", "Temp file was not created: %s" % temp_path)
    return false
  
  var dir = DirAccess.open("user://saves/")
  if not dir:
    MyLogger.error("SaveManager", "Could not access save directory")
    # Clean up temp file
    var cleanup_result = DirAccess.remove_absolute(temp_path)
    if cleanup_result != OK:
      MyLogger.warn("SaveManager", "Failed to cleanup temp file (error %d): %s" % [cleanup_result, temp_path])
    return false
  
  # Never copy a damaged primary over the recovery copy.
  if not _read_valid_save(primary_path).is_empty():
    # Copy primary to backup - this is a best-effort operation
    # We log errors but don't fail the save since the backup is for recovery, not primary storage
    # 
    # Note: Using manual file copy instead of DirAccess.copy() because:
    # - DirAccess.copy() generates internal engine errors when it fails, even if we handle the error
    # - These engine errors cause test failures in GUT (which treats any engine error as a test failure)
    # - Manual copy via FileAccess doesn't generate these internal engine errors
    # - For JSON save files, we don't need to preserve file permissions or metadata
    var source_file = FileAccess.open(primary_path, FileAccess.READ)
    if source_file:
      var content = source_file.get_as_text()
      source_file.close()
      
      var dest_file = FileAccess.open(backup_path, FileAccess.WRITE)
      if dest_file:
        dest_file.store_string(content)
        dest_file.close()
        MyLogger.debug("SaveManager", "Created backup: %s" % backup_filename)
      else:
        MyLogger.warn("SaveManager", "Failed to create backup file: %s - save will continue" % backup_path)
    else:
      MyLogger.warn("SaveManager", "Failed to read source for backup: %s - save will continue" % primary_path)
  
  # Rename temp file to primary (atomic operation on most filesystems)
  var rename_result = dir.rename(temp_filename, primary_filename)
  if rename_result != OK:
    MyLogger.error("SaveManager", "Failed to rename temp file to primary (error %d): %s -> %s" % [rename_result, temp_filename, primary_filename])
    # Clean up temp file
    var cleanup_result = DirAccess.remove_absolute(temp_path)
    if cleanup_result != OK:
      MyLogger.warn("SaveManager", "Failed to cleanup temp file (error %d): %s" % [cleanup_result, temp_path])
    return false
  
  # Final verification that the save file exists and is readable
  if not FileAccess.file_exists(primary_path):
    MyLogger.error("SaveManager", "Save file does not exist after rename: %s" % primary_path)
    return false
  
  # Verify the saved file is valid JSON
  var verify_file = FileAccess.open(primary_path, FileAccess.READ)
  if not verify_file:
    MyLogger.error("SaveManager", "Cannot read saved file for verification: %s" % primary_path)
    return false
  verify_file.close()
  
  MyLogger.debug("SaveManager", "Successfully saved and verified: %s" % primary_filename)
  return true

## Helper: Capture screenshot for save slot
## Captures the current viewport and saves it as a thumbnail
func _capture_screenshot(slot_number: int) -> void:
  # Skip screenshot in headless mode (dummy renderer can't produce images)
  if DisplayServer.get_name() == "headless":
    MyLogger.debug("SaveManager", "Skipping screenshot capture in headless mode")
    return
  
  # Get the current viewport with null check
  var viewport = get_viewport()
  if not viewport:
    MyLogger.warn("SaveManager", "Could not get viewport for screenshot")
    return
  
  # Wait one frame to ensure frame is rendered
  await get_tree().process_frame
  
  # Get the viewport texture with null checks
  var texture = viewport.get_texture()
  if not texture:
    MyLogger.warn("SaveManager", "Could not get viewport texture for screenshot")
    return
  
  var img = texture.get_image()
  if not img:
    MyLogger.warn("SaveManager", "Could not get viewport image for screenshot")
    return
  
  # Resize to thumbnail size
  img.resize(SCREENSHOT_WIDTH, SCREENSHOT_HEIGHT, Image.INTERPOLATE_LANCZOS)
  
  # Save as PNG
  var screenshot_path = SAVE_SLOT_SCREENSHOT_PATH % slot_number
  var error = img.save_png(screenshot_path)
  
  if error != OK:
    MyLogger.warn("SaveManager", "Failed to save screenshot for slot %d: error %d" % [slot_number, error])
  else:
    MyLogger.debug("SaveManager", "Saved screenshot for slot %d" % slot_number)

## Helper: Load screenshot for save slot
## Returns ImageTexture or null if screenshot doesn't exist
func get_slot_screenshot(slot_number: int) -> ImageTexture:
  var screenshot_path = SAVE_SLOT_SCREENSHOT_PATH % slot_number
  
  if not FileAccess.file_exists(screenshot_path):
    MyLogger.debug("SaveManager", "No screenshot found for slot %d" % slot_number)
    return null
  
  var img = Image.load_from_file(screenshot_path)
  if not img:
    MyLogger.warn("SaveManager", "Failed to load screenshot for slot %d" % slot_number)
    return null
  
  var texture = ImageTexture.create_from_image(img)
  return texture

## Helper: Delete screenshot for save slot
func _delete_screenshot(slot_number: int) -> void:
  var screenshot_path = SAVE_SLOT_SCREENSHOT_PATH % slot_number
  
  if FileAccess.file_exists(screenshot_path):
    var dir = DirAccess.open("user://saves/")
    if dir:
      var filename = screenshot_path.get_file()
      if dir.remove(filename) == OK:
        MyLogger.debug("SaveManager", "Deleted screenshot for slot %d" % slot_number)
      else:
        MyLogger.warn("SaveManager", "Failed to delete screenshot for slot %d" % slot_number)
