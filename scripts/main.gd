extends Control

const PROJECT_FILE_EXTENSION: String = "gddraw"
const PROJECT_FORMAT_ID: String = "gddraw"
const PROJECT_FORMAT_VERSION: int = 1
const PROJECT_MAX_SIZE: int = 4096
const IMPORT_SCALE_STEP: float = 1.1  # size change per mouse-wheel notch in the import menu
const VIEW_ZOOM_STEP: float = 1.15     # canvas zoom per mouse-wheel notch
const VIEW_ZOOM_MIN: float = 0.25
const VIEW_ZOOM_MAX: float = 32.0
const VIEW_MIN_VISIBLE_PX: float = 32.0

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

@export_group("Editor Menu References")
@export var layers_menu_container: Control
@export var layers_list_container: VBoxContainer
@export var add_layer_button: BaseButton
@export var remove_layer_button: BaseButton
@export var move_layer_up_button: BaseButton
@export var move_layer_down_button: BaseButton
@export var layer_opacity_spinbox: SpinBox
@export var layer_opacity_input: LineEdit
@export var layer_opacity_slider: HSlider
@export var canvas_layers_root: Control

@export_group("Shortcuts")
@export var shortcut_draw: Key = KEY_B
@export var shortcut_eraser: Key = KEY_E
@export var shortcut_eyedropper: Key = KEY_I
@export var shortcut_line: Key = KEY_L
@export var shortcut_rectangle: Key = KEY_R
@export var shortcut_circle: Key = KEY_C
@export var shortcut_reset_view: Key = KEY_0
@export var shortcut_drag: Key = KEY_V
@export var shortcut_fill: Key = KEY_F
@export var shortcut_toggle_grid: Key = KEY_G
@export var shortcut_clear_canvas: Key = KEY_DELETE
@export var shortcut_undo: Key = KEY_Z
@export var shortcut_redo: Key = KEY_Y
@export var shortcut_export_png: Key = KEY_S

var active_tool: String = "draw"
var current_color: Color = Color.BLACK
# Interior colour for rectangles and circles. Alpha 0 = outline only (no fill).
var fill_color: Color = Color(0, 0, 0, 0)
var is_drawing: bool = false
var is_temp_erasing: bool = false
var is_drawing_line: bool = false
var last_pixel: Vector2i = Vector2i(-1, -1)
var line_start: Vector2i = Vector2i(-1, -1)
var line_current: Vector2i = Vector2i(-1, -1)
var shape_raw_end: Vector2i = Vector2i(-1, -1)
var shape_is_erase: bool = false
# Preview tint shown while right-dragging an erase rectangle/circle.
var shape_erase_preview_color: Color = Color(1.0, 0.25, 0.25, 0.6)

var pending_confirm_action: String = ""
var pending_resize_size: Vector2i = Vector2i(-1, -1)
var pending_remove_layer_index: int = -1
var export_target_mode: String = "canvas"
var base_canvas_max_extent: Vector2 = Vector2.ZERO

# Layer stack: index 0 = top-most rendered layer, last index = bottom-most rendered layer.
# Each entry: {"name": String, "image": Image, "texture": ImageTexture, "rect": TextureRect, "visible": bool, "opacity": float}
var layers: Array[Dictionary] = []
var active_layer_index: int = 0

var image: Image
var preview_image: Image
var canvas_texture: ImageTexture
var preview_texture: ImageTexture
var checkerboard_texture: ImageTexture
var undo_stack: Array[Array] = []
var redo_stack: Array[Array] = []

var color_picker: ColorPickerButton
var fill_color_picker: ColorPickerButton
var clear_button: Button
var export_button: Button
var export_layer_button: BaseButton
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
var rectangle_button: BaseButton
var circle_button: BaseButton
var save_project_button: BaseButton
var open_project_button: BaseButton
var project_save_dialog: FileDialog
var project_open_dialog: FileDialog
var png_import_dialog: FileDialog
var import_png_button: BaseButton
var recenter_view_button: BaseButton
var web_import_callback: JavaScriptObject

# Drag (move layer) tool state
var drag_button: BaseButton
var is_moving_layer: bool = false
var move_source: Image
var move_start_mouse: Vector2i = Vector2i.ZERO
var move_offset: Vector2i = Vector2i.ZERO

# View zoom / pan state
var view_zoom: float = 1.0
var view_pan: Vector2 = Vector2.ZERO
var view_panning: bool = false
var view_pan_last_mouse: Vector2 = Vector2.ZERO

# Import placement state
var import_active: bool = false
var import_source: Image
var import_scaled: Image
var import_scale: float = 1.0
var import_pos: Vector2i = Vector2i.ZERO
var import_layer_name: String = ""
var import_dragging: bool = false
var import_drag_offset: Vector2i = Vector2i.ZERO
var import_panel: PanelContainer
var import_size_label: Label
var info_dialog: AcceptDialog
var last_project_path: String = ""
var pending_project_text: String = ""
var web_open_callback: JavaScriptObject
var paint_button: BaseButton

var layer_row_buttons: Array[Button] = []


func _ready() -> void:
	checkerboard_scale = max(1, checkerboard_scale)
	grid_line_thickness = max(0.5, grid_line_thickness)
	brush_size = maxi(1, int(round(float(brush_size))))
	mouse_filter = Control.MOUSE_FILTER_PASS
	_resolve_nodes()
	_capture_base_canvas_extent()
	_ensure_preview_canvas()
	_ensure_confirm_dialog()
	_bind_layers_menu()
	_configure_mouse_filters()
	_init_canvas()
	_setup_ui()
	_set_active_tool("draw", true)
	_push_undo_snapshot()

func _capture_base_canvas_extent() -> void:
	if canvas_layers_root == null:
		return
	var min_sz: Vector2 = canvas_layers_root.custom_minimum_size
	var cur_sz: Vector2 = canvas_layers_root.size
	var max_w: float = maxf(min_sz.x, cur_sz.x)
	var max_h: float = maxf(min_sz.y, cur_sz.y)
	if max_w > 0.0 and max_h > 0.0:
		base_canvas_max_extent = Vector2(max_w, max_h)
	else:
		base_canvas_max_extent = Vector2(512.0, 512.0)

	var parent_ctrl := canvas_layers_root.get_parent() as Control
	if parent_ctrl != null and not parent_ctrl.resized.is_connected(_update_canvas_aspect_ratio):
		parent_ctrl.resized.connect(_update_canvas_aspect_ratio)
	if parent_ctrl != null:
		# View zoom/pan: keep the zoomed canvas from drawing over the toolbars and side panels,
		# and let the empty area around the canvas receive wheel / middle-mouse input too.
		parent_ctrl.clip_contents = true
		parent_ctrl.mouse_filter = Control.MOUSE_FILTER_PASS
		if not parent_ctrl.gui_input.is_connected(_on_canvas_container_gui_input):
			parent_ctrl.gui_input.connect(_on_canvas_container_gui_input)
		# Containers re-centre their children whenever they re-sort; re-apply zoom/pan afterwards.
		if parent_ctrl is Container and not (parent_ctrl as Container).sort_children.is_connected(_apply_view_transform):
			(parent_ctrl as Container).sort_children.connect(_apply_view_transform)

func _update_canvas_aspect_ratio() -> void:
	if canvas_layers_root == null or grid_size.x <= 0 or grid_size.y <= 0:
		return

	var aspect: float = float(grid_size.x) / float(grid_size.y)
	var parent_ctrl := canvas_layers_root.get_parent() as Control

	if parent_ctrl is AspectRatioContainer:
		(parent_ctrl as AspectRatioContainer).ratio = aspect

	var max_bounds: Vector2 = base_canvas_max_extent
	if parent_ctrl != null and parent_ctrl.size.x > 16.0 and parent_ctrl.size.y > 16.0:
		var padded: Vector2 = parent_ctrl.size - Vector2(24.0, 24.0)
		if max_bounds.x <= 0.0 or max_bounds.y <= 0.0:
			max_bounds = padded
		else:
			max_bounds = Vector2(minf(max_bounds.x, padded.x), minf(max_bounds.y, padded.y))

	if max_bounds.x <= 0.0 or max_bounds.y <= 0.0:
		max_bounds = Vector2(512.0, 512.0)

	var target_w: float = max_bounds.x
	var target_h: float = target_w / aspect
	if target_h > max_bounds.y:
		target_h = max_bounds.y
		target_w = target_h * aspect

	var target_size := Vector2(maxf(16.0, round(target_w)), maxf(16.0, round(target_h)))
	# custom_minimum_size stays at the unzoomed "fit" size so the surrounding layout never grows;
	# the zoomed size/position is applied on top by _apply_view_transform().
	canvas_layers_root.custom_minimum_size = target_size
	canvas_layers_root.size = target_size
	_apply_view_transform()

	if grid_overlay:
		grid_overlay.queue_redraw()

# ---------------------------------------------------------------------------
# View zoom (mouse wheel) and pan (middle mouse drag)
# ---------------------------------------------------------------------------

func _apply_view_transform() -> void:
	if canvas_layers_root == null:
		return
	var base: Vector2 = canvas_layers_root.custom_minimum_size
	if base.x <= 0.0 or base.y <= 0.0:
		return
	var zoomed: Vector2 = (base * view_zoom).round()
	canvas_layers_root.size = zoomed
	var parent_ctrl := canvas_layers_root.get_parent() as Control
	if parent_ctrl != null:
		var centered: Vector2 = (parent_ctrl.size - zoomed) * 0.5
		# Keep at least VIEW_MIN_VISIBLE_PX of the canvas on screen so it can't be lost.
		var pos: Vector2 = centered + view_pan
		pos.x = clampf(pos.x, VIEW_MIN_VISIBLE_PX - zoomed.x, parent_ctrl.size.x - VIEW_MIN_VISIBLE_PX)
		pos.y = clampf(pos.y, VIEW_MIN_VISIBLE_PX - zoomed.y, parent_ctrl.size.y - VIEW_MIN_VISIBLE_PX)
		view_pan = pos - centered
		canvas_layers_root.position = pos.round()
	if grid_overlay:
		grid_overlay.queue_redraw()
	if pixel_canvas:
		pixel_canvas.queue_redraw()

# Zooms so the canvas point under `mouse_in_parent` stays under the cursor.
func _zoom_view_at(factor: float, mouse_in_parent: Vector2) -> void:
	if canvas_layers_root == null:
		return
	var parent_ctrl := canvas_layers_root.get_parent() as Control
	var base: Vector2 = canvas_layers_root.custom_minimum_size
	if parent_ctrl == null or base.x <= 0.0 or base.y <= 0.0:
		return
	var new_zoom: float = clampf(view_zoom * factor, VIEW_ZOOM_MIN, VIEW_ZOOM_MAX)
	if absf(new_zoom - 1.0) < 0.03:
		new_zoom = 1.0  # easy to land back on the default size
	if is_equal_approx(new_zoom, view_zoom):
		return
	var old_size: Vector2 = canvas_layers_root.size
	var old_pos: Vector2 = canvas_layers_root.position
	var frac: Vector2 = (mouse_in_parent - old_pos) / old_size
	var new_size: Vector2 = (base * new_zoom).round()
	var new_pos: Vector2 = mouse_in_parent - frac * new_size
	view_pan = new_pos - (parent_ctrl.size - new_size) * 0.5
	view_zoom = new_zoom
	_apply_view_transform()

# Recenter button: moves the canvas back to the middle and resets zoom to 100%
# (same as the 0 key).
func _recenter_view() -> void:
	_reset_view()

