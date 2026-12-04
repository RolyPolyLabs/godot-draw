extends Control


enum ResizeAnchor {
	CENTER,
	TOP,
	BOTTOM,
	LEFT,
	RIGHT,
	TOP_LEFT,
	TOP_RIGHT,
	BOTTOM_LEFT,
	BOTTOM_RIGHT
}

@export var grid_size := Vector2i(64, 64)
@export var resize_anchor: ResizeAnchor = ResizeAnchor.CENTER:
	set(value):
		resize_anchor = value
		if is_node_ready():
			_sync_resize_mode_option()
@export var auto_scale_grid_with_size: bool = true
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
@export var checkerboard_scale: int = 4:
	set(value):
		checkerboard_scale = max(1, value)
		if is_node_ready():
			_rebuild_checkerboard()
@export var brush_size: int = 1:
	set(value):
		brush_size = maxi(1, int(round(float(value))))
		if is_node_ready():
			_sync_brush_size_ui()
@export var round_large_brushes: bool = true

@export var shortcut_draw: Key = KEY_B
@export var shortcut_eraser: Key = KEY_E
@export var shortcut_eyedropper: Key = KEY_I
@export var shortcut_line: Key = KEY_L
@export var shortcut_fill: Key = KEY_F
@export var shortcut_toggle_grid: Key = KEY_G
@export var shortcut_clear_canvas: Key = KEY_DELETE
@export var shortcut_undo: Key = KEY_Z
@export var shortcut_redo: Key = KEY_Y
@export var shortcut_export_png: Key = KEY_S

var active_tool: String = "draw"
var current_color: Color = Color.BLACK
var is_drawing: bool = false
var is_temp_erasing: bool = false
var is_drawing_line: bool = false
var last_pixel: Vector2i = Vector2i(-1, -1)
var line_start: Vector2i = Vector2i(-1, -1)
var line_current: Vector2i = Vector2i(-1, -1)

var pending_confirm_action: String = ""
var pending_resize_size: Vector2i = Vector2i(-1, -1)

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
var resize_button: BaseButton
var resize_mode_option: OptionButton
var resize_x_input: LineEdit
var resize_y_input: LineEdit
var h_slider: HSlider
var line_size_label: Label
var checkerboard: TextureRect
var pixel_canvas: TextureRect
var preview_canvas: TextureRect
var grid_overlay: Control
var save_dialog: FileDialog
var confirm_dialog: ConfirmationDialog
var draw_button: BaseButton
var eraser_button: BaseButton
var eyedropper_button: BaseButton
var line_button: BaseButton
var paint_button: BaseButton


