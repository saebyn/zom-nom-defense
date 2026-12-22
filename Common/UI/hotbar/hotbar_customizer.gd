extends Control
class_name UI_HotbarCustomizer

signal close_requested
signal building_assigned(slot_index: int, building: Resource_BuildingType)
signal slot_dropped(source: int, destination: int)

const BuildingEntry := preload("res://Common/UI/hotbar/hotbar_building_entry.tscn")
const BuildingEntryScript := preload("res://Common/UI/hotbar/hotbar_building_entry.gd")

@onready var panel: PanelContainer = %Panel
@onready var close_button: Button = %Close
@onready var slot_hint: Label = %SlotHint
@onready var slots_host: CenterContainer = %SlotsHost
@onready var buildings_list: VBoxContainer = %Buildings
@onready var empty_picker: Label = %EmptyPicker

var _assignment_slot := -1
var _drag_source_slot := -1
var _slots: HBoxContainer


func _ready() -> void:
  close_button.pressed.connect(close_requested.emit)
  resized.connect(_resize_panel)
  _resize_panel()


func open(slot_index: int, slots: HBoxContainer) -> void:
  _slots = slots
  slots.reparent(slots_host, false)
  _set_assignment_slot(slot_index)
  refresh_buildings()
  show()
  close_button.grab_focus()


func close(hotbar: Control) -> void:
  if get_viewport().gui_is_dragging():
    get_viewport().gui_cancel_drag()
  for button: HotbarButton in _slots.get_children():
    button.set_customizing(false)
  _slots.reparent(hotbar, false)
  _slots.position = Vector2.ZERO
  _slots.reset_size()
  _slots = null
  hide()

func refresh_buildings() -> void:
  for child in buildings_list.get_children():
    buildings_list.remove_child(child)
    child.queue_free()
  var available := BuildingRegistry.available_building_types
  empty_picker.visible = available.is_empty()
  for building in available:
    var entry := BuildingEntry.instantiate() as BuildingEntryScript
    entry.load_building(building)
    entry.pressed.connect(func(): building_assigned.emit(_assignment_slot, building))
    entry.set_drag_forwarding(_start_building_drag.bind(entry, building), Callable(), Callable())
    buildings_list.add_child(entry)


func select_slot(slot_index: int) -> void:
  _set_assignment_slot(slot_index)

func register_slot(button: HotbarButton, slot_index: int) -> void:
  button.set_drag_forwarding(_start_slot_drag.bind(button, slot_index), _can_drop_on_slot, _drop_on_slot.bind(slot_index))


func _start_building_drag(_at: Vector2, entry: Button, building: Resource_BuildingType) -> Variant:
  entry.set_drag_preview(_make_drag_preview(building.icon))
  return building


func _start_slot_drag(_at: Vector2, button: HotbarButton, slot_index: int) -> Variant:
  if not visible or button.disabled:
    return null
  button.set_drag_preview(_make_drag_preview(button.building_icon.texture))
  _drag_source_slot = slot_index
  _update_slot_hint(ControllerPointer.position_for(get_viewport()))
  return slot_index


func _make_drag_preview(icon: Texture2D) -> Control:
  var preview := TextureRect.new()
  preview.texture = icon
  preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  preview.size = Vector2(48, 48)
  preview.position = -preview.size / 2.0
  preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
  preview.modulate.a = 0.85
  return preview


func _can_drop_on_slot(_at: Vector2, data: Variant) -> bool:
  return visible and (data is Resource_BuildingType or data is int)


func _drop_on_slot(_at: Vector2, data: Variant, slot_index: int) -> void:
  if data is Resource_BuildingType:
    building_assigned.emit(slot_index, data)
  elif data is int:
    slot_dropped.emit(data, slot_index)
  select_slot(slot_index)


func _set_assignment_slot(slot_index: int) -> void:
  _assignment_slot = slot_index
  for button: HotbarButton in _slots.get_children():
    button.set_customizing(true, button.get_index() == slot_index)
  _update_slot_hint(ControllerPointer.position_for(get_viewport()))


func _update_slot_hint(mouse_position: Vector2) -> void:
  if _drag_source_slot >= 0 and not _is_over_slots(mouse_position):
    slot_hint.text = "Release to clear slot %d." % (_drag_source_slot + 1)
  else:
    slot_hint.text = "Assign to slot %d" % (_assignment_slot + 1)


func _is_over_slots(mouse_position: Vector2) -> bool:
  return _slots.get_global_rect().has_point(mouse_position)


func _resize_panel() -> void:
  panel.custom_minimum_size = (size * Vector2(0.9, 0.8)).min(Vector2(700, 680)).floor()


func _input(event: InputEvent) -> void:
  if not is_visible_in_tree():
    return
  var viewport := get_viewport()
  if event.is_action_pressed("toggle_in_game_menu", true) or event.is_action_pressed("ui_cancel"):
    viewport.set_input_as_handled()
    if event.is_echo():
      return
    if viewport.gui_is_dragging():
      viewport.gui_cancel_drag()
    else:
      close_requested.emit()
  elif _drag_source_slot >= 0 and event is InputEventMouseMotion:
    _update_slot_hint(event.position)
  elif _drag_source_slot >= 0 and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
    # Let Godot handle drops inside the Hotbar. Outside, only a real release clears.
    if event.canceled or not _is_over_slots(event.position):
      var source := _drag_source_slot
      viewport.gui_cancel_drag()
      if not event.canceled:
        building_assigned.emit(source, null)


func _notification(what: int) -> void:
  if what == NOTIFICATION_DRAG_END and _drag_source_slot >= 0:
    _drag_source_slot = -1
    _update_slot_hint(Vector2.ZERO)