func _reset_view() -> void:
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	view_panning = false
	_apply_view_transform()

# Shared by the canvas and the empty area around it. Returns true if the event was used.
func _handle_view_input(event: InputEvent) -> bool:
	if canvas_layers_root == null:
		return false
	var parent_ctrl := canvas_layers_root.get_parent() as Control
	if parent_ctrl == null:
		return false
	var mouse_in_parent: Vector2 = parent_ctrl.get_local_mouse_position()

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			# In the import menu the wheel resizes the image; hold Ctrl to zoom the view instead.
			if import_active and not mb.ctrl_pressed:
				return false
			if mb.pressed:
				var steps: float = mb.factor if mb.factor > 0.0 else 1.0
				var factor: float = pow(VIEW_ZOOM_STEP, steps)
				_zoom_view_at(factor if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / factor, mouse_in_parent)
			return true
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			view_panning = mb.pressed
			view_pan_last_mouse = mouse_in_parent
			return true
	elif event is InputEventMouseMotion and view_panning:
		view_pan += mouse_in_parent - view_pan_last_mouse
		view_pan_last_mouse = mouse_in_parent
		_apply_view_transform()
		return true
	return false

func _on_canvas_container_gui_input(event: InputEvent) -> void:
	if _handle_view_input(event):
		var parent_ctrl := canvas_layers_root.get_parent() as Control
		if parent_ctrl:
			parent_ctrl.accept_event()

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
	export_layer_button = _find_first([
		"VBoxContainer/TopBar/HBoxContainer/ExportLayer",
		"VBoxContain/TopBar/HBoxCont/ExportLayer",
		"HBoxContainer/ExportLayer",
		"ExportLayer"
	]) as BaseButton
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
		"VBoxContainer/SecondBar/HBoxContainer/HSlider",
		"Second Bar/HBoxCont/HSlider",
		"HSlider"
	]) as HSlider
	line_size_label = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/LineSizeLabel",
		"VBoxContain/Second Bar/HBoxCont/Line",
		"VBoxContainer/SecondBar/HBoxContainer/Line",
		"Second Bar/HBoxCont/Line",
		"Line"
	]) as Label
	resize_x_input = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/XResizeValue",
		"VBoxContainer/Second Bar/HBoxCont/ResizeText",
		"VBoxContain/Second Bar/HBoxCont/XResizeValue",
		"Second Bar/HBoxCont/XResizeValue",
		"XResizeValue",
		"ResizeText"
	]) as LineEdit
	resize_y_input = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/YResizeValue",
		"VBoxContainer/Second Bar/HBoxCont/ResizeText2",
		"VBoxContain/Second Bar/HBoxCont/YResizeValue",
		"Second Bar/HBoxCont/YResizeValue",
		"YResizeValue",
		"ResizeText2"
	]) as LineEdit
	resize_mode_option = _find_first([
		"VBoxContainer/Second Bar/HBoxContainer/ResizeOptionButton",
		"Second Bar/HBoxContainer/ResizeOptionButton",
		"VBoxContainer/Second Bar/HBoxContainer/ResizeModeOptionButton",
		"VBoxContainer/TopBar/HBoxContainer/ResizeOptionButton",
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
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/DrawButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/DrawButton"
	]) as BaseButton
	eraser_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/EraserButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/EraserButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/EraserButton"
	]) as BaseButton
	eyedropper_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/EyedropperButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/EyedropperButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/EyedropperButton"
	]) as BaseButton
	line_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/LineButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/LineButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/LineButton"
	]) as BaseButton
	rectangle_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/RectangleButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/RectangleButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/RectangleButton"
	]) as BaseButton
	circle_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/CircleButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/CircleButton",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/CircleButton"
	]) as BaseButton
	paint_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/PaintTool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/painttool",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/PaintTool",
		"Workspace/HBoxContainer/PanelContainer/VBoxContainer/PaintTool"
	]) as BaseButton
	resize_button = _find_first([
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/GridContainer/ResizeButton",
		"VBoxContainer/Workspace/HBoxContainer/PanelContainer/VBoxContainer/ResizeButton",
		"VBoxContainer/TopBar/HBoxContainer/ResizeButton",
		"ResizeButton"
	]) as BaseButton

	if export_layer_button == null:
		export_layer_button = find_child("ExportLayer", true, false) as BaseButton
	if draw_button == null:
		draw_button = find_child("DrawButton", true, false) as BaseButton
	if eraser_button == null:
		eraser_button = find_child("EraserButton", true, false) as BaseButton
	if eyedropper_button == null:
		eyedropper_button = find_child("EyedropperButton", true, false) as BaseButton
	if line_button == null:
		line_button = find_child("LineButton", true, false) as BaseButton
	if rectangle_button == null:
		rectangle_button = find_child("RectangleButton", true, false) as BaseButton
	if rectangle_button == null:
		rectangle_button = find_child("RectButton", true, false) as BaseButton
	if circle_button == null:
		circle_button = find_child("CircleButton", true, false) as BaseButton
	for drag_name in ["DragButton", "MoveButton", "DragTool", "MoveTool"]:
		if drag_button == null:
			drag_button = find_child(drag_name, true, false) as BaseButton
	for save_name in ["SaveButton", "SaveProjectButton", "SaveGDDRAWButton", "SaveGddrawButton"]:
		if save_project_button == null:
			save_project_button = find_child(save_name, true, false) as BaseButton
	for open_name in ["LoadButton", "OpenButton", "LoadGDDRAWButton", "LoadGddrawButton", "OpenProjectButton"]:
		if open_project_button == null:
			open_project_button = find_child(open_name, true, false) as BaseButton
	for recenter_name in ["RecenterButton", "RecenterViewButton", "CenterViewButton"]:
		if recenter_view_button == null:
			recenter_view_button = find_child(recenter_name, true, false) as BaseButton
	for import_name in ["ImportButton", "ImportPngButton", "LoadPngButton"]:
		if import_png_button == null:
			import_png_button = find_child(import_name, true, false) as BaseButton
	if paint_button == null:
		paint_button = find_child("PaintTool", true, false) as BaseButton
	if paint_button == null:
		paint_button = find_child("painttool", true, false) as BaseButton
	if resize_button == null:
		resize_button = find_child("ResizeButton", true, false) as BaseButton
	if resize_mode_option == null:
		resize_mode_option = find_child("ResizeOptionButton", true, false) as OptionButton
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
	# Second picker: interior fill colour for rectangles and circles. "ColorPickerButton2" is the name Godot
	# gives a duplicated ColorPickerButton.
	for fill_picker_name in ["FillColorPickerButton", "FillColorPicker", "FillColorButton", "ColorPickerButton2"]:
		if fill_color_picker == null:
			var found_picker := find_child(fill_picker_name, true, false) as ColorPickerButton
			if found_picker != null and found_picker != color_picker:
				fill_color_picker = found_picker

	if canvas_layers_root == null and pixel_canvas != null:
		canvas_layers_root = pixel_canvas.get_parent() as Control

	if layers_menu_container == null:
		for menu_name in ["LayersMenu", "LayerMenu", "LayersPanel", "LayersContainer"]:
			var found_menu := find_child(menu_name, true, false)
			if found_menu is Control:
				layers_menu_container = found_menu as Control
				break

	if add_layer_button == null:
		for btn_name in ["AddLayerButton", "NewLayerButton", "AddLayer"]:
			var found_btn := find_child(btn_name, true, false)
			if found_btn is BaseButton:
				add_layer_button = found_btn as BaseButton
				break

	if remove_layer_button == null:
		for btn_name in ["RemoveLayerButton", "DeleteLayerButton", "RemoveLayer"]:
			var found_btn := find_child(btn_name, true, false)
			if found_btn is BaseButton:
				remove_layer_button = found_btn as BaseButton
				break

	if move_layer_up_button == null:
		for btn_name in ["MoveLayerUpButton", "LayerUpButton", "MoveUpButton"]:
			var found_btn := find_child(btn_name, true, false)
			if found_btn is BaseButton:
				move_layer_up_button = found_btn as BaseButton
				break

	if move_layer_down_button == null:
		for btn_name in ["MoveLayerDownButton", "LayerDownButton", "MoveDownButton"]:
			var found_btn := find_child(btn_name, true, false)
			if found_btn is BaseButton:
				move_layer_down_button = found_btn as BaseButton
				break

	if layer_opacity_spinbox == null:
		for spin_name in ["LayerOpacitySpinBox", "OpacitySpinBox", "LayerTransparencySpinBox"]:
			var found_spin := find_child(spin_name, true, false)
			if found_spin is SpinBox:
				layer_opacity_spinbox = found_spin as SpinBox
				break

	if layer_opacity_input == null:
		for input_name in ["LayerOpacityInput", "OpacityInput", "LayerTransparencyInput"]:
			var found_input := find_child(input_name, true, false)
			if found_input is LineEdit:
				layer_opacity_input = found_input as LineEdit
				break

	if layer_opacity_slider == null:
		for slider_name in ["LayerOpacitySlider", "OpacitySlider", "LayerTransparencySlider"]:
			var found_slider := find_child(slider_name, true, false)
			if found_slider is HSlider:
				layer_opacity_slider = found_slider as HSlider
				break

	if layers_list_container == null:
		for list_name in ["LayersList", "LayersListBox", "LayersVBox"]:
			var found_list := find_child(list_name, true, false)
			if found_list is VBoxContainer:
				layers_list_container = found_list as VBoxContainer
				break