func _ready() -> void:
	checkerboard_scale = max(1, checkerboard_scale)
	grid_line_thickness = max(0.5, grid_line_thickness)
	brush_size = maxi(1, int(round(float(brush_size))))
	mouse_filter = Control.MOUSE_FILTER_PASS
	_resolve_nodes()
	_ensure_preview_canvas()
	_ensure_confirm_dialog()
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
		"VBoxContainer/Second Bar/HBoxContainer/HSlider",
		"VBoxContain/Second Bar/HBoxCont/HSlider",
		"VBoxContainer/Second Bar/HBoxCont/HSlider",
		"VBoxContainer/SecondBar/HBoxContainer/HSlider",
		"Second Bar/HBoxCont/HSlider",
		"HSlider"
	]) as HSlider
	line_size_label = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/LineSizeLabel",
		"VBoxContain/Second Bar/HBoxCont/Line",
		"VBoxContainer/Second Bar/HBoxCont/Line",
		"VBoxContainer/SecondBar/HBoxContainer/Line",
		"Second Bar/HBoxCont/Line",
		"Line"
	]) as Label
	resize_x_input = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/XResizeValue",
		"VBoxContainer/Second Bar/HBoxCont/ResizeText",
		"VBoxContain/Second Bar/HBoxCont/XResizeValue",
		"VBoxContain/Second Bar/HBoxCont/ResizeText",
		"Second Bar/HBoxCont/XResizeValue",
		"Second Bar/HBoxCont/ResizeText",
		"XResizeValue",
		"ResizeText"
	]) as LineEdit
	resize_y_input = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/YResizeValue",
		"VBoxContainer/Second Bar/HBoxCont/ResizeText2",
		"VBoxContain/Second Bar/HBoxCont/YResizeValue",
		"VBoxContain/Second Bar/HBoxCont/ResizeText2",
		"Second Bar/HBoxCont/YResizeValue",
		"Second Bar/HBoxCont/ResizeText2",
		"YResizeValue",
		"ResizeText2"
	]) as LineEdit
	resize_mode_option = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/ResizeOptionButton",
		"Second Bar/HBoxContainer/ResizeOptionButton",
		"VBoxContainer/Second Bar/HBoxContainer/ResizeModeOptionButton",
		"VBoxContainer/Second Bar/HBoxContainer/ResizeAnchorOption",
		"VBoxContainer/TopBar/HBoxContainer/ResizeOptionButton",
		"VBoxContainer/TopBar/HBoxContainer/ResizeModeOptionButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/ResizeOptionButton",
		"ResizeOptionButton",
		"ResizeModeOptionButton"
	]) as OptionButton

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
	paint_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/PaintTool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/painttool",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/PaintTool",
		"VBoxContain/Workspace/HBoxCont/PanelContainer/VBoxCont/GridContainer/painttool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/PaintTool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/GridContainer/painttool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/PaintTool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/painttool",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/PaintTool",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/painttool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/PaintTool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/painttool",
		"PaintTool",
		"painttool"
	]) as BaseButton
	resize_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/ResizeButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/ResizeButton",
		"VBoxContainer/TopBar/HBoxContainer/ResizeButton",
		"ResizeButton"
	]) as BaseButton

	if draw_button == null:
		draw_button = find_child("DrawButton", true, false) as BaseButton
	if eraser_button == null:
		eraser_button = find_child("EraserButton", true, false) as BaseButton
	if eyedropper_button == null:
		eyedropper_button = find_child("EyedropperButton", true, false) as BaseButton
	if line_button == null:
		line_button = find_child("LineButton", true, false) as BaseButton
	if paint_button == null:
		paint_button = find_child("PaintTool", true, false) as BaseButton
	if paint_button == null:
		paint_button = find_child("painttool", true, false) as BaseButton
	if resize_button == null:
		resize_button = find_child("ResizeButton", true, false) as BaseButton
	if resize_mode_option == null:
		resize_mode_option = find_child("ResizeOptionButton", true, false) as OptionButton
	if resize_mode_option == null:
		resize_mode_option = find_child("ResizeModeOptionButton", true, false) as OptionButton
	if resize_x_input == null:
		resize_x_input = find_child("XResizeValue", true, false) as LineEdit
	if resize_x_input == null:
		resize_x_input = find_child("ResizeText", true, false) as LineEdit
	if resize_y_input == null:
		resize_y_input = find_child("YResizeValue", true, false) as LineEdit
	if resize_y_input == null:
		resize_y_input = find_child("ResizeText2", true, false) as LineEdit
	if h_slider == null:
		h_slider = find_child("HSlider", true, false) as HSlider
	if line_size_label == null:
		line_size_label = find_child("LineSizeLabel", true, false) as Label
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

func _ensure_confirm_dialog() -> void:
	if confirm_dialog == null:
		confirm_dialog = ConfirmationDialog.new()
		confirm_dialog.name = "ActionConfirmDialog"
		confirm_dialog.ok_button_text = "Confirm"
		confirm_dialog.cancel_button_text = "Cancel"
		add_child(confirm_dialog)
	if not confirm_dialog.confirmed.is_connected(_on_confirm_dialog_confirmed):
		confirm_dialog.confirmed.connect(_on_confirm_dialog_confirmed)
	if not confirm_dialog.canceled.is_connected(_on_confirm_dialog_canceled):
		confirm_dialog.canceled.connect(_on_confirm_dialog_canceled)

func _show_confirm_warning(action_id: String, title: String, message: String) -> void:
	_ensure_confirm_dialog()
	pending_confirm_action = action_id
	confirm_dialog.title = title
	confirm_dialog.dialog_text = message
	confirm_dialog.popup_centered()

