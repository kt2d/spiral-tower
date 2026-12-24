extends SceneTree

func _initialize() -> void:
	var wall_path := "res://assets/wall_sheet.png"
	if ResourceLoader.exists(wall_path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(wall_path))
		if img:
			var tile_w := img.get_width() / 4
			var tile_h := img.get_height() / 4
			var tile := img.get_region(Rect2i(0, 0, tile_w, tile_h))
			tile.save_png(ProjectSettings.globalize_path("res://assets/wall-tile.png"))
	quit()