func _bind_layers_menu() -> void:
	var root_scope: Node = layers_menu_container if layers_menu_container != null else self

	if add_layer_button == null:
		for btn_name in ["AddLayerButton", "NewLayerButton", "AddLayer"]:
			var found_btn := root_scope.find_child(btn_name, true, false)
			if found_btn is BaseButton:
				add_layer_button = found_btn as BaseButton
				break
	if add_layer_button == null:
		add_layer_button = Button.new()
		add_layer_button.name = "AddLayerButton"
		add_layer_button.text = "+ Add Layer"
		if layers_menu_container != null:
			layers_menu_container.add_child(add_layer_button)
		else:
			add_child(add_layer_button)

	if not add_layer_button.pressed.is_connected(_on_add_layer_pressed):
		add_layer_button.pressed.connect(_on_add_layer_pressed)

	var controls_host: Control = add_layer_button.get_parent() as Control
	if controls_host == null:
		controls_host = layers_menu_container if layers_menu_container != null else self

	if remove_layer_button == null:
		for btn_name in ["RemoveLayerButton", "DeleteLayerButton", "RemoveLayer"]:
			var found_btn := root_scope.find_child(btn_name, true, false)
			if found_btn is BaseButton:
				remove_layer_button = found_btn as BaseButton
				break
	if remove_layer_button == null:
		var rm_btn := Button.new()
		rm_btn.name = "RemoveLayerButton"
		rm_btn.text = "- Remove Layer"
		rm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		controls_host.add_child(rm_btn)
		controls_host.move_child(rm_btn, mini(add_layer_button.get_index() + 1, controls_host.get_child_count() - 1))
		remove_layer_button = rm_btn

	if not remove_layer_button.pressed.is_connected(_on_remove_layer_pressed):
		remove_layer_button.pressed.connect(_on_remove_layer_pressed)

	if move_layer_up_button == null or move_layer_down_button == null:
		var order_row := controls_host.get_node_or_null("LayerOrderRow") as HBoxContainer
		if order_row == null:
			order_row = HBoxContainer.new()
			order_row.name = "LayerOrderRow"
			order_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			order_row.add_theme_constant_override("separation", 4)
			controls_host.add_child(order_row)
			var after_node: Control = remove_layer_button if remove_layer_button.get_parent() == controls_host else add_layer_button
			controls_host.move_child(order_row, mini(after_node.get_index() + 1, controls_host.get_child_count() - 1))

		if move_layer_up_button == null:
			var up_btn := Button.new()
			up_btn.name = "MoveLayerUpButton"
			up_btn.text = "Move Up"
			up_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			order_row.add_child(up_btn)
			move_layer_up_button = up_btn

		if move_layer_down_button == null:
			var down_btn := Button.new()
			down_btn.name = "MoveLayerDownButton"
			down_btn.text = "Move Down"
			down_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			order_row.add_child(down_btn)
			move_layer_down_button = down_btn

	if not move_layer_up_button.pressed.is_connected(_on_move_layer_up_pressed):
		move_layer_up_button.pressed.connect(_on_move_layer_up_pressed)
	if not move_layer_down_button.pressed.is_connected(_on_move_layer_down_pressed):
		move_layer_down_button.pressed.connect(_on_move_layer_down_pressed)

	if layer_opacity_spinbox == null and layer_opacity_input == null and layer_opacity_slider == null:
		var opacity_row := controls_host.get_node_or_null("LayerOpacityRow") as HBoxContainer
		if opacity_row == null:
			opacity_row = HBoxContainer.new()
			opacity_row.name = "LayerOpacityRow"
			opacity_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			opacity_row.add_theme_constant_override("separation", 4)
			controls_host.add_child(opacity_row)
			var anchor_node: Control = move_layer_down_button.get_parent() as Control if move_layer_down_button != null else add_layer_button
			if anchor_node != null and anchor_node.get_parent() == controls_host:
				controls_host.move_child(opacity_row, mini(anchor_node.get_index() + 1, controls_host.get_child_count() - 1))

		var opacity_lbl := Label.new()
		opacity_lbl.text = "Opacity:"
		opacity_row.add_child(opacity_lbl)

		var spin := SpinBox.new()
		spin.name = "LayerOpacitySpinBox"
		spin.min_value = 0.0
		spin.max_value = 100.0
		spin.step = 1.0
		spin.value = 100.0
		spin.suffix = "%"
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opacity_row.add_child(spin)
		layer_opacity_spinbox = spin

	if layer_opacity_spinbox != null:
		layer_opacity_spinbox.min_value = 0.0
		layer_opacity_spinbox.max_value = 100.0
		layer_opacity_spinbox.step = 1.0
		if not layer_opacity_spinbox.value_changed.is_connected(_on_layer_opacity_percent_changed):
			layer_opacity_spinbox.value_changed.connect(_on_layer_opacity_percent_changed)

	if layer_opacity_slider != null:
		layer_opacity_slider.min_value = 0.0
		layer_opacity_slider.max_value = 100.0
		layer_opacity_slider.step = 1.0
		if not layer_opacity_slider.value_changed.is_connected(_on_layer_opacity_percent_changed):
			layer_opacity_slider.value_changed.connect(_on_layer_opacity_percent_changed)

	if layer_opacity_input != null:
		if not layer_opacity_input.text_submitted.is_connected(_on_layer_opacity_text_submitted):
			layer_opacity_input.text_submitted.connect(_on_layer_opacity_text_submitted)
		if not layer_opacity_input.focus_exited.is_connected(_on_layer_opacity_input_focus_exited):
			layer_opacity_input.focus_exited.connect(_on_layer_opacity_input_focus_exited)

	if layers_list_container == null:
		for list_name in ["LayersList", "LayersListBox", "LayersVBox"]:
			var found_list := root_scope.find_child(list_name, true, false)
			if found_list is VBoxContainer:
				layers_list_container = found_list as VBoxContainer
				break
	if layers_list_container == null:
		layers_list_container = VBoxContainer.new()
		layers_list_container.name = "LayersList"
		layers_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		layers_list_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if layers_menu_container != null:
			layers_menu_container.add_child(layers_list_container)
		else:
			add_child(layers_list_container)

func _ensure_preview_canvas() -> void:
	if preview_canvas == null and canvas_layers_root != null:
		preview_canvas = TextureRect.new()
		preview_canvas.name = "PreviewCanvas"
		preview_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview_canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview_canvas.stretch_mode = TextureRect.STRETCH_SCALE
		canvas_layers_root.add_child(preview_canvas)

func _create_blank_layer_image(size: Vector2i) -> Image:
	var img := Image.create(maxi(1, size.x), maxi(1, size.y), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img

func _create_layer_rect(layer_img: Image, layer_name: String, is_visible: bool, opacity: float = 1.0) -> Dictionary:
	var clamped_opacity: float = clampf(opacity, 0.0, 1.0)
	var tex := ImageTexture.create_from_image(layer_img)
	var rect: TextureRect = null
	if canvas_layers_root != null:
		rect = TextureRect.new()
		rect.name = "LayerRect_%s" % layer_name
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.texture = tex
		rect.visible = is_visible
		rect.modulate = Color(1.0, 1.0, 1.0, clamped_opacity)
		canvas_layers_root.add_child(rect)
	return {
		"name": layer_name,
		"visible": is_visible,
		"opacity": clamped_opacity,
		"image": layer_img,
		"texture": tex,
		"rect": rect
	}

func _clear_layer_rects() -> void:
	for entry in layers:
		var rect_node := entry.get("rect") as TextureRect
		if rect_node != null and is_instance_valid(rect_node):
			rect_node.queue_free()

func _sync_layer_visual_order() -> void:
	if canvas_layers_root == null:
		return
	var stack_parent: Node = canvas_layers_root
	var insert_idx: int = 0
	if checkerboard != null and is_instance_valid(checkerboard) and checkerboard.get_parent() == stack_parent:
		checkerboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		insert_idx = checkerboard.get_index() + 1

	# index 0 = top-most layer, so bottom-most layer goes first and top-most sits highest among layer rects.
	for i in range(layers.size() - 1, -1, -1):
		var entry: Dictionary = layers[i]
		var rect_node := entry.get("rect") as TextureRect
		var tex_node := entry.get("texture") as ImageTexture
		var img_node := entry.get("image") as Image
		var layer_opacity: float = clampf(float(entry.get("opacity", 1.0)), 0.0, 1.0)
		if tex_node != null and img_node != null:
			tex_node.update(img_node)
		if rect_node != null and is_instance_valid(rect_node):
			if rect_node.get_parent() != stack_parent:
				stack_parent.add_child(rect_node)
			rect_node.visible = bool(entry.get("visible", true))
			rect_node.modulate = Color(1.0, 1.0, 1.0, layer_opacity)
			rect_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rect_node.texture = tex_node
			stack_parent.move_child(rect_node, clampi(insert_idx, 0, stack_parent.get_child_count() - 1))
			insert_idx += 1

	if preview_canvas != null and is_instance_valid(preview_canvas) and preview_canvas.get_parent() == stack_parent:
		preview_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack_parent.move_child(preview_canvas, clampi(stack_parent.get_child_count() - 1, 0, stack_parent.get_child_count() - 1))
	if grid_overlay != null and is_instance_valid(grid_overlay) and grid_overlay.get_parent() == stack_parent:
		grid_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack_parent.move_child(grid_overlay, clampi(stack_parent.get_child_count() - 1, 0, stack_parent.get_child_count() - 1))
	if pixel_canvas != null and is_instance_valid(pixel_canvas) and pixel_canvas.get_parent() == stack_parent:
		pixel_canvas.visible = true
		pixel_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
		pixel_canvas.texture = null
		stack_parent.move_child(pixel_canvas, clampi(stack_parent.get_child_count() - 1, 0, stack_parent.get_child_count() - 1))

func _get_active_layer_image() -> Image:
	if layers.is_empty():
		return image
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	return layers[active_layer_index]["image"] as Image

func _refresh_active_layer_texture() -> void:
	if layers.is_empty():
		_refresh_texture()
		return
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	var entry: Dictionary = layers[active_layer_index]
	var img_node := entry.get("image") as Image
	var tex_node := entry.get("texture") as ImageTexture
	if img_node != null and tex_node != null:
		tex_node.update(img_node)
	_composite_layers_to_image()

func _composite_layers_to_image() -> void:
	if image == null or image.get_width() != grid_size.x or image.get_height() != grid_size.y:
		image = _create_blank_layer_image(grid_size)
	else:
		image.fill(Color(0, 0, 0, 0))

	for i in range(layers.size() - 1, -1, -1):
		var layer_data: Dictionary = layers[i]
		if not bool(layer_data.get("visible", true)):
			continue
		var layer_opacity: float = clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0)
		if layer_opacity <= 0.0:
			continue
		var layer_img: Image = layer_data.get("image") as Image
		if layer_img != null and layer_img.get_width() == grid_size.x and layer_img.get_height() == grid_size.y:
			if is_equal_approx(layer_opacity, 1.0):
				image.blend_rect(layer_img, Rect2i(0, 0, grid_size.x, grid_size.y), Vector2i(0, 0))
			else:
				var scaled_img: Image = layer_img.duplicate()
				for y in range(grid_size.y):
					for x in range(grid_size.x):
						var c: Color = scaled_img.get_pixel(x, y)
						if c.a > 0.0:
							c.a *= layer_opacity
							scaled_img.set_pixel(x, y, c)
				image.blend_rect(scaled_img, Rect2i(0, 0, grid_size.x, grid_size.y), Vector2i(0, 0))

	_sync_layer_visual_order()

func _clone_layers_snapshot() -> Array[Dictionary]:
	var snap: Array[Dictionary] = []
	for layer_data in layers:
		var img: Image = layer_data.get("image") as Image
		snap.append({
			"name": String(layer_data.get("name", "Layer")),
			"visible": bool(layer_data.get("visible", true)),
			"opacity": clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0),
			"image": img.duplicate() if img != null else _create_blank_layer_image(grid_size)
		})
	return snap

func _restore_layers_snapshot(snap: Array[Dictionary]) -> void:
	_clear_layer_rects()
	layers.clear()
	for entry in snap:
		var img: Image = entry.get("image") as Image
		var layer_img: Image = img.duplicate() if img != null else _create_blank_layer_image(grid_size)
		var layer_name: String = String(entry.get("name", "Layer"))
		var is_vis: bool = bool(entry.get("visible", true))
		var layer_opacity: float = clampf(float(entry.get("opacity", 1.0)), 0.0, 1.0)
		layers.append(_create_layer_rect(layer_img, layer_name, is_vis, layer_opacity))
	if layers.is_empty():
		layers.append(_create_layer_rect(_create_blank_layer_image(grid_size), "Layer 1", true, 1.0))
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	_composite_layers_to_image()
	_rebuild_layers_ui()

