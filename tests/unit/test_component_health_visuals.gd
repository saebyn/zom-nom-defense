extends GutTest

const HEALTH_SCENE: PackedScene = preload("res://Common/Components/health/health.tscn")

## Unit tests for Component_Health visual improvements:
## - Dynamic transparency based on HP ratio
## - Entity-type-based bar color selection

# Helper: create a health instance attached to a parent node
func _make_health(parent: Node = null) -> Component_Health:
  if not parent:
    parent = Node3D.new()
  var health := _attach_health(parent)
  add_child_autofree(parent)
  return health

func _attach_health(parent: Node) -> Component_Health:
  var health: Component_Health = HEALTH_SCENE.instantiate()
  parent.add_child(health)
  return health

## Helper: create a Node3D with an enemy_type property via an inline script.
## Required because plain Node3D doesn't accept dynamic property assignment via set().
func _make_enemy_parent(enemy_type_value: String) -> Node3D:
  var script = GDScript.new()
  script.source_code = "extends Node3D\nvar enemy_type: String = \"\""
  var err = script.reload()
  assert_eq(err, OK, "_make_enemy_parent: inline script failed to compile")
  var parent = Node3D.new()
  parent.set_script(script)
  parent.enemy_type = enemy_type_value
  return parent


# ────────────────────────────────────────────────────────────────
# Unit-frame visibility tests
# ────────────────────────────────────────────────────────────────

func test_unit_frame_hidden_at_full_health_by_default():
  var health := _make_health()
  await get_tree().process_frame

  # No damage taken, not hovered — sprite should be hidden
  assert_false(health.sprite.visible,
    "Unit frame should be hidden at full health with no hover")

func test_unit_frame_shown_on_hover():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()

  assert_true(health.sprite.visible,
    "Unit frame should be visible while hovered")

func test_unit_frame_hidden_after_hover_ends():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()
  health.hide_unit_frame()

  assert_false(health.sprite.visible,
    "Unit frame should hide when hover ends")

func test_damage_does_not_reveal_unit_frame():
  var health := _make_health()
  health.take_damage(1)
  assert_false(health.sprite.visible)

  health.show_unit_frame()
  health.take_damage(1)
  assert_true(health.sprite.visible)
  health.hide_unit_frame()
  assert_false(health.sprite.visible)


func test_survivor_details_only_visible_during_hover():
  var health := _make_health(_make_survivor_parent("Carol"))
  assert_false(health.sprite.visible)
  health.show_unit_frame()
  assert_true(health.sprite.visible)
  health.hide_unit_frame()
  assert_false(health.sprite.visible)


# ────────────────────────────────────────────────────────────────
# Transparency tests (unit frame must be revealed first)
# ────────────────────────────────────────────────────────────────

func test_full_health_fades_to_high_opacity():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame() # reveal so bar alpha is meaningful
  # At 100% HP the bar should be nearly invisible (HIGH_HP_OPACITY)
  assert_almost_eq(health.health_bar.modulate.a, Component_Health.HIGH_HP_OPACITY, 0.01,
    "Full HP should use HIGH_HP_OPACITY")

func test_low_health_shows_full_opacity():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()
  # Drop HP to or below LOW_HP_THRESHOLD — bar must be fully opaque
  health.hitpoints = int(health.max_hitpoints * Component_Health.LOW_HP_THRESHOLD)
  health._update_display()

  assert_almost_eq(health.health_bar.modulate.a, Component_Health.FULL_OPACITY, 0.01,
    "HP at LOW_HP_THRESHOLD should use FULL_OPACITY")

func test_zero_health_shows_full_opacity():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()
  health.hitpoints = 0
  health._update_display()

  assert_almost_eq(health.health_bar.modulate.a, Component_Health.FULL_OPACITY, 0.01,
    "Zero HP should use FULL_OPACITY")

