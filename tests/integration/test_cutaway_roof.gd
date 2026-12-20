extends GutTest

const MAIN_SCENE := preload("res://Stages/Game/main/main.tscn")
const POOL_PARTY := preload("res://Stages/Scenarios/scenario_pool_party.tscn")
const CUTAWAY_ROOF := preload("res://Common/Effects/cutaway_roof/cutaway_roof.tscn")

var viewport: SubViewport
var rig: Main_CameraController


func before_each() -> void:
  viewport = add_child_autofree(SubViewport.new())
  viewport.size = Vector2i(960, 540)
  var main := MAIN_SCENE.instantiate()
  rig = main.get_node("CameraRig") as Main_CameraController
  main.remove_child(rig)
  main.free()
  viewport.add_child(rig)
  rig.input_enabled = false


func test_pool_party_roof_opens_where_the_gameplay_camera_is_focused() -> void:
  var scenario := POOL_PARTY.instantiate()
  var house: Node3D = scenario.get_node("MainHouse")
  var pool_center: Vector3 = scenario.get_node("MainHouseYard/Pool").position
  pool_center.y = 0
  var roof := house.get_node_or_null("House/CutawayRoof") as Node3D
  assert_not_null(roof, "Pool Party has a cutaway roof over the central house")
  if not roof:
    scenario.free()
    return
  assert_true("editor_preview_transparency" in roof, "The roof exposes a preview setting in the Inspector")
  roof.set("editor_preview_transparency", 0.6)
  scenario.remove_child(house)
  scenario.free()
  viewport.add_child(house)
  await wait_process_frames(2)

  var model_roof := house.get_node("House/House/Roof") as Node3D
  var visible_roof := _find_roof_surface(model_roof, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
  var shadow_roof := _find_roof_surface(roof, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
  assert_not_null(visible_roof, "The supplied model provides the visible roof")
  assert_not_null(shadow_roof, "A matching shadow-only roof is present")
  if not visible_roof or not shadow_roof:
    return

  rig.global_position = pool_center
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "Looking at the pool leaves the roof on")
  assert_eq(visible_roof.transparency, 0.0, "The roof is opaque well outside the house")

  # The street-side eave is 12.58 m east of the imported model's origin.
  var halfway := house.to_global(Vector3(12.58, 0, 0)) + Vector3.RIGHT * 1.5
  halfway.y = 0.0 # Gameplay focuses on the ground plane even when the house is elevated.
  rig.global_position = halfway
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "The roof is visible within the fade band")
  assert_almost_eq(visible_roof.transparency, 0.5, 0.01, "Halfway through the fade band, the roof is partly transparent")
  assert_true(shadow_roof.is_visible_in_tree(), "Fading the roof keeps its shadow active")

  rig.global_position = house.global_position
  await wait_process_frames(2)
  for part: MeshInstance3D in model_roof.find_children("*", "MeshInstance3D", true, false):
    assert_false(part.is_visible_in_tree(), "Looking inside the house hides %s" % part.name)
  var floor_mesh := house.get_node("House/House/Floors/Floor_Oak") as MeshInstance3D
  assert_true(floor_mesh.is_visible_in_tree(), "Opening the roof reveals the floor")
  assert_true(shadow_roof.is_visible_in_tree(), "The cutaway leaves the shadow caster active")

  # Just inside the east wall, but the center ray can miss the roof at eave height.
  rig.global_position = house.to_global(Vector3(11.5, 0, 0))
  rig.yaw_pivot.rotate_y(PI / 2.0)
  for size: float in [15.0, 100.0]:
    rig.camera.size = size
    await wait_process_frames(2)
    assert_false(visible_roof.is_visible_in_tree(), "Rotation and zoom leave the centered interior open")

  rig.global_position = house.to_global(Vector3(-10, 0, -10))
  await wait_process_frames(2)
  assert_false(visible_roof.is_visible_in_tree(), "The house's side wing also opens")

  rig.global_position = house.to_global(Vector3(-10, 0, 10))
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "The yard beside the side wing is outside the footprint")
  assert_eq(visible_roof.transparency, 0.0, "The yard stays outside the fade band too")

  rig.global_position = house.global_position
  await wait_process_frames(2)
  rig.global_position = halfway
  await wait_process_frames(2)
  assert_almost_eq(visible_roof.transparency, 0.5, 0.01, "Panning out reverses the fade")
  rig.global_position = pool_center
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "Panning away puts the roof back")
  assert_true(shadow_roof.is_visible_in_tree(), "The same caster remains active after the roof closes")


