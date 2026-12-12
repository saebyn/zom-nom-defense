extends GutTest

const MAIN_SCENE := preload("res://Stages/Game/main/main.tscn")
const POOL_PARTY := preload("res://Stages/Scenarios/scenario_pool_party.tscn")
const CUTAWAY_ROOF := preload("res://Common/Effects/cutaway_roof/cutaway_roof.tscn")
const HOUSE_CENTER := Vector3(58.5, 0, 0)
const POOL_CENTER := Vector3.ZERO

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
  var roof := scenario.get_node_or_null("MainHouseArea/CutawayRoof") as Node3D
  assert_not_null(roof, "Pool Party has a cutaway roof over the central house")
  if not roof:
    scenario.free()
    return
  roof.get_parent().remove_child(roof)
  scenario.free()
  viewport.add_child(roof)

  var visible_roof := _find_roof_surface(roof, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
  var shadow_roof := _find_roof_surface(roof, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
  assert_not_null(visible_roof, "The supplied model provides the visible roof")
  assert_not_null(shadow_roof, "A matching shadow-only roof is present")
  if not visible_roof or not shadow_roof:
    return

  rig.global_position = POOL_CENTER
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "Looking at the pool leaves the roof on")

  rig.global_position = HOUSE_CENTER
  await wait_process_frames(2)
  assert_false(visible_roof.is_visible_in_tree(), "Looking inside the house opens the roof")
  assert_true(shadow_roof.is_visible_in_tree(), "The cutaway leaves the shadow caster active")

  # Just inside the east wall, but the center ray can miss the roof at eave height.
  rig.global_position = Vector3(80.0, 0, 0)
  rig.yaw_pivot.rotate_y(PI / 2.0)
  for size: float in [15.0, 100.0]:
    rig.camera.size = size
    await wait_process_frames(2)
    assert_false(visible_roof.is_visible_in_tree(), "Rotation and zoom leave the centered interior open")

  rig.global_position = Vector3(29, 0, -10)
  await wait_process_frames(2)
  assert_false(visible_roof.is_visible_in_tree(), "The house's side wing also opens")

  rig.global_position = Vector3(29, 0, 10)
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "The yard beside the side wing is outside the footprint")

  rig.global_position = HOUSE_CENTER
  await wait_process_frames(2)
  rig.global_position = POOL_CENTER
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "Panning away puts the roof back")
  assert_true(shadow_roof.is_visible_in_tree(), "The same caster remains active after the roof closes")


func test_cutaway_accepts_an_authored_mesh_and_a_rotated_footprint() -> void:
  var mesh := MeshInstance3D.new()
  mesh.mesh = BoxMesh.new()
  var custom_geometry := PackedScene.new()
  assert_eq(custom_geometry.pack(mesh), OK)
  mesh.free()

  var roof := CUTAWAY_ROOF.instantiate()
  roof.roof_geometry = custom_geometry
  roof.footprint = PackedVector2Array([
    Vector2(-2, -1), Vector2(2, -1), Vector2(2, 1), Vector2(-2, 1),
  ])
  roof.position = Vector3(4, 0, 6)
  roof.rotation.y = PI / 2.0
  viewport.add_child(roof)

  var visible_roof := _find_roof_surface(roof, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
  assert_is(visible_roof, MeshInstance3D)
  if not visible_roof:
    return

  rig.global_position = Vector3(4, 0, 7.5)
  await wait_process_frames(2)
  assert_false(visible_roof.is_visible_in_tree(), "The cutaway follows the longer side of the rotated roof")

  rig.global_position = Vector3(5.5, 0, 6)
  await wait_process_frames(2)
  assert_true(visible_roof.is_visible_in_tree(), "The cutaway stops beyond the shorter side")


func _find_roof_surface(roof: Node3D, casting: GeometryInstance3D.ShadowCastingSetting) -> GeometryInstance3D:
  for surface: GeometryInstance3D in roof.find_children("*", "GeometryInstance3D", true, false):
    if surface is CSGShape3D and not surface.is_root_shape():
      continue
    if surface.cast_shadow == casting:
      return surface
  return null
