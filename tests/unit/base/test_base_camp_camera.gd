extends GutTest

func test_zoom_clamps_to_range():
	var cam = BaseCampCamera.new()
	add_child_autofree(cam)
	
	cam.zoom_to(5.0, Vector2(512, 512))
	await get_tree().create_timer(0.3).timeout
	
	assert_lte(cam.zoom.x, cam.MAX_ZOOM)
	assert_eq(cam.zoom.x, cam.MAX_ZOOM)

func test_zoom_min_clamp():
	var cam = BaseCampCamera.new()
	add_child_autofree(cam)
	
	cam.zoom_to(0.1, Vector2(512, 512))
	await get_tree().create_timer(0.3).timeout
	
	assert_gte(cam.zoom.x, cam.MIN_ZOOM)
	assert_eq(cam.zoom.x, cam.MIN_ZOOM)

func test_pan_clamps_within_bounds():
	var cam = BaseCampCamera.new()
	add_child_autofree(cam)
	
	cam.position = Vector2(-1000, 2000)
	cam._clamp_pan()
	
	assert_gte(cam.position.x, -cam.PAN_MARGIN)
	assert_lte(cam.position.y, 1024 + cam.PAN_MARGIN)

func test_center_on_grid_resets():
	var cam = BaseCampCamera.new()
	add_child_autofree(cam)
	
	cam.position = Vector2(0, 0)
	cam.zoom = Vector2(0.5, 0.5)
	
	cam.center_on_grid()
	
	assert_eq(cam.position, Vector2(512, 512))
	assert_eq(cam.zoom, Vector2(1.0, 1.0))