func _on_confirm_dialog_confirmed() -> void:
	var action: String = pending_confirm_action
	var target_size: Vector2i = pending_resize_size
	pending_confirm_action = ""
	pending_resize_size = Vector2i(-1, -1)

	match action:
		"clear":
			_perform_clear_canvas()
		"resize":
			if target_size.x > 0 and target_size.y > 0:
				resize_canvas(target_size)

func _on_confirm_dialog_canceled() -> void:
	pending_confirm_action = ""
	pending_resize_size = Vector2i(-1, -1)
	_sync_resize_inputs()

func _find_first(paths: Array[String]) -> Node:
	for path in paths:
		if has_node(path):
			return get_node(path)
	return null

func _configure_mouse_filters() -> void:
	if checkerboard:
		checkerboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not checkerboard.resized.is_connected(_rebuild_checkerboard):
			checkerboard.resized.connect(_rebuild_checkerboard)
	if grid_overlay:
		grid_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if preview_canvas:
		preview_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if pixel_canvas:
		pixel_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
		if not pixel_canvas.gui_input.is_connected(_on_canvas_gui_input):
			pixel_canvas.gui_input.connect(_on_canvas_gui_input)

func _get_checker_square_px() -> int:
	if checkerboard and checkerboard.size.x > 0.0 and checkerboard.size.y > 0.0 and grid_size.x > 0 and grid_size.y > 0:
		var cell_w: float = checkerboard.size.x / float(grid_size.x)
		var cell_h: float = checkerboard.size.y / float(grid_size.y)
		var sq: int = int(round(minf(cell_w, cell_h) * 0.5))
		return maxi(1, sq)
	return maxi(1, checkerboard_scale)

func _build_checkerboard_texture(sq_px: int) -> ImageTexture:
	var sq: int = maxi(1, sq_px)
	var checker_img := Image.create(sq * 2, sq * 2, false, Image.FORMAT_RGBA8)
	var light := Color(0.78, 0.78, 0.78, 1.0)
	var dark := Color(0.58, 0.58, 0.58, 1.0)

	for y in range(sq * 2):
		for x in range(sq * 2):
			var is_light: bool = ((x / sq) + (y / sq)) % 2 == 0
			checker_img.set_pixel(x, y, light if is_light else dark)

	return ImageTexture.create_from_image(checker_img)

func _rebuild_checkerboard() -> void:
	var sq_px: int = _get_checker_square_px()
	checkerboard_texture = _build_checkerboard_texture(sq_px)
	if checkerboard:
		checkerboard.texture = checkerboard_texture
		checkerboard.stretch_mode = TextureRect.STRETCH_TILE
		checkerboard.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _apply_auto_grid_scale() -> void:
	if not auto_scale_grid_with_size:
		return
	checkerboard_scale = _get_checker_square_px()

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
	_apply_auto_grid_scale()
	_sync_resize_inputs()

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

func _populate_resize_mode_option() -> void:
	if resize_mode_option == null:
		return
	var mode_names: Array[String] = [
		"Center",
		"Top",
		"Bottom",
		"Left",
		"Right",
		"Top Left",
		"Top Right",
		"Bottom Left",
		"Bottom Right"
	]
	if resize_mode_option.item_count == 0:
		for i in range(mode_names.size()):
			resize_mode_option.add_item(mode_names[i], i)
	_sync_resize_mode_option()

func _normalize_anchor_label(label: String) -> String:
	var normalized: String = label.strip_edges().to_lower().replace("_", " ").replace("-", " ")
	while normalized.find("  ") != -1:
		normalized = normalized.replace("  ", " ")
	return normalized

func _parse_resize_anchor_label(label: String) -> int:
	match _normalize_anchor_label(label):
		"center": return ResizeAnchor.CENTER
		"top": return ResizeAnchor.TOP
		"bottom": return ResizeAnchor.BOTTOM
		"left": return ResizeAnchor.LEFT
		"right": return ResizeAnchor.RIGHT
		"top left": return ResizeAnchor.TOP_LEFT
		"top right": return ResizeAnchor.TOP_RIGHT
		"bottom left": return ResizeAnchor.BOTTOM_LEFT
		"bottom right": return ResizeAnchor.BOTTOM_RIGHT
		_: return -1

