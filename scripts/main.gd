extends Control

@export var grid_size := Vector2i(64, 64)
@export var grid_line_color := Color(1.0, 1.0, 1.0, 0.14)
@export var max_undo_steps: int = 50

@onready var color_picker: ColorPickerButton = $VBoxContainer/TopBar/HBoxContainer/ColorPickerButton
@onready var clear_button: Button = $VBoxContainer/TopBar/HBoxContainer/ClearButton
@onready var export_button: Button = $VBoxContainer/TopBar/HBoxContainer/ExportPngButton
@onready var grid_toggle: Button = $VBoxContainer/TopBar/HBoxContainer/GridToggleButton
@onready var undo_button: Button = $VBoxContainer/TopBar/HBoxContainer/UndoButton
@onready var redo_button: Button = $VBoxContainer/TopBar/HBoxContainer/RedoButton
@onready var checkerboard: TextureRect = $VBoxContainer/Workspace/CanvasStack/Checkerboard
@onready var pixel_canvas: TextureRect = $VBoxContainer/Workspace/CanvasStack/PixelCanvas
@onready var grid_overlay: Control = $VBoxContainer/Workspace/CanvasStack/GridOverlay
@onready var save_dialog: FileDialog = $SavePngDialog

var frames: Array[Image] = []
var current_frame_idx: int = 0
var canvas_texture: ImageTexture

var undo_stack: Array[Image] = []
var redo_stack: Array[Image] = []

var current_color: Color = Color.BLACK
var show_grid: bool = true
var is_drawing: bool = false
var last_pixel := Vector2i(-1, -1)

func _ready() -> void:
	_setup_checkerboard()
	_init_project(grid_size)

	if color_picker:
		color_picker.color = current_color
		color_picker.color_changed.connect(_on_color_changed)

	if grid_toggle:
		grid_toggle.button_pressed = show_grid
		grid_toggle.toggled.connect(_on_grid_toggled)

	if clear_button:
		clear_button.pressed.connect(_on_clear_pressed)

	if export_button:
		export_button.pressed.connect(_on_export_pressed)

	if undo_button:
		undo_button.pressed.connect(_undo)

	if redo_button:
		redo_button.pressed.connect(_redo)

	if save_dialog:
		save_dialog.access = FileDialog.ACCESS_FILESYSTEM
		save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		save_dialog.clear_filters()
		save_dialog.add_filter("*.png", "PNG Images")
		if not save_dialog.file_selected.is_connected(_on_save_png_file_selected):
			save_dialog.file_selected.connect(_on_save_png_file_selected)

	if pixel_canvas:
		pixel_canvas.gui_input.connect(_on_canvas_gui_input)
		if grid_overlay:
			pixel_canvas.resized.connect(grid_overlay.queue_redraw)

	if grid_overlay:
		grid_overlay.draw.connect(_on_grid_overlay_draw)

	_update_history_buttons()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_command_or_control_pressed():
			if event.keycode == KEY_Z and not event.shift_pressed:
				_undo()
				get_viewport().set_input_as_handled()
			elif event.keycode == KEY_Y or (event.keycode == KEY_Z and event.shift_pressed):
				_redo()
				get_viewport().set_input_as_handled()

func _init_project(size: Vector2i) -> void:
	grid_size = size
	frames.clear()
	undo_stack.clear()
	redo_stack.clear()

	var first_frame := Image.create(grid_size.x, grid_size.y, false, Image.FORMAT_RGBA8)
	first_frame.fill(Color(0, 0, 0, 0))
	frames.append(first_frame)
	current_frame_idx = 0

	canvas_texture = ImageTexture.create_from_image(frames[current_frame_idx])
	if pixel_canvas:
		pixel_canvas.texture = canvas_texture

	if grid_overlay:
		grid_overlay.queue_redraw()

	_update_history_buttons()

func _push_undo_state() -> void:
	if frames.is_empty():
		return

	var snapshot := frames[current_frame_idx].duplicate() as Image
	undo_stack.append(snapshot)
	if undo_stack.size() > max_undo_steps:
		undo_stack.pop_front()

	redo_stack.clear()
	_update_history_buttons()

func _undo() -> void:
	if undo_stack.is_empty() or frames.is_empty():
		return

	var current_snapshot := frames[current_frame_idx].duplicate() as Image
	redo_stack.append(current_snapshot)

	var restored := undo_stack.pop_back() as Image
	frames[current_frame_idx] = restored
	canvas_texture.update(frames[current_frame_idx])
	_update_history_buttons()

func _redo() -> void:
	if redo_stack.is_empty() or frames.is_empty():
		return

	var current_snapshot := frames[current_frame_idx].duplicate() as Image
	undo_stack.append(current_snapshot)

	var restored := redo_stack.pop_back() as Image
	frames[current_frame_idx] = restored
	canvas_texture.update(frames[current_frame_idx])
	_update_history_buttons()

func _update_history_buttons() -> void:
	if undo_button:
		undo_button.disabled = undo_stack.is_empty()
	if redo_button:
		redo_button.disabled = redo_stack.is_empty()