func test_opacity_at_high_hp_threshold_boundary():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()
  # Exactly at HIGH_HP_THRESHOLD (80%)
  health.hitpoints = int(health.max_hitpoints * Component_Health.HIGH_HP_THRESHOLD)
  health._update_display()

  # Should be at HIGH_HP_OPACITY (at or above threshold)
  assert_almost_eq(health.health_bar.modulate.a, Component_Health.HIGH_HP_OPACITY, 0.05,
    "HP at HIGH_HP_THRESHOLD should be near HIGH_HP_OPACITY")

func test_opacity_interpolates_between_thresholds():
  var health := _make_health()
  await get_tree().process_frame

  health.show_unit_frame()
  # Set HP midway between LOW_HP_THRESHOLD and HIGH_HP_THRESHOLD
  var mid_hp_ratio: float = (Component_Health.LOW_HP_THRESHOLD + Component_Health.HIGH_HP_THRESHOLD) / 2.0
  health.hitpoints = int(health.max_hitpoints * mid_hp_ratio)
  health._update_display()

  # Should be between HIGH_HP_OPACITY and FULL_OPACITY, not at either extreme
  assert_gt(health.health_bar.modulate.a, Component_Health.HIGH_HP_OPACITY,
    "Mid-health should be more opaque than HIGH_HP_OPACITY")
  assert_lt(health.health_bar.modulate.a, Component_Health.FULL_OPACITY,
    "Mid-health should be less opaque than FULL_OPACITY")

func test_label_opacity_never_below_minimum():
  var health := _make_health()
  await get_tree().process_frame

  # Label modulate is never touched by the health system, so it stays at 1.0
  assert_almost_eq(health.health_label.modulate.a, 1.0, 0.01,
    "Label opacity should be 1.0 (untouched)")

func test_label_opacity_at_low_health():
  var health := _make_health()
  await get_tree().process_frame

  health.hitpoints = 1
  health._update_display()

  assert_almost_eq(health.health_label.modulate.a, 1.0, 0.01,
    "Label opacity should be 1.0 (untouched) even at low HP")


# ────────────────────────────────────────────────────────────────
# Bar color tests
# ────────────────────────────────────────────────────────────────

func test_default_color_when_no_parent_type():
  var health := _make_health()
  await get_tree().process_frame

  # Plain Node3D parent has no enemy_type — should use DEFAULT color
  var color := health._get_effective_bar_color()
  assert_eq(color, Component_Health.COLOR_DEFAULT,
    "No-type parent should yield COLOR_DEFAULT")

func test_fast_enemy_type_yields_fast_color():
  # enemy_type strings are runtime identifiers set via Resource_EnemyType.enemy_type
  # (Config/Enemies/enemy_type_resource.gd). "fast" substring triggers fast-zombie coloring.
  var parent := _make_enemy_parent("zombie_fast")
  var health := _make_health(parent)
  await get_tree().process_frame

  var color := health._get_effective_bar_color()
  assert_eq(color, Component_Health.COLOR_ZOMBIE_FAST,
    "fast enemy_type should yield COLOR_ZOMBIE_FAST")

func test_tank_enemy_type_yields_tank_color():
  # "tank" substring triggers tank-zombie coloring.
  var parent := _make_enemy_parent("zombie_tank")
  var health := _make_health(parent)
  await get_tree().process_frame

  var color := health._get_effective_bar_color()
  assert_eq(color, Component_Health.COLOR_ZOMBIE_TANK,
    "tank enemy_type should yield COLOR_ZOMBIE_TANK")

func test_standard_enemy_type_yields_standard_color():
  # Any enemy_type without "fast"/"tank" falls through to standard zombie coloring.
  var parent := _make_enemy_parent("base_enemy")
  var health := _make_health(parent)
  await get_tree().process_frame

  var color := health._get_effective_bar_color()
  assert_eq(color, Component_Health.COLOR_ZOMBIE_STANDARD,
    "base enemy_type should yield COLOR_ZOMBIE_STANDARD")