func _sync_layer_controls_ui() -> void:
	var has_layers: bool = not layers.is_empty()
	if has_layers:
		active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)

	if remove_layer_button != null:
		remove_layer_button.disabled = layers.size() <= 1
	if move_layer_up_button != null:
		move_layer_up_button.disabled = (not has_layers) or (active_layer_index <= 0)
	if move_layer_down_button != null:
		move_layer_down_button.disabled = (not has_layers) or (active_layer_index >= layers.size() - 1)

	var pct: float = 100.0
	if has_layers:
		pct = round(clampf(float(layers[active_layer_index].get("opacity", 1.0)), 0.0, 1.0) * 100.0)

	if layer_opacity_spinbox != null:
		layer_opacity_spinbox.editable = has_layers
		layer_opacity_spinbox.set_value_no_signal(pct)
	if layer_opacity_slider != null:
		layer_opacity_slider.editable = has_layers
		layer_opacity_slider.set_value_no_signal(pct)
	if layer_opacity_input != null:
		layer_opacity_input.editable = has_layers
		if not layer_opacity_input.has_focus():
			layer_opacity_input.text = "%d" % int(pct)

func _set_active_layer_opacity_percent(percent_value: float, push_history: bool = true) -> void:
	if layers.is_empty():
		return
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	var clamped_pct: float = clampf(percent_value, 0.0, 100.0)
	var new_opacity: float = clamped_pct / 100.0
	var old_opacity: float = clampf(float(layers[active_layer_index].get("opacity", 1.0)), 0.0, 1.0)
	layers[active_layer_index]["opacity"] = new_opacity

	var rect_node := layers[active_layer_index].get("rect") as TextureRect
	if rect_node != null and is_instance_valid(rect_node):
		rect_node.modulate = Color(1.0, 1.0, 1.0, new_opacity)

	_sync_layer_controls_ui()
	_rebuild_layers_ui()
	_composite_layers_to_image()
	if push_history and not is_equal_approx(old_opacity, new_opacity):
		_push_undo_snapshot()

func _on_layer_opacity_percent_changed(value: float) -> void:
	_set_active_layer_opacity_percent(value, true)

func _on_layer_opacity_text_submitted(new_text: String) -> void:
	var cleaned: String = new_text.strip_edges().replace("%", "").strip_edges()
	if cleaned.is_valid_float():
		_set_active_layer_opacity_percent(cleaned.to_float(), true)
	else:
		_sync_layer_controls_ui()

func _on_layer_opacity_input_focus_exited() -> void:
	if layer_opacity_input == null:
		return
	_on_layer_opacity_text_submitted(layer_opacity_input.text)

func _on_move_layer_up_pressed() -> void:
	if layers.size() <= 1 or active_layer_index <= 0:
		return
	var target_idx: int = active_layer_index - 1
	var moved_layer: Dictionary = layers[active_layer_index]
	layers.remove_at(active_layer_index)
	layers.insert(target_idx, moved_layer)
	active_layer_index = target_idx
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _on_move_layer_down_pressed() -> void:
	if layers.size() <= 1 or active_layer_index >= layers.size() - 1:
		return
	var target_idx: int = active_layer_index + 1
	var moved_layer: Dictionary = layers[active_layer_index]
	layers.remove_at(active_layer_index)
	layers.insert(target_idx, moved_layer)
	active_layer_index = target_idx
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _on_add_layer_pressed() -> void:
	var next_num: int = layers.size() + 1
	var layer_name: String = "Layer %d" % next_num
	var new_entry: Dictionary = _create_layer_rect(_create_blank_layer_image(grid_size), layer_name, true, 1.0)
	layers.insert(0, new_entry)
	active_layer_index = 0
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _on_remove_layer_pressed() -> void:
	if layers.size() <= 1:
		return
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	pending_remove_layer_index = active_layer_index
	var layer_name: String = String(layers[pending_remove_layer_index].get("name", "Layer"))
	_show_confirm_warning(
		"remove_layer",
		"Confirm Remove Layer",
		"Remove \"%s\"? You can still undo this action afterward." % layer_name
	)

func _perform_remove_layer(layer_idx: int) -> void:
	if layers.size() <= 1 or layer_idx < 0 or layer_idx >= layers.size():
		return
	var removed_entry: Dictionary = layers[layer_idx]
	var rect_node := removed_entry.get("rect") as TextureRect
	if rect_node != null and is_instance_valid(rect_node):
		rect_node.queue_free()
	layers.remove_at(layer_idx)
	active_layer_index = clampi(layer_idx, 0, layers.size() - 1)
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _rebuild_layers_ui() -> void:
	_sync_layer_controls_ui()
	if layers_list_container == null:
		return
	for child in layers_list_container.get_children():
		child.queue_free()
	layer_row_buttons.clear()

	for i in range(layers.size()):
		var layer_data: Dictionary = layers[i]
		var layer_opacity: float = clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0)
		var row_hbox := HBoxContainer.new()
		row_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_hbox.add_theme_constant_override("separation", 4)
		layers_list_container.add_child(row_hbox)

		var vis_btn := Button.new()
		vis_btn.custom_minimum_size = Vector2(28, 32)
		vis_btn.toggle_mode = true
		vis_btn.button_pressed = bool(layer_data.get("visible", true))
		vis_btn.text = "V" if vis_btn.button_pressed else "-"
		vis_btn.tooltip_text = "Toggle Layer Visibility"
		vis_btn.toggled.connect(_on_layer_visibility_toggled.bind(i))
		row_hbox.add_child(vis_btn)

		var preview_frame := PanelContainer.new()
		preview_frame.custom_minimum_size = Vector2(32, 32)
		preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_hbox.add_child(preview_frame)

		var preview_bg := ColorRect.new()
		preview_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview_bg.color = Color(0.22, 0.22, 0.24, 1.0)
		preview_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview_frame.add_child(preview_bg)

		var thumb_rect := TextureRect.new()
		thumb_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		thumb_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb_rect.modulate = Color(1.0, 1.0, 1.0, layer_opacity)
		var tex_node := layer_data.get("texture") as ImageTexture
		var img_node := layer_data.get("image") as Image
		if tex_node != null and img_node != null:
			tex_node.update(img_node)
		thumb_rect.texture = tex_node
		preview_frame.add_child(thumb_rect)

		var select_btn := Button.new()
		select_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		select_btn.custom_minimum_size = Vector2(0, 32)
		select_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var prefix: String = "> " if i == active_layer_index else "  "
		var opacity_tag: String = " (%d%%)" % int(round(layer_opacity * 100.0)) if layer_opacity < 0.999 else ""
		select_btn.text = "%s%s%s" % [prefix, String(layer_data.get("name", "Layer")), opacity_tag]
		select_btn.toggle_mode = true
		select_btn.button_pressed = (i == active_layer_index)
		select_btn.pressed.connect(_on_layer_row_pressed.bind(i))
		row_hbox.add_child(select_btn)
		layer_row_buttons.append(select_btn)

func _on_layer_visibility_toggled(pressed: bool, layer_idx: int) -> void:
	if layer_idx < 0 or layer_idx >= layers.size():
		return
	layers[layer_idx]["visible"] = pressed
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _on_layer_row_pressed(layer_idx: int) -> void:
	if layer_idx >= 0 and layer_idx < layers.size():
		active_layer_index = layer_idx
		_rebuild_layers_ui()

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
	var remove_idx: int = pending_remove_layer_index
	var project_text: String = pending_project_text
	pending_confirm_action = ""
	pending_resize_size = Vector2i(-1, -1)
	pending_remove_layer_index = -1
	pending_project_text = ""

	match action:
		"open_project":
			if project_text != "":
				_load_project_from_text(project_text)
		"clear":
			_perform_clear_canvas()
		"resize":
			if target_size.x > 0 and target_size.y > 0:
				resize_canvas(target_size)
		"remove_layer":
			if remove_idx >= 0:
				_perform_remove_layer(remove_idx)

