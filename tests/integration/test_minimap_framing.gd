extends GutTest

const MAIN_SCENE := preload("res://Stages/Game/main/main.tscn")
const SCENARIO_CENTER := Vector3(55.0, 0.0, -35.0)


func test_minimap_outlines_the_gameplay_view_as_the_camera_moves() -> void:
  if DisplayServer.get_name() == "headless":
    pending("Requires a display driver to sample the rendered Minimap.")
    return

  var main := _start_scenario(_make_collider_scenario())
  var viewport := main.get_viewport() as SubViewport
  var minimap := main.get_node("UI/Minimap") as UI_Minimap
  minimap.update_timer.stop() # Camera movement should not wait for a marker refresh.
  main.camera_controller.global_position = SCENARIO_CENTER
  main.camera_controller.yaw_pivot.rotation.y = 0.0
  main.camera.size = 9.0

  # A 16 x 9 view at 45 degrees covers 16 x 12.73 of the 40-unit wide ground.
  await _check_outline(viewport, minimap, Rect2i(45, 51, 60, 48))
  main.camera_controller.global_position.x += 4.0
  await _check_outline(viewport, minimap, Rect2i(60, 51, 60, 48))
  main.camera.size = 6.0
  await _check_outline(viewport, minimap, Rect2i(70, 59, 40, 32))
  viewport.size = Vector2i(540, 540)
  await _check_outline(viewport, minimap, Rect2i(79, 59, 22, 32))
  main.camera_controller.yaw_pivot.rotation.y = PI / 2.0
  await _check_outline(viewport, minimap, Rect2i(64, 74, 22, 32))

  # At this yaw the ground spans x=30..120. The view extends into the padding.
  main.camera.size = 28.0
  await wait_process_frames(2)
  await RenderingServer.frame_post_draw
  var image := viewport.get_texture().get_image()
  var origin := Vector2i(minimap.get_global_rect().position)
  assert_gt(image.get_pixelv(origin + Vector2i(75, 15)).r, 0.6, "Top edge crosses the ground")
  assert_lt(image.get_pixelv(origin + Vector2i(25, 15)).r, 0.2, "Outline stops at the ground")


func _check_outline(viewport: SubViewport, minimap: UI_Minimap, expected: Rect2i) -> void:
  await wait_process_frames(2)
  await RenderingServer.frame_post_draw
  var image := viewport.get_texture().get_image()
  var origin := Vector2i(minimap.get_global_rect().position)
  var center := expected.get_center()
  for point in [Vector2i(expected.position.x, center.y), Vector2i(expected.end.x, center.y),
      Vector2i(center.x, expected.position.y), Vector2i(center.x, expected.end.y)]:
    # Allow a pixel of rounding on the thin line over the green and blue fixture.
    var brightest := 0.0
    for x in range(-1, 2):
      for y in range(-1, 2):
        brightest = maxf(brightest, image.get_pixelv(origin + point + Vector2i(x, y)).r)
    assert_gt(brightest, 0.6, "Expected a view edge near %s for %s" % [point, expected])
  var left := origin + Vector2i(expected.position.x, center.y)
  assert_lt(image.get_pixelv(left + Vector2i(1, 0)).g, 0.9, "Dark rim contrasts with bright ground")
  assert_lt(image.get_pixelv(origin + center).r, 0.2, "Ground remains visible inside the outline")


func test_live_minimap_shows_ground_beyond_pan_limits_and_masks_padding_as_camera_turns() -> void:
  if DisplayServer.get_name() == "headless":
    pending("Requires a display driver to sample the rendered Minimap.")
    return

  var main := _start_scenario(_make_collider_scenario())
  var viewport := main.get_viewport() as SubViewport
  var minimap := main.get_node("UI/Minimap") as Control
  var origin := Vector2i(minimap.get_global_rect().position)

  # The blue landmark is east of the pan limits but still on the green ground.
  # The red apron lies outside the ground and should not show through the padding.
  for view in [[0.0, Vector2i(120, 75)], [PI / 4.0, Vector2i(103, 103)], [3.0 * PI / 4.0, Vector2i(47, 103)]]:
    main.camera_controller.yaw_pivot.rotation.y = view[0]
    await wait_process_frames(2)
    await RenderingServer.frame_post_draw
    var image := viewport.get_texture().get_image()
    var landmark: Vector2i = view[1]
    var landmark_color := image.get_pixelv(origin + landmark)
    assert_gt(landmark_color.b, 0.8, "Landmark beyond the pan limits is visible at yaw %s" % view[0])
    assert_gt(image.get_pixelv(origin + Vector2i(75, 75)).g, 0.8, "Ground is visible at the center")
    for corner in [Vector2i(2, 2), Vector2i(147, 2), Vector2i(2, 147), Vector2i(147, 147)]:
      var color := image.get_pixelv(origin + corner)
      assert_lt(maxf(color.r, color.g), 0.2, "Padding is masked at %s at yaw %s, got %s" % [corner, view[0], color])