func _anchor_to_label(anchor: ResizeAnchor) -> String:
	match anchor:
		ResizeAnchor.CENTER: return "center"
		ResizeAnchor.TOP: return "top"
		ResizeAnchor.BOTTOM: return "bottom"
		ResizeAnchor.LEFT: return "left"
		ResizeAnchor.RIGHT: return "right"
		ResizeAnchor.TOP_LEFT: return "top left"
		ResizeAnchor.TOP_RIGHT: return "top right"
		ResizeAnchor.BOTTOM_LEFT: return "bottom left"
		ResizeAnchor.BOTTOM_RIGHT: return "bottom right"
		_: return "center"

func _anchor_to_display_name(anchor: ResizeAnchor) -> String:
	match anchor:
		ResizeAnchor.CENTER: return "Center"
		ResizeAnchor.TOP: return "Top"
		ResizeAnchor.BOTTOM: return "Bottom"
		ResizeAnchor.LEFT: return "Left"
		ResizeAnchor.RIGHT: return "Right"
		ResizeAnchor.TOP_LEFT: return "Top Left"
		ResizeAnchor.TOP_RIGHT: return "Top Right"
		ResizeAnchor.BOTTOM_LEFT: return "Bottom Left"
		ResizeAnchor.BOTTOM_RIGHT: return "Bottom Right"
		_: return "Center"

func _sync_resize_mode_option() -> void:
	if resize_mode_option == null:
		return
	var desired_label: String = _anchor_to_label(resize_anchor)
	for i in range(resize_mode_option.item_count):
		if _normalize_anchor_label(resize_mode_option.get_item_text(i)) == desired_label:
			resize_mode_option.select(i)
			return

func _on_resize_mode_selected(index: int) -> void:
	if resize_mode_option == null or index < 0 or index >= resize_mode_option.item_count:
		return
	var parsed: int = _parse_resize_anchor_label(resize_mode_option.get_item_text(index))
	if parsed != -1:
		resize_anchor = parsed as ResizeAnchor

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
	if paint_button:
		paint_button.toggle_mode = true
		if not paint_button.toggled.is_connected(_on_paint_button_toggled):
			paint_button.toggled.connect(_on_paint_button_toggled)
	if resize_button and not resize_button.pressed.is_connected(_on_resize_button_pressed):
		resize_button.pressed.connect(_on_resize_button_pressed)
	if resize_mode_option:
		_populate_resize_mode_option()
		if not resize_mode_option.item_selected.is_connected(_on_resize_mode_selected):
			resize_mode_option.item_selected.connect(_on_resize_mode_selected)
	if resize_x_input:
		if resize_x_input.text.strip_edges().is_empty():
			resize_x_input.text = str(grid_size.x)
		if not resize_x_input.text_submitted.is_connected(_on_resize_text_submitted):
			resize_x_input.text_submitted.connect(_on_resize_text_submitted)
	if resize_y_input:
		if resize_y_input.text.strip_edges().is_empty():
			resize_y_input.text = str(grid_size.y)
		if not resize_y_input.text_submitted.is_connected(_on_resize_text_submitted):
			resize_y_input.text_submitted.connect(_on_resize_text_submitted)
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

func _on_resize_text_submitted(_new_text: String) -> void:
	_on_resize_button_pressed()

func _on_resize_button_pressed() -> void:
	var target_x: int = grid_size.x
	var target_y: int = grid_size.y

	if resize_x_input:
		var x_str: String = resize_x_input.text.strip_edges()
		if x_str.is_valid_int():
			target_x = maxi(1, x_str.to_int())

	if resize_y_input:
		var y_str: String = resize_y_input.text.strip_edges()
		if y_str.is_valid_int():
			target_y = maxi(1, y_str.to_int())

	var target_size := Vector2i(target_x, target_y)
	if target_size == grid_size:
		_sync_resize_inputs()
		_sync_resize_mode_option()
		return

	pending_resize_size = target_size
	var anchor_label: String = _anchor_to_display_name(resize_anchor)
	_show_confirm_warning(
		"resize",
		"Confirm Resize",
		"Resize canvas from %dx%d to %dx%d using %s anchor? Shrinking will crop outside pixels and reset undo history." % [
			grid_size.x, grid_size.y, target_size.x, target_size.y, anchor_label
		]
	)

