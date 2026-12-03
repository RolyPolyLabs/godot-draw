extends Control


@export var grid_size := Vector2i(64, 64)
@export var grid_line_color := Color(1.0, 1.0, 1.0, 0.14):
	set(value):
		grid_line_color = value
		if is_node_ready() and grid_overlay:
			grid_overlay.queue_redraw()
@export var grid_line_thickness: float = 1.0:
	set(value):
		grid_line_thickness = max(0.5, value)
		if is_node_ready() and grid_overlay:
			grid_overlay.queue_redraw()
@export var max_undo_steps: int = 50
@export var checkerboard_scale: int = 8:
	set(value):
		checkerboard_scale = max(1, value)
		if is_node_ready():
			_rebuild_checkerboard()
@export var brush_size: int = 1:
	set(value):
		brush_size = maxi(1, int(round(float(value))))
		if is_node_ready():
			_sync_brush_size_ui()

var active_tool: String = "draw"
var current_color: Color = Color.BLACK
var is_drawing: bool = false
var is_temp_erasing: bool = false
var is_drawing_line: bool = false
var last_pixel: Vector2i = Vector2i(-1, -1)
var line_start: Vector2i = Vector2i(-1, -1)
var line_current: Vector2i = Vector2i(-1, -1)

var image: Image
var preview_image: Image
var canvas_texture: ImageTexture
var preview_texture: ImageTexture
var checkerboard_texture: ImageTexture
var undo_stack: Array[Image] = []
var redo_stack: Array[Image] = []

var color_picker: ColorPickerButton
var clear_button: Button
var export_button: Button
var grid_toggle: Button
var undo_button: Button
var redo_button: Button
var h_slider: HSlider
var line_size_label: Label
var checkerboard: TextureRect
var pixel_canvas: TextureRect
var preview_canvas: TextureRect
var grid_overlay: Control
var save_dialog: FileDialog
var draw_button: BaseButton
var eraser_button: BaseButton
var eyedropper_button: BaseButton
var line_button: BaseButton


func _ready() -> void:
	checkerboard_scale = max(1, checkerboard_scale)
	grid_line_thickness = max(0.5, grid_line_thickness)
	brush_size = maxi(1, int(round(float(brush_size))))
	mouse_filter = Control.MOUSE_FILTER_PASS
	_resolve_nodes()
	_ensure_preview_canvas()
	_configure_mouse_filters()
	_init_canvas()
	_setup_ui()
	_set_active_tool("draw", true)
	_push_undo_snapshot()