func _on_confirm_dialog_canceled() -> void:
	pending_confirm_action = ""
	pending_resize_size = Vector2i(-1, -1)
	pending_remove_layer_index = -1
	pending_project_text = ""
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
		pixel_canvas.visible = true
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
	_clear_layer_rects()
	layers.clear()
	layers.append(_create_layer_rect(_create_blank_layer_image(grid_size), "Layer 1", true, 1.0))
	active_layer_index = 0

	image = _create_blank_layer_image(grid_size)
	canvas_texture = ImageTexture.create_from_image(image)
	if pixel_canvas:
		pixel_canvas.texture = null
		pixel_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	preview_image = Image.create(grid_size.x, grid_size.y, false, Image.FORMAT_RGBA8)
	preview_image.fill(Color(0, 0, 0, 0))
	preview_texture = ImageTexture.create_from_image(preview_image)
	if preview_canvas:
		preview_canvas.texture = preview_texture
		preview_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	_update_canvas_aspect_ratio()
	_rebuild_layers_ui()
	_composite_layers_to_image()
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
	if rectangle_button:
		rectangle_button.toggle_mode = true
		if not rectangle_button.toggled.is_connected(_on_rectangle_button_toggled):
			rectangle_button.toggled.connect(_on_rectangle_button_toggled)
	if circle_button:
		circle_button.toggle_mode = true
		if not circle_button.toggled.is_connected(_on_circle_button_toggled):
			circle_button.toggled.connect(_on_circle_button_toggled)
	if drag_button:
		drag_button.toggle_mode = true
		if not drag_button.toggled.is_connected(_on_drag_button_toggled):
			drag_button.toggled.connect(_on_drag_button_toggled)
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
	if fill_color_picker:
		fill_color = fill_color_picker.color
		if not fill_color_picker.color_changed.is_connected(_on_fill_color_changed):
			fill_color_picker.color_changed.connect(_on_fill_color_changed)
		fill_color_picker.edit_alpha = true  # alpha 0 = no fill
	if clear_button and not clear_button.pressed.is_connected(clear_canvas):
		clear_button.pressed.connect(clear_canvas)
	if export_button and not export_button.pressed.is_connected(_on_export_pressed):
		export_button.pressed.connect(_on_export_pressed)
	if export_layer_button and not export_layer_button.pressed.is_connected(_on_export_layer_pressed):
		export_layer_button.pressed.connect(_on_export_layer_pressed)
	if grid_toggle:
		grid_toggle.toggle_mode = true
		if not grid_toggle.toggled.is_connected(_on_grid_toggled):
			grid_toggle.toggled.connect(_on_grid_toggled)
	if undo_button and not undo_button.pressed.is_connected(undo):
		undo_button.pressed.connect(undo)
	if redo_button and not redo_button.pressed.is_connected(redo):
		redo_button.pressed.connect(redo)
	if save_project_button and not save_project_button.pressed.is_connected(_on_save_project_pressed):
		save_project_button.pressed.connect(_on_save_project_pressed)
	if open_project_button and not open_project_button.pressed.is_connected(_on_open_project_pressed):
		open_project_button.pressed.connect(_on_open_project_pressed)
	if recenter_view_button and not recenter_view_button.pressed.is_connected(_recenter_view):
		recenter_view_button.pressed.connect(_recenter_view)
	if import_png_button and not import_png_button.pressed.is_connected(_on_import_png_pressed):
		import_png_button.pressed.connect(_on_import_png_pressed)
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
	_cancel_import_placement()
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	_finish_move_drag()
	if target_size == grid_size and image != null and preview_image != null and not layers.is_empty():
		_update_canvas_aspect_ratio()
		_sync_resize_inputs()
		_sync_resize_mode_option()
		return

	var old_size: Vector2i = grid_size
	grid_size = target_size
	var blit_info: Dictionary = _compute_blit_offsets(old_size, grid_size, resize_anchor)
	var copy_size: Vector2i = blit_info["copy_size"]
	var src_rect := Rect2i(blit_info["src_pos"], copy_size)

	for i in range(layers.size()):
		var old_layer_img: Image = layers[i].get("image") as Image
		var resized_img: Image = _create_blank_layer_image(grid_size)
		if old_layer_img != null and copy_size.x > 0 and copy_size.y > 0:
			resized_img.blit_rect(old_layer_img, src_rect, blit_info["dst_pos"])
		var resized_tex := ImageTexture.create_from_image(resized_img)
		layers[i]["image"] = resized_img
		layers[i]["texture"] = resized_tex
		var rect_node := layers[i].get("rect") as TextureRect
		if rect_node != null and is_instance_valid(rect_node):
			rect_node.texture = resized_tex

	image = _create_blank_layer_image(grid_size)
	canvas_texture = ImageTexture.create_from_image(image)
	if pixel_canvas:
		pixel_canvas.texture = null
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
	shape_raw_end = Vector2i(-1, -1)
	shape_is_erase = false

	undo_stack.clear()
	redo_stack.clear()
	_update_canvas_aspect_ratio()
	_composite_layers_to_image()
	_rebuild_layers_ui()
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
		"tool_rectangle":
			_set_active_tool("rectangle", true)
		"tool_circle":
			_set_active_tool("circle", true)
		"reset_view":
			_reset_view()
		"tool_move":
			_set_active_tool("move", true)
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
		if shortcut_rectangle != KEY_NONE and code == shortcut_rectangle:
			return "tool_rectangle"
		if shortcut_circle != KEY_NONE and code == shortcut_circle:
			return "tool_circle"
		if shortcut_drag != KEY_NONE and code == shortcut_drag:
			return "tool_move"
		if shortcut_reset_view != KEY_NONE and code == shortcut_reset_view:
			return "reset_view"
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
	# Import menu: Enter places, Esc cancels, other shortcuts are paused.
	if import_active:
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
				_place_import()
			elif key_event.keycode == KEY_ESCAPE:
				_cancel_import_placement()
		accept_event()
		return
	# Pressing/releasing Shift mid-drag re-applies the aspect lock without moving the mouse.
	if key_event.keycode == KEY_SHIFT and not key_event.echo:
		if is_drawing_line and _is_shape_tool(active_tool):
			_update_shape_drag(shape_raw_end, key_event.pressed)
		return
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

	var px: int = clampi(int(floor((local_pos.x / rect_size.x) * float(grid_size.x))), 0, grid_size.x - 1) if (local_pos.x >= 0.0 and local_pos.x < rect_size.x) else -1
	var py: int = clampi(int(floor((local_pos.y / rect_size.y) * float(grid_size.y))), 0, grid_size.y - 1) if (local_pos.y >= 0.0 and local_pos.y < rect_size.y) else -1
	var coord: Vector2i = Vector2i(px, py)
	# Unclamped grid coord: may lie outside the canvas. Used by the circle tool so it can be
	# dragged partly offscreen (the offscreen part is clipped when drawn).
	var unclamped_coord := Vector2i(
		int(floor((local_pos.x / rect_size.x) * float(grid_size.x))),
		int(floor((local_pos.y / rect_size.y) * float(grid_size.y)))
	)
	var drag_coord: Vector2i = unclamped_coord if _allows_offscreen_drag() else coord

	# Wheel = zoom view, middle mouse = pan view (checked before tools and the import menu).
	if _handle_view_input(event):
		pixel_canvas.accept_event()
		return

	# While the import menu is open, the canvas only moves/resizes the imported image.
	if _handle_import_canvas_input(event, unclamped_coord, local_pos, rect_size):
		pixel_canvas.accept_event()
		return

	# Drag tool: left-drag moves the whole active layer (pixels pushed offscreen are cropped on release).
	if active_tool == "move":
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin_move_drag(unclamped_coord)
			else:
				_finish_move_drag()
		elif event is InputEventMouseMotion and is_moving_layer:
			_update_move_drag(unclamped_coord)
		return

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
				if is_drawing_line:
					return
				if active_tool == "line" or _is_shape_tool(active_tool):
					_begin_shape_drag(coord, false)
					return
				is_drawing = true
				last_pixel = coord
				_paint_pixel(coord)
				_refresh_active_layer_texture()
		else:
			if is_drawing_line and not shape_is_erase:
				_finish_shape_drag(drag_coord, event.shift_pressed)
			elif is_drawing:
				is_drawing = false
				last_pixel = Vector2i(-1, -1)
				_refresh_active_layer_texture()
				_push_undo_snapshot()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if not is_drawing and not is_drawing_line and _is_valid_pixel(coord):
				if _is_shape_tool(active_tool):
					# Right-drag with rectangle/circle draws an erase shape.
					_begin_shape_drag(coord, true)
					return
				is_temp_erasing = true
				last_pixel = coord
				_paint_pixel(coord)
				_refresh_active_layer_texture()
		else:
			if is_drawing_line and shape_is_erase:
				_finish_shape_drag(drag_coord, event.shift_pressed)
			elif is_temp_erasing:
				is_temp_erasing = false
				last_pixel = Vector2i(-1, -1)
				_refresh_active_layer_texture()
				_push_undo_snapshot()
	elif event is InputEventMouseMotion:
		if is_drawing_line:
			_update_shape_drag(drag_coord, event.shift_pressed)
		elif (is_drawing or is_temp_erasing) and _is_valid_pixel(coord) and coord != last_pixel:
			_paint_line(last_pixel, coord)
			last_pixel = coord
			_refresh_active_layer_texture()

# ---------------------------------------------------------------------------
# Drag tool (moves the active layer)
# ---------------------------------------------------------------------------

func _begin_move_drag(mouse_coord: Vector2i) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null or is_moving_layer:
		return
	is_moving_layer = true
	move_source = target_img.duplicate()
	move_start_mouse = mouse_coord
	move_offset = Vector2i.ZERO

func _update_move_drag(mouse_coord: Vector2i) -> void:
	if not is_moving_layer:
		return
	var new_offset: Vector2i = mouse_coord - move_start_mouse
	if new_offset == move_offset:
		return
	move_offset = new_offset
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	target_img.fill(Color(0, 0, 0, 0))
	_blit_clipped(target_img, move_source, move_offset)
	_refresh_active_layer_texture()

func _finish_move_drag() -> void:
	if not is_moving_layer:
		return
	is_moving_layer = false
	move_source = null
	if move_offset != Vector2i.ZERO:
		_push_undo_snapshot()
	move_offset = Vector2i.ZERO