func _setup_checkerboard() -> void:
	const SQUARE_SIZE := 8
	const TILE_SIZE := SQUARE_SIZE * 2
	var bg := Image.create(TILE_SIZE, TILE_SIZE, false, Image.FORMAT_RGBA8)
	var light := Color(0.32, 0.32, 0.35, 1.0)
	var dark := Color(0.22, 0.22, 0.25, 1.0)

	for y in range(TILE_SIZE):
		for x in range(TILE_SIZE):
			var is_light := (x < SQUARE_SIZE) == (y < SQUARE_SIZE)
			bg.set_pixel(x, y, light if is_light else dark)

	var checker_tex := ImageTexture.create_from_image(bg)
	if checkerboard:
		checkerboard.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		checkerboard.texture = checker_tex

func _on_canvas_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_push_undo_state()
			is_drawing = true
			var px := _local_to_grid(event.position)
			_paint_pixel(px)
			last_pixel = px
		else:
			is_drawing = false
			last_pixel = Vector2i(-1, -1)

	elif event is InputEventMouseMotion and is_drawing:
		var px := _local_to_grid(event.position)
		if px != last_pixel:
			_paint_line(last_pixel, px)
			last_pixel = px

func _local_to_grid(local_pos: Vector2) -> Vector2i:
	var x := clampi(int((local_pos.x / pixel_canvas.size.x) * grid_size.x), 0, grid_size.x - 1)
	var y := clampi(int((local_pos.y / pixel_canvas.size.y) * grid_size.y), 0, grid_size.y - 1)
	return Vector2i(x, y)

func _paint_pixel(px: Vector2i) -> void:
	var img := frames[current_frame_idx]
	img.set_pixelv(px, current_color)
	canvas_texture.update(img)

func _paint_line(from: Vector2i, to: Vector2i) -> void:
	var img := frames[current_frame_idx]
	var steps := maxi(absi(to.x - from.x), absi(to.y - from.y))
	for i in range(steps + 1):
		var t := 0.0 if steps == 0 else float(i) / float(steps)
		var p := Vector2i(roundi(lerpf(from.x, to.x, t)), roundi(lerpf(from.y, to.y, t)))
		img.set_pixelv(p, current_color)
	canvas_texture.update(img)

func _on_color_changed(new_color: Color) -> void:
	current_color = new_color

func _on_grid_toggled(toggled_on: bool) -> void:
	show_grid = toggled_on
	if grid_overlay:
		grid_overlay.queue_redraw()

func _on_grid_overlay_draw() -> void:
	if not show_grid or grid_overlay == null or pixel_canvas == null or grid_size.x <= 0 or grid_size.y <= 0:
		return

	var canvas_rect := pixel_canvas.get_rect()
	var cell_w := canvas_rect.size.x / float(grid_size.x)
	var cell_h := canvas_rect.size.y / float(grid_size.y)

	if cell_w < 4.0 or cell_h < 4.0:
		return

	for x in range(1, grid_size.x):
		var px_x := canvas_rect.position.x + float(x) * cell_w
		grid_overlay.draw_line(
			Vector2(px_x, canvas_rect.position.y),
			Vector2(px_x, canvas_rect.position.y + canvas_rect.size.y),
			grid_line_color,
			1.0
		)

	for y in range(1, grid_size.y):
		var px_y := canvas_rect.position.y + float(y) * cell_h
		grid_overlay.draw_line(
			Vector2(canvas_rect.position.x, px_y),
			Vector2(canvas_rect.position.x + canvas_rect.size.x, px_y),
			grid_line_color,
			1.0
		)

func _on_clear_pressed() -> void:
	_push_undo_state()
	var img := frames[current_frame_idx]
	img.fill(Color(0, 0, 0, 0))
	canvas_texture.update(img)

func _on_export_pressed() -> void:
	if frames.is_empty():
		push_warning("No frames available to export.")
		return

	if OS.has_feature("web"):
		var png_bytes := frames[current_frame_idx].save_png_to_buffer()
		if png_bytes.is_empty():
			push_error("Failed to encode PNG buffer.")
			return
		_download_web_file(png_bytes, "pixel_art.png", "image/png")
		print("Triggered browser download for pixel_art.png")
	elif save_dialog:
		save_dialog.current_file = "pixel_art.png"
		save_dialog.popup_centered()
	else:
		_write_png_to_path("user://pixel_art.png")

func _on_save_png_file_selected(path: String) -> void:
	var target_path := path if path.to_lower().ends_with(".png") else path + ".png"
	_write_png_to_path(target_path)

func _write_png_to_path(path: String) -> void:
	var png_bytes := frames[current_frame_idx].save_png_to_buffer()
	if png_bytes.is_empty():
		push_error("Failed to encode PNG buffer.")
		return

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_buffer(png_bytes)
		file.close()
		print("Saved PNG to ", ProjectSettings.globalize_path(path))
	else:
		push_error("Failed to open file for writing at: " + path)

func _download_web_file(bytes: PackedByteArray, filename: String, mime: String) -> void:
	var b64 := Marshalls.raw_to_base64(bytes)
	var js := """
		const bin = atob('%s');
		const arr = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
		const blob = new Blob([arr], { type: '%s' });
		const url = URL.createObjectURL(blob);
		const a = document.createElement('a');
		a.href = url;
		a.download = '%s';
		document.body.appendChild(a);
		a.click();
		document.body.removeChild(a);
		setTimeout(() => URL.revokeObjectURL(url), 1000);
	""" % [b64, mime, filename]
	JavaScriptBridge.eval(js)