func test_survivor_group_yields_survivor_color():
  var parent = Node3D.new()
  add_child_autofree(parent)
  parent.add_to_group("survivors")
  var health_scene = load("res://Common/Components/health/health.tscn")
  var health: Component_Health = health_scene.instantiate()
  parent.add_child(health)
  await get_tree().process_frame

  var color := health._get_effective_bar_color()
  assert_eq(color, Component_Health.COLOR_SURVIVOR,
    "survivor group should yield COLOR_SURVIVOR")

func test_explicit_fill_color_overrides_auto():
  var health: Component_Health = HEALTH_SCENE.instantiate()
  health.use_custom_fill_color = true
  health.fill_color = Color.RED
  add_child_autofree(health)
  await get_tree().process_frame

  var fill: StyleBoxFlat = health.health_bar.get_theme_stylebox("fill")
  assert_eq(fill.bg_color, Color.RED, "Explicit fill_color should override auto-detection")


# ────────────────────────────────────────────────────────────────
# Name label tests
# ────────────────────────────────────────────────────────────────

## Helper: create a Node3D in the "survivors" group with a survivor_name property.
func _make_survivor_parent(survivor_name_value: String) -> Node3D:
  var script = GDScript.new()
  script.source_code = "extends Node3D\nvar survivor_name: String = \"\""
  var err = script.reload()
  assert_eq(err, OK, "_make_survivor_parent: inline script failed to compile")
  var parent = Node3D.new()
  parent.set_script(script)
  parent.survivor_name = survivor_name_value
  parent.add_to_group("survivors")
  return parent

func test_get_entity_display_name_empty_when_no_type():
  var health := _make_health()
  await get_tree().process_frame

  assert_eq(health._get_entity_display_name(), "",
    "Entity with no type should return empty display name")

func test_get_entity_display_name_formats_basic_enemy_type():
  var parent := _make_enemy_parent("basic_zombie")
  var health := _make_health(parent)
  await get_tree().process_frame

  assert_eq(health._get_entity_display_name(), "Basic Zombie",
    "basic_zombie enemy_type should format to 'Basic Zombie'")

func test_get_entity_display_name_formats_sprinter_enemy_type():
  var parent := _make_enemy_parent("sprinter_zombie")
  var health := _make_health(parent)
  await get_tree().process_frame

  assert_eq(health._get_entity_display_name(), "Sprinter Zombie",
    "sprinter_zombie enemy_type should format to 'Sprinter Zombie'")

func test_get_entity_display_name_returns_survivor_name():
  var parent := _make_survivor_parent("Alice")
  var health := _make_health(parent)
  await get_tree().process_frame

  assert_eq(health._get_entity_display_name(), "Alice",
    "Survivor should return their assigned name")

func test_name_label_text_set_for_enemy():
  var parent := _make_enemy_parent("tank_zombie")
  var health := _make_health(parent)
  await get_tree().process_frame

  health._update_display()

  assert_eq(health.name_label.text, "Tank Zombie",
    "Name label should show formatted enemy type")

func test_name_label_text_set_for_survivor():
  var parent := _make_survivor_parent("Bob")
  var health := _make_health(parent)
  await get_tree().process_frame

  health._update_display()

  assert_eq(health.name_label.text, "Bob",
    "Name label should show survivor name")

func test_name_label_populated_after_late_name_assignment():
  # Simulate the Godot _ready() ordering issue:
  # health._ready() runs before target._ready(), so survivor_name is "" when
  # the health component first calls _update_display(). target._ready() must
  # call health.refresh_display() again after assigning the name.
  var script = GDScript.new()
  script.source_code = "extends Node3D\nvar survivor_name: String = \"\""
  var err = script.reload()
  assert_eq(err, OK, "inline script failed to compile")
  var parent = Node3D.new()
  parent.set_script(script)
  parent.add_to_group("survivors")
  # survivor_name is empty here (mimics target._ready() not yet having run)
  var health := _make_health(parent)
  await wait_process_frames(1) # Let health._ready() run with survivor_name == ""

  # At this point health._ready() has run with survivor_name == "", so label is blank
  assert_eq(health.name_label.text, "",
    "Name label should be blank before survivor name is assigned")

  # Now simulate target._ready() assigning the name and refreshing the display
  parent.survivor_name = "Eve"
  health.refresh_display()

  assert_eq(health.name_label.text, "Eve",
    "Name label should show survivor name after refresh_display() is called post-assignment")