func _is_valid_pixel(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.y >= 0 and coord.x < grid_size.x and coord.y < grid_size.y

func _colors_match(a: Color, b: Color) -> bool:
	return a.is_equal_approx(b)

func _flood_fill(start_coord: Vector2i, bucket_color: Color) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null or not _is_valid_pixel(start_coord):
		return
	var target_color: Color = target_img.get_pixel(start_coord.x, start_coord.y)
	if _colors_match(target_color, bucket_color):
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
		if not _colors_match(target_img.get_pixel(current.x, current.y), target_color):
			continue

		target_img.set_pixel(current.x, current.y, bucket_color)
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
		_refresh_active_layer_texture()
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
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	_stamp_to_image(target_img, coord, _get_paint_color())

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
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	for pt in _get_line_points(from_coord, to_coord):
		_stamp_to_image(target_img, pt, _get_paint_color())

func _is_shape_tool(tool_name: String) -> bool:
	return tool_name == "rectangle" or tool_name == "circle"

# --- Shape drag (shared by line, rectangle, circle) ---

func _begin_shape_drag(coord: Vector2i, erase: bool) -> void:
	is_drawing_line = true
	shape_is_erase = erase
	line_start = coord
	line_current = coord
	shape_raw_end = coord
	_update_line_preview(line_start, line_current)

# The circle tool may extend past the canvas edge (handy for semicircles / arcs).
func _allows_offscreen_drag() -> bool:
	return active_tool == "circle"

func _is_valid_drag_end(coord: Vector2i) -> bool:
	return _allows_offscreen_drag() or _is_valid_pixel(coord)

func _update_shape_drag(raw_coord: Vector2i, shift_held: bool) -> void:
	if not is_drawing_line or not _is_valid_drag_end(raw_coord):
		return
	shape_raw_end = raw_coord
	var target_coord: Vector2i = raw_coord
	if shift_held and _is_shape_tool(active_tool):
		target_coord = _constrain_to_square(line_start, raw_coord, not _allows_offscreen_drag())
	if target_coord != line_current:
		line_current = target_coord
		_update_line_preview(line_start, line_current)

func _finish_shape_drag(coord: Vector2i, shift_held: bool) -> void:
	if _is_valid_drag_end(coord):
		_update_shape_drag(coord, shift_held)
	var start_coord: Vector2i = line_start
	var end_coord: Vector2i = line_current
	var erase: bool = shape_is_erase
	_cancel_shape_drag()
	# Only on-canvas pixels are written; anything dragged offscreen is discarded here.
	if _is_valid_pixel(start_coord) and _is_valid_drag_end(end_coord):
		_commit_line(start_coord, end_coord, erase)

func _cancel_shape_drag() -> void:
	is_drawing_line = false
	shape_is_erase = false
	_clear_line_preview()
	line_start = Vector2i(-1, -1)
	line_current = Vector2i(-1, -1)
	shape_raw_end = Vector2i(-1, -1)

# Locks the drag to a 1:1 box (square / perfect circle). When clamp_to_canvas is true
# the box shrinks to stay inside the canvas; otherwise it may extend offscreen.
func _constrain_to_square(from_coord: Vector2i, to_coord: Vector2i, clamp_to_canvas: bool = true) -> Vector2i:
	var dx: int = to_coord.x - from_coord.x
	var dy: int = to_coord.y - from_coord.y
	var sx: int = 1 if dx >= 0 else -1
	var sy: int = 1 if dy >= 0 else -1
	var side: int = maxi(absi(dx), absi(dy))
	if clamp_to_canvas:
		var room_x: int = (grid_size.x - 1 - from_coord.x) if sx > 0 else from_coord.x
		var room_y: int = (grid_size.y - 1 - from_coord.y) if sy > 0 else from_coord.y
		side = mini(side, mini(room_x, room_y))
	return Vector2i(from_coord.x + side * sx, from_coord.y + side * sy)

# Rectangle outline that grows inward from the dragged box, so corners are always square.
func _get_rectangle_points(from_coord: Vector2i, to_coord: Vector2i) -> Array[Vector2i]:
	var x0: int = mini(from_coord.x, to_coord.x)
	var y0: int = mini(from_coord.y, to_coord.y)
	var x1: int = maxi(from_coord.x, to_coord.x)
	var y1: int = maxi(from_coord.y, to_coord.y)
	var t: int = maxi(1, brush_size)
	var points: Array[Vector2i] = []
	for y in range(y0, y1 + 1):
		if y < y0 + t or y > y1 - t:
			for x in range(x0, x1 + 1):
				points.append(Vector2i(x, y))
		else:
			var left_end: int = mini(x0 + t - 1, x1)
			var right_start: int = maxi(x1 - t + 1, left_end + 1)
			for x in range(x0, left_end + 1):
				points.append(Vector2i(x, y))
			for x in range(right_start, x1 + 1):
				points.append(Vector2i(x, y))
	return points

# Horizontal pixel span [lo, hi] of an ellipse on row y. Returns Vector2i(1, 0) (empty) if none.
func _ellipse_row_span(y: int, cx: float, cy: float, rx: float, ry: float) -> Vector2i:
	if rx <= 0.0 or ry <= 0.0:
		return Vector2i(1, 0)
	var dy: float = (float(y) + 0.5 - cy) / ry
	if dy * dy > 1.0:
		return Vector2i(1, 0)
	var hw: float = rx * sqrt(1.0 - dy * dy)
	return Vector2i(int(ceil(cx - hw - 0.5)), int(floor(cx + hw - 0.5)))

# Ellipse outline that fits inside the dragged box; thickness grows inward.
func _get_circle_points(from_coord: Vector2i, to_coord: Vector2i) -> Array[Vector2i]:
	var x0: int = mini(from_coord.x, to_coord.x)
	var y0: int = mini(from_coord.y, to_coord.y)
	var x1: int = maxi(from_coord.x, to_coord.x)
	var y1: int = maxi(from_coord.y, to_coord.y)
	var t: float = float(maxi(1, brush_size))
	var cx: float = float(x0 + x1 + 1) * 0.5
	var cy: float = float(y0 + y1 + 1) * 0.5
	# The 0.25 inset keeps small circles round instead of boxy.
	var rx: float = float(x1 - x0 + 1) * 0.5 - 0.25
	var ry: float = float(y1 - y0 + 1) * 0.5 - 0.25
	var points: Array[Vector2i] = []

	# Only visit rows/columns that are on the canvas; offscreen parts are clipped away.
	for y in range(maxi(y0, 0), mini(y1, grid_size.y - 1) + 1):
		var outer: Vector2i = _ellipse_row_span(y, cx, cy, rx, ry)
		if outer.x > outer.y:
			continue
		# Pixels whose 4 neighbours are all inside the outer ellipse (guarantees a gap-free 1px edge).
		var above: Vector2i = _ellipse_row_span(y - 1, cx, cy, rx, ry) if y > y0 else Vector2i(1, 0)
		var below: Vector2i = _ellipse_row_span(y + 1, cx, cy, rx, ry) if y < y1 else Vector2i(1, 0)
		var interior := Vector2i(
			maxi(outer.x + 1, maxi(above.x, below.x)),
			mini(outer.y - 1, mini(above.y, below.y))
		)
		if above.x > above.y or below.x > below.y:
			interior = Vector2i(1, 0)
		# Pixels inside the inner ellipse (outer shrunk by brush thickness).
		var inner: Vector2i = _ellipse_row_span(y, cx, cy, rx - t, ry - t)
		var hole := Vector2i(maxi(interior.x, inner.x), mini(interior.y, inner.y))
		for x in range(maxi(outer.x, 0), mini(outer.y, grid_size.x - 1) + 1):
			if hole.x <= hole.y and x >= hole.x and x <= hole.y:
				continue
			points.append(Vector2i(x, y))
	return points

func _shape_fill_enabled() -> bool:
	return fill_color.a > 0.0

# Interior pixels of the rectangle/circle (inside the outline, clipped to the canvas).
func _get_shape_fill_points(from_coord: Vector2i, to_coord: Vector2i, outline: Array[Vector2i]) -> Array[Vector2i]:
	var x0: int = mini(from_coord.x, to_coord.x)
	var y0: int = mini(from_coord.y, to_coord.y)
	var x1: int = maxi(from_coord.x, to_coord.x)
	var y1: int = maxi(from_coord.y, to_coord.y)
	var t: int = maxi(1, brush_size)
	var points: Array[Vector2i] = []
	if active_tool == "rectangle":
		for y in range(maxi(y0 + t, 0), mini(y1 - t, grid_size.y - 1) + 1):
			for x in range(maxi(x0 + t, 0), mini(x1 - t, grid_size.x - 1) + 1):
				points.append(Vector2i(x, y))
		return points
	# Circle: everything inside the outer ellipse that isn't part of the outline.
	var on_outline: Dictionary = {}
	for pt in outline:
		on_outline[pt] = true
	var cx: float = float(x0 + x1 + 1) * 0.5
	var cy: float = float(y0 + y1 + 1) * 0.5
	var rx: float = float(x1 - x0 + 1) * 0.5 - 0.25
	var ry: float = float(y1 - y0 + 1) * 0.5 - 0.25
	for y in range(maxi(y0, 0), mini(y1, grid_size.y - 1) + 1):
		var span: Vector2i = _ellipse_row_span(y, cx, cy, rx, ry)
		for x in range(maxi(span.x, 0), mini(span.y, grid_size.x - 1) + 1):
			var p := Vector2i(x, y)
			if not on_outline.has(p):
				points.append(p)
	return points

# Draws the active tool's shape. For rectangle/circle, `interior` (if its alpha > 0) fills the
# inside first. `replace_interior` writes it as-is (preview / erase); otherwise it is
# alpha-blended over the existing pixels so a semi-transparent fill tints instead of punching holes.
func _draw_shape_to_image(target_image: Image, from_coord: Vector2i, to_coord: Vector2i, color: Color, interior: Color = Color(0, 0, 0, 0), interior_enabled: bool = false, replace_interior: bool = true) -> void:
	if target_image == null:
		return
	if active_tool == "rectangle" or active_tool == "circle":
		var pts: Array[Vector2i] = _get_rectangle_points(from_coord, to_coord) if active_tool == "rectangle" else _get_circle_points(from_coord, to_coord)
		if interior_enabled:
			for fp in _get_shape_fill_points(from_coord, to_coord, pts):
				if replace_interior or interior.a >= 1.0:
					target_image.set_pixel(fp.x, fp.y, interior)
				else:
					target_image.set_pixel(fp.x, fp.y, target_image.get_pixel(fp.x, fp.y).blend(interior))
		for pt in pts:
			if _is_valid_pixel(pt):
				target_image.set_pixel(pt.x, pt.y, color)
	else:
		for pt in _get_line_points(from_coord, to_coord):
			_stamp_to_image(target_image, pt, color)

func _update_line_preview(from_coord: Vector2i, to_coord: Vector2i) -> void:
	if preview_image == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	var preview_color: Color = shape_erase_preview_color if shape_is_erase else current_color
	var preview_fill: Color = fill_color
	if shape_is_erase:
		preview_fill = Color(shape_erase_preview_color, shape_erase_preview_color.a * 0.5)
	_draw_shape_to_image(preview_image, from_coord, to_coord, preview_color, preview_fill, _shape_fill_enabled())
	if preview_texture:
		preview_texture.update(preview_image)

func _clear_line_preview() -> void:
	if preview_image == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	if preview_texture:
		preview_texture.update(preview_image)

func _commit_line(from_coord: Vector2i, to_coord: Vector2i, erase: bool = false) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	var paint_color: Color = Color(0, 0, 0, 0) if erase else _get_paint_color()
	# With fill on, an erase shape clears its inside too; a normal shape is filled with fill_color.
	var interior: Color = Color(0, 0, 0, 0) if erase else fill_color
	_draw_shape_to_image(target_img, from_coord, to_coord, paint_color, interior, _shape_fill_enabled(), erase)
	_refresh_active_layer_texture()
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

func _on_rectangle_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("rectangle", true)
	elif active_tool == "rectangle" and rectangle_button:
		rectangle_button.set_pressed_no_signal(true)

func _on_circle_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("circle", true)
	elif active_tool == "circle" and circle_button:
		circle_button.set_pressed_no_signal(true)

func _on_drag_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("move", true)
	elif active_tool == "move" and drag_button:
		drag_button.set_pressed_no_signal(true)

func _on_paint_button_toggled(pressed: bool) -> void:
	if pressed:
		_set_active_tool("fill", true)
	elif active_tool == "fill" and paint_button:
		paint_button.set_pressed_no_signal(true)

func _set_active_tool(tool_name: String, pressed: bool) -> void:
	if not pressed:
		return
	if is_drawing_line:
		_cancel_shape_drag()
	_finish_move_drag()
	active_tool = tool_name
	if draw_button:
		draw_button.set_pressed_no_signal(active_tool == "draw")
	if eraser_button:
		eraser_button.set_pressed_no_signal(active_tool == "eraser")
	if eyedropper_button:
		eyedropper_button.set_pressed_no_signal(active_tool == "eyedropper")
	if line_button:
		line_button.set_pressed_no_signal(active_tool == "line")
	if rectangle_button:
		rectangle_button.set_pressed_no_signal(active_tool == "rectangle")
	if circle_button:
		circle_button.set_pressed_no_signal(active_tool == "circle")
	if drag_button:
		drag_button.set_pressed_no_signal(active_tool == "move")
	if paint_button:
		paint_button.set_pressed_no_signal(active_tool == "fill")

func _on_color_changed(new_color: Color) -> void:
	current_color = new_color

func _on_fill_color_changed(new_color: Color) -> void:
	fill_color = new_color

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
		"Clear the active layer (%s) on the %dx%d canvas? You can still undo this action afterward." % [
			String(layers[active_layer_index].get("name", "Layer")) if not layers.is_empty() else "Layer",
			grid_size.x,
			grid_size.y
		]
	)

func _perform_clear_canvas() -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	target_img.fill(Color(0, 0, 0, 0))
	_clear_line_preview()
	_refresh_active_layer_texture()
	_push_undo_snapshot()

func _push_undo_snapshot() -> void:
	if layers.is_empty():
		return
	undo_stack.append(_clone_layers_snapshot())
	while max_undo_steps > 0 and undo_stack.size() > max_undo_steps + 1:
		undo_stack.pop_front()
	redo_stack.clear()

func undo() -> void:
	if undo_stack.size() <= 1:
		return
	var current_snapshot: Array[Dictionary] = undo_stack.pop_back()
	redo_stack.append(current_snapshot)
	_restore_layers_snapshot(undo_stack.back())

func redo() -> void:
	if redo_stack.is_empty():
		return
	var next_snapshot: Array[Dictionary] = redo_stack.pop_back()
	undo_stack.append(next_snapshot)
	_restore_layers_snapshot(next_snapshot)

func _build_active_layer_export_image() -> Image:
	if layers.is_empty():
		return image.duplicate() if image != null else _create_blank_layer_image(grid_size)
	active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
	var layer_data: Dictionary = layers[active_layer_index]
	var layer_img: Image = layer_data.get("image") as Image
	if layer_img == null:
		return _create_blank_layer_image(grid_size)
	var out_img: Image = layer_img.duplicate()
	var layer_opacity: float = clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0)
	if not is_equal_approx(layer_opacity, 1.0):
		for y in range(out_img.get_height()):
			for x in range(out_img.get_width()):
				var c: Color = out_img.get_pixel(x, y)
				if c.a > 0.0:
					c.a *= layer_opacity
					out_img.set_pixel(x, y, c)
	return out_img

