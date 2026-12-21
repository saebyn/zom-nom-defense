extends Node
class_name Main_PlayerInputController

## PlayerInputController
##
## Manages pointer input in the game world:
## - Enemy attacks and Scrap Pickup harvesting on left-click
## - Building removal under the pointer
## - Hover state delegation to HoverController
## - Target-specific cooldown cursor management

signal enemy_attacked ## Emitted when the player clicks to attack an enemy

@export var camera: Camera3D
@export var attack: Component_Attack
@export var scrap_click_timer: Timer
@export var building_placement: Utility_BuildingPlacement
@export var hover_controller: Main_HoverController
@export var ui: MainUI
@export var attack_cursor_image: Texture2D
@export var attack_cursor_hotspot: Vector2 = Vector2(16, 16)
@export var attack_waiting_cursor_image: Texture2D
@export var raycast_length: float = 1000.0

var _click_raycast: RayCast3D
var _building_raycast: RayCast3D


func _ready() -> void:
  # Keep the platform arrow intact. Only the gameplay surface uses these shapes.
  Input.set_custom_mouse_cursor(attack_cursor_image, Input.CURSOR_CROSS, attack_cursor_hotspot)
  Input.set_custom_mouse_cursor(attack_waiting_cursor_image, Input.CURSOR_FORBIDDEN)

  # Ensure player attacks are attributed correctly
  if attack:
    attack.damage_source = "player"
    attack.cooldown_ended.connect(_set_mouse_cursor)
  if scrap_click_timer:
    scrap_click_timer.timeout.connect(_set_mouse_cursor)

  _click_raycast = RayCast3D.new()
  _click_raycast.enabled = false
  # Scrap Pickups are clickable without blocking Enemies, which only collide with layers 1–3.
  _click_raycast.collision_mask = 4 | 8 # Layers 3 (attackable) and 4 (Scrap Pickups).
  add_child(_click_raycast)

  # Create building detection raycast
  _building_raycast = RayCast3D.new()
  _building_raycast.enabled = false
  _building_raycast.collision_mask = 2 # Only detect buildings (layer 2)
  add_child(_building_raycast)

  # Sync tech tree unlocks with attack effects
  for tech_id in TechTreeManager.list_unlocked_techs():
    _on_tech_unlocked(tech_id)

  TechTreeManager.tech_unlocked.connect(_on_tech_unlocked)

  GameManager.game_state_changed.connect(func(_new_state: GameManager.GameState): _set_mouse_cursor())
  GameManager.speed_changed.connect(func(_speed: float): _set_mouse_cursor())


func _exit_tree() -> void:
  _restore_pointer()
  Input.set_custom_mouse_cursor(null, Input.CURSOR_CROSS)
  Input.set_custom_mouse_cursor(null, Input.CURSOR_FORBIDDEN)


func _physics_process(_delta: float) -> void:
  # The camera or an Enemy can move under a stationary pointer.
  _set_mouse_cursor()


func _input(event: InputEvent) -> void:
  if event is InputEventMouseMotion and not building_placement.busy and hover_controller:
    hover_controller.handle_hover(event.position)


func _unhandled_input(event: InputEvent) -> void:
  # MainUI passes clicks on empty space through after its controls handle input.
  if building_placement.busy or GameManager.is_paused():
    return
  # Require the exact shortcut so Shift+Q can rotate the camera when Q removes a Building.
  var remove_pressed := event.is_action_pressed("remove_building", false, true)
  var attack_pressed := event.is_action_pressed("attack_or_collect", false, true)
  if not remove_pressed and not attack_pressed:
    return
  var point := ControllerPointer.position_for(get_viewport())
  if event is InputEventMouseButton:
    point = event.position
  else:
    var hovered := get_viewport().gui_get_hovered_control()
    if hovered and hovered != ui:
      return
  if remove_pressed and _handle_building_remove_click(point):
    return
  if attack_pressed:
    _handle_world_click(point)


func _set_mouse_cursor() -> void:
  if not ui:
    return
  var hovered := get_viewport().gui_get_hovered_control()
  if not GameManager.is_playing() or GameManager.is_paused() or building_placement.busy or (hovered and hovered != ui):
    _restore_pointer()
    return
  var collider := _get_click_target(ControllerPointer.position_for(get_viewport()))
  var ready: bool
  if collider is Entity_Scrap and scrap_click_timer:
    ready = scrap_click_timer.is_stopped()
  elif collider and collider.is_in_group("enemies") and attack:
    ready = attack.is_ready
  else:
    _restore_pointer()
    return

  ui.mouse_default_cursor_shape = Control.CURSOR_CROSS if ready else Control.CURSOR_FORBIDDEN