func test_name_label_empty_for_plain_node():
  var health := _make_health()
  await get_tree().process_frame

  health._update_display()

  assert_eq(health.name_label.text, "",
    "Name label should be empty for entity with no type or survivor_name")

func test_name_label_font_color_override_applied():
  var parent := _make_enemy_parent("basic_zombie")
  var health := _make_health(parent)
  await get_tree().process_frame

  # _update_display → _update_unit_frame_visuals applies the color override
  health._update_display()

  assert_true(health.name_label.has_theme_color_override("font_color"),
    "Name label should have a font_color theme override after display update")


func _add_mesh(parent: Node, internal_mode := Node.INTERNAL_MODE_DISABLED) -> MeshInstance3D:
  var mesh := MeshInstance3D.new()
  mesh.mesh = BoxMesh.new()
  parent.add_child(mesh, false, internal_mode)
  return mesh


func test_default_damage_overlay_covers_nested_meshes_without_changing_base_materials():
  var entity := Node3D.new()
  var mesh := _add_mesh(entity)
  var model_branch := Node3D.new()
  entity.add_child(model_branch)
  var nested_mesh := _add_mesh(model_branch, Node.INTERNAL_MODE_BACK)
  var surface_material := StandardMaterial3D.new()
  var override_material := StandardMaterial3D.new()
  mesh.set_surface_override_material(0, surface_material)
  nested_mesh.material_override = override_material

  _make_health(entity)

  assert_is(mesh.material_overlay, ShaderMaterial, "No configured roots should use the entity")
  assert_same(nested_mesh.material_overlay, mesh.material_overlay, "Both meshes should share the overlay")
  assert_same(mesh.get_surface_override_material(0), surface_material)
  assert_same(nested_mesh.material_override, override_material)


func test_damage_updates_each_mesh_immediately_with_unit_frame_disabled():
  var first_entity := Node3D.new()
  var first_mesh := _add_mesh(first_entity)
  var second_mesh := _add_mesh(first_entity)
  var health := _make_health(first_entity)
  health.unit_frame_enabled = false

  var other_entity := Node3D.new()
  var other_mesh := _add_mesh(other_entity)
  _make_health(other_entity)

  assert_same(first_mesh.material_overlay, other_mesh.material_overlay)
  assert_eq(first_mesh.get_instance_shader_parameter(&"damage_amount"), 0.0)
  health.take_damage(250)

  assert_false(health.sprite.visible, "Model damage should not reveal a disabled unit frame")
  assert_eq(first_mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)
  assert_eq(second_mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)
  assert_eq(other_mesh.get_instance_shader_parameter(&"damage_amount"), 0.0)


func test_configured_damage_roots_exclude_unrelated_meshes_and_health_subtrees():
  var entity := Node3D.new()
  var body := _add_mesh(entity)
  var accessory := _add_mesh(body)
  var unselected_mesh := _add_mesh(entity)
  var health := _attach_health(entity)
  var unit_frame_mesh := _add_mesh(health)

  var custom_overlay := ShaderMaterial.new()
  custom_overlay.shader = load("res://Assets/Shaders/damage_character.gdshader")
  health.damage_overlay_material = custom_overlay
  health.damage_model_roots.assign([body, accessory, unit_frame_mesh, null])
  add_child_autofree(entity)

  assert_same(body.material_overlay, custom_overlay, "A root that is a mesh should receive the overlay")
  assert_same(accessory.material_overlay, custom_overlay)
  assert_null(unselected_mesh.material_overlay)
  assert_null(unit_frame_mesh.material_overlay, "Explicit roots must not bypass subtree exclusions")


