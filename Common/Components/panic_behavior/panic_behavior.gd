class_name Component_PanicBehavior
extends Node

## Component that makes survivors panic and run around when enemies are nearby
##
## This component detects nearby enemies and causes the survivor to move erratically
## within a constrained area, never leaving the designated focus zone.
##
## [b]IMPORTANT:[/b] This component must be attached to a Node3D parent node (the survivor).
## It will automatically disable itself if the parent is not a Node3D.

signal movement_changed(is_moving: bool) ## Emitted when the Survivor starts or stops moving.

@export_category("Panic Settings")
@export var panic_detection_radius: float = 10.0 ## Distance at which enemies trigger panic
@export var panic_move_radius: float = 3.0 ## Maximum distance survivor can move from spawn point
@export var panic_move_speed: float = 3.0 ## Movement speed when panicking
@export var panic_move_interval: float = 1.5 ## Time between choosing new panic destinations
@export var enemy_group: String = "enemies" ## Group name for enemies to detect
@export var minimum_move_threshold: float = 0.1 ## Minimum distance to move towards destination to avoid jittering

@export_category("Audio")
@export var yelp_sound_chance: float = 0.33 ## Chance per second to play a yelp sound when we are panicking

var is_panicking: bool = false
var spawn_position: Vector3
var current_panic_destination: Vector3
var panic_timer: float = 0.0
var survivor: Node3D # Reference to the parent survivor node

var _is_moving := false
var _suspended := false
var _motion_query := PhysicsShapeQueryParameters3D.new()

func _ready() -> void:
  # Get reference to parent survivor
  survivor = get_parent() as Node3D
  if not survivor:
    MyLogger.error("PanicBehavior", "Parent must be a Node3D! PanicBehavior disabled.")
    set_physics_process(false)
    return
  
  # Sweep the Survivor's width, leaving clearance for floors and door thresholds.
  var body := CapsuleShape3D.new()
  body.radius = 0.38
  body.height = 1.4
  _motion_query.shape = body
  _motion_query.collision_mask = 16 | 32 # Ground (including Scenario walls) and Buildings.
  spawn_position = survivor.global_position
  current_panic_destination = spawn_position
  
  MyLogger.debug("PanicBehavior", "PanicBehavior initialized successfully for survivor: %s" % survivor.name)

## Cancel the current panic and prevent another until the Survivor can move again.
func set_suspended(suspended: bool) -> void:
  _suspended = suspended
  if _suspended and is_panicking:
    is_panicking = false
    _stop_panic()


func _physics_process(delta: float) -> void:
  if _suspended:
    return

  # Check for nearby enemies
  var should_panic = _check_for_nearby_enemies()
  
  if should_panic != is_panicking:
    is_panicking = should_panic
    if is_panicking:
      _start_panic()
    else:
      _stop_panic()
  
  if is_panicking:
    _update_panic_movement(delta)
    # Randomly play yelp sounds while panicking
    if randi() % 1000 < int(yelp_sound_chance * 1000 * delta):
      _play_yelp_sound()

func _play_yelp_sound() -> void:
  if survivor and "audio_player" in survivor and survivor.audio_player:
    var pitch_override = survivor.voice_pitch if survivor.voice_pitch != null else null
    AudioManager.play_sound(survivor.audio_player, Resource_SoundEffect.SoundEffect.SURVIVOR_YELP, pitch_override)

func _check_for_nearby_enemies() -> bool:
  if not survivor:
    return false
  
  # Note: For large numbers of enemies, consider using Area3D with collision layers
  # or spatial partitioning for better performance. Current implementation is
  # acceptable for typical tower defense enemy counts (< 100 enemies).
  var enemies = get_tree().get_nodes_in_group(enemy_group)
  
  for enemy in enemies:
    if not is_instance_valid(enemy):
      continue
    
    # Ensure enemy is a Node3D before accessing position
    if not enemy is Node3D:
      continue
    
    var distance = survivor.position.distance_to(enemy.position)
    if distance <= panic_detection_radius:
      return true
  
  return false

func _start_panic() -> void:
  MyLogger.trace("PanicBehavior", "Survivor started panicking!")
  _choose_new_panic_destination()
  panic_timer = 0.0

func _stop_panic() -> void:
  MyLogger.trace("PanicBehavior", "Survivor stopped panicking")
  current_panic_destination = spawn_position
  _set_moving(false)

func _update_panic_movement(delta: float) -> void:
  if not survivor:
    return
  
  panic_timer += delta
  
  # Choose a new destination periodically
  if panic_timer >= panic_move_interval:
    _choose_new_panic_destination()
    panic_timer = 0.0
  
  # Move towards the panic destination
  var move := current_panic_destination - survivor.global_position
  move.y = 0 # Keep movement on the horizontal plane
  var distance := move.length()
  if distance <= minimum_move_threshold or panic_move_speed <= 0.0:
    _set_moving(false)
    return

  var direction := move.normalized()
  _motion_query.transform = Transform3D(Basis.IDENTITY, survivor.global_position + Vector3.UP)
  _motion_query.motion = direction * minf(panic_move_speed * delta, distance)
  var space := survivor.get_world_3d().direct_space_state
  var safe_fraction := space.cast_motion(_motion_query)[0]
  var travel := _motion_query.motion * safe_fraction
  if travel.is_zero_approx():
    _set_moving(false)
    return

  survivor.global_position += travel
  survivor.look_at(survivor.global_position + direction, Vector3.UP, true)
  _set_moving(true)

func _set_moving(is_moving: bool) -> void:
  if _is_moving != is_moving:
    _is_moving = is_moving
    movement_changed.emit(is_moving)

func _choose_new_panic_destination() -> void:
  # Choose a random point within panic_move_radius of spawn_position
  var random_angle = randf() * TAU
  var random_distance = randf() * panic_move_radius
  
  var offset = Vector3(
    cos(random_angle) * random_distance,
    0.0,
    sin(random_angle) * random_distance
  )
  
  current_panic_destination = spawn_position + offset
  MyLogger.debug("PanicBehavior", "Chose new panic destination: %v" % current_panic_destination)