func test_cutaway_uses_the_referenced_mesh_and_ignores_its_own_children() -> void:
  var box := BoxMesh.new()
  box.size = Vector3(4, 0.5, 2)
  var mesh := MeshInstance3D.new()
  mesh.mesh = box
  mesh.position = Vector3(4, 5, 6)
  mesh.rotation.y = PI / 2.0
  viewport.add_child(mesh)

  var roof := CUTAWAY_ROOF.instantiate() as Effect_CutawayRoof
  roof.roof_root = mesh
  var unrelated := MeshInstance3D.new()
  unrelated.mesh = box
  unrelated.position = Vector3(5.5, 0, 6)
  roof.add_child(unrelated)
  viewport.add_child(roof)

  rig.global_position = Vector3(4, 0, 7.5)
  await wait_process_frames(2)
  assert_false(mesh.is_visible_in_tree(), "The cutaway follows the longer side of the rotated roof")
  assert_true(unrelated.is_visible_in_tree(), "The effect only hides the referenced geometry")

  rig.global_position = unrelated.global_position
  await wait_process_frames(2)
  assert_true(mesh.is_visible_in_tree(), "The cutaway stops beyond the shorter side")


func test_unassigned_cutaway_leaves_its_children_visible() -> void:
  var roof := CUTAWAY_ROOF.instantiate()
  var mesh := MeshInstance3D.new()
  mesh.mesh = BoxMesh.new()
  roof.add_child(mesh)
  viewport.add_child(roof)

  rig.global_position = mesh.global_position
  await wait_process_frames(2)
  assert_true(mesh.is_visible_in_tree(), "An empty Roof Root does not select the effect's children")


func test_single_l_shaped_mesh_preserves_its_notch_and_uses_both_fade_distances() -> void:
  var main_section := BoxMesh.new()
  main_section.size = Vector3(4, 0.5, 10)
  var wing := BoxMesh.new()
  wing.size = Vector3(8, 0.5, 5)
  var builder := SurfaceTool.new()
  builder.begin(Mesh.PRIMITIVE_TRIANGLES)
  builder.append_from(main_section, 0, Transform3D.IDENTITY)
  builder.append_from(wing, 0, Transform3D(Basis.IDENTITY, Vector3(-6, 0, -2.5)))
  var mesh := MeshInstance3D.new()
  mesh.mesh = builder.commit()
  mesh.position.y = 5.0
  viewport.add_child(mesh)

  var roof := CUTAWAY_ROOF.instantiate() as Effect_CutawayRoof
  roof.roof_root = mesh
  roof.fade_start_distance = 4.0
  roof.fade_end_distance = 1.0
  viewport.add_child(roof)

  rig.global_position = Vector3(-7, 0, 4.5)
  await wait_process_frames(2)
  assert_true(mesh.is_visible_in_tree(), "The notch is outside an L-shaped roof even when authored as one mesh")
  assert_eq(mesh.transparency, 0.0, "Outside the start distance the roof is opaque")

  rig.global_position = Vector3(-7, 0, 2.5)
  await wait_process_frames(2)
  assert_almost_eq(mesh.transparency, 0.5, 0.01, "The configured distances set the fade band")

  rig.global_position = Vector3(-7, 0, 0.75)
  await wait_process_frames(2)
  assert_false(mesh.is_visible_in_tree(), "The end distance can hide the roof just outside its edge")


func _find_roof_surface(roof: Node3D, casting: GeometryInstance3D.ShadowCastingSetting) -> GeometryInstance3D:
  for surface: GeometryInstance3D in roof.find_children("*", "GeometryInstance3D", true, false):
    if surface is CSGShape3D and not surface.is_root_shape():
      continue
    if surface.cast_shadow == casting:
      return surface
  return null