func test_nested_damageable_entity_keeps_its_own_damage_amount():
  var entity := Node3D.new()
  var mesh := _add_mesh(entity)
  var health := _attach_health(entity)
  var nested_entity := Node3D.new()
  entity.add_child(nested_entity)
  var nested_mesh := _add_mesh(nested_entity)
  var nested_health := _attach_health(nested_entity)
  health.damage_model_roots.assign([entity, nested_mesh])
  add_child_autofree(entity)

  nested_health.take_damage(750)
  health.take_damage(250)

  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)
  assert_eq(nested_mesh.get_instance_shader_parameter(&"damage_amount"), 0.75,
    "Neither recursive traversal nor a root inside the nested entity should claim its mesh")


func test_damage_overlay_can_be_disabled_without_losing_an_existing_overlay():
  var entity := Node3D.new()
  var mesh := _add_mesh(entity)
  var existing_overlay := StandardMaterial3D.new()
  mesh.material_overlay = existing_overlay
  var health := _attach_health(entity)
  health.damage_overlay_enabled = false
  add_child_autofree(entity)

  health.take_damage(250)
  assert_same(mesh.material_overlay, existing_overlay)
  assert_null(mesh.get_instance_shader_parameter(&"damage_amount"))

  health.damage_overlay_enabled = true
  assert_is(mesh.material_overlay, ShaderMaterial)
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)

  health.damage_overlay_enabled = false
  health.take_damage(250)
  assert_same(mesh.material_overlay, existing_overlay, "Disabling should restore the original overlay")
  assert_null(mesh.get_instance_shader_parameter(&"damage_amount"))


func test_damage_amount_tracks_direct_health_changes_and_stays_in_range():
  var entity := Node3D.new()
  var mesh := _add_mesh(entity)
  var health := _make_health(entity)

  health.hitpoints = 750
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)
  health.max_hitpoints = 1500
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.5)
  health.hitpoints = 1750
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.0)
  health.take_damage(2000)
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 1.0)
  health.max_hitpoints = 0
  assert_eq(mesh.get_instance_shader_parameter(&"damage_amount"), 0.0)


func test_damage_overlay_uses_the_model_installed_during_entity_ready():
  var entity := Node3D.new()
  var placeholder := _add_mesh(entity)
  var replacement := MeshInstance3D.new()
  replacement.mesh = BoxMesh.new()
  entity.ready.connect(func() -> void:
    entity.remove_child(placeholder)
    placeholder.free()
    entity.add_child(replacement)
  , CONNECT_ONE_SHOT)
  var health := _make_health(entity)

  health.take_damage(250)
  assert_is(replacement.material_overlay, ShaderMaterial)
  assert_eq(replacement.get_instance_shader_parameter(&"damage_amount"), 0.25)


func test_damage_updates_continue_after_a_cached_mesh_is_freed():
  var entity := Node3D.new()
  var removed_mesh := _add_mesh(entity)
  var remaining_mesh := _add_mesh(entity)
  var health := _make_health(entity)

  removed_mesh.free()
  health.take_damage(250)

  assert_eq(remaining_mesh.get_instance_shader_parameter(&"damage_amount"), 0.25)


func test_character_damage_offset_is_shared_stable_and_unique_per_entity():
  var material := preload("res://Assets/Materials/Damage/damage_survivor.tres")
  var offsets: Array[Vector2] = []
  for i in range(2):
    var entity := Node3D.new()
    var body := _add_mesh(entity)
    var head := _add_mesh(entity)
    var health := _attach_health(entity)
    health.damage_overlay_material = material
    add_child_autofree(entity)

    var offset: Vector2 = body.get_instance_shader_parameter(&"damage_offset")
    offsets.append(offset)
    assert_eq(head.get_instance_shader_parameter(&"damage_offset"), offset)
    health.hitpoints /= 2
    assert_eq(body.get_instance_shader_parameter(&"damage_offset"), offset)
    health.damage_overlay_enabled = false
    assert_null(body.get_instance_shader_parameter(&"damage_offset"))
    health.damage_overlay_enabled = true
    assert_eq(body.get_instance_shader_parameter(&"damage_offset"), offset)
  assert_ne(offsets[0], offsets[1])