func _resolve_nodes() -> void:
	color_picker = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/ColorPickerButton",
		"VBoxContain/TopBar/HBoxCont/ColorPickerButton",
		"HBoxContainer/ColorPickerButton",
		"ColorPickerButton"
	]) as ColorPickerButton
	clear_button = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/ClearButton",
		"VBoxContain/TopBar/HBoxCont/ClearButton",
		"HBoxContainer/ClearButton",
		"ClearButton"
	]) as Button
	export_button = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/ExportPngButton",
		"VBoxContain/TopBar/HBoxCont/ExportPngButton",
		"HBoxContainer/ExportPngButton",
		"ExportPngButton"
	]) as Button
	grid_toggle = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/GridToggleButton",
		"VBoxContain/TopBar/HBoxCont/GridToggleButton",
		"HBoxContainer/GridToggleButton",
		"GridToggleButton"
	]) as Button
	undo_button = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/UndoButton",
		"VBoxContain/TopBar/HBoxCont/UndoButton",
		"HBoxContainer/UndoButton",
		"UndoButton"
	]) as Button
	redo_button = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/RedoButton",
		"VBoxContain/TopBar/HBoxCont/RedoButton",
		"HBoxContainer/RedoButton",
		"RedoButton"
	]) as Button

	h_slider = _find_first([
		"VBoxContain/Second Bar/HBoxCont/HSlider",
		"VBoxContainer/Second Bar/HBoxContainer/HSlider",
		"VBoxContainer/SecondBar/HBoxContainer/HSlider",
		"Second Bar/HBoxCont/HSlider",
		"HSlider"
	]) as HSlider
	line_size_label = _find_first([
		"VBoxContain/Second Bar/HBoxCont/Line",
		"VBoxContainer/Second Bar/HBoxContainer/Line",
		"VBoxContainer/SecondBar/HBoxContainer/Line",
		"Second Bar/HBoxCont/Line",
		"Line"
	]) as Label

	checkerboard = _find_first([
		"VBoxContainer/Workspace/CanvasStack/Checkerboard",
		"VBoxContain/Workspace/CanvasStack/Checkerboard",
		"VBoxContainer/Workspace/HBoxContainer/CenterContainer/CanvasStack/Checkerboard",
		"Workspace/HBoxContainer/CenterContainer/CanvasStack/Checkerboard",
		"Workspace/CanvasStack/Checkerboard"
	]) as TextureRect
	pixel_canvas = _find_first([
		"VBoxContainer/Workspace/CanvasStack/PixelCanvas",
		"VBoxContain/Workspace/CanvasStack/PixelCanvas",
		"VBoxContainer/Workspace/HBoxContainer/CenterContainer/CanvasStack/PixelCanvas",
		"Workspace/HBoxContainer/CenterContainer/CanvasStack/PixelCanvas",
		"Workspace/CanvasStack/PixelCanvas"
	]) as TextureRect
	preview_canvas = _find_first([
		"VBoxContainer/Workspace/CanvasStack/PreviewCanvas",
		"VBoxContain/Workspace/CanvasStack/PreviewCanvas",
		"VBoxContainer/Workspace/HBoxContainer/CenterContainer/CanvasStack/PreviewCanvas",
		"Workspace/HBoxContainer/CenterContainer/CanvasStack/PreviewCanvas",
		"Workspace/CanvasStack/PreviewCanvas"
	]) as TextureRect
	grid_overlay = _find_first([
		"VBoxContainer/Workspace/CanvasStack/GridOverlay",
		"VBoxContain/Workspace/CanvasStack/GridOverlay",
		"VBoxContainer/Workspace/HBoxContainer/CenterContainer/CanvasStack/GridOverlay",
		"Workspace/HBoxContainer/CenterContainer/CanvasStack/GridOverlay",
		"Workspace/CanvasStack/GridOverlay"
	]) as Control

	save_dialog = _find_first(["SavePngDialog"]) as FileDialog

	draw_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/DrawButton",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/DrawButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/DrawButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/DrawButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/DrawButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/DrawButton"
	]) as BaseButton
	eraser_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/EraserButton",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/EraserButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/EraserButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/EraserButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/EraserButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/EraserButton"
	]) as BaseButton
	eyedropper_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/EyedropperButton",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/EyedropperButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/EyedropperButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/EyedropperButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/EyedropperButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/EyedropperButton"
	]) as BaseButton
	line_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/LineButton",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/LineButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/LineButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/LineButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/LineButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/LineButton"
	]) as BaseButton

	if draw_button == null:
		draw_button = find_child("DrawButton", true, false) as BaseButton
	if eraser_button == null:
		eraser_button = find_child("EraserButton", true, false) as BaseButton
	if eyedropper_button == null:
		eyedropper_button = find_child("EyedropperButton", true, false) as BaseButton
	if line_button == null:
		line_button = find_child("LineButton", true, false) as BaseButton
	if h_slider == null:
		h_slider = find_child("HSlider", true, false) as HSlider
	if line_size_label == null:
		line_size_label = find_child("Line", true, false) as Label
	if pixel_canvas == null:
		pixel_canvas = find_child("PixelCanvas", true, false) as TextureRect
	if preview_canvas == null:
		preview_canvas = find_child("PreviewCanvas", true, false) as TextureRect
	if grid_overlay == null:
		grid_overlay = find_child("GridOverlay", true, false) as Control
	if checkerboard == null:
		checkerboard = find_child("Checkerboard", true, false) as TextureRect
	if color_picker == null:
		color_picker = find_child("ColorPickerButton", true, false) as ColorPickerButton