func _get_active_layer_download_filename() -> String:
	var raw_name: String = "layer"
	if not layers.is_empty():
		active_layer_index = clampi(active_layer_index, 0, layers.size() - 1)
		raw_name = String(layers[active_layer_index].get("name", "layer")).strip_edges().to_lower()
	var safe_name: String = ""
	for i in range(raw_name.length()):
		var ch: String = raw_name[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			safe_name += ch
		elif ch == " ":
			safe_name += "_"
	if safe_name.is_empty():
		safe_name = "layer"
	return "%s.png" % safe_name

func _on_export_pressed() -> void:
	export_target_mode = "canvas"
	_composite_layers_to_image()
	if OS.has_feature("web"):
		_export_image_web(image, "pixel_art.png")
	elif save_dialog:
		save_dialog.popup_centered()
	else:
		_save_png_to_path("user://canvas.png")

func _on_export_layer_pressed() -> void:
	export_target_mode = "layer"
	var layer_img: Image = _build_active_layer_export_image()
	if OS.has_feature("web"):
		_export_image_web(layer_img, _get_active_layer_download_filename())
	elif save_dialog:
		save_dialog.popup_centered()
	else:
		_save_png_to_path("user://%s" % _get_active_layer_download_filename())

func _save_png_to_path(path: String) -> void:
	if export_target_mode == "layer":
		var layer_img: Image = _build_active_layer_export_image()
		if layer_img:
			layer_img.save_png(path)
		export_target_mode = "canvas"
		return
	_composite_layers_to_image()
	if image:
		image.save_png(path)

func _export_image_web(target_img: Image, filename: String) -> void:
	if target_img == null:
		return
	_download_bytes_web(target_img.save_png_to_buffer(), filename, "image/png")

# Triggers a browser download of arbitrary bytes (web export only).
func _download_bytes_web(bytes: PackedByteArray, filename: String, mime_type: String) -> void:
	var base64_data: String = Marshalls.raw_to_base64(bytes)
	var js_code: String = """
		(function() {
			const byteCharacters = atob('%s');
			const byteArray = new Uint8Array(byteCharacters.length);
			for (let i = 0; i < byteCharacters.length; i++) {
				byteArray[i] = byteCharacters.charCodeAt(i);
			}
			const blob = new Blob([byteArray], { type: '%s' });
			const url = URL.createObjectURL(blob);
			const a = document.createElement('a');
			a.href = url;
			a.download = '%s';
			document.body.appendChild(a);
			a.click();
			document.body.removeChild(a);
			URL.revokeObjectURL(url);
		})();
	""" % [base64_data, mime_type, filename]
	JavaScriptBridge.eval(js_code, true)

func _export_png_web() -> void:
	_composite_layers_to_image()
	_export_image_web(image, "pixel_art.png")

# ---------------------------------------------------------------------------
# .gddraw project files (multi-layer save / open)
#
# A .gddraw file is UTF-8 JSON:
# {
#   "format": "gddraw", "version": 1,
#   "width": 32, "height": 32, "active_layer": 0,
#   "layers": [   # index 0 = top-most layer (same order as `layers`)
#     {"name": "Layer 1", "visible": true, "opacity": 1.0, "png": "<base64 PNG>"}
#   ]
# }
# ---------------------------------------------------------------------------

func _build_project_data() -> Dictionary:
	var layer_entries: Array = []
	for layer_data in layers:
		var img: Image = layer_data.get("image") as Image
		if img == null:
			img = _create_blank_layer_image(grid_size)
		layer_entries.append({
			"name": String(layer_data.get("name", "Layer")),
			"visible": bool(layer_data.get("visible", true)),
			"opacity": clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0),
			"png": Marshalls.raw_to_base64(img.save_png_to_buffer())
		})
	return {
		"format": PROJECT_FORMAT_ID,
		"version": PROJECT_FORMAT_VERSION,
		"width": grid_size.x,
		"height": grid_size.y,
		"active_layer": active_layer_index,
		"layers": layer_entries
	}

func _build_project_text() -> String:
	return JSON.stringify(_build_project_data())

func _on_save_project_pressed() -> void:
	if is_drawing_line:
		_cancel_shape_drag()
	if OS.has_feature("web"):
		_download_bytes_web(_build_project_text().to_utf8_buffer(), "drawing.%s" % PROJECT_FILE_EXTENSION, "application/json")
		return
	_ensure_project_dialogs()
	project_save_dialog.popup_centered_ratio(0.6)

func _save_project_to_path(path: String) -> void:
	if path.get_extension().to_lower() != PROJECT_FILE_EXTENSION:
		path += "." + PROJECT_FILE_EXTENSION
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_show_info_message("Save Failed", "Could not write %s\n(error %d)" % [path, FileAccess.get_open_error()])
		return
	file.store_string(_build_project_text())
	file.close()
	last_project_path = path

func _on_open_project_pressed() -> void:
	if OS.has_feature("web"):
		_open_project_web()
		return
	_ensure_project_dialogs()
	project_open_dialog.popup_centered_ratio(0.6)

