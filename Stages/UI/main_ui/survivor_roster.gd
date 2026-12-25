extends HBoxContainer

## Only instantiate the visual model. A second Survivor would claim a profile,
## register gameplay components and appear in the roster itself.
const MODEL := preload("res://Assets/Models/survivor1.glb")
const ACCENT := Color("#f2a75a")
const CRITICAL := Color("#e4513a")
var _cards: Dictionary[int, PanelContainer] = {}


func _ready() -> void:
  _sync_roster()
  get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
  for id in _cards:
    var health := instance_from_id(id) as Component_Health
    if health:
      health.set_roster_hovered(false)


func _on_node_added(node: Node) -> void:
  if node is Component_Health and node.get_parent().is_in_group(&"survivors"):
    _sync_roster.call_deferred()


func _sync_roster() -> void:
  for survivor in get_tree().get_nodes_in_group(&"survivors"):
    if not survivor.has_meta("health_component"):
      continue
    var health := survivor.get_meta("health_component") as Component_Health
    if not health or health.dead or _cards.has(health.get_instance_id()):
      continue
    var id := health.get_instance_id()
    var card := _make_card(survivor)
    _cards[id] = card
    add_child(card)
    health.tree_exiting.connect(_remove_card.bind(id), CONNECT_ONE_SHOT)
    health.died.connect(_remove_card.bind(id).unbind(1), CONNECT_ONE_SHOT)


func _remove_card(id: int) -> void:
  if _cards.has(id):
    _cards[id].queue_free()
    _cards.erase(id)


func _process(_delta: float) -> void:
  # Direct HP adjustments (including healing) need not emit damaged.
  for id in _cards:
    var health := instance_from_id(id) as Component_Health
    var card := _cards[id]
    card.visible = health.can_show_unit_frame()
    var bar := card.get_node("Contents/HP") as ProgressBar
    bar.max_value = maxi(1, health.max_hitpoints)
    bar.value = health.hitpoints
    bar.modulate = CRITICAL if bar.ratio <= 0.3 else ACCENT
    card.modulate = Color(1.3, 1.3, 1.3) if health.sprite.visible else Color.WHITE
    health.set_roster_hovered(card.is_visible_in_tree() and card.get_global_rect().has_point(get_global_mouse_position()))


func _make_card(survivor: Node) -> PanelContainer:
  var card := PanelContainer.new()
  var contents := VBoxContainer.new()
  contents.name = "Contents"
  contents.add_theme_constant_override("separation", 2)
  card.add_child(contents)

  var portrait := TextureRect.new()
  portrait.custom_minimum_size = Vector2(70, 64)
  portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  contents.add_child(portrait)
  _render_portrait(portrait, survivor)

  var label := Label.new()
  label.text = survivor.survivor_name if "survivor_name" in survivor else survivor.name
  label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  contents.add_child(label)

  var bar := ProgressBar.new()
  bar.name = "HP"
  bar.show_percentage = false
  bar.custom_minimum_size.y = 6
  var track := StyleBoxFlat.new()
  track.bg_color = Color("#1a1f2e")
  bar.add_theme_stylebox_override("background", track)
  var fill := StyleBoxFlat.new()
  fill.bg_color = Color.WHITE
  bar.add_theme_stylebox_override("fill", fill)
  contents.add_child(bar)
  for control in [card, contents, portrait, label, bar]:
    control.mouse_filter = Control.MOUSE_FILTER_IGNORE
  return card


func _render_portrait(portrait: TextureRect, survivor: Node) -> void:
  var viewport := SubViewport.new()
  viewport.size = Vector2i(144, 144)
  viewport.own_world_3d = true
  viewport.transparent_bg = true
  viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
  portrait.add_child(viewport)
  portrait.texture = viewport.get_texture()

  var model := MODEL.instantiate()
  viewport.add_child(model)
  var mesh := model.find_child("Mesh", true, false) as MeshInstance3D
  if mesh and "skin_material" in survivor and survivor.skin_material:
    mesh.set_surface_override_material(0, survivor.skin_material)

  var camera := Camera3D.new()
  camera.projection = Camera3D.PROJECTION_ORTHOGONAL
  camera.size = 0.96
  camera.position = Vector3(0.55, 1.63, 2.0)
  camera.look_at_from_position(camera.position, Vector3(0, 1.45, 0))
  viewport.add_child(camera)
  var light := DirectionalLight3D.new()
  light.rotation_degrees = Vector3(-25, -20, 0)
  light.light_energy = 1.6
  viewport.add_child(light)