func _sync_resize_inputs() -> void:
	if resize_x_input and not resize_x_input.has_focus():
		resize_x_input.text = str(grid_size.x)
	if resize_y_input and not resize_y_input.has_focus():
		resize_y_input.text = str(grid_size.y)

func _compute_blit_offsets(old_size: Vector2i, new_size: Vector2i, anchor: ResizeAnchor) -> Dictionary:
	var delta: Vector2i = new_size - old_size
	var offset_x: int = 0
	var offset_y: int = 0

	match anchor:
		ResizeAnchor.TOP_LEFT:
			offset_x = 0
			offset_y = 0
		ResizeAnchor.TOP:
			offset_x = int(floor(float(delta.x) * 0.5))
			offset_y = 0
		ResizeAnchor.TOP_RIGHT:
			offset_x = delta.x
			offset_y = 0
		ResizeAnchor.LEFT:
			offset_x = 0
			offset_y = int(floor(float(delta.y) * 0.5))
		ResizeAnchor.CENTER:
			offset_x = int(floor(float(delta.x) * 0.5))
			offset_y = int(floor(float(delta.y) * 0.5))
		ResizeAnchor.RIGHT:
			offset_x = delta.x
			offset_y = int(floor(float(delta.y) * 0.5))
		ResizeAnchor.BOTTOM_LEFT:
			offset_x = 0
			offset_y = delta.y
		ResizeAnchor.BOTTOM:
			offset_x = int(floor(float(delta.x) * 0.5))
			offset_y = delta.y
		ResizeAnchor.BOTTOM_RIGHT:
			offset_x = delta.x
			offset_y = delta.y

	var src_x: int = maxi(0, -offset_x)
	var src_y: int = maxi(0, -offset_y)
	var dst_x: int = maxi(0, offset_x)
	var dst_y: int = maxi(0, offset_y)

	var copy_w: int = mini(old_size.x - src_x, new_size.x - dst_x)
	var copy_h: int = mini(old_size.y - src_y, new_size.y - dst_y)

	return {
		"src_pos": Vector2i(src_x, src_y),
		"dst_pos": Vector2i(dst_x, dst_y),
		"copy_size": Vector2i(maxi(0, copy_w), maxi(0, copy_h))
	}