func _ensure_preview_canvas() -> void:
	if preview_canvas == null and pixel_canvas != null and pixel_canvas.get_parent() != null:
		preview_canvas = TextureRect.new()
		preview_canvas.name = "PreviewCanvas"
		preview_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview_canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview_canvas.stretch_mode = TextureRect.STRETCH_SCALE
		var parent := pixel_canvas.get_parent()
		parent.add_child(preview_canvas)
		var canvas_idx: int = pixel_canvas.get_index()
		parent.move_child(preview_canvas, canvas_idx + 1)
		if grid_overlay != null and grid_overlay.get_parent() == parent:
			var grid_idx: int = grid_overlay.get_index()
			if preview_canvas.get_index() > grid_idx:
				parent.move_child(preview_canvas, grid_idx)

func _find_first(paths: Array[String]) -> Node:
	for path in paths:
		if has_node(path):
			return get_node(path)
	return null

func _configure_mouse_filters() -> void:
	if checkerboard:
		checkerboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if grid_overlay:
		grid_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if preview_canvas:
		preview_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if pixel_canvas:
		pixel_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
		if not pixel_canvas.gui_input.is_connected(_on_canvas_gui_input):
			pixel_canvas.gui_input.connect(_on_canvas_gui_input)

func _build_checkerboard_texture(cell_size: int) -> ImageTexture:
	var sq: int = max(1, cell_size)
	var checker_img := Image.create(sq * 2, sq * 2, false, Image.FORMAT_RGBA8)
	var light := Color(0.78, 0.78, 0.78, 1.0)
	var dark := Color(0.58, 0.58, 0.58, 1.0)

	for y in range(sq * 2):
		for x in range(sq * 2):
			var is_light: bool = ((x / sq) + (y / sq)) % 2 == 0
			checker_img.set_pixel(x, y, light if is_light else dark)

	return ImageTexture.create_from_image(checker_img)