func _on_project_file_chosen_for_open(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_show_info_message("Open Failed", "Could not read %s\n(error %d)" % [path, FileAccess.get_open_error()])
		return
	var text: String = file.get_as_text()
	file.close()
	last_project_path = path
	_request_open_project_text(text)

func _open_project_web() -> void:
	if web_open_callback == null:
		web_open_callback = JavaScriptBridge.create_callback(_on_web_project_file_loaded)
	_web_pick_file(".%s" % PROJECT_FILE_EXTENSION, "gddrawOnFileLoaded", web_open_callback, false)

func _on_web_project_file_loaded(args: Array) -> void:
	if args.is_empty():
		return
	_request_open_project_text(String(args[0]))

# Opens the browser's file picker. The chosen file is passed to `callback` as text,
# or (as_base64 = true) as a base64 string of its raw bytes.
func _web_pick_file(accept: String, js_callback_name: String, callback: JavaScriptObject, as_base64: bool) -> void:
	var window = JavaScriptBridge.get_interface("window")  # untyped: JS properties are dynamic
	window.set(js_callback_name, callback)
	JavaScriptBridge.eval("""
		(function() {
			const input = document.createElement('input');
			input.type = 'file';
			input.accept = '%s';
			input.onchange = () => {
				const f = input.files[0];
				if (!f) return;
				const reader = new FileReader();
				const asBase64 = %s;
				reader.onload = () => {
					let result = reader.result;
					if (asBase64) result = result.substring(result.indexOf(',') + 1);
					window['%s'](result);
				};
				if (asBase64) reader.readAsDataURL(f); else reader.readAsText(f);
			};
			input.click();
		})();
	""" % [accept, "true" if as_base64 else "false", js_callback_name], true)

# ---------------------------------------------------------------------------
# Import PNG as a new layer
# ---------------------------------------------------------------------------

func _on_import_png_pressed() -> void:
	if OS.has_feature("web"):
		if web_import_callback == null:
			web_import_callback = JavaScriptBridge.create_callback(_on_web_png_file_loaded)
		_web_pick_file(".png,image/png", "gddrawOnPngLoaded", web_import_callback, true)
		return
	_ensure_project_dialogs()
	png_import_dialog.popup_centered_ratio(0.6)

func _on_png_file_chosen_for_import(path: String) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_show_info_message("Import Failed", "Could not read %s" % path)
		return
	_import_png_bytes_as_layer(bytes, path.get_file().get_basename())

func _on_web_png_file_loaded(args: Array) -> void:
	if args.is_empty():
		return
	_import_png_bytes_as_layer(Marshalls.base64_to_raw(String(args[0])), "Imported")

# Decodes the PNG and opens the import placement menu (drag to move, scroll to resize).
func _import_png_bytes_as_layer(bytes: PackedByteArray, layer_name: String) -> void:
	var decoded := Image.new()
	if bytes.is_empty() or decoded.load_png_from_buffer(bytes) != OK:
		_show_info_message("Import Failed", "That file is not a readable PNG.")
		return
	decoded.convert(Image.FORMAT_RGBA8)
	if layer_name.strip_edges().is_empty():
		layer_name = "Imported"
	_begin_import_placement(decoded, layer_name)

# ---------------------------------------------------------------------------
# Import placement mode
#   Left-drag on the canvas: move the image (it may hang off the edges)
#   Mouse wheel: resize around the cursor (nearest-neighbour, keeps aspect)
#   Enter / Place: commit as a new top layer (offscreen parts are cropped)
#   Esc / Cancel: discard
# ---------------------------------------------------------------------------

func _begin_import_placement(img: Image, layer_name: String) -> void:
	if import_active:
		_end_import_placement()
	if is_drawing_line:
		_cancel_shape_drag()
	is_drawing = false
	is_temp_erasing = false
	last_pixel = Vector2i(-1, -1)

	import_active = true
	import_source = img
	import_layer_name = layer_name
	import_dragging = false

	var src_size := Vector2i(img.get_width(), img.get_height())
	if src_size.x <= grid_size.x and src_size.y <= grid_size.y:
		import_scale = 1.0
		_rebuild_import_scaled()
		_center_import_on_canvas()
	else:
		_fit_import_to_canvas()

	_ensure_import_panel()
	import_panel.visible = true
	import_panel.call_deferred("set_anchors_and_offsets_preset", Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 16)
	if pixel_canvas and not pixel_canvas.draw.is_connected(_on_pixel_canvas_draw_import):
		pixel_canvas.draw.connect(_on_pixel_canvas_draw_import)
	_refresh_import_preview()

func _end_import_placement() -> void:
	import_active = false
	import_dragging = false
	import_source = null
	import_scaled = null
	if import_panel:
		import_panel.visible = false
	_clear_line_preview()
	if pixel_canvas:
		if pixel_canvas.draw.is_connected(_on_pixel_canvas_draw_import):
			pixel_canvas.draw.disconnect(_on_pixel_canvas_draw_import)
		pixel_canvas.queue_redraw()

func _cancel_import_placement() -> void:
	if import_active:
		_end_import_placement()

func _place_import() -> void:
	if not import_active or import_scaled == null:
		return
	var layer_img: Image = _create_blank_layer_image(grid_size)
	_blit_clipped(layer_img, import_scaled, import_pos)
	var layer_name: String = import_layer_name
	_end_import_placement()
	layers.insert(0, _create_layer_rect(layer_img, layer_name, true, 1.0))
	active_layer_index = 0
	_rebuild_layers_ui()
	_composite_layers_to_image()
	_push_undo_snapshot()

func _import_scaled_size_for(scale_value: float) -> Vector2i:
	return Vector2i(
		maxi(1, int(round(float(import_source.get_width()) * scale_value))),
		maxi(1, int(round(float(import_source.get_height()) * scale_value)))
	)

func _rebuild_import_scaled() -> void:
	var target: Vector2i = _import_scaled_size_for(import_scale)
	import_scaled = import_source.duplicate()
	if target.x != import_source.get_width() or target.y != import_source.get_height():
		import_scaled.resize(target.x, target.y, Image.INTERPOLATE_NEAREST)

# Changes the scale while keeping the point `pivot` (in canvas pixel units) fixed on screen.
func _set_import_scale(new_scale: float, pivot: Vector2) -> void:
	if import_source == null:
		return
	var longest: float = float(maxi(import_source.get_width(), import_source.get_height()))
	var min_scale: float = 1.0 / longest
	var max_scale: float = minf(64.0, float(PROJECT_MAX_SIZE) / longest)
	new_scale = clampf(new_scale, min_scale, max_scale)
	# Snap to exactly 100% when passing through it, so 1:1 is easy to hit with the wheel.
	if absf(new_scale - 1.0) < 0.04:
		new_scale = 1.0
	var old_size := Vector2(import_scaled.get_width(), import_scaled.get_height())
	var frac: Vector2 = (pivot - Vector2(import_pos)) / old_size
	import_scale = new_scale
	_rebuild_import_scaled()
	var new_size := Vector2(import_scaled.get_width(), import_scaled.get_height())
	var new_pos: Vector2 = pivot - frac * new_size
	import_pos = Vector2i(int(round(new_pos.x)), int(round(new_pos.y)))
	_refresh_import_preview()

func _import_center_pivot() -> Vector2:
	return Vector2(import_pos) + Vector2(import_scaled.get_width(), import_scaled.get_height()) * 0.5

func _center_import_on_canvas() -> void:
	import_pos = Vector2i(
		int(floor(float(grid_size.x - import_scaled.get_width()) / 2.0)),
		int(floor(float(grid_size.y - import_scaled.get_height()) / 2.0))
	)

func _fit_import_to_canvas() -> void:
	if import_source == null:
		return
	import_scale = minf(
		float(grid_size.x) / float(import_source.get_width()),
		float(grid_size.y) / float(import_source.get_height())
	)
	_rebuild_import_scaled()
	_center_import_on_canvas()
	_refresh_import_preview()

# blit_rect that tolerates a destination partly (or fully) outside the target image.
func _blit_clipped(dst: Image, src: Image, pos: Vector2i) -> void:
	var x0: int = maxi(0, pos.x)
	var y0: int = maxi(0, pos.y)
	var x1: int = mini(dst.get_width(), pos.x + src.get_width())
	var y1: int = mini(dst.get_height(), pos.y + src.get_height())
	if x1 <= x0 or y1 <= y0:
		return
	dst.blit_rect(src, Rect2i(x0 - pos.x, y0 - pos.y, x1 - x0, y1 - y0), Vector2i(x0, y0))

func _refresh_import_preview() -> void:
	if not import_active or preview_image == null or import_scaled == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	_blit_clipped(preview_image, import_scaled, import_pos)
	if preview_texture:
		preview_texture.update(preview_image)
	if import_size_label:
		import_size_label.text = "Size: %d × %d px  (%d%%)" % [
			import_scaled.get_width(), import_scaled.get_height(), int(round(import_scale * 100.0))
		]
	if pixel_canvas:
		pixel_canvas.queue_redraw()

# Outline of the full image bounds, including any part hanging off the canvas.
func _on_pixel_canvas_draw_import() -> void:
	if not import_active or import_scaled == null or pixel_canvas == null:
		return
	var cell := Vector2(pixel_canvas.size.x / float(grid_size.x), pixel_canvas.size.y / float(grid_size.y))
	var r := Rect2(Vector2(import_pos) * cell, Vector2(import_scaled.get_width(), import_scaled.get_height()) * cell)
	pixel_canvas.draw_rect(r.grow(1.0), Color(0, 0, 0, 0.8), false, 1.0)
	pixel_canvas.draw_rect(r, Color(1, 1, 1, 0.9), false, 1.0)

# Returns true if the event was consumed by import placement.
func _handle_import_canvas_input(event: InputEvent, unclamped_coord: Vector2i, local_pos: Vector2, rect_size: Vector2) -> bool:
	if not import_active:
		return false
	var pivot := Vector2(local_pos.x / rect_size.x * float(grid_size.x), local_pos.y / rect_size.y * float(grid_size.y))
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				import_dragging = mb.pressed
				if mb.pressed:
					import_drag_offset = unclamped_coord - import_pos
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_set_import_scale(import_scale * IMPORT_SCALE_STEP, pivot)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_set_import_scale(import_scale / IMPORT_SCALE_STEP, pivot)
	elif event is InputEventMouseMotion and import_dragging:
		var new_pos: Vector2i = unclamped_coord - import_drag_offset
		if new_pos != import_pos:
			import_pos = new_pos
			_refresh_import_preview()
	return true

func _ensure_import_panel() -> void:
	if import_panel != null:
		return
	import_panel = PanelContainer.new()
	import_panel.name = "ImportMenu"
	import_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var vbox := VBoxContainer.new()
	import_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Import Image"
	vbox.add_child(title)
	var hint := Label.new()
	hint.text = "Drag to move  •  Scroll to resize  •  Enter to place  •  Esc to cancel"
	hint.modulate = Color(1, 1, 1, 0.7)
	vbox.add_child(hint)
	import_size_label = Label.new()
	vbox.add_child(import_size_label)

	var row := HBoxContainer.new()
	vbox.add_child(row)
	_add_import_menu_button(row, "−", func(): _set_import_scale(import_scale / IMPORT_SCALE_STEP, _import_center_pivot()))
	_add_import_menu_button(row, "+", func(): _set_import_scale(import_scale * IMPORT_SCALE_STEP, _import_center_pivot()))
	_add_import_menu_button(row, "1:1", func(): _set_import_scale(1.0, _import_center_pivot()))
	_add_import_menu_button(row, "Fit", _fit_import_to_canvas)
	_add_import_menu_button(row, "Center", _on_import_center_pressed)
	_add_import_menu_button(row, "Place", _place_import)
	_add_import_menu_button(row, "Cancel", _cancel_import_placement)

	import_panel.visible = false
	add_child(import_panel)

func _on_import_center_pressed() -> void:
	_center_import_on_canvas()
	_refresh_import_preview()

func _add_import_menu_button(parent: Control, text: String, on_pressed: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE  # so Enter/Esc go to the shortcuts, not a focused button
	b.pressed.connect(on_pressed)
	parent.add_child(b)

# Opening replaces the current drawing, so confirm first (uses the existing confirm dialog).
func _request_open_project_text(text: String) -> void:
	pending_project_text = text
	_show_confirm_warning(
		"open_project",
		"Open Drawing",
		"Open this .%s file? Unsaved changes to the current drawing will be lost and undo history will be reset." % PROJECT_FILE_EXTENSION
	)

func _load_project_from_text(text: String) -> bool:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_show_info_message("Open Failed", "This file is not a valid .%s drawing." % PROJECT_FILE_EXTENSION)
		return false
	var data: Dictionary = parsed
	if String(data.get("format", "")) != PROJECT_FORMAT_ID:
		_show_info_message("Open Failed", "This file is not a .%s drawing." % PROJECT_FILE_EXTENSION)
		return false
	if int(data.get("version", 0)) > PROJECT_FORMAT_VERSION:
		_show_info_message("Open Failed", "This drawing was saved by a newer version of the editor.")
		return false

	var size := Vector2i(int(data.get("width", 0)), int(data.get("height", 0)))
	if size.x < 1 or size.y < 1 or size.x > PROJECT_MAX_SIZE or size.y > PROJECT_MAX_SIZE:
		_show_info_message("Open Failed", "Invalid canvas size in file.")
		return false

	var raw_layers: Variant = data.get("layers", [])
	if typeof(raw_layers) != TYPE_ARRAY or (raw_layers as Array).is_empty():
		_show_info_message("Open Failed", "The file contains no layers.")
		return false

	var snap: Array[Dictionary] = []
	for raw_entry in raw_layers:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var layer_img: Image = _create_blank_layer_image(size)
		var png_bytes: PackedByteArray = Marshalls.base64_to_raw(String(entry.get("png", "")))
		if not png_bytes.is_empty():
			var decoded := Image.new()
			if decoded.load_png_from_buffer(png_bytes) == OK:
				decoded.convert(Image.FORMAT_RGBA8)
				var copy_w: int = mini(decoded.get_width(), size.x)
				var copy_h: int = mini(decoded.get_height(), size.y)
				layer_img.blit_rect(decoded, Rect2i(0, 0, copy_w, copy_h), Vector2i.ZERO)
		snap.append({
			"name": String(entry.get("name", "Layer %d" % (snap.size() + 1))),
			"visible": bool(entry.get("visible", true)),
			"opacity": clampf(float(entry.get("opacity", 1.0)), 0.0, 1.0),
			"image": layer_img
		})
	if snap.is_empty():
		_show_info_message("Open Failed", "The file contains no readable layers.")
		return false

	# Reset any in-progress interaction.
	_cancel_import_placement()
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	is_moving_layer = false
	move_source = null
	if is_drawing_line:
		_cancel_shape_drag()
	is_drawing = false
	is_temp_erasing = false
	last_pixel = Vector2i(-1, -1)

	# Rebuild size-dependent buffers (mirrors resize_canvas / _init_canvas).
	grid_size = size
	image = _create_blank_layer_image(grid_size)
	canvas_texture = ImageTexture.create_from_image(image)
	preview_image = _create_blank_layer_image(grid_size)
	preview_texture = ImageTexture.create_from_image(preview_image)
	if preview_canvas:
		preview_canvas.texture = preview_texture
		preview_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	active_layer_index = clampi(int(data.get("active_layer", 0)), 0, snap.size() - 1)
	_restore_layers_snapshot(snap)

	undo_stack.clear()
	redo_stack.clear()
	_push_undo_snapshot()
	_update_canvas_aspect_ratio()
	_rebuild_checkerboard()
	_apply_auto_grid_scale()
	_sync_resize_inputs()
	_sync_resize_mode_option()
	if grid_overlay:
		grid_overlay.queue_redraw()
	return true

func _ensure_project_dialogs() -> void:
	var filter: String = "*.%s ; Drawing Project" % PROJECT_FILE_EXTENSION
	if project_save_dialog == null:
		project_save_dialog = _find_or_create_file_dialog(["SaveGDDRAWDialog", "SaveGddrawDialog", "SaveProjectDialog"], "SaveProjectDialog")
		# Settings are always forced, even if the node was duplicated from the PNG dialog.
		project_save_dialog.title = "Save Drawing"
		project_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		project_save_dialog.access = FileDialog.ACCESS_FILESYSTEM
		project_save_dialog.filters = PackedStringArray([filter])
		project_save_dialog.current_file = "drawing.%s" % PROJECT_FILE_EXTENSION
		_connect_dialog_only_to(project_save_dialog, _save_project_to_path)
	if project_open_dialog == null:
		project_open_dialog = _find_or_create_file_dialog(["LoadGDDRAWDialog", "LoadGddrawDialog", "OpenProjectDialog"], "OpenProjectDialog")
		project_open_dialog.title = "Load Drawing"
		project_open_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		project_open_dialog.access = FileDialog.ACCESS_FILESYSTEM
		project_open_dialog.filters = PackedStringArray([filter])
		_connect_dialog_only_to(project_open_dialog, _on_project_file_chosen_for_open)
	if png_import_dialog == null:
		png_import_dialog = _find_or_create_file_dialog(["LoadPngDialog", "ImportPngDialog"], "ImportPngDialog")
		png_import_dialog.title = "Import PNG as Layer"
		png_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		png_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		png_import_dialog.filters = PackedStringArray(["*.png ; PNG Image"])
		_connect_dialog_only_to(png_import_dialog, _on_png_file_chosen_for_import)
	if last_project_path != "":
		project_save_dialog.current_path = last_project_path
		project_open_dialog.current_dir = last_project_path.get_base_dir()

# Uses a FileDialog placed in the scene if one of `names` exists, otherwise creates one.
func _find_or_create_file_dialog(names: Array, fallback_name: String) -> FileDialog:
	for dialog_name in names:
		var found := find_child(String(dialog_name), true, false) as FileDialog
		if found != null:
			return found
	var created := FileDialog.new()
	created.name = fallback_name
	add_child(created)
	return created

# Makes `dialog` call only `handler` when a file is chosen, dropping any PNG-export hookup
# it may have kept from being duplicated in the editor.
func _connect_dialog_only_to(dialog: FileDialog, handler: Callable) -> void:
	for conn in dialog.file_selected.get_connections():
		var cb: Callable = conn["callable"]
		if cb.get_object() == self and cb != handler:
			dialog.file_selected.disconnect(cb)
	if not dialog.file_selected.is_connected(handler):
		dialog.file_selected.connect(handler)

func _show_info_message(title_text: String, message: String) -> void:
	if info_dialog == null:
		info_dialog = AcceptDialog.new()
		info_dialog.name = "InfoDialog"
		add_child(info_dialog)
	info_dialog.title = title_text
	info_dialog.dialog_text = message
	info_dialog.popup_centered()
