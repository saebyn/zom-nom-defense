extends PanelContainer
class_name UI_TechNodeCard

signal selected()
signal unlock_requested()

enum NodeState { UNLOCKED, AVAILABLE, LOCKED, PERMANENTLY_LOCKED }

const STATE_LABELS := ["Unlocked", "Available", "Locked", "Permanently Locked"]
const STATE_COLORS := [
  Color(0.65, 0.86, 0.56),
  Color(1.0, 0.79, 0.46),
  Color(0.72, 0.78, 0.79),
  Color(1.0, 0.63, 0.56),
]

var tech: Resource_TechNode
var current_state: NodeState = NodeState.LOCKED
var _selected := false

@onready var icon: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var state_label: Label = %StateLabel

func _ready() -> void:
  focus_entered.connect(_update_style)
  focus_exited.connect(_update_style)
  _update_style()

func setup(tech_node: Resource_TechNode) -> void:
  tech = tech_node
  name_label.text = tech.display_name
  icon.texture = tech.icon

func update_state(new_state: NodeState) -> void:
  current_state = new_state
  _update_style()

func set_selected(value: bool) -> void:
  _selected = value
  _update_style()

func _update_style() -> void:
  var accent: Color = STATE_COLORS[current_state]
  state_label.text = STATE_LABELS[current_state]
  state_label.add_theme_color_override("font_color", accent)
  var style := StyleBoxFlat.new()
  style.set_content_margin_all(8.0)
  style.bg_color = Color(0.23, 0.34, 0.36) if _selected else Color(0.15, 0.25, 0.27)
  style.set_border_width_all(2)
  style.border_color = Color(1.0, 0.88, 0.67) if _selected or has_focus() else accent.darkened(0.38)
  style.set_corner_radius_all(5)
  add_theme_stylebox_override("panel", style)

func _gui_input(event: InputEvent) -> void:
  if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
    grab_focus()
    if event.double_click and current_state == NodeState.AVAILABLE:
      unlock_requested.emit()
    else:
      selected.emit()
    accept_event()
  elif event.is_action_pressed("ui_accept"):
    selected.emit()
    accept_event()