func _rebuild_checkerboard() -> void:
	checkerboard_texture = _build_checkerboard_texture(checkerboard_scale)
	if checkerboard:
		checkerboard.texture = checkerboard_texture
		checkerboard.stretch_mode = TextureRect.STRETCH_TILE
		checkerboard.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _init_canvas() -> void:
	image = Image.create(grid_size.x, grid_size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	canvas_texture = ImageTexture.create_from_image(image)
	if pixel_canvas:
		pixel_canvas.texture = canvas_texture
		pixel_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	preview_image = Image.create(grid_size.x, grid_size.y, false, Image.FORMAT_RGBA8)
	preview_image.fill(Color(0, 0, 0, 0))
	preview_texture = ImageTexture.create_from_image(preview_image)
	if preview_canvas:
		preview_canvas.texture = preview_texture
		preview_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_rebuild_checkerboard()

	if grid_overlay:
		if not grid_overlay.draw.is_connected(_on_grid_overlay_draw):
			grid_overlay.draw.connect(_on_grid_overlay_draw)
		if not grid_overlay.resized.is_connected(_on_grid_overlay_resized):
			grid_overlay.resized.connect(_on_grid_overlay_resized)
		grid_overlay.visible = grid_toggle.button_pressed if grid_toggle else true
		grid_overlay.queue_redraw()

func _on_grid_overlay_resized() -> void:
	if grid_overlay:
		grid_overlay.queue_redraw()

func _on_grid_overlay_draw() -> void:
	if not grid_overlay or grid_size.x <= 0 or grid_size.y <= 0:
		return
	var overlay_size: Vector2 = grid_overlay.size
	if overlay_size.x <= 0.0 or overlay_size.y <= 0.0:
		return

	var thickness: float = max(0.5, grid_line_thickness)
	var cell_w: float = overlay_size.x / float(grid_size.x)
	var cell_h: float = overlay_size.y / float(grid_size.y)

	for x in range(grid_size.x + 1):
		var px: float = float(x) * cell_w
		grid_overlay.draw_line(Vector2(px, 0.0), Vector2(px, overlay_size.y), grid_line_color, thickness)

	for y in range(grid_size.y + 1):
		var py: float = float(y) * cell_h
		grid_overlay.draw_line(Vector2(0.0, py), Vector2(overlay_size.x, py), grid_line_color, thickness)

func _setup_ui() -> void:
	if draw_button:
		draw_button.toggle_mode = true
		if not draw_button.toggled.is_connected(_on_draw_button_toggled):
			draw_button.toggled.connect(_on_draw_button_toggled)
	if eraser_button:
		eraser_button.toggle_mode = true
		if not eraser_button.toggled.is_connected(_on_eraser_button_toggled):
			eraser_button.toggled.connect(_on_eraser_button_toggled)
	if eyedropper_button:
		eyedropper_button.toggle_mode = true
		if not eyedropper_button.toggled.is_connected(_on_eyedropper_button_toggled):
			eyedropper_button.toggled.connect(_on_eyedropper_button_toggled)
	if line_button:
		line_button.toggle_mode = true
		if not line_button.toggled.is_connected(_on_line_button_toggled):
			line_button.toggled.connect(_on_line_button_toggled)
	if h_slider:
		h_slider.min_value = 1.0
		h_slider.max_value = maxf(float(h_slider.max_value), 16.0)
		h_slider.step = 1.0
		h_slider.rounded = true
		h_slider.set_value_no_signal(float(brush_size))
		if not h_slider.value_changed.is_connected(_on_brush_size_changed):
			h_slider.value_changed.connect(_on_brush_size_changed)
	_sync_brush_size_ui()
	if color_picker:
		current_color = color_picker.color
		if not color_picker.color_changed.is_connected(_on_color_changed):
			color_picker.color_changed.connect(_on_color_changed)
	if clear_button and not clear_button.pressed.is_connected(clear_canvas):
		clear_button.pressed.connect(clear_canvas)
	if export_button and not export_button.pressed.is_connected(_on_export_pressed):
		export_button.pressed.connect(_on_export_pressed)
	if grid_toggle:
		grid_toggle.toggle_mode = true
		if not grid_toggle.toggled.is_connected(_on_grid_toggled):
			grid_toggle.toggled.connect(_on_grid_toggled)
	if undo_button and not undo_button.pressed.is_connected(undo):
		undo_button.pressed.connect(undo)
	if redo_button and not redo_button.pressed.is_connected(redo):
		redo_button.pressed.connect(redo)
	if save_dialog and not save_dialog.file_selected.is_connected(_save_png_to_path):
		save_dialog.file_selected.connect(_save_png_to_path)

func _on_brush_size_changed(value: float) -> void:
	brush_size = maxi(1, int(round(value)))

func _sync_brush_size_ui() -> void:
	if h_slider and int(round(h_slider.value)) != brush_size:
		h_slider.set_value_no_signal(float(brush_size))
	if line_size_label:
		line_size_label.text = "%d px" % brush_size

func _execute_command(command_id: String) -> void:
	match command_id:
		"tool_draw":
			_set_active_tool("draw", true)
		"tool_eraser":
			_set_active_tool("eraser", true)
		"tool_eyedropper":
			_set_active_tool("eyedropper", true)
		"tool_line":
			_set_active_tool("line", true)
		"toggle_grid":
			var next_state := not grid_overlay.visible if grid_overlay else true
			if grid_toggle:
				grid_toggle.button_pressed = next_state
			else:
				_on_grid_toggled(next_state)
		"undo":
			undo()
		"redo":
			redo()
		"clear_canvas":
			clear_canvas()
		"export_png":
			_on_export_pressed()

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return

	var command_id := ""
	if key_event.ctrl_pressed and key_event.keycode == KEY_Z:
		command_id = "undo"
	elif key_event.ctrl_pressed and key_event.keycode == KEY_Y:
		command_id = "redo"
	elif key_event.ctrl_pressed and key_event.keycode == KEY_S:
		command_id = "export_png"
	elif not key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		match key_event.keycode:
			KEY_B: command_id = "tool_draw"
			KEY_E: command_id = "tool_eraser"
			KEY_I: command_id = "tool_eyedropper"
			KEY_L: command_id = "tool_line"
			KEY_G: command_id = "toggle_grid"
			KEY_DELETE: command_id = "clear_canvas"

	if command_id != "":
		_execute_command(command_id)
		accept_event()

func _on_canvas_gui_input(event: InputEvent) -> void:
	if not pixel_canvas or image == null:
		return
	var rect_size: Vector2 = pixel_canvas.size
	if rect_size.x <= 0.0 or rect_size.y <= 0.0:
		return

	var local_pos: Vector2
	if event is InputEventMouseButton:
		local_pos = event.position
	elif event is InputEventMouseMotion:
		local_pos = event.position
	else:
		return

	var px: int = int(floor((local_pos.x / rect_size.x) * float(grid_size.x)))
	var py: int = int(floor((local_pos.y / rect_size.y) * float(grid_size.y)))
	var coord: Vector2i = Vector2i(px, py)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if is_temp_erasing:
				return
			if _is_valid_pixel(coord):
				if active_tool == "eyedropper":
					_sample_pixel_color(coord)
					return
				if active_tool == "line":
					is_drawing_line = true
					line_start = coord
					line_current = coord
					_update_line_preview(line_start, line_current)
					return
				is_drawing = true
				last_pixel = coord
				_paint_pixel(coord)
				_refresh_texture()
		else:
			if is_drawing_line:
				var end_coord: Vector2i = coord if _is_valid_pixel(coord) else line_current
				is_drawing_line = false
				_clear_line_preview()
				if _is_valid_pixel(line_start) and _is_valid_pixel(end_coord):
					_commit_line(line_start, end_coord)
				line_start = Vector2i(-1, -1)
				line_current = Vector2i(-1, -1)
			elif is_drawing:
				is_drawing = false
				last_pixel = Vector2i(-1, -1)
				_push_undo_snapshot()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if not is_drawing and not is_drawing_line and _is_valid_pixel(coord):
				is_temp_erasing = true
				last_pixel = coord
				_paint_pixel(coord)
				_refresh_texture()
		else:
			if is_temp_erasing:
				is_temp_erasing = false
				last_pixel = Vector2i(-1, -1)
				_push_undo_snapshot()
	elif event is InputEventMouseMotion:
		if is_drawing_line:
			var target_coord: Vector2i = coord if _is_valid_pixel(coord) else line_current
			if target_coord != line_current:
				line_current = target_coord
				_update_line_preview(line_start, line_current)
		elif (is_drawing or is_temp_erasing) and _is_valid_pixel(coord) and coord != last_pixel:
			_paint_line(last_pixel, coord)
			last_pixel = coord
			_refresh_texture()

func _is_valid_pixel(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.y >= 0 and coord.x < grid_size.x and coord.y < grid_size.y

func _get_paint_color() -> Color:
	if is_temp_erasing or active_tool == "eraser":
		return Color(0, 0, 0, 0)
	return current_color

func _sample_pixel_color(coord: Vector2i) -> void:
	if image == null or not _is_valid_pixel(coord):
		return
	var sampled: Color = image.get_pixel(coord.x, coord.y)
	if sampled.a <= 0.0:
		_set_active_tool("draw", true)
		return
	current_color = sampled
	if color_picker:
		color_picker.color = current_color
	_set_active_tool("draw", true)

func _stamp_to_image(target_image: Image, coord: Vector2i, color: Color) -> void:
	if target_image == null:
		return
	var size: int = maxi(1, int(round(float(brush_size))))
	var half_low: int = int(floor(float(size - 1) / 2.0))
	var half_high: int = size - 1 - half_low

	for dy in range(-half_low, half_high + 1):
		for dx in range(-half_low, half_high + 1):
			var target := Vector2i(coord.x + dx, coord.y + dy)
			if _is_valid_pixel(target):
				target_image.set_pixel(target.x, target.y, color)

func _paint_pixel(coord: Vector2i) -> void:
	if image == null:
		return
	_stamp_to_image(image, coord, _get_paint_color())

func _get_line_points(from_coord: Vector2i, to_coord: Vector2i) -> Array[Vector2i]:
	var points: Array[Vector2i] = []
	var x0: int = from_coord.x
	var y0: int = from_coord.y
	var x1: int = to_coord.x
	var y1: int = to_coord.y
	var dx: int = abs(x1 - x0)
	var dy: int = -abs(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy

	while true:
		points.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy

	return points

func _paint_line(from_coord: Vector2i, to_coord: Vector2i) -> void:
	if image == null:
		return
	for pt in _get_line_points(from_coord, to_coord):
		_paint_pixel(pt)

func _update_line_preview(from_coord: Vector2i, to_coord: Vector2i) -> void:
	if preview_image == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	for pt in _get_line_points(from_coord, to_coord):
		_stamp_to_image(preview_image, pt, current_color)
	if preview_texture:
		preview_texture.update(preview_image)

func _clear_line_preview() -> void:
	if preview_image == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	if preview_texture:
		preview_texture.update(preview_image)

func _commit_line(from_coord: Vector2i, to_coord: Vector2i) -> void:
	if image == null:
		return
	_paint_line(from_coord, to_coord)
	_refresh_texture()
	_push_undo_snapshot()

func _refresh_texture() -> void:
	if canvas_texture and image:
		canvas_texture.update(image)

func _on_draw_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("draw", true)
	elif active_tool == "draw" and draw_button:
		draw_button.set_pressed_no_signal(true)

func _on_eraser_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("eraser", true)
	elif active_tool == "eraser" and eraser_button:
		eraser_button.set_pressed_no_signal(true)

func _on_eyedropper_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("eyedropper", true)
	elif active_tool == "eyedropper" and eyedropper_button:
		eyedropper_button.set_pressed_no_signal(true)

func _on_line_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("line", true)
	elif active_tool == "line" and line_button:
		line_button.set_pressed_no_signal(true)

func _set_active_tool(tool_name: String, pressed: bool) -> void:
	if not pressed:
		return
	if is_drawing_line:
		is_drawing_line = false
		_clear_line_preview()
		line_start = Vector2i(-1, -1)
		line_current = Vector2i(-1, -1)
	active_tool = tool_name
	if draw_button:
		draw_button.set_pressed_no_signal(active_tool == "draw")
	if eraser_button:
		eraser_button.set_pressed_no_signal(active_tool == "eraser")
	if eyedropper_button:
		eyedropper_button.set_pressed_no_signal(active_tool == "eyedropper")
	if line_button:
		line_button.set_pressed_no_signal(active_tool == "line")

func _on_color_changed(new_color: Color) -> void:
	current_color = new_color

func _on_grid_toggled(pressed: bool) -> void:
	if grid_overlay:
		grid_overlay.visible = pressed
		grid_overlay.queue_redraw()

func clear_canvas() -> void:
	if image == null:
		return
	image.fill(Color(0, 0, 0, 0))
	_clear_line_preview()
	_refresh_texture()
	_push_undo_snapshot()

func _push_undo_snapshot() -> void:
	if image == null:
		return
	undo_stack.append(image.duplicate())
	while max_undo_steps > 0 and undo_stack.size() > max_undo_steps + 1:
		undo_stack.pop_front()
	redo_stack.clear()

func undo() -> void:
	if undo_stack.size() <= 1:
		return
	var current_snapshot: Image = undo_stack.pop_back()
	redo_stack.append(current_snapshot)
	image = undo_stack.back().duplicate()
	_refresh_texture()

func redo() -> void:
	if redo_stack.is_empty():
		return
	var next_snapshot: Image = redo_stack.pop_back()
	undo_stack.append(next_snapshot.duplicate())
	image = next_snapshot.duplicate()
	_refresh_texture()

func _on_export_pressed() -> void:
	if OS.has_feature("web"):
		_export_png_web()
	elif save_dialog:
		save_dialog.popup_centered()
	else:
		_save_png_to_path("user://canvas.png")

func _save_png_to_path(path: String) -> void:
	if image:
		image.save_png(path)

func _export_png_web() -> void:
	if image == null:
		return
	var png_bytes: PackedByteArray = image.save_png_to_buffer()
	var base64_data: String = Marshalls.raw_to_base64(png_bytes)
	var js_code: String = """
		(function() {
			const byteCharacters = atob('%s');
			const byteNumbers = new Array(byteCharacters.length);
			for (let i = 0; i < byteCharacters.length; i++) {
				byteNumbers[i] = byteCharacters.charCodeAt(i);
			}
			const byteArray = new Uint8Array(byteNumbers);
			const blob = new Blob([byteArray], { type: 'image/png' });
			const url = URL.createObjectURL(blob);
			const a = document.createElement('a');
			a.href = url;
			a.download = 'pixel_art.png';
			document.body.appendChild(a);
			a.click();
			document.body.removeChild(a);
			URL.revokeObjectURL(url);
		})();
	""" % base64_data
	JavaScriptBridge.eval(js_code, true)