func _restore_pointer() -> void:
  if not ui or ui.mouse_default_cursor_shape == Control.CURSOR_ARROW:
    return
  ui.mouse_default_cursor_shape = Control.CURSOR_ARROW
  # On X11 without a themed left_ptr, Godot reports ARROW but leaves the
  # custom image on the window. Showing the pointer again restores the
  # inherited X11 cursor. Only do this when leaving a gameplay cursor.
  if DisplayServer.get_name() == "X11" and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
    Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _get_click_target(position: Vector2) -> Node:
  _click_raycast.position = camera.project_ray_origin(position)
  _click_raycast.target_position = camera.project_ray_normal(position) * raycast_length
  _click_raycast.force_raycast_update()
  var collider := _click_raycast.get_collider() as Node
  if collider and not collider.is_queued_for_deletion():
    return collider
  return null


func _handle_world_click(click_position: Vector2) -> void:
  # Track every left-click for achievement purposes, regardless of what was hit
  StatsManager.track_click_performed()

  var collider := _get_click_target(click_position)
  if not collider:
    return

  MyLogger.debug("PlayerInput", "Clicked on: %s" % collider.name)
  if collider is Entity_Scrap:
    if scrap_click_timer and scrap_click_timer.is_stopped() and collider.harvest():
      scrap_click_timer.start()
      _set_mouse_cursor()
  elif collider.is_in_group("enemies"):
    StatsManager.track_enemy_click()
    if attack and attack.perform_attack(collider) == Component_Attack.AttackResult.SUCCESS:
      attack.release_attack()
      attack.finish_attack()
      enemy_attacked.emit()
      _set_mouse_cursor()


func _handle_building_remove_click(click_position: Vector2) -> bool:
  var removed := false
  # Create a raycast from the camera to detect what was clicked
  var ray_origin := camera.project_ray_origin(click_position)
  var ray_direction := camera.project_ray_normal(click_position)

  # Use the dedicated building raycast (layer 2 for buildings)
  _building_raycast.enabled = true
  _building_raycast.collision_mask = 2 # Only detect buildings
  _building_raycast.position = ray_origin
  _building_raycast.target_position = ray_direction * raycast_length

  # Force the raycast to update
  _building_raycast.force_raycast_update()

  if _building_raycast.is_colliding():
    var collider = _building_raycast.get_collider()
    MyLogger.info("PlayerInput", "Removal requested on: %s (type: %s)" % [collider.name, collider.get_class()])

    # A second click can still hit the Building until the frame ends.
    if collider is Entity_PlaceableBuilding and not collider.is_queued_for_deletion():
      var building := collider as Entity_PlaceableBuilding
      MyLogger.info("PlayerInput", "Confirmed Entity_PlaceableBuilding, calling remove()")

      # Clear hover state before removing to prevent dangling references
      if hover_controller and building is Entity_RangedBuilding:
        hover_controller.clear_hover_for_building(building as Entity_RangedBuilding)
        hover_controller.clear_tooltip_for_building(building as Entity_RangedBuilding)
      if hover_controller:
        hover_controller.clear_hover_for_entity(building)

      var refund := building.remove()
      # Even a successful removal can return zero Scrap.
      removed = building.is_queued_for_deletion()
      MyLogger.info("PlayerInput", "Removed building and recovered %d scrap" % refund)

      # Show UI feedback
      if removed and ui and ui.has_method("show_building_removed"):
        ui.show_building_removed(refund)
    else:
      MyLogger.info("PlayerInput", "Clicked object is not a removable building")
  else:
    MyLogger.info("PlayerInput", "Building removal raycast did not hit anything")

  # Disable the building raycast after use
  _building_raycast.enabled = false
  return removed


func _on_tech_unlocked(tech_id: String) -> void:
  MyLogger.info("PlayerInput", "Tech unlocked: %s - Checking for attack effect" % tech_id)
  var tech_node = TechTreeManager.get_tech_node(tech_id)
  if tech_node == null:
    MyLogger.warning("PlayerInput", "Tech unlocked with unknown tech_id: %s" % tech_id)
    return
  if attack and tech_node.player_attack_effect:
    attack.attack_effect.stack_effect(tech_node.player_attack_effect)