func test_survivor_roster_tracks_spawn_damage_and_death():
  var roster := preload("res://Stages/UI/main_ui/survivor_roster.gd").new()
  add_child_autofree(roster)
  var health := _make_health(_make_survivor_parent("Vera"))
  await get_tree().process_frame
  await get_tree().process_frame
  assert_eq(roster.get_child_count(), 1)
  var contents := roster.get_child(0).get_node("Contents")
  assert_eq(contents.get_child(1).text, "Vera")
  health.take_damage(10)
  await get_tree().process_frame
  await get_tree().process_frame
  assert_eq(contents.get_node("HP").value, float(health.hitpoints))
  health.take_damage(health.hitpoints)
  await get_tree().process_frame
  assert_eq(roster.get_child_count(), 0)


func test_unit_frame_overlay_only_appears_while_action_held():
  var overlay := preload("res://Stages/UI/main_ui/unit_frame_overlay.gd").new()
  add_child_autofree(overlay)
  overlay._process(0)
  assert_false(overlay.visible)
  Input.action_press(&"show_unit_frames")
  overlay._process(0)
  assert_true(overlay.visible)
  Input.action_release(&"show_unit_frames")
  overlay._process(0)
  assert_false(overlay.visible)


func test_overlapping_bars_separate_toward_their_respective_anchors():
  var overlay := preload("res://Stages/UI/main_ui/unit_frame_overlay.gd").new()
  add_child_autofree(overlay)
  var rect := Rect2(100, 100, 54, 7)
  var occupied: Array[Rect2] = [rect]
  assert_lt(overlay._place_bar(rect, occupied, false).end.y, rect.position.y)
  assert_gt(overlay._place_bar(rect, occupied, true).position.y, rect.end.y)


func test_roster_cards_show_the_matching_skin_and_visible_face_pixels():
  var roster := preload("res://Stages/UI/main_ui/survivor_roster.gd").new()
  add_child_autofree(roster)
  var survivor := Node3D.new()
  var script := GDScript.new()
  script.source_code = "extends Node3D\nvar skin_material: StandardMaterial3D"
  assert_eq(script.reload(), OK)
  survivor.set_script(script)
  add_child_autofree(survivor)
  var skins: Array[String] = [""]
  for file in ResourceLoader.list_directory("res://Assets/Textures/"):
    if file.begins_with("survivor") and file.get_extension() == "material":
      skins.append(file.get_basename())
  assert_true(skins.has("survivorFemaleA"))
  assert_true(skins.has("survivorMaleB"))
  for skin in skins:
    var expected: String = skin if skin != "" else "survivorMaleB"
    survivor.set("skin_material", load("res://Assets/Textures/%s.material" % skin) if skin != "" else null)
    var card := roster._make_card(survivor)
    add_child_autofree(card)
    var portrait := card.get_node("Contents").get_child(0) as TextureRect
    var path := "res://Assets/Portraits/%s.png" % expected
    assert_true(ResourceLoader.exists(path), "Missing portrait for " + expected)
    assert_eq(portrait.texture.resource_path, path)
    var image := portrait.texture.get_image()
    var center := image.get_size() / 2
    assert_gt(image.get_pixelv(center).a, 0.9)
    assert_lt(image.get_pixel(0, 0).a, 0.1)
    # Idle shoulders should slope down inside the frame. A T-pose spans both edges.
    for x in [0, image.get_width() - 1]:
      var edge_alpha := 0.0
      for y in range(center.y, image.get_height()):
        edge_alpha = maxf(edge_alpha, image.get_pixel(x, y).a)
      assert_lt(edge_alpha, 0.1, "Arms should be lowered in the idle portrait")