func resize_canvas(new_size: Vector2i) -> void:
	var target_size := Vector2i(maxi(1, new_size.x), maxi(1, new_size.y))
	if target_size == grid_size and image != null and preview_image != null:
		_sync_resize_inputs()
		_sync_resize_mode_option()
		return

	var old_size: Vector2i = grid_size
	var old_image: Image = image
	grid_size = target_size

	image = Image.create(grid_size.x, grid_size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	if old_image != null:
		var blit_info: Dictionary = _compute_blit_offsets(old_size, grid_size, resize_anchor)
		var copy_size: Vector2i = blit_info["copy_size"]
		if copy_size.x > 0 and copy_size.y > 0:
			var src_rect := Rect2i(blit_info["src_pos"], copy_size)
			image.blit_rect(old_image, src_rect, blit_info["dst_pos"])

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

	is_drawing = false
	is_temp_erasing = false
	is_drawing_line = false
	last_pixel = Vector2i(-1, -1)
	line_start = Vector2i(-1, -1)
	line_current = Vector2i(-1, -1)

	undo_stack.clear()
	redo_stack.clear()
	_push_undo_snapshot()
	_rebuild_checkerboard()
	_apply_auto_grid_scale()
	_sync_resize_inputs()
	_sync_resize_mode_option()

	if grid_overlay:
		grid_overlay.queue_redraw()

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
		"tool_fill":
			_set_active_tool("fill", true)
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

func _resolve_command_for_key(key_event: InputEventKey) -> String:
	var code: Key = key_event.keycode
	if code == KEY_NONE:
		code = key_event.physical_keycode

	if key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		if shortcut_undo != KEY_NONE and code == shortcut_undo:
			return "undo"
		if shortcut_redo != KEY_NONE and code == shortcut_redo:
			return "redo"
		if shortcut_export_png != KEY_NONE and code == shortcut_export_png:
			return "export_png"
		return ""

	if not key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		if shortcut_draw != KEY_NONE and code == shortcut_draw:
			return "tool_draw"
		if shortcut_eraser != KEY_NONE and code == shortcut_eraser:
			return "tool_eraser"
		if shortcut_eyedropper != KEY_NONE and code == shortcut_eyedropper:
			return "tool_eyedropper"
		if shortcut_line != KEY_NONE and code == shortcut_line:
			return "tool_line"
		if shortcut_fill != KEY_NONE and code == shortcut_fill:
			return "tool_fill"
		if shortcut_toggle_grid != KEY_NONE and code == shortcut_toggle_grid:
			return "toggle_grid"
		if shortcut_clear_canvas != KEY_NONE and code == shortcut_clear_canvas:
			return "clear_canvas"

	return ""

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return

	var command_id := _resolve_command_for_key(key_event)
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
				if active_tool == "fill":
					_flood_fill(coord, current_color)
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

func _colors_match(a: Color, b: Color) -> bool:
	return a.is_equal_approx(b)

func _flood_fill(start_coord: Vector2i, fill_color: Color) -> void:
	if image == null or not _is_valid_pixel(start_coord):
		return
	var target_color: Color = image.get_pixel(start_coord.x, start_coord.y)
	if _colors_match(target_color, fill_color):
		return

	var queue: Array[Vector2i] = [start_coord]
	var visited: Dictionary = {start_coord: true}
	var head: int = 0
	var changed: bool = false

	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1

		if not _is_valid_pixel(current):
			continue
		if not _colors_match(image.get_pixel(current.x, current.y), target_color):
			continue

		image.set_pixel(current.x, current.y, fill_color)
		changed = true

		var neighbors: Array[Vector2i] = [
			Vector2i(current.x + 1, current.y),
			Vector2i(current.x - 1, current.y),
			Vector2i(current.x, current.y + 1),
			Vector2i(current.x, current.y - 1)
		]
		for n in neighbors:
			if _is_valid_pixel(n) and not visited.has(n):
				visited[n] = true
				queue.append(n)

	if changed:
		_refresh_texture()
		_push_undo_snapshot()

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

func _is_inside_rounded_brush(dx: int, dy: int, half_low: int, half_high: int, size: int) -> bool:
	if not round_large_brushes or size < 4:
		return true
	var rx: float = maxf(1.0, float(half_low + half_high) * 0.5)
	var ry: float = rx
	var cx: float = float(half_high - half_low) * 0.5
	var nx: float = (float(dx) - cx) / rx
	var ny: float = (float(dy) - cx) / ry
	var roundness: float = clampf(float(size - 3) / 12.0, 0.25, 0.75)
	var box_dist: float = maxf(absf(nx), absf(ny))
	var circle_dist: float = sqrt(nx * nx + ny * ny)
	var blended: float = lerpf(box_dist, circle_dist, roundness)
	return blended <= 1.05

func _stamp_to_image(target_image: Image, coord: Vector2i, color: Color) -> void:
	if target_image == null:
		return
	var size: int = maxi(1, int(round(float(brush_size))))
	var half_low: int = int(floor(float(size - 1) / 2.0))
	var half_high: int = size - 1 - half_low

	for dy in range(-half_low, half_high + 1):
		for dx in range(-half_low, half_high + 1):
			if not _is_inside_rounded_brush(dx, dy, half_low, half_high, size):
				continue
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

func _on_paint_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("fill", true)
	elif active_tool == "fill" and paint_button:
		paint_button.set_pressed_no_signal(true)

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
	if paint_button:
		paint_button.set_pressed_no_signal(active_tool == "fill")

func _on_color_changed(new_color: Color) -> void:
	current_color = new_color

func _on_grid_toggled(pressed: bool) -> void:
	if grid_overlay:
		grid_overlay.visible = pressed
		grid_overlay.queue_redraw()

func clear_canvas() -> void:
	if image == null:
		return
	_show_confirm_warning(
		"clear",
		"Confirm Clear Canvas",
		"Clear the entire %dx%d canvas? You can still undo this action afterward." % [grid_size.x, grid_size.y]
	)

func _perform_clear_canvas() -> void:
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