func test_live_minimap_preserves_separate_ground_mesh_regions() -> void:
  if DisplayServer.get_name() == "headless":
    pending("Requires a display driver to sample the rendered Minimap.")
    return

  var scenario := _make_scenario()
  var landscape := Node3D.new()
  scenario.add_child(landscape)
  landscape.owner = scenario
  landscape.position = SCENARIO_CENTER
  landscape.rotation.y = PI / 2.0
  var blue := _add_plane(scenario, landscape, Vector2(10, 8), Vector3(10, 0, 0), Color.BLUE)
  var green := _add_plane(scenario, landscape, Vector2(10, 8), Vector3(-10, 0, 0), Color.GREEN)
  var ground_regions: Array[Node3D] = [blue, green]
  scenario.minimap_ground_regions = ground_regions

  var main := _start_scenario(_pack_scenario(scenario))
  var viewport := main.get_viewport() as SubViewport
  var minimap := main.get_node("UI/Minimap") as Control
  var origin := Vector2i(minimap.get_global_rect().position)
  for view in [[0.0, Vector2i(75, 25), Vector2i(75, 125)], [PI / 2.0, Vector2i(125, 75), Vector2i(25, 75)]]:
    main.camera_controller.yaw_pivot.rotation.y = view[0]
    await wait_process_frames(2)
    await RenderingServer.frame_post_draw
    var image := viewport.get_texture().get_image()
    assert_gt(image.get_pixelv(origin + view[1]).b, 0.8, "First ground region is visible")
    assert_gt(image.get_pixelv(origin + view[2]).g, 0.8, "Second ground region is visible")
    assert_lt(image.get_pixelv(origin + Vector2i(75, 75)).r, 0.2, "Scenery between regions is masked")


func _start_scenario(scenario: PackedScene) -> Node3D:
  var viewport := SubViewport.new()
  viewport.size = Vector2i(960, 540)
  viewport.own_world_3d = true
  viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
  add_child_autofree(viewport)
  var main := MAIN_SCENE.instantiate()
  main.scenario_scene = scenario
  viewport.add_child(main)
  main.camera_controller.enable_edge_scroll = false
  return main


func _make_scenario() -> Stage_Scenario:
  var scenario := Stage_Scenario.new()
  scenario.boundary_min_x = 45.0
  scenario.boundary_max_x = 65.0
  scenario.boundary_min_z = -41.0
  scenario.boundary_max_z = -29.0

  var spawner := System_EnemySpawner.new()
  scenario.add_child(spawner)
  spawner.owner = scenario
  scenario.enemy_spawner = spawner
  _add_plane(scenario, scenario, Vector2(200.0, 200.0), Vector3(0, -0.1, 0), Color.RED)
  return scenario


func _make_collider_scenario() -> PackedScene:
  var scenario := _make_scenario()
  var ground_body := StaticBody3D.new()
  scenario.add_child(ground_body)
  ground_body.owner = scenario
  ground_body.position = SCENARIO_CENTER - Vector3(0, 0.05, 0)
  var ground_collider := CollisionShape3D.new()
  ground_body.add_child(ground_collider)
  ground_collider.owner = scenario
  var ground_shape := BoxShape3D.new()
  ground_shape.size = Vector3(40, 0.1, 24)
  ground_collider.shape = ground_shape
  var ground_regions: Array[Node3D] = [ground_collider]
  scenario.minimap_ground_regions = ground_regions

  _add_plane(scenario, scenario, Vector2(40, 24), SCENARIO_CENTER, Color.GREEN)
  _add_plane(scenario, scenario, Vector2(3, 3), SCENARIO_CENTER + Vector3(12, 0.1, 0), Color.BLUE)
  return _pack_scenario(scenario)


func _pack_scenario(scenario: Stage_Scenario) -> PackedScene:
  var packed := PackedScene.new()
  assert_eq(packed.pack(scenario), OK)
  scenario.free()
  return packed


func _add_plane(scenario: Stage_Scenario, parent: Node3D, plane_size: Vector2, at: Vector3, color: Color) -> MeshInstance3D:
  var material := StandardMaterial3D.new()
  material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  material.albedo_color = color
  var plane := PlaneMesh.new()
  plane.size = plane_size
  plane.material = material
  var instance := MeshInstance3D.new()
  instance.mesh = plane
  instance.position = at
  parent.add_child(instance)
  instance.owner = scenario
  return instance
