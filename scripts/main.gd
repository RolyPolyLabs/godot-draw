extends Control

const PROJECT_FILE_EXTENSION: String = "gddraw"
const PROJECT_FORMAT_ID: String = "gddraw"
const PROJECT_FORMAT_VERSION: int = 2  # 2 = frames; version 1 files (single frame) still open
const PROJECT_MAX_SIZE: int = 4096
const IMPORT_SCALE_STEP: float = 1.1  # size change per mouse-wheel notch in the import menu
const VIEW_ZOOM_STEP: float = 1.15     # canvas zoom per mouse-wheel notch
const VIEW_ZOOM_MIN: float = 0.25
const VIEW_ZOOM_MAX: float = 32.0
const VIEW_MIN_VISIBLE_PX: float = 32.0
const SELECT_MODES: Array[String] = ["lasso", "rectangle", "magic"]
const SELECT_MODE_LABELS: Array[String] = ["Lasso", "Rectangle", "Magic"]
const SELECTION_OUTLINE_DARK: Color = Color(0, 0, 0, 0.85)
const SELECTION_OUTLINE_LIGHT: Color = Color(1, 1, 1, 0.95)
const MOVE_GHOST_COLOR: Color = Color(0.5, 0.5, 0.5, 0.5)  # pixels being dragged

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
## Snaps the canvas so every pixel is a whole number of screen pixels (sharp, even pixels).
@export var pixel_perfect_zoom: bool = true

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

@export_group("Panels")
## Rotation for sideways fold labels: 90 reads top-to-bottom, -90 reads bottom-to-top.
@export_range(-90, 90, 180) var fold_label_rotation_degrees: float = 90.0
## Smallest frame thumbnail. In a VBoxContainer list, thumbnails grow to fill the list's width.
@export var frame_thumb_size: Vector2 = Vector2(64, 64)
## Largest thumbnail width in a VBoxContainer list (0 = no limit).
@export var frame_thumb_max_width: float = 0.0
## Pixel scale for GIF export (used when there is no GifScaleSpinBox). 4 = each pixel becomes 4x4.
@export_range(1, 32) var gif_export_scale: int = 4
## Pixel scale for PNG exports (Nearest, so it stays sharp). 1 = real size.
## Bigger exports look crisp in image viewers that blur small images.
@export_range(1, 32) var png_export_scale: int = 1
## Colour/transparency of the previous frame shown by onion skin.
@export var onion_skin_tint: Color = Color(1.0, 0.45, 0.45, 0.35)

@export_group("Frame Shortcuts")
@export var shortcut_prev_frame: Key = KEY_COMMA
@export var shortcut_next_frame: Key = KEY_PERIOD
@export var shortcut_play: Key = KEY_ENTER

@export_group("Shortcuts")
@export var shortcut_fill: Key = KEY_F
@export var shortcut_toggle_grid: Key = KEY_G
@export var shortcut_clear_canvas: Key = KEY_DELETE
@export var shortcut_undo: Key = KEY_Z
@export var shortcut_redo: Key = KEY_Y
## Ctrl+this exports a PNG.
@export var shortcut_export_png: Key = KEY_E
## Ctrl+this saves the .gddraw file (Ctrl+Shift+this = Save As).
@export var shortcut_save_project: Key = KEY_S
## Ctrl+this shows/hides the node named OptionsMenu.
@export var shortcut_options_menu: Key = KEY_O
## Toggles mirror drawing left/right (Shift+this: top/bottom).
@export var shortcut_mirror: Key = KEY_M
## Toggles the 3x3 tile preview around the canvas.
@export var shortcut_tile_preview: Key = KEY_T
## Previous / next colour in the current palette.
@export var shortcut_palette_prev: Key = KEY_BRACKETLEFT
@export var shortcut_palette_next: Key = KEY_BRACKETRIGHT
## Ctrl+this turns layout mode on/off (drag panels around, right-click to hide).
@export var shortcut_layout_mode: Key = KEY_L
## Toggles fullscreen (also works in the web build, including on itch.io).
@export var shortcut_fullscreen: Key = KEY_F11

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

# Drag / selection tool state
var drag_button: BaseButton
var select_mode: String = "rectangle"   # "lasso", "rectangle" or "magic"
var has_selection: bool = false
var selection_mask: PackedByteArray     # 1 byte per canvas pixel, 1 = selected
var selection_bounds: Rect2i = Rect2i()
var selection_edges: PackedVector2Array # outline segments, in canvas pixel units
var is_selecting: bool = false
var select_additive: bool = false
var select_moved: bool = false
var select_start: Vector2i = Vector2i.ZERO
var select_current: Vector2i = Vector2i.ZERO
var lasso_points: PackedVector2Array
var is_moving_layer: bool = false       # true while dragging selected pixels
var move_float: Image                   # the lifted (selected) pixels
var move_base: Image                    # the layer with the selected pixels removed
var move_ghost: Image                   # translucent grey stand-in shown while dragging
var move_start_mouse: Vector2i = Vector2i.ZERO
var move_offset: Vector2i = Vector2i.ZERO

# View zoom / pan state
var view_base_size: Vector2 = Vector2.ZERO  # canvas size at 100% zoom (fits the workspace)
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

# Frames (see the "Frames" section at the end of the file).
var frames: Array[Dictionary] = []
var current_frame: int = 0
var pending_remove_frame_index: int = -1
var frame_buttons: Array[Button] = []
var frames_list_container: Container
var add_frame_button: BaseButton
var duplicate_frame_button: BaseButton
var remove_frame_button: BaseButton
var move_frame_back_button: BaseButton
var move_frame_forward_button: BaseButton
var prev_frame_button: BaseButton
var next_frame_button: BaseButton
var play_button: BaseButton
var fps_spinbox: SpinBox
var loop_button: BaseButton
var onion_skin_button: BaseButton
var frame_label: Label
var onion_rect: TextureRect
var playback_rect: TextureRect
var is_playing: bool = false
var playback_fps: float = 12.0
var playback_loop: bool = true
var playback_time: float = 0.0
var playback_index: int = 0
var playback_textures: Array[ImageTexture] = []
var onion_skin_enabled: bool = false
var export_gif_button: BaseButton
var gif_scale_spinbox: SpinBox
var gif_save_dialog: FileDialog

# File tabs (see the "File tabs" section at the end of the file).
var documents: Array[Dictionary] = []   # one per tab; the open one's entry is {} (its data is live)
var current_doc: int = 0
var file_tabs: TabBar
var new_file_button: BaseButton
var new_file_size: Vector2i = Vector2i(64, 64)
var untitled_counter: int = 1
var doc_title: String = "Untitled 1"
var doc_dirty: bool = false        # unsaved changes in the open drawing (tab shows "*")
var suppress_dirty: bool = false
var updating_tabs: bool = false
var pending_close_doc_index: int = -1
var options_menu: Node  # found by name "OptionsMenu"; toggled with Ctrl+O
var settings_button: BaseButton  # found by name "SettingsButton"; opens/closes OptionsMenu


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
	_bind_frames_menu()
	_init_frames()
	_bind_gif_export()
	_bind_file_tabs()
	_bind_options_menu()
	_bind_palette_menu()
	_bind_extras()
	_bind_dropdown_menus()
	_bind_ribbon()
	_fix_brush_label_widths()
	_setup_auto_tooltips()
	_bind_button_copies()
	_bind_splash_screen()

# A plain Window node only *asks* to close when its X is clicked (close_requested);
# it never hides itself. Popups/AcceptDialogs do, plain Windows don't.
func _bind_splash_screen() -> void:
	var splash := find_child("SplashScreen", true, false) as Window
	if splash == null:
		return
	if not splash.close_requested.is_connected(splash.hide):
		splash.close_requested.connect(splash.hide)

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
	# view_base_size is the unzoomed "fit" size; _apply_view_transform() derives the actual
	# size, position and minimum size from it and the current zoom.
	view_base_size = target_size
	_apply_view_transform()

	if grid_overlay:
		grid_overlay.queue_redraw()

# ---------------------------------------------------------------------------
# View zoom (mouse wheel) and pan (middle mouse drag)
# ---------------------------------------------------------------------------

func _apply_view_transform() -> void:
	if canvas_layers_root == null:
		return
	var base: Vector2 = view_base_size
	if base.x <= 0.0 or base.y <= 0.0:
		return
	var zoomed: Vector2 = (base * view_zoom).round()
	if pixel_perfect_zoom and grid_size.x > 0 and grid_size.y > 0:
		# Every art pixel = the same whole number of screen pixels, so none are drawn
		# 12 wide and others 13 (which looks fuzzy). Below 1 screen px per art pixel this is skipped.
		var cell: float = minf(zoomed.x / float(grid_size.x), zoomed.y / float(grid_size.y))
		if cell >= 1.0:
			var whole: float = maxf(1.0, round(cell))
			zoomed = Vector2(grid_size) * whole
	# A Control can never be smaller than its minimum size, so when zoomed out the minimum
	# must shrink too (otherwise the canvas stays full-size and drifts off-centre).
	# When zoomed in it stays at the base size so the surrounding layout never grows.
	var min_size: Vector2 = (base * minf(view_zoom, 1.0)).round()
	min_size = Vector2(minf(min_size.x, zoomed.x), minf(min_size.y, zoomed.y))
	if canvas_layers_root.custom_minimum_size != min_size:
		canvas_layers_root.custom_minimum_size = min_size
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

# Zooms around the centre of the view (not the mouse). Unpanned, the canvas stays centred;
# after panning, the canvas point in the middle of the view stays in the middle.
func _zoom_view(factor: float) -> void:
	if canvas_layers_root == null:
		return
	var base: Vector2 = view_base_size
	if base.x <= 0.0 or base.y <= 0.0:
		return
	var new_zoom: float = clampf(view_zoom * factor, VIEW_ZOOM_MIN, VIEW_ZOOM_MAX)
	if absf(new_zoom - 1.0) < 0.03:
		new_zoom = 1.0  # easy to land back on the default size
	if is_equal_approx(new_zoom, view_zoom):
		return
	view_pan *= new_zoom / view_zoom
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
				_zoom_view(factor if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / factor)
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
	var parent_ctrl := canvas_layers_root.get_parent() as Control
	if _handle_view_input(event):
		if parent_ctrl:
			parent_ctrl.accept_event()
		return
	# Selection tool: a left click in the empty area around the canvas clears the selection.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if active_tool == "move" and not import_active and not is_moving_layer and not is_selecting:
			if has_selection:
				_clear_selection()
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

	# Name-based fallbacks, so menus can be re-parented (e.g. wrapped in a FoldableContainer)
	# without breaking the fixed paths above.
	if clear_button == null:
		clear_button = find_child("ClearButton", true, false) as Button
	if export_button == null:
		export_button = find_child("ExportPngButton", true, false) as Button
	if grid_toggle == null:
		grid_toggle = find_child("GridToggleButton", true, false) as Button
	if undo_button == null:
		undo_button = find_child("UndoButton", true, false) as Button
	if redo_button == null:
		redo_button = find_child("RedoButton", true, false) as Button
	if save_dialog == null:
		save_dialog = find_child("SavePngDialog", true, false) as FileDialog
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

func _create_blank_layer_image(img_size: Vector2i) -> Image:
	var img := Image.create(maxi(1, img_size.x), maxi(1, img_size.y), false, Image.FORMAT_RGBA8)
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

	# Onion skin (previous frame) sits under every layer.
	if onion_rect != null and is_instance_valid(onion_rect) and onion_rect.get_parent() == stack_parent:
		stack_parent.move_child(onion_rect, clampi(insert_idx, 0, stack_parent.get_child_count() - 1))
		insert_idx = onion_rect.get_index() + 1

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

	# Animation playback image sits just above the layers.
	if playback_rect != null and is_instance_valid(playback_rect) and playback_rect.get_parent() == stack_parent:
		stack_parent.move_child(playback_rect, clampi(insert_idx, 0, stack_parent.get_child_count() - 1))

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
	# Tile preview copies sit behind everything; the mirror axis line is drawn on top.
	if tile_preview_overlay != null and is_instance_valid(tile_preview_overlay) and tile_preview_overlay.get_parent() == stack_parent:
		stack_parent.move_child(tile_preview_overlay, 0)
	if mirror_overlay != null and is_instance_valid(mirror_overlay) and mirror_overlay.get_parent() == stack_parent:
		stack_parent.move_child(mirror_overlay, stack_parent.get_child_count() - 1)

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
	_tile_preview_refresh()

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
	if not confirm_dialog.has_meta("normal_ok_text"):
		confirm_dialog.set_meta("normal_ok_text", confirm_dialog.ok_button_text)
	confirm_dialog.ok_button_text = "Quit Without Saving" if action_id == "quit" else String(confirm_dialog.get_meta("normal_ok_text"))
	confirm_dialog.title = title
	confirm_dialog.dialog_text = message
	confirm_dialog.popup_centered()

func _on_confirm_dialog_confirmed() -> void:
	var action: String = pending_confirm_action
	var target_size: Vector2i = pending_resize_size
	var remove_idx: int = pending_remove_layer_index
	var project_text: String = pending_project_text
	var remove_frame_idx: int = pending_remove_frame_index
	var close_doc_idx: int = pending_close_doc_index
	pending_close_doc_index = -1
	pending_confirm_action = ""
	pending_resize_size = Vector2i(-1, -1)
	pending_remove_layer_index = -1
	pending_remove_frame_index = -1
	pending_project_text = ""

	match action:
		"quit":
			get_tree().quit()
		"close_doc":
			if close_doc_idx >= 0:
				_close_document(close_doc_idx)
		"remove_frame":
			if remove_frame_idx >= 0:
				_perform_remove_frame(remove_frame_idx)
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
	pending_remove_frame_index = -1
	pending_close_doc_index = -1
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
		if not pixel_canvas.draw.is_connected(_on_pixel_canvas_draw_selection):
			pixel_canvas.draw.connect(_on_pixel_canvas_draw_selection)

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

var _checker_built_for: Vector2i = Vector2i(-1, -1)

# The checkerboard is built in canvas pixels (2x2 checks per canvas pixel) and
# stretched over the canvas, so it lines up with the pixels at every zoom level.
func _build_canvas_checker_texture(grid: Vector2i) -> ImageTexture:
	var per_px: int = 2 if maxi(grid.x, grid.y) <= 1024 else 1
	var w: int = maxi(1, grid.x) * per_px
	var h: int = maxi(1, grid.y) * per_px
	var light := Color(0.78, 0.78, 0.78, 1.0)
	var dark := Color(0.58, 0.58, 0.58, 1.0)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	# Paint the first two rows, then copy them down the image (much faster than set_pixel everywhere).
	for y in range(mini(2, h)):
		for x in range(w):
			img.set_pixel(x, y, light if (x + y) % 2 == 0 else dark)
	var y2: int = 2
	while y2 < h:
		img.blit_rect(img, Rect2i(0, 0, w, mini(2, h - y2)), Vector2i(0, y2))
		y2 += 2
	return ImageTexture.create_from_image(img)

func _rebuild_checkerboard() -> void:
	if checkerboard == null:
		return
	checkerboard.stretch_mode = TextureRect.STRETCH_SCALE
	checkerboard.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	checkerboard.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Zooming only resizes the rect; rebuild the texture only when the canvas size changes.
	if _checker_built_for == grid_size and checkerboard.texture != null:
		return
	_checker_built_for = grid_size
	checkerboard_texture = _build_canvas_checker_texture(grid_size)
	checkerboard.texture = checkerboard_texture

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

# ---------------------------------------------------------------------------
# Sideways folding for side panels.
# Any button named "...FoldButton" (e.g. ToolsFoldButton, LayersFoldButton) hides the other
# nodes that share its parent when pressed, so the panel shrinks to the button's width.
# Turn on "Button Pressed" in the Inspector to start a panel folded.
# Fold buttons show an arrow icon (Fold Icons below) pointing the way the panel will move.
# ---------------------------------------------------------------------------

@export_group("Fold Icons")
## Arrow icons for every "...FoldButton". Each points the way the panel will move when clicked.
## If one is empty the button falls back to a text arrow.
@export var fold_icon_left: Texture2D
@export var fold_icon_right: Texture2D
@export var fold_icon_up: Texture2D
@export var fold_icon_down: Texture2D
## Tint for the fold icons. Same as the colour picker's "I" (intensity) slider:
## the colour is multiplied by 2^intensity, so 10 pushes any non-black pixel to full white.
@export var fold_icon_color: Color = Color(1, 1, 1)
@export_range(-10, 10, 0.1) var fold_icon_intensity: float = 10.0

# Puts the arrow for `dir` ("left"/"right"/"up"/"down") on a fold button.
# A button whose icon you set yourself in the Inspector (not one of the Fold Icons) is left alone.
func _set_fold_arrow(btn: BaseButton, dir: String) -> void:
	if not (btn is Button):
		return
	var b := btn as Button
	if not b.has_meta("fold_icon_owned"):
		# First time: remember whether the Inspector already gave it its own icon.
		b.set_meta("fold_icon_owned", b.icon == null)
	if not bool(b.get_meta("fold_icon_owned")):
		return
	var tex: Texture2D = null
	var fallback: String = ""
	match dir:
		"left":
			tex = fold_icon_left
			fallback = "◀"
		"right":
			tex = fold_icon_right
			fallback = "▶"
		"up":
			tex = fold_icon_up
			fallback = "▲"
		_:
			tex = fold_icon_down
			fallback = "▼"
	if tex != null:
		b.icon = tex
		b.text = ""
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = false
		var mul: float = pow(2.0, fold_icon_intensity)
		var tint := Color(fold_icon_color.r * mul, fold_icon_color.g * mul, fold_icon_color.b * mul, fold_icon_color.a)
		for key in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_hover_pressed_color", "icon_focus_color"]:
			b.add_theme_color_override(key, tint)
		b.add_theme_color_override("icon_disabled_color", Color(tint, tint.a * 0.4))
	else:
		b.icon = null
		b.text = fallback

func _setup_side_fold_buttons() -> void:
	for node in find_children("*FoldButton", "BaseButton", true, false):
		var btn := node as BaseButton
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		var cb := _on_side_fold_toggled.bind(btn)
		if not btn.toggled.is_connected(cb):
			btn.toggled.connect(cb)
		_apply_side_fold(btn, btn.button_pressed)

func _on_side_fold_toggled(folded: bool, btn: BaseButton) -> void:
	_apply_side_fold(btn, folded)

# "SecondBarFoldButton" -> the node named "SecondBar" / "Second Bar" (spaces and case ignored).
# Returns null if no other node matches, in which case the button folds its siblings.
func _find_fold_target(btn: BaseButton) -> CanvasItem:
	if btn.has_meta("fold_target_checked"):
		if not btn.has_meta("fold_target"):
			return null
		var cached: Variant = btn.get_meta("fold_target")
		return cached as CanvasItem if is_instance_valid(cached) else null
	btn.set_meta("fold_target_checked", true)
	var prefix: String = String(btn.name).trim_suffix("FoldButton").replace(" ", "").to_lower()
	if prefix.is_empty():
		return null
	for node in find_children("*", "CanvasItem", true, false):
		if node == btn or node.is_ancestor_of(btn):
			continue
		if String(node.name).replace(" ", "").to_lower() == prefix:
			btn.set_meta("fold_target", node)
			return node as CanvasItem
	return null

func _apply_side_fold(btn: BaseButton, folded: bool) -> void:
	# Named target elsewhere in the scene (e.g. TopBar button folding Second Bar): fold it up/down.
	var target: CanvasItem = _find_fold_target(btn)
	if target != null:
		target.visible = not folded
		_set_fold_arrow(btn, "down" if folded else "up")
		return
	var parent: Node = btn.get_parent()
	if parent == null:
		return
	for child in parent.get_children():
		if child == btn or not (child is CanvasItem):
			continue
		if String(child.name).ends_with("FoldLabel") and not (child is Label) and child is Control:
			# A plain Control holding a Label: the Label is turned sideways (see _layout_sideways_label).
			var holder := child as Control
			holder.visible = folded
			if not holder.resized.is_connected(_layout_sideways_label.bind(holder)):
				holder.resized.connect(_layout_sideways_label.bind(holder))
			_layout_sideways_label(holder)
		elif child is Label and String(child.name).ends_with("FoldLabel"):
			# Shown only while folded, written top-to-bottom to fit the narrow strip.
			var lbl := child as Label
			if not lbl.has_meta("fold_label_text"):
				lbl.set_meta("fold_label_text", lbl.text)
			var src: String = String(lbl.get_meta("fold_label_text"))
			lbl.text = "\n".join(src.split("")) if not src.contains("\n") else src
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.visible = folded
		else:
			(child as CanvasItem).visible = not folded
	# Arrow: a left-side panel folds toward the left, a right-side one toward the right.
	var on_left: bool = true
	if pixel_canvas:
		on_left = btn.get_global_rect().get_center().x < pixel_canvas.get_global_rect().get_center().x
	var dir: String
	if on_left:
		dir = "right" if folded else "left"
	else:
		dir = "left" if folded else "right"
	_set_fold_arrow(btn, dir)

# Rotates the first Label inside `holder` by fold_label_rotation_degrees and sizes the holder
# so the rotated text fits, centred horizontally in the strip.
func _layout_sideways_label(holder: Control) -> void:
	var lbl: Label = null
	for c in holder.get_children():
		if c is Label:
			lbl = c as Label
			break
	if lbl == null:
		return
	var text_size: Vector2 = lbl.get_combined_minimum_size()
	lbl.size = text_size
	lbl.pivot_offset = Vector2.ZERO
	lbl.rotation_degrees = fold_label_rotation_degrees
	# Rotated size is (height, width); reserve that much room in the strip.
	var needed := Vector2(text_size.y, text_size.x)
	if holder.custom_minimum_size != needed:
		holder.custom_minimum_size = needed
	var x0: float = maxf(0.0, (holder.size.x - needed.x) * 0.5)
	if fold_label_rotation_degrees < 0.0:
		lbl.position = Vector2(x0, text_size.x)   # -90°: reads bottom to top
	else:
		lbl.position = Vector2(x0 + text_size.y, 0.0)  # +90°: reads top to bottom

func _setup_ui() -> void:
	_setup_side_fold_buttons()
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
	if drag_button is MenuButton:
		# MenuButton: its list (set up in the Inspector) picks the mode and opens to the side.
		_setup_drag_menu_button(drag_button as MenuButton)
		_update_drag_button_tooltip()
	elif drag_button:
		# Plain button: just selects the tool (uses the current mode).
		drag_button.toggle_mode = true
		if not drag_button.toggled.is_connected(_on_drag_button_toggled):
			drag_button.toggled.connect(_on_drag_button_toggled)
		_update_drag_button_tooltip()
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
	if save_dialog:
		# Correct filter so the dialog itself adds ".png" (a filter like "png" adds it without the dot).
		save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		save_dialog.filters = PackedStringArray(["*.png ; PNG Image"])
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
	_stop_playback()
	_cancel_import_placement()
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	_finish_move_drag()
	if target_size != grid_size:
		_clear_selection()  # the mask is sized to the old canvas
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
	_resize_stored_frames(src_rect, blit_info["dst_pos"])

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
	_rebuild_frames_ui()

	if grid_overlay:
		grid_overlay.queue_redraw()

func _on_brush_size_changed(value: float) -> void:
	brush_size = maxi(1, int(round(value)))

# The labels next to the brush slider ("1 px", "1.0") get wider at 10+ and push the
# slider sideways under the mouse, which makes the value jump back and forth.
# Giving them room for the largest value keeps the slider still.
func _fix_brush_label_widths() -> void:
	var max_size: int = int(h_slider.max_value) if h_slider else 64
	var labels: Array[Label] = []
	if line_size_label:
		labels.append(line_size_label)
	if h_slider and h_slider.get_parent():
		for sib in h_slider.get_parent().get_children():
			if sib is Label and not labels.has(sib):
				var t: String = (sib as Label).text
				if t.strip_edges() != "" and t.strip_edges().replace(" px", "").replace(".", "").is_valid_int():
					labels.append(sib as Label)
	for lbl in labels:
		var sample: String
		if lbl == line_size_label or lbl.text.contains("px"):
			sample = "%d px" % max_size
		elif lbl.text.contains("."):
			sample = "%d.0" % max_size
		else:
			sample = "%d" % max_size
		var font: Font = lbl.get_theme_font("font")
		var font_size: int = lbl.get_theme_font_size("font_size")
		var w: float = font.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 4.0
		if lbl.custom_minimum_size.x < w:
			lbl.custom_minimum_size.x = w
		lbl.clip_text = false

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
			# With a selection, Delete erases just the selected pixels.
			if has_selection:
				_delete_selected_pixels()
			else:
				clear_canvas()
		"select_all":
			_set_active_tool("move", true)
			_select_all()
		"export_png":
			_on_export_pressed()
		"save_project":
			_quick_save_project()
		"save_project_as":
			_on_save_project_pressed()
		"toggle_options_menu":
			_toggle_options_menu()
		"prev_frame":
			_step_frame(-1)
		"next_frame":
			_step_frame(1)
		"toggle_play":
			_toggle_playback()
		"toggle_mirror_x":
			_set_mirror(not mirror_x_enabled, mirror_y_enabled)
		"toggle_mirror_y":
			_set_mirror(mirror_x_enabled, not mirror_y_enabled)
		"toggle_tile_preview":
			_set_tile_preview(not tile_preview_enabled)
		"palette_prev":
			_palette_step(-1)
		"palette_next":
			_palette_step(1)
		"toggle_layout_mode":
			_set_layout_edit_mode(not layout_edit_mode)
		"toggle_fullscreen":
			_toggle_fullscreen()

func _toggle_fullscreen() -> void:
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _resolve_command_for_key(key_event: InputEventKey) -> String:
	var code: Key = key_event.keycode
	if code == KEY_NONE:
		code = key_event.physical_keycode
	# Fullscreen works with or without modifiers.
	if shortcut_fullscreen != KEY_NONE and code == shortcut_fullscreen:
		return "toggle_fullscreen"

	if key_event.ctrl_pressed and not key_event.alt_pressed and key_event.shift_pressed:
		if shortcut_save_project != KEY_NONE and code == shortcut_save_project:
			return "save_project_as"
		return ""

	if key_event.shift_pressed and not key_event.ctrl_pressed and not key_event.alt_pressed:
		if shortcut_mirror != KEY_NONE and code == shortcut_mirror:
			return "toggle_mirror_y"

	if key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		if shortcut_save_project != KEY_NONE and code == shortcut_save_project:
			return "save_project"
		if shortcut_options_menu != KEY_NONE and code == shortcut_options_menu:
			return "toggle_options_menu"
		if shortcut_layout_mode != KEY_NONE and code == shortcut_layout_mode:
			return "toggle_layout_mode"
		if shortcut_undo != KEY_NONE and code == shortcut_undo:
			return "undo"
		if shortcut_redo != KEY_NONE and code == shortcut_redo:
			return "redo"
		if shortcut_export_png != KEY_NONE and code == shortcut_export_png:
			return "export_png"
		if code == KEY_A:
			return "select_all"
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
		if shortcut_prev_frame != KEY_NONE and code == shortcut_prev_frame:
			return "prev_frame"
		if shortcut_next_frame != KEY_NONE and code == shortcut_next_frame:
			return "next_frame"
		if shortcut_play != KEY_NONE and (code == shortcut_play or (shortcut_play == KEY_ENTER and code == KEY_KP_ENTER)):
			return "toggle_play"
		if shortcut_mirror != KEY_NONE and code == shortcut_mirror:
			return "toggle_mirror_x"
		if shortcut_tile_preview != KEY_NONE and code == shortcut_tile_preview:
			return "toggle_tile_preview"
		if shortcut_palette_prev != KEY_NONE and code == shortcut_palette_prev:
			return "palette_prev"
		if shortcut_palette_next != KEY_NONE and code == shortcut_palette_next:
			return "palette_next"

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

	# Esc: cancel an in-progress selection, otherwise deselect.
	if key_event.keycode == KEY_ESCAPE and (has_selection or is_selecting):
		if is_selecting:
			is_selecting = false
			lasso_points = PackedVector2Array()
			if pixel_canvas:
				pixel_canvas.queue_redraw()
		elif not is_moving_layer:
			_clear_selection()
		accept_event()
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

	# During animation playback the canvas can be zoomed/panned but not drawn on.
	if is_playing:
		return

	# While the import menu is open, the canvas only moves/resizes the imported image.
	if _handle_import_canvas_input(event, unclamped_coord, local_pos, rect_size):
		pixel_canvas.accept_event()
		return

	# Drag tool: select (lasso / rectangle / magic) and drag the selection to move it.
	if active_tool == "move":
		# Nearest pixel corner (grid line intersection) under the mouse; the lasso snaps to these.
		var corner_coord := Vector2i(
			int(round((local_pos.x / rect_size.x) * float(grid_size.x))),
			int(round((local_pos.y / rect_size.y) * float(grid_size.y)))
		)
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_on_select_tool_press(unclamped_coord, corner_coord, event.shift_pressed, event.ctrl_pressed)
			else:
				_on_select_tool_release()
		elif event is InputEventMouseMotion:
			_on_select_tool_motion(unclamped_coord, corner_coord)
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
# Drag tool = selection tool with three modes (chosen from the DragButton flyout):
#   Rectangle: drag a box        Lasso: draw a freehand outline
#   Magic:     click to select the connected area of the same colour (active layer)
# Hold Ctrl to add to the current selection. Drag inside the selection, or Shift+drag
# from anywhere, to move those pixels (offscreen parts are cropped on release). Esc deselects, Delete erases the
# selected pixels, Ctrl+A selects everything.
# ---------------------------------------------------------------------------

func _sel_index(p: Vector2i) -> int:
	return p.y * grid_size.x + p.x

func _is_selected(p: Vector2i) -> bool:
	return has_selection and _is_valid_pixel(p) and selection_mask[_sel_index(p)] == 1

func _clamp_to_canvas(p: Vector2i) -> Vector2i:
	return Vector2i(clampi(p.x, 0, grid_size.x - 1), clampi(p.y, 0, grid_size.y - 1))

func _clear_selection() -> void:
	has_selection = false
	is_selecting = false
	selection_mask = PackedByteArray()
	selection_edges = PackedVector2Array()
	selection_bounds = Rect2i()
	lasso_points = PackedVector2Array()
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _new_empty_mask() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(grid_size.x * grid_size.y)
	m.fill(0)
	return m

# Replaces (or with `additive`, adds to) the selection.
func _apply_selection_mask(new_mask: PackedByteArray, additive: bool) -> void:
	if additive and has_selection and selection_mask.size() == new_mask.size():
		for i in range(new_mask.size()):
			if selection_mask[i] == 1:
				new_mask[i] = 1
	var min_p := Vector2i(grid_size.x, grid_size.y)
	var max_p := Vector2i(-1, -1)
	for y in range(grid_size.y):
		var row: int = y * grid_size.x
		for x in range(grid_size.x):
			if new_mask[row + x] == 1:
				min_p.x = mini(min_p.x, x)
				min_p.y = mini(min_p.y, y)
				max_p.x = maxi(max_p.x, x)
				max_p.y = maxi(max_p.y, y)
	if max_p.x < 0:
		_clear_selection()
		return
	selection_mask = new_mask
	selection_bounds = Rect2i(min_p, max_p - min_p + Vector2i.ONE)
	has_selection = true
	_rebuild_selection_edges()

# Outline segments (pairs of points, in canvas pixel units) between selected and unselected pixels.
func _rebuild_selection_edges() -> void:
	var edges := PackedVector2Array()
	var b := selection_bounds
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			var p := Vector2i(x, y)
			if not _is_selected(p):
				continue
			if not _is_selected(Vector2i(x - 1, y)):
				edges.append_array([Vector2(x, y), Vector2(x, y + 1)])
			if not _is_selected(Vector2i(x + 1, y)):
				edges.append_array([Vector2(x + 1, y), Vector2(x + 1, y + 1)])
			if not _is_selected(Vector2i(x, y - 1)):
				edges.append_array([Vector2(x, y), Vector2(x + 1, y)])
			if not _is_selected(Vector2i(x, y + 1)):
				edges.append_array([Vector2(x, y + 1), Vector2(x + 1, y + 1)])
	selection_edges = edges
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _select_all() -> void:
	var m := _new_empty_mask()
	m.fill(1)
	_apply_selection_mask(m, false)

func _rect_selection_mask(a: Vector2i, b: Vector2i) -> PackedByteArray:
	var m := _new_empty_mask()
	for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
			m[y * grid_size.x + x] = 1
	return m

# Lasso points are pixel corners joined only by horizontal/vertical steps along grid lines,
# so the outline runs exactly on pixel edges. A pixel is selected if its centre is inside.
func _lasso_selection_mask(points: PackedVector2Array) -> PackedByteArray:
	var m := _new_empty_mask()
	var poly: PackedVector2Array = _lasso_closed_path(points)
	if poly.size() < 4:
		return m
	var min_v := Vector2(INF, INF)
	var max_v := Vector2(-INF, -INF)
	for v in poly:
		min_v = min_v.min(v)
		max_v = max_v.max(v)
	var x0: int = maxi(0, int(min_v.x))
	var y0: int = maxi(0, int(min_v.y))
	var x1: int = mini(grid_size.x - 1, int(max_v.x) - 1)
	var y1: int = mini(grid_size.y - 1, int(max_v.y) - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), poly):
				m[y * grid_size.x + x] = 1
	return m

# Corner-to-corner path that only moves along grid lines (a staircase for diagonal moves).
func _grid_edge_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var steps: Array[Vector2i] = _get_line_points(a, b)
	for i in range(1, steps.size()):
		var prev: Vector2i = steps[i - 1]
		var cur: Vector2i = steps[i]
		if prev.x != cur.x and prev.y != cur.y:
			out.append(Vector2i(cur.x, prev.y))  # turn the diagonal step into two edge steps
		out.append(cur)
	return out

# Adds a lasso corner, filling in the grid-edge steps from the previous corner.
func _append_lasso_corner(corner: Vector2i) -> bool:
	var pt := Vector2(corner)
	if lasso_points.is_empty():
		lasso_points.append(pt)
		return true
	var last := Vector2i(lasso_points[lasso_points.size() - 1])
	if last == corner:
		return false
	for p in _grid_edge_path(last, corner):
		lasso_points.append(Vector2(p))
	return true

# The lasso path plus the grid-edge steps that close it back to the start.
func _lasso_closed_path(points: PackedVector2Array) -> PackedVector2Array:
	var poly := PackedVector2Array(points)
	if points.size() >= 2:
		var last := Vector2i(points[points.size() - 1])
		var first := Vector2i(points[0])
		var closing: Array[Vector2i] = _grid_edge_path(last, first)
		for i in range(closing.size() - 1):  # skip the final point (== first)
			poly.append(Vector2(closing[i]))
	return poly

# Magic wand: connected (4-way) pixels of exactly the clicked colour on the active layer.
func _magic_selection_mask(start: Vector2i) -> PackedByteArray:
	var m := _new_empty_mask()
	var img: Image = _get_active_layer_image()
	if img == null or not _is_valid_pixel(start):
		return m
	var target: Color = img.get_pixel(start.x, start.y)
	var queue: Array[Vector2i] = [start]
	m[_sel_index(start)] = 1
	var head: int = 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for n in [Vector2i(cur.x + 1, cur.y), Vector2i(cur.x - 1, cur.y), Vector2i(cur.x, cur.y + 1), Vector2i(cur.x, cur.y - 1)]:
			if _is_valid_pixel(n) and m[_sel_index(n)] == 0 and _colors_match(img.get_pixel(n.x, n.y), target):
				m[_sel_index(n)] = 1
				queue.append(n)
	return m

func _on_select_tool_press(c: Vector2i, corner: Vector2i, shift: bool, ctrl: bool) -> void:
	if is_moving_layer or is_selecting:
		return
	# Move the selection: drag inside it, or hold Shift and drag from anywhere.
	# The move lasts until the mouse button is released (letting go of Shift doesn't stop it).
	if has_selection and not ctrl and (shift or _is_selected(c)):
		_begin_move_drag(c)
		return
	# Ctrl = add to the current selection.
	select_additive = ctrl
	select_moved = false
	match select_mode:
		"magic":
			if _is_valid_pixel(c):
				_apply_selection_mask(_magic_selection_mask(c), ctrl)
			elif not ctrl:
				_clear_selection()
		"lasso":
			is_selecting = true
			lasso_points = PackedVector2Array()
			_append_lasso_corner(corner)
		_:
			is_selecting = true
			select_start = _clamp_to_canvas(c)
			select_current = select_start
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _on_select_tool_motion(c: Vector2i, corner: Vector2i) -> void:
	if is_moving_layer:
		_update_move_drag(c)
		return
	if not is_selecting:
		return
	if select_mode == "lasso":
		if _append_lasso_corner(corner):
			select_moved = true
	else:
		var cur: Vector2i = _clamp_to_canvas(c)
		if cur != select_current:
			select_current = cur
			select_moved = true
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _on_select_tool_release() -> void:
	if is_moving_layer:
		_finish_move_drag()
		return
	if not is_selecting:
		return
	is_selecting = false
	if not select_moved:
		# A plain click (no drag) outside the selection deselects.
		if not select_additive:
			_clear_selection()
	elif select_mode == "lasso":
		if lasso_points.size() >= 3:
			_apply_selection_mask(_lasso_selection_mask(lasso_points), select_additive)
	else:
		_apply_selection_mask(_rect_selection_mask(select_start, select_current), select_additive)
	lasso_points = PackedVector2Array()
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _cancel_select_interaction() -> void:
	is_selecting = false
	lasso_points = PackedVector2Array()
	_finish_move_drag()

# --- Moving the selected pixels ---

func _begin_move_drag(mouse_coord: Vector2i) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null or is_moving_layer or not has_selection:
		return
	# Lift the selected pixels into a floating image; leave transparency behind.
	var b := selection_bounds
	move_float = target_img.get_region(b)
	move_base = target_img.duplicate()
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			if selection_mask[y * grid_size.x + x] == 1:
				move_base.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				move_float.set_pixel(x - b.position.x, y - b.position.y, Color(0, 0, 0, 0))
	# Ghost shown while dragging: same shape as the lifted pixels, in translucent grey.
	move_ghost = Image.create(b.size.x, b.size.y, false, Image.FORMAT_RGBA8)
	move_ghost.fill(Color(0, 0, 0, 0))
	for gy in range(b.size.y):
		for gx in range(b.size.x):
			if move_float.get_pixel(gx, gy).a > 0.0:
				move_ghost.set_pixel(gx, gy, MOVE_GHOST_COLOR)
	is_moving_layer = true
	move_start_mouse = mouse_coord
	move_offset = Vector2i.ZERO
	# The real pixels stay off the layer until release; only the grey ghost is shown.
	target_img.copy_from(move_base)
	_refresh_active_layer_texture()
	_show_move_ghost()

func _show_move_ghost() -> void:
	if preview_image == null or move_ghost == null:
		return
	preview_image.fill(Color(0, 0, 0, 0))
	_blit_clipped(preview_image, move_ghost, selection_bounds.position + move_offset)
	if preview_texture:
		preview_texture.update(preview_image)
	if pixel_canvas:
		pixel_canvas.queue_redraw()

func _update_move_drag(mouse_coord: Vector2i) -> void:
	if not is_moving_layer:
		return
	var new_offset: Vector2i = mouse_coord - move_start_mouse
	if new_offset == move_offset:
		return
	move_offset = new_offset
	_show_move_ghost()

func _finish_move_drag() -> void:
	if not is_moving_layer:
		return
	is_moving_layer = false
	var offset: Vector2i = move_offset
	move_offset = Vector2i.ZERO
	# Drop the real pixels at their new spot (offscreen parts are cropped).
	var target_img: Image = _get_active_layer_image()
	if target_img != null and move_base != null and move_float != null:
		target_img.copy_from(move_base)
		_blend_clipped(target_img, move_float, selection_bounds.position + offset)
		_refresh_active_layer_texture()
	move_float = null
	move_base = null
	move_ghost = null
	_clear_line_preview()
	if pixel_canvas:
		pixel_canvas.queue_redraw()
	if offset == Vector2i.ZERO:
		return
	# Move the selection along with the pixels (parts pushed offscreen are dropped).
	var shifted := _new_empty_mask()
	var b := selection_bounds
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			if selection_mask[y * grid_size.x + x] == 1:
				var np := Vector2i(x, y) + offset
				if _is_valid_pixel(np):
					shifted[_sel_index(np)] = 1
	_apply_selection_mask(shifted, false)
	_push_undo_snapshot()

func _delete_selected_pixels() -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null or not has_selection:
		return
	var b := selection_bounds
	for y in range(b.position.y, b.end.y):
		for x in range(b.position.x, b.end.x):
			if selection_mask[y * grid_size.x + x] == 1:
				target_img.set_pixel(x, y, Color(0, 0, 0, 0))
	_refresh_active_layer_texture()
	_push_undo_snapshot()

# Like _blit_clipped, but alpha-blends (moved pixels sit on top of what's underneath).
func _blend_clipped(dst: Image, src: Image, pos: Vector2i) -> void:
	var x0: int = maxi(0, pos.x)
	var y0: int = maxi(0, pos.y)
	var x1: int = mini(dst.get_width(), pos.x + src.get_width())
	var y1: int = mini(dst.get_height(), pos.y + src.get_height())
	if x1 <= x0 or y1 <= y0:
		return
	dst.blend_rect(src, Rect2i(x0 - pos.x, y0 - pos.y, x1 - x0, y1 - y0), Vector2i(x0, y0))

# --- Drawing the selection outline / in-progress selection ---

func _on_pixel_canvas_draw_selection() -> void:
	if pixel_canvas == null or grid_size.x <= 0 or grid_size.y <= 0:
		return
	var cell := Vector2(pixel_canvas.size.x / float(grid_size.x), pixel_canvas.size.y / float(grid_size.y))
	if has_selection and not selection_edges.is_empty():
		var off := Vector2(move_offset) if is_moving_layer else Vector2.ZERO
		var pts := PackedVector2Array()
		pts.resize(selection_edges.size())
		for i in range(selection_edges.size()):
			pts[i] = (selection_edges[i] + off) * cell
		pixel_canvas.draw_multiline(pts, SELECTION_OUTLINE_DARK, 3.0)
		pixel_canvas.draw_multiline(pts, SELECTION_OUTLINE_LIGHT, 1.0)
	if is_selecting:
		if select_mode == "lasso" and lasso_points.size() >= 2:
			var poly := PackedVector2Array()
			for v in lasso_points:
				poly.append(v * cell)
			pixel_canvas.draw_polyline(poly, SELECTION_OUTLINE_DARK, 3.0)
			pixel_canvas.draw_polyline(poly, SELECTION_OUTLINE_LIGHT, 1.0)
			# Closing edge back to the start, also along pixel edges (faint).
			var closing := PackedVector2Array([poly[poly.size() - 1]])
			for p in _grid_edge_path(Vector2i(lasso_points[lasso_points.size() - 1]), Vector2i(lasso_points[0])):
				closing.append(Vector2(p) * cell)
			if closing.size() >= 2:
				pixel_canvas.draw_polyline(closing, Color(SELECTION_OUTLINE_LIGHT, 0.5), 1.0)
		elif select_mode != "lasso":
			var a := Vector2(mini(select_start.x, select_current.x), mini(select_start.y, select_current.y))
			var b := Vector2(maxi(select_start.x, select_current.x) + 1, maxi(select_start.y, select_current.y) + 1)
			var r := Rect2(a * cell, (b - a) * cell)
			pixel_canvas.draw_rect(r, SELECTION_OUTLINE_DARK, false, 3.0)
			pixel_canvas.draw_rect(r, SELECTION_OUTLINE_LIGHT, false, 1.0)

# --- DragButton as a MenuButton (items are set up in the Inspector) ---
# The script only opens the MenuButton's list to the side and reacts to the chosen item.
# Items are matched by their text: anything containing "lasso", "rect" or "magic".

func _setup_drag_menu_button(mb: MenuButton) -> void:
	var popup: PopupMenu = mb.get_popup()
	if not popup.about_to_popup.is_connected(_on_drag_menu_about_to_popup):
		popup.about_to_popup.connect(_on_drag_menu_about_to_popup)
	if not popup.id_pressed.is_connected(_on_drag_menu_id_pressed):
		popup.id_pressed.connect(_on_drag_menu_id_pressed)
	if not popup.popup_hide.is_connected(_on_drag_menu_hidden):
		popup.popup_hide.connect(_on_drag_menu_hidden)
	# Start in Rectangle mode and show that item's icon on the button.
	select_mode = "rectangle"
	_sync_drag_menu_button()

# Puts the selected mode's item icon on the DragButton and ticks that item.
func _sync_drag_menu_button() -> void:
	var mb := drag_button as MenuButton
	if mb == null:
		return
	var popup: PopupMenu = mb.get_popup()
	for i in range(popup.item_count):
		var is_current: bool = _mode_from_item_text(popup.get_item_text(i)) == select_mode
		popup.set_item_checked(i, is_current)
		if is_current and popup.get_item_icon(i) != null:
			mb.icon = popup.get_item_icon(i)
	_update_drag_button_tooltip()

func _on_drag_menu_about_to_popup() -> void:
	var mb := drag_button as MenuButton
	if mb == null:
		return
	_set_active_tool("move", true)
	var popup: PopupMenu = mb.get_popup()
	_sync_drag_menu_button()
	# Open to the right of the button instead of below it.
	# get_screen_position() gives the right coordinates for the popup (embedded or not);
	# scale the width in case the UI is scaled.
	var screen_pos: Vector2 = mb.get_screen_position()
	var width: float = mb.size.x * mb.get_global_transform_with_canvas().get_scale().x
	popup.position = Vector2i(int(screen_pos.x + width), int(screen_pos.y))

func _on_drag_menu_id_pressed(id: int) -> void:
	var mb := drag_button as MenuButton
	if mb == null:
		return
	var popup: PopupMenu = mb.get_popup()
	var mode: String = _mode_from_item_text(popup.get_item_text(popup.get_item_index(id)))
	if mode == "":
		return
	if is_selecting:
		is_selecting = false
		lasso_points = PackedVector2Array()
	select_mode = mode
	_set_active_tool("move", true)
	_sync_drag_menu_button()  # swap the button icon to the chosen item's icon

# A MenuButton un-presses itself when its list closes; re-show it as the active tool.
func _on_drag_menu_hidden() -> void:
	if drag_button:
		drag_button.call_deferred("set_pressed_no_signal", active_tool == "move")

func _mode_from_item_text(text: String) -> String:
	var t: String = text.to_lower()
	if t.contains("lasso"):
		return "lasso"
	if t.contains("rect"):
		return "rectangle"
	if t.contains("magic"):
		return "magic"
	return ""

func _update_drag_button_tooltip() -> void:
	if drag_button:
		var idx: int = SELECT_MODES.find(select_mode)
		var suffix: String = " (click for modes)" if drag_button is MenuButton else ""
		drag_button.tooltip_text = "Select: %s%s" % [SELECT_MODE_LABELS[maxi(idx, 0)], suffix]

func _is_valid_pixel(coord: Vector2i) -> bool:
	return coord.x >= 0 and coord.y >= 0 and coord.x < grid_size.x and coord.y < grid_size.y

func _colors_match(a: Color, b: Color) -> bool:
	return a.is_equal_approx(b)

func _flood_fill(start_coord: Vector2i, bucket_color: Color) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null or not _is_valid_pixel(start_coord):
		return
	# With mirror drawing on, the mirrored spots are filled too (one undo step).
	var changed: bool = false
	for v in _mirror_variants():
		if _flood_fill_once(target_img, _mirror_point(start_coord, v), bucket_color):
			changed = true
	if changed:
		_refresh_active_layer_texture()
		_push_undo_snapshot()

func _flood_fill_once(target_img: Image, start_coord: Vector2i, bucket_color: Color) -> bool:
	if not _is_valid_pixel(start_coord):
		return false
	var target_color: Color = target_img.get_pixel(start_coord.x, start_coord.y)
	if _colors_match(target_color, bucket_color):
		return false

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

	return changed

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
	_palette_highlight_current()
	_set_active_tool("draw", true)

func _is_inside_rounded_brush(dx: int, dy: int, half_low: int, half_high: int, brush_px: int) -> bool:
	if not round_large_brushes or brush_px < 4:
		return true
	var rx: float = maxf(1.0, float(half_low + half_high) * 0.5)
	var ry: float = rx
	var cx: float = float(half_high - half_low) * 0.5
	var nx: float = (float(dx) - cx) / rx
	var ny: float = (float(dy) - cx) / ry
	var roundness: float = clampf(float(brush_px - 3) / 12.0, 0.25, 0.75)
	var box_dist: float = maxf(absf(nx), absf(ny))
	var circle_dist: float = sqrt(nx * nx + ny * ny)
	var blended: float = lerpf(box_dist, circle_dist, roundness)
	return blended <= 1.05

# flip_x / flip_y mirror the brush shape itself, so a mirrored stroke is an exact
# mirror image even with even-sized brushes.
func _stamp_to_image(target_image: Image, coord: Vector2i, color: Color, flip_x: bool = false, flip_y: bool = false) -> void:
	if target_image == null:
		return
	var stamp_size: int = maxi(1, int(round(float(brush_size))))
	var half_low: int = int(floor(float(stamp_size - 1) / 2.0))
	var half_high: int = stamp_size - 1 - half_low

	for dy in range(-half_low, half_high + 1):
		for dx in range(-half_low, half_high + 1):
			if not _is_inside_rounded_brush(dx, dy, half_low, half_high, stamp_size):
				continue
			var target := Vector2i(coord.x + (-dx if flip_x else dx), coord.y + (-dy if flip_y else dy))
			if _is_valid_pixel(target):
				target_image.set_pixel(target.x, target.y, color)

# Stamps at `coord` and at its mirror positions (when mirror drawing is on).
func _stamp_mirrored(target_image: Image, coord: Vector2i, color: Color) -> void:
	for v in _mirror_variants():
		_stamp_to_image(target_image, _mirror_point(coord, v), color, v.x == 1, v.y == 1)

func _paint_pixel(coord: Vector2i) -> void:
	var target_img: Image = _get_active_layer_image()
	if target_img == null:
		return
	_stamp_mirrored(target_img, coord, _get_paint_color())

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
		_stamp_mirrored(target_img, pt, _get_paint_color())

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
	# With mirror drawing on, the shape is also drawn at each mirror position.
	for v in _mirror_variants():
		_draw_shape_once(target_image, _mirror_point(from_coord, v), _mirror_point(to_coord, v), color, interior, interior_enabled, replace_interior, v.x == 1, v.y == 1)

func _draw_shape_once(target_image: Image, from_coord: Vector2i, to_coord: Vector2i, color: Color, interior: Color, interior_enabled: bool, replace_interior: bool, flip_x: bool, flip_y: bool) -> void:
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
			_stamp_to_image(target_image, pt, color, flip_x, flip_y)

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
	_cancel_select_interaction()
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
	_palette_highlight_current()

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
	_update_current_frame_thumb()
	_mark_dirty()
	palette_used_dirty = true

func undo() -> void:
	if is_playing or undo_stack.size() <= 1:
		return
	_cancel_select_interaction()
	_clear_selection()
	var current_snapshot: Array[Dictionary] = undo_stack.pop_back()
	redo_stack.append(current_snapshot)
	_restore_layers_snapshot(undo_stack.back())
	_update_current_frame_thumb()
	_mark_dirty()
	palette_used_dirty = true

func redo() -> void:
	if is_playing or redo_stack.is_empty():
		return
	_cancel_select_interaction()
	_clear_selection()
	var next_snapshot: Array[Dictionary] = redo_stack.pop_back()
	undo_stack.append(next_snapshot)
	_restore_layers_snapshot(next_snapshot)
	_update_current_frame_thumb()
	_mark_dirty()
	palette_used_dirty = true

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

# Makes sure `path` ends in ".<ext>". Also repairs names like "drawingpng" that a FileDialog
# produces when its filter is written without "*." (e.g. "png" instead of "*.png").
func _ensure_extension(path: String, ext: String) -> String:
	var lower: String = path.to_lower()
	if lower.ends_with("." + ext):
		return path
	if lower.ends_with(ext) and path.length() > ext.length():
		path = path.substr(0, path.length() - ext.length())
	if path.ends_with("."):
		path = path.substr(0, path.length() - 1)
	return path + "." + ext

func _save_png_to_path(path: String) -> void:
	path = _ensure_extension(path, "png")
	if export_target_mode == "layer":
		var layer_img: Image = _build_active_layer_export_image()
		if layer_img:
			_scaled_for_export(layer_img).save_png(path)
		export_target_mode = "canvas"
		return
	_composite_layers_to_image()
	if image:
		_scaled_for_export(image).save_png(path)

# Copy of `img` enlarged by png_export_scale with Nearest (no blur). Scale 1 returns `img` itself.
func _scaled_for_export(img: Image) -> Image:
	var s: int = maxi(1, png_export_scale)
	if s == 1:
		return img
	var out: Image = img.duplicate() as Image
	out.resize(img.get_width() * s, img.get_height() * s, Image.INTERPOLATE_NEAREST)
	return out

func _export_image_web(target_img: Image, filename: String) -> void:
	if target_img == null:
		return
	_download_bytes_web(_scaled_for_export(target_img).save_png_to_buffer(), filename, "image/png")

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

func _layers_to_project_entries(layer_list: Array) -> Array:
	var layer_entries: Array = []
	for layer_data in layer_list:
		var img: Image = layer_data.get("image") as Image
		if img == null:
			img = _create_blank_layer_image(grid_size)
		layer_entries.append({
			"name": String(layer_data.get("name", "Layer")),
			"visible": bool(layer_data.get("visible", true)),
			"opacity": clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0),
			"png": Marshalls.raw_to_base64(img.save_png_to_buffer())
		})
	return layer_entries

func _build_project_data() -> Dictionary:
	var frame_entries: Array = []
	if frames.is_empty():
		frame_entries.append({"active_layer": active_layer_index, "layers": _layers_to_project_entries(layers)})
	else:
		for i in range(frames.size()):
			if i == current_frame:
				frame_entries.append({"active_layer": active_layer_index, "layers": _layers_to_project_entries(layers)})
			else:
				frame_entries.append({
					"active_layer": int(frames[i].get("active_layer", 0)),
					"layers": _layers_to_project_entries(frames[i].get("layers", []))
				})
	return {
		"format": PROJECT_FORMAT_ID,
		"version": PROJECT_FORMAT_VERSION,
		"width": grid_size.x,
		"height": grid_size.y,
		"fps": playback_fps,
		"loop": playback_loop,
		"current_frame": current_frame,
		"frames": frame_entries
	}

func _build_project_text() -> String:
	return JSON.stringify(_build_project_data())

func _on_save_project_pressed() -> void:
	if is_drawing_line:
		_cancel_shape_drag()
	if OS.has_feature("web"):
		_download_bytes_web(_build_project_text().to_utf8_buffer(), "%s.%s" % [doc_title.validate_filename(), PROJECT_FILE_EXTENSION], "application/json")
		_mark_saved("")
		return
	_ensure_project_dialogs()
	project_save_dialog.popup_centered_ratio(0.6)

# Ctrl+S: save over the last .gddraw file used; the first time, ask where to save.
func _quick_save_project() -> void:
	if is_drawing_line:
		_cancel_shape_drag()
	if last_project_path != "" and not OS.has_feature("web"):
		_save_project_to_path(last_project_path)
	else:
		_on_save_project_pressed()

func _save_project_to_path(path: String) -> void:
	path = _ensure_extension(path, PROJECT_FILE_EXTENSION)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_show_info_message("Save Failed", "Could not write %s\n(error %d)" % [path, FileAccess.get_open_error()])
		return
	file.store_string(_build_project_text())
	file.close()
	_mark_saved(path)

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
	_open_project_in_tab(text, path)

func _open_project_web() -> void:
	_web_pick_file(".%s" % PROJECT_FILE_EXTENSION, _on_web_project_file_loaded, false)

func _on_web_project_file_loaded(args: Array) -> void:
	if args.is_empty():
		return
	_open_project_in_tab(String(args[0]), "")

# ---------------------------------------------------------------------------
# Web file picker
# Opens the browser's own file picker. The browser reads the chosen file and leaves it in
# window.gddrawPicked; _web_pick_poll (called from _process) collects it and calls `handler`
# with [data, file_name]. data is text, or (as_base64 = true) base64 of the raw bytes.
# Polling avoids JavaScriptBridge callbacks, which were not firing in some web builds.
# ---------------------------------------------------------------------------

var web_pick_handler: Callable = Callable()

func _web_pick_file(accept: String, handler: Callable, as_base64: bool) -> void:
	web_pick_handler = handler
	print("Godot Draw: opening browser file picker (%s)" % accept)
	JavaScriptBridge.eval("""
		(function() {
			window.gddrawPicked = null;
			let input = document.getElementById('gddraw-file-input');
			if (!input) {
				input = document.createElement('input');
				input.type = 'file';
				input.id = 'gddraw-file-input';
				input.style.position = 'fixed';
				input.style.left = '-10000px';
				input.style.opacity = '0';
				document.body.appendChild(input);
			}
			input.accept = '%s';
			input.value = '';
			const asBase64 = %s;
			input.onchange = () => {
				const f = input.files && input.files[0];
				if (!f) return;
				const reader = new FileReader();
				reader.onload = () => {
					let result = String(reader.result);
					if (asBase64) result = result.substring(result.indexOf(',') + 1);
					window.gddrawPicked = { data: result, name: f.name };
					console.log('Godot Draw: read ' + f.name + ' (' + result.length + ' chars)');
				};
				reader.onerror = () => console.error('Godot Draw: could not read ' + f.name);
				if (asBase64) reader.readAsDataURL(f); else reader.readAsText(f);
			};
			input.click();
		})();
	""" % [accept, "true" if as_base64 else "false"], true)

func _web_pick_poll() -> void:
	if not web_pick_handler.is_valid():
		return
	var picked: Variant = JavaScriptBridge.eval("window.gddrawPicked ? 1 : 0", true)
	if picked == null or int(picked) != 1:
		return
	var data: Variant = JavaScriptBridge.eval("window.gddrawPicked.data", true)
	var file_name: Variant = JavaScriptBridge.eval("window.gddrawPicked.name", true)
	JavaScriptBridge.eval("window.gddrawPicked = null;", true)
	var handler: Callable = web_pick_handler
	web_pick_handler = Callable()
	print("Godot Draw: file received from browser: %s" % str(file_name))
	handler.call([String(data) if data != null else "", String(file_name) if file_name != null else ""])

# ---------------------------------------------------------------------------
# Import PNG as a new layer
# ---------------------------------------------------------------------------

func _on_import_png_pressed() -> void:
	if OS.has_feature("web"):
		_web_pick_file(".png,image/png", _on_web_png_file_loaded, true)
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
	var layer_name: String = String(args[1]).get_basename() if args.size() > 1 else "Imported"
	_import_png_bytes_as_layer(Marshalls.base64_to_raw(String(args[0])), layer_name)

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

	var canvas_size := Vector2i(int(data.get("width", 0)), int(data.get("height", 0)))
	if canvas_size.x < 1 or canvas_size.y < 1 or canvas_size.x > PROJECT_MAX_SIZE or canvas_size.y > PROJECT_MAX_SIZE:
		_show_info_message("Open Failed", "Invalid canvas size in file.")
		return false

	# Version 2 has "frames": [{active_layer, layers}]; version 1 has one "layers" list.
	var raw_frames: Array = []
	if typeof(data.get("frames")) == TYPE_ARRAY:
		for rf in data["frames"]:
			if typeof(rf) == TYPE_DICTIONARY:
				raw_frames.append(rf)
	else:
		raw_frames.append({"active_layer": data.get("active_layer", 0), "layers": data.get("layers", [])})

	var frame_snaps: Array = []
	var frame_active: Array[int] = []
	for rf in raw_frames:
		var fsnap: Array[Dictionary] = _parse_project_layers(rf.get("layers", []), canvas_size)
		if fsnap.is_empty():
			continue
		frame_snaps.append(fsnap)
		frame_active.append(clampi(int(rf.get("active_layer", 0)), 0, fsnap.size() - 1))
	if frame_snaps.is_empty():
		_show_info_message("Open Failed", "The file contains no readable layers.")
		return false

	# Reset any in-progress interaction.
	_stop_playback()
	_cancel_import_placement()
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	is_moving_layer = false
	move_float = null
	move_base = null
	move_offset = Vector2i.ZERO
	_clear_selection()
	if is_drawing_line:
		_cancel_shape_drag()
	is_drawing = false
	is_temp_erasing = false
	last_pixel = Vector2i(-1, -1)

	# Rebuild size-dependent buffers (mirrors resize_canvas / _init_canvas).
	grid_size = canvas_size
	image = _create_blank_layer_image(grid_size)
	canvas_texture = ImageTexture.create_from_image(image)
	preview_image = _create_blank_layer_image(grid_size)
	preview_texture = ImageTexture.create_from_image(preview_image)
	if preview_canvas:
		preview_canvas.texture = preview_texture
		preview_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	# Every frame gets a fresh history holding just its loaded state.
	# (New arrays, not clear(): other open file tabs may still hold the old ones.)
	frames = []
	for i in range(frame_snaps.size()):
		var u: Array[Array] = []
		var r: Array[Array] = []
		frames.append(_make_frame_entry(frame_snaps[i], u, r, frame_active[i]))
	undo_stack = []
	redo_stack = []
	frames[0]["undo"] = undo_stack
	frames[0]["redo"] = redo_stack
	current_frame = 0
	var start_frame: int = clampi(int(data.get("current_frame", 0)), 0, frames.size() - 1)
	_load_frame(0)
	if start_frame != 0:
		_store_current_frame()
		_load_frame(start_frame)

	playback_fps = maxf(1.0, float(data.get("fps", playback_fps)))
	playback_loop = bool(data.get("loop", playback_loop))
	if fps_spinbox:
		fps_spinbox.set_value_no_signal(playback_fps)
	if loop_button:
		loop_button.set_pressed_no_signal(playback_loop)

	_update_canvas_aspect_ratio()
	_rebuild_checkerboard()
	_apply_auto_grid_scale()
	_sync_resize_inputs()
	_sync_resize_mode_option()
	_rebuild_frames_ui()
	if grid_overlay:
		grid_overlay.queue_redraw()
	return true

func _parse_project_layers(raw_layers: Variant, canvas_size: Vector2i) -> Array[Dictionary]:
	var snap: Array[Dictionary] = []
	if typeof(raw_layers) != TYPE_ARRAY:
		return snap
	for raw_entry in raw_layers:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var layer_img: Image = _create_blank_layer_image(canvas_size)
		var png_bytes: PackedByteArray = Marshalls.base64_to_raw(String(entry.get("png", "")))
		if not png_bytes.is_empty():
			var decoded := Image.new()
			if decoded.load_png_from_buffer(png_bytes) == OK:
				decoded.convert(Image.FORMAT_RGBA8)
				var copy_w: int = mini(decoded.get_width(), canvas_size.x)
				var copy_h: int = mini(decoded.get_height(), canvas_size.y)
				layer_img.blit_rect(decoded, Rect2i(0, 0, copy_w, copy_h), Vector2i.ZERO)
		snap.append({
			"name": String(entry.get("name", "Layer %d" % (snap.size() + 1))),
			"visible": bool(entry.get("visible", true)),
			"opacity": clampf(float(entry.get("opacity", 1.0)), 0.0, 1.0),
			"image": layer_img
		})
	return snap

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

# ---------------------------------------------------------------------------
# Frames (animation)
#
# The current frame's data lives in `layers`, `undo_stack`, `redo_stack` and
# `active_layer_index`, so every tool keeps working unchanged. Other frames are
# stored in `frames` as layer snapshots; switching frames swaps them in and out.
# Each frame keeps its own undo/redo history.
#
# Frames-panel nodes are found by name anywhere in the scene (all optional):
#   FramesList (any Container), AddFrameButton, DuplicateFrameButton,
#   RemoveFrameButton, MoveFrameLeftButton / MoveFrameUpButton,
#   MoveFrameRightButton / MoveFrameDownButton, PrevFrameButton, NextFrameButton,
#   PlayButton, FpsSpinBox, LoopButton / LoopCheckBox, OnionSkinButton, FrameLabel
# ---------------------------------------------------------------------------

func _find_named(names: Array[String]) -> Node:
	for n in names:
		var found: Node = find_child(n, true, false)
		if found != null:
			return found
	return null

func _bind_frames_menu() -> void:
	frames_list_container = _find_named(["FramesList", "FrameList"]) as Container
	add_frame_button = _find_named(["AddFrameButton"]) as BaseButton
	duplicate_frame_button = _find_named(["DuplicateFrameButton"]) as BaseButton
	remove_frame_button = _find_named(["RemoveFrameButton"]) as BaseButton
	move_frame_back_button = _find_named(["MoveFrameLeftButton", "MoveFrameUpButton"]) as BaseButton
	move_frame_forward_button = _find_named(["MoveFrameRightButton", "MoveFrameDownButton"]) as BaseButton
	prev_frame_button = _find_named(["PrevFrameButton", "PreviousFrameButton"]) as BaseButton
	next_frame_button = _find_named(["NextFrameButton"]) as BaseButton
	play_button = _find_named(["PlayButton"]) as BaseButton
	fps_spinbox = _find_named(["FpsSpinBox", "FPSSpinBox"]) as SpinBox
	loop_button = _find_named(["LoopButton", "LoopCheckBox"]) as BaseButton
	onion_skin_button = _find_named(["OnionSkinButton", "OnionButton"]) as BaseButton
	frame_label = _find_named(["FrameLabel"]) as Label
	if frames_list_container == null:
		push_warning("Frames: no Container named 'FramesList' found, so no frame thumbnails will show.")
	else:
		# A ScrollContainer collapses to 0 height unless it expands, which hides the thumbnails.
		var scroll := frames_list_container.get_parent() as ScrollContainer
		# Inside a ScrollContainer, a vertical list only gets the full width if it has Expand.
		if scroll != null and frames_list_container is VBoxContainer:
			frames_list_container.size_flags_horizontal |= Control.SIZE_EXPAND | Control.SIZE_FILL
		if scroll != null and scroll.custom_minimum_size.y < frame_thumb_size.y \
				and (scroll.size_flags_vertical & Control.SIZE_EXPAND) == 0:
			scroll.custom_minimum_size.y = frame_thumb_size.y + 8.0
			push_warning("Frames: '%s' had no height; set its Vertical size flags to Expand + Fill." % scroll.name)

	_connect_pressed(add_frame_button, _on_add_frame_pressed)
	_connect_pressed(duplicate_frame_button, _on_duplicate_frame_pressed)
	_connect_pressed(remove_frame_button, _on_remove_frame_pressed)
	_connect_pressed(move_frame_back_button, _move_current_frame.bind(-1))
	_connect_pressed(move_frame_forward_button, _move_current_frame.bind(1))
	_connect_pressed(prev_frame_button, _step_frame.bind(-1))
	_connect_pressed(next_frame_button, _step_frame.bind(1))
	_connect_pressed(_find_named(["SkipToStartButton", "FirstFrameButton"]) as BaseButton, _skip_to_start)
	_connect_pressed(_find_named(["SkipToEndButton", "LastFrameButton"]) as BaseButton, _skip_to_end)
	if play_button:
		play_button.toggle_mode = true
		play_button.focus_mode = Control.FOCUS_NONE
		if not play_button.toggled.is_connected(_on_play_toggled):
			play_button.toggled.connect(_on_play_toggled)
		_sync_play_button(false)
	if fps_spinbox:
		if fps_spinbox.min_value < 1.0:
			fps_spinbox.min_value = 1.0
		if fps_spinbox.max_value < 2.0:
			fps_spinbox.max_value = 60.0
		if fps_spinbox.value < 1.0:
			fps_spinbox.set_value_no_signal(float(playback_fps))
		playback_fps = fps_spinbox.value
		if not fps_spinbox.value_changed.is_connected(_on_fps_changed):
			fps_spinbox.value_changed.connect(_on_fps_changed)
	if loop_button:
		loop_button.toggle_mode = true
		playback_loop = loop_button.button_pressed
		if not loop_button.toggled.is_connected(_on_loop_toggled):
			loop_button.toggled.connect(_on_loop_toggled)
	if onion_skin_button:
		onion_skin_button.toggle_mode = true
		onion_skin_enabled = onion_skin_button.button_pressed
		if not onion_skin_button.toggled.is_connected(_on_onion_skin_toggled):
			onion_skin_button.toggled.connect(_on_onion_skin_toggled)

func _connect_pressed(btn: BaseButton, cb: Callable) -> void:
	if btn == null:
		return
	btn.focus_mode = Control.FOCUS_NONE
	if not btn.pressed.is_connected(cb):
		btn.pressed.connect(cb)

func _ensure_frame_overlays() -> void:
	if canvas_layers_root == null:
		return
	if onion_rect == null:
		onion_rect = _make_canvas_overlay("OnionSkinCanvas")
		onion_rect.modulate = onion_skin_tint
		onion_rect.visible = false
	if playback_rect == null:
		playback_rect = _make_canvas_overlay("PlaybackCanvas")
		playback_rect.visible = false

func _make_canvas_overlay(node_name: String) -> TextureRect:
	var r := TextureRect.new()
	r.name = node_name
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_layers_root.add_child(r)
	return r

# Called once from _ready (after the first undo snapshot) and after loading a v1 file.
func _init_frames() -> void:
	frames = []  # new array: other open file tabs may still hold the old one
	frames.append(_make_frame_entry([], undo_stack, redo_stack, active_layer_index))
	current_frame = 0
	_ensure_frame_overlays()
	_sync_layer_visual_order()
	_update_current_frame_thumb()
	_rebuild_frames_ui()

func _make_frame_entry(snap: Array, undo_list: Array[Array], redo_list: Array[Array], active_layer: int) -> Dictionary:
	return {
		"layers": snap,
		"undo": undo_list,
		"redo": redo_list,
		"active_layer": active_layer,
		"thumb": ImageTexture.create_from_image(_composite_snapshot(snap) if not snap.is_empty() else _create_blank_layer_image(grid_size))
	}

# Copies the live data of the current frame into `frames`.
func _store_current_frame() -> void:
	if frames.is_empty():
		return
	var f: Dictionary = frames[current_frame]
	f["layers"] = _clone_layers_snapshot()
	f["undo"] = undo_stack
	f["redo"] = redo_stack
	f["active_layer"] = active_layer_index

# Makes frame `idx` the live one (assumes the current frame was stored first).
func _load_frame(idx: int) -> void:
	current_frame = clampi(idx, 0, frames.size() - 1)
	var f: Dictionary = frames[current_frame]
	active_layer_index = int(f.get("active_layer", 0))
	var snap: Array[Dictionary] = []
	for entry in f.get("layers", []):
		snap.append(entry)
	_restore_layers_snapshot(snap)
	undo_stack = f["undo"]
	redo_stack = f["redo"]
	f["layers"] = []  # live copy is in `layers` now
	if undo_stack.is_empty():
		var was_suppressed: bool = suppress_dirty
		suppress_dirty = true  # a starting history point is not an edit
		_push_undo_snapshot()
		suppress_dirty = was_suppressed
	_update_current_frame_thumb()

func _reset_interactions_for_frame_change() -> void:
	_cancel_import_placement()
	if is_drawing_line:
		_cancel_shape_drag()
	_cancel_select_interaction()
	_clear_selection()
	is_drawing = false
	is_temp_erasing = false
	last_pixel = Vector2i(-1, -1)

func _select_frame(idx: int) -> void:
	if frames.is_empty() or idx < 0 or idx >= frames.size():
		return
	if is_playing:
		_stop_playback()
	if idx == current_frame:
		_rebuild_frames_ui()
		return
	_reset_interactions_for_frame_change()
	_store_current_frame()
	_load_frame(idx)
	_rebuild_frames_ui()

func _skip_to_start() -> void:
	_select_frame(0)

func _skip_to_end() -> void:
	_select_frame(frames.size() - 1)

func _step_frame(delta: int) -> void:
	if frames.size() <= 1:
		return
	_select_frame(posmod(current_frame + delta, frames.size()))

# New frame: same layer names/visibility/opacity as the current frame, blank pixels.
func _on_add_frame_pressed() -> void:
	var snap: Array[Dictionary] = []
	for layer_data in layers:
		snap.append({
			"name": String(layer_data.get("name", "Layer")),
			"visible": bool(layer_data.get("visible", true)),
			"opacity": clampf(float(layer_data.get("opacity", 1.0)), 0.0, 1.0),
			"image": _create_blank_layer_image(grid_size)
		})
	_insert_frame_after_current(snap)

func _on_duplicate_frame_pressed() -> void:
	_insert_frame_after_current(_clone_layers_snapshot())

func _insert_frame_after_current(snap: Array[Dictionary]) -> void:
	if is_playing:
		_stop_playback()
	_reset_interactions_for_frame_change()
	_store_current_frame()
	var u: Array[Array] = []
	var r: Array[Array] = []
	frames.insert(current_frame + 1, _make_frame_entry(snap, u, r, active_layer_index))
	_load_frame(current_frame + 1)
	_rebuild_frames_ui()
	_mark_dirty()

func _on_remove_frame_pressed() -> void:
	if frames.size() <= 1:
		return
	pending_remove_frame_index = current_frame
	_show_confirm_warning(
		"remove_frame",
		"Confirm Remove Frame",
		"Remove frame %d? This cannot be undone." % (current_frame + 1)
	)

func _perform_remove_frame(idx: int) -> void:
	if frames.size() <= 1 or idx < 0 or idx >= frames.size():
		return
	if is_playing:
		_stop_playback()
	_reset_interactions_for_frame_change()
	_mark_dirty()
	if idx != current_frame:
		_store_current_frame()
		frames.remove_at(idx)
		if idx < current_frame:
			current_frame -= 1
		_rebuild_frames_ui()
		return
	frames.remove_at(idx)
	_load_frame(mini(idx, frames.size() - 1))
	_rebuild_frames_ui()

func _move_current_frame(delta: int) -> void:
	var target: int = current_frame + delta
	if target < 0 or target >= frames.size():
		return
	if is_playing:
		_stop_playback()
	var f: Dictionary = frames[current_frame]
	frames.remove_at(current_frame)
	frames.insert(target, f)
	current_frame = target
	_rebuild_frames_ui()
	_mark_dirty()

func _update_current_frame_thumb() -> void:
	if frames.is_empty() or image == null:
		return
	var tex := frames[current_frame].get("thumb") as ImageTexture
	if tex == null:
		frames[current_frame]["thumb"] = ImageTexture.create_from_image(image)
	else:
		tex.set_image(image)

# Flattens a stored layer snapshot (index 0 = top layer) into one image.
func _composite_snapshot(snap: Array) -> Image:
	var out: Image = _create_blank_layer_image(grid_size)
	for i in range(snap.size() - 1, -1, -1):
		var entry: Dictionary = snap[i]
		if not bool(entry.get("visible", true)):
			continue
		var op: float = clampf(float(entry.get("opacity", 1.0)), 0.0, 1.0)
		var img := entry.get("image") as Image
		if op <= 0.0 or img == null or img.get_size() != grid_size:
			continue
		if not is_equal_approx(op, 1.0):
			img = img.duplicate()
			for y in range(grid_size.y):
				for x in range(grid_size.x):
					var c: Color = img.get_pixel(x, y)
					if c.a > 0.0:
						c.a *= op
						img.set_pixel(x, y, c)
		out.blend_rect(img, Rect2i(Vector2i.ZERO, grid_size), Vector2i.ZERO)
	return out

# Flattened image of any frame (the current one comes from the live composite).
func _frame_composite(idx: int) -> Image:
	if idx == current_frame:
		return image.duplicate()
	return _composite_snapshot(frames[idx].get("layers", []))

func _refresh_onion_skin() -> void:
	if onion_rect == null:
		return
	if not onion_skin_enabled or is_playing or current_frame <= 0 or frames.size() <= 1:
		onion_rect.visible = false
		return
	onion_rect.texture = ImageTexture.create_from_image(_frame_composite(current_frame - 1))
	onion_rect.modulate = onion_skin_tint
	onion_rect.visible = true

func _rebuild_frames_ui() -> void:
	if frame_label:
		frame_label.text = "Frame %d / %d" % [current_frame + 1, frames.size()]
	if remove_frame_button:
		remove_frame_button.disabled = frames.size() <= 1
	if move_frame_back_button:
		move_frame_back_button.disabled = current_frame <= 0
	if move_frame_forward_button:
		move_frame_forward_button.disabled = current_frame >= frames.size() - 1
	_refresh_onion_skin()
	if frames_list_container == null:
		return
	for child in frames_list_container.get_children():
		child.queue_free()
	frame_buttons.clear()
	for i in range(frames.size()):
		var btn := Button.new()
		btn.custom_minimum_size = frame_thumb_size
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.button_pressed = (i == current_frame)
		btn.tooltip_text = "Frame %d" % (i + 1)
		btn.pressed.connect(_select_frame.bind(i))
		frames_list_container.add_child(btn)
		frame_buttons.append(btn)

		var thumb := TextureRect.new()
		thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		thumb.offset_left = 3
		thumb.offset_top = 3
		thumb.offset_right = -3
		thumb.offset_bottom = -3
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tex := frames[i].get("thumb") as ImageTexture
		if i != current_frame and (tex == null or tex.get_size() != Vector2(grid_size)):
			tex = ImageTexture.create_from_image(_frame_composite(i))
			frames[i]["thumb"] = tex
		thumb.texture = tex
		btn.add_child(thumb)

		var num := Label.new()
		num.text = str(i + 1)
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		num.add_theme_font_size_override("font_size", 14)
		num.position = Vector2(5, 2)
		btn.add_child(num)

	if not frames_list_container.resized.is_connected(_fit_frame_thumbs):
		frames_list_container.resized.connect(_fit_frame_thumbs)
	_fit_frame_thumbs()

# Vertical list: thumbnails fill the list's width, with the canvas's aspect ratio.
# Other containers (HBox, Grid, Flow): fixed frame_thumb_size.
func _fit_frame_thumbs() -> void:
	if frames_list_container == null:
		return
	var thumb_size: Vector2 = frame_thumb_size
	if frames_list_container is VBoxContainer:
		var w: float = maxf(frame_thumb_size.x, frames_list_container.size.x)
		if frame_thumb_max_width > 0.0:
			w = minf(w, maxf(frame_thumb_max_width, frame_thumb_size.x))
		var aspect: float = float(grid_size.y) / float(maxi(1, grid_size.x))
		thumb_size = Vector2(w, roundf(w * aspect))
	for btn in frame_buttons:
		if is_instance_valid(btn) and btn.custom_minimum_size != thumb_size:
			btn.custom_minimum_size = thumb_size

# --- Playback ---

func _on_play_toggled(pressed: bool) -> void:
	if pressed:
		_start_playback()
	else:
		_stop_playback()

@export_group("Play Button")
## Icon while stopped. Leave empty to use the icon set on PlayButton in the Inspector.
@export var play_icon: Texture2D
## Icon while playing.
@export var pause_icon: Texture2D

# Shows the pressed state plus the play / pause icon and tooltip.
func _sync_play_button(playing: bool) -> void:
	if play_button == null:
		return
	play_button.set_pressed_no_signal(playing)
	var b := play_button as Button
	if b == null:
		return
	if not b.has_meta("play_icon"):
		b.set_meta("play_icon", play_icon if play_icon != null else b.icon)  # remember the original
	var stopped_icon := b.get_meta("play_icon") as Texture2D
	if pause_icon != null:
		b.icon = pause_icon if playing else stopped_icon
	b.tooltip_text = "%s (%s)" % ["Pause" if playing else "Play", _key_name(shortcut_play)]

func _toggle_playback() -> void:
	if is_playing:
		_stop_playback()
	else:
		_start_playback()

func _start_playback() -> void:
	if is_playing or frames.size() <= 1 or playback_rect == null:
		_sync_play_button(false)
		return
	_reset_interactions_for_frame_change()
	_clear_line_preview()
	playback_textures.clear()
	for i in range(frames.size()):
		playback_textures.append(ImageTexture.create_from_image(_frame_composite(i)))
	is_playing = true
	playback_index = current_frame
	playback_time = 0.0
	for entry in layers:
		var rect_node := entry.get("rect") as TextureRect
		if rect_node != null and is_instance_valid(rect_node):
			rect_node.visible = false
	if onion_rect:
		onion_rect.visible = false
	playback_rect.texture = playback_textures[playback_index]
	playback_rect.visible = true
	_show_playback_index()
	_sync_play_button(true)

func _stop_playback() -> void:
	if not is_playing:
		_sync_play_button(false)
		return
	is_playing = false
	playback_textures.clear()
	if playback_rect:
		playback_rect.visible = false
		playback_rect.texture = null
	_sync_layer_visual_order()  # shows the layer rects again
	_sync_play_button(false)
	_rebuild_frames_ui()

func _process(delta: float) -> void:
	_palette_process(delta)
	_sync_button_copies()
	if OS.has_feature("web"):
		_web_pick_poll()
	if not is_playing:
		return
	playback_time += delta
	var frame_time: float = 1.0 / maxf(1.0, playback_fps)
	while playback_time >= frame_time:
		playback_time -= frame_time
		var next_idx: int = playback_index + 1
		if next_idx >= playback_textures.size():
			if not playback_loop:
				_stop_playback()
				return
			next_idx = 0
		playback_index = next_idx
	playback_rect.texture = playback_textures[playback_index]
	_show_playback_index()

func _show_playback_index() -> void:
	if frame_label:
		frame_label.text = "Frame %d / %d" % [playback_index + 1, frames.size()]
	for i in range(frame_buttons.size()):
		frame_buttons[i].set_pressed_no_signal(i == playback_index)

func _on_fps_changed(value: float) -> void:
	playback_fps = maxf(1.0, value)

func _on_loop_toggled(pressed: bool) -> void:
	playback_loop = pressed

func _on_onion_skin_toggled(pressed: bool) -> void:
	onion_skin_enabled = pressed
	_refresh_onion_skin()

# --- Canvas resize: frames other than the current one ---

func _resize_stored_frames(src_rect: Rect2i, dst_pos: Vector2i) -> void:
	for i in range(frames.size()):
		if i == current_frame:
			continue
		var f: Dictionary = frames[i]
		var snap: Array = f.get("layers", [])
		for entry in snap:
			var old_img := entry.get("image") as Image
			var new_img: Image = _create_blank_layer_image(grid_size)
			if old_img != null and src_rect.size.x > 0 and src_rect.size.y > 0:
				new_img.blit_rect(old_img, src_rect, dst_pos)
			entry["image"] = new_img
		# Old history no longer matches the canvas size.
		var u: Array[Array] = []
		var r: Array[Array] = []
		var base: Array[Dictionary] = []
		for entry in snap:
			var e: Dictionary = entry.duplicate()
			e["image"] = (entry["image"] as Image).duplicate()
			base.append(e)
		u.append(base)
		f["undo"] = u
		f["redo"] = r
		f["thumb"] = ImageTexture.create_from_image(_composite_snapshot(snap))

# ---------------------------------------------------------------------------
# Animated GIF export
#
# Scene nodes (found by name, all optional):
#   ExportGifButton  - starts the export
#   SaveGifDialog    - FileDialog used on desktop (created in code if missing)
#   GifScaleSpinBox  - pixel scale for the GIF (otherwise gif_export_scale is used)
#
# Uses the frames' FPS and Loop settings. Pixels with alpha < 50% become transparent;
# GIF has no partial transparency. Up to 255 colours; more are reduced automatically.
# ---------------------------------------------------------------------------

func _bind_gif_export() -> void:
	export_gif_button = _find_named(["ExportGifButton", "ExportGIFButton"]) as BaseButton
	gif_scale_spinbox = _find_named(["GifScaleSpinBox", "GIFScaleSpinBox"]) as SpinBox
	_connect_pressed(export_gif_button, _on_export_gif_pressed)
	if gif_scale_spinbox:
		if gif_scale_spinbox.min_value < 1.0:
			gif_scale_spinbox.min_value = 1.0
		if gif_scale_spinbox.value < 1.0:
			gif_scale_spinbox.set_value_no_signal(float(gif_export_scale))

func _on_export_gif_pressed() -> void:
	if is_drawing_line:
		_cancel_shape_drag()
	if is_playing:
		_stop_playback()
	if OS.has_feature("web"):
		var bytes: PackedByteArray = _build_gif_bytes()
		if not bytes.is_empty():
			_download_bytes_web(bytes, "animation.gif", "image/gif")
		return
	if gif_save_dialog == null:
		gif_save_dialog = _find_or_create_file_dialog(["SaveGifDialog", "SaveGIFDialog", "ExportGifDialog"], "SaveGifDialog")
		gif_save_dialog.title = "Export GIF"
		gif_save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		gif_save_dialog.access = FileDialog.ACCESS_FILESYSTEM
		gif_save_dialog.filters = PackedStringArray(["*.gif ; GIF Animation"])
		gif_save_dialog.current_file = "animation.gif"
		_connect_dialog_only_to(gif_save_dialog, _save_gif_to_path)
	gif_save_dialog.popup_centered_ratio(0.6)

func _save_gif_to_path(path: String) -> void:
	path = _ensure_extension(path, "gif")
	var bytes: PackedByteArray = _build_gif_bytes()
	if bytes.is_empty():
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_show_info_message("Export Failed", "Could not write %s" % path)
		return
	f.store_buffer(bytes)
	f.close()

func _gif_scale() -> int:
	if gif_scale_spinbox:
		return maxi(1, int(gif_scale_spinbox.value))
	return maxi(1, gif_export_scale)

func _build_gif_bytes() -> PackedByteArray:
	# Flattened frames (the live frame comes from the current composite).
	_composite_layers_to_image()
	var frame_images: Array[Image] = []
	var count: int = maxi(1, frames.size())
	for i in range(count):
		var img: Image = image.duplicate() if frames.is_empty() else _frame_composite(i)
		img.convert(Image.FORMAT_RGBA8)
		frame_images.append(img)
	var px_scale: int = _gif_scale()
	var w: int = grid_size.x * px_scale
	var h: int = grid_size.y * px_scale
	if w > 65535 or h > 65535:
		_show_info_message("Export Failed", "GIF is too large; lower the scale.")
		return PackedByteArray()

	# Palette: index 0 = transparent, then up to 255 colours. If there are more,
	# drop low colour bits until they fit.
	var mask: int = 0xFF
	var palette: Array[int] = []
	var lookup: Dictionary = {}
	while true:
		palette.clear()
		lookup.clear()
		var ok: bool = true
		for img in frame_images:
			var data: PackedByteArray = img.get_data()
			for p in range(0, data.size(), 4):
				if data[p + 3] < 128:
					continue
				var key: int = ((data[p] & mask) << 16) | ((data[p + 1] & mask) << 8) | (data[p + 2] & mask)
				if not lookup.has(key):
					if palette.size() >= 255:
						ok = false
						break
					lookup[key] = palette.size() + 1
					palette.append(key)
			if not ok:
				break
		if ok:
			break
		mask = (mask << 1) & 0xFF

	var table_bits: int = 1
	while (1 << table_bits) < palette.size() + 1:
		table_bits += 1
	var table_len: int = 1 << table_bits
	var half_step: int = ((~mask) & 0xFF) >> 1  # centre of each reduced colour bucket

	var out := PackedByteArray()
	out.append_array("GIF89a".to_ascii_buffer())
	_gif_u16(out, w)
	_gif_u16(out, h)
	out.append(0xF0 | (table_bits - 1))  # global colour table, 8-bit colour resolution
	out.append(0)  # background colour index
	out.append(0)  # pixel aspect ratio
	for i in range(table_len):
		var c: int = palette[i - 1] if i >= 1 and i <= palette.size() else 0
		out.append(mini(255, ((c >> 16) & 0xFF) + (half_step if mask != 0xFF else 0)))
		out.append(mini(255, ((c >> 8) & 0xFF) + (half_step if mask != 0xFF else 0)))
		out.append(mini(255, (c & 0xFF) + (half_step if mask != 0xFF else 0)))

	if playback_loop:
		# NETSCAPE2.0 extension: loop forever.
		out.append_array(PackedByteArray([0x21, 0xFF, 0x0B]))
		out.append_array("NETSCAPE2.0".to_ascii_buffer())
		out.append_array(PackedByteArray([0x03, 0x01, 0x00, 0x00, 0x00]))

	var delay_cs: int = maxi(2, int(round(100.0 / maxf(1.0, playback_fps))))
	var min_code_size: int = maxi(2, table_bits)
	for img in frame_images:
		# Graphic control: clear to transparent before the next frame, index 0 transparent.
		out.append_array(PackedByteArray([0x21, 0xF9, 0x04, 0x09]))
		_gif_u16(out, delay_cs)
		out.append(0)  # transparent colour index
		out.append(0)
		# Image descriptor: full canvas, no local colour table.
		out.append(0x2C)
		_gif_u16(out, 0)
		_gif_u16(out, 0)
		_gif_u16(out, w)
		_gif_u16(out, h)
		out.append(0)
		out.append(min_code_size)
		var indices: PackedByteArray = _gif_indices(img, lookup, mask, px_scale)
		var lzw: PackedByteArray = _gif_lzw(indices, min_code_size)
		for start in range(0, lzw.size(), 255):
			var n: int = mini(255, lzw.size() - start)
			out.append(n)
			out.append_array(lzw.slice(start, start + n))
		out.append(0)
	out.append(0x3B)
	return out

func _gif_u16(out: PackedByteArray, v: int) -> void:
	out.append(v & 0xFF)
	out.append((v >> 8) & 0xFF)

# Palette index per output pixel (scaled up by `px_scale`, nearest neighbour).
func _gif_indices(img: Image, lookup: Dictionary, mask: int, px_scale: int) -> PackedByteArray:
	var sw: int = img.get_width()
	var sh: int = img.get_height()
	var data: PackedByteArray = img.get_data()
	var row := PackedByteArray()
	row.resize(sw * px_scale)
	var out := PackedByteArray()
	for y in range(sh):
		for x in range(sw):
			var p: int = (y * sw + x) * 4
			var idx: int = 0
			if data[p + 3] >= 128:
				idx = int(lookup.get(((data[p] & mask) << 16) | ((data[p + 1] & mask) << 8) | (data[p + 2] & mask), 0))
			for s in range(px_scale):
				row[x * px_scale + s] = idx
		for s in range(px_scale):
			out.append_array(row)
	return out

# GIF variable-length LZW, bits packed least-significant first.
func _gif_lzw(indices: PackedByteArray, min_code_size: int) -> PackedByteArray:
	var out := PackedByteArray()
	var clear_code: int = 1 << min_code_size
	var eoi_code: int = clear_code + 1
	var next_code: int = eoi_code + 1
	var code_size: int = min_code_size + 1
	var table: Dictionary = {}
	var bit_buf: int = 0
	var bit_count: int = 0

	# emit clear
	bit_buf |= clear_code << bit_count
	bit_count += code_size
	while bit_count >= 8:
		out.append(bit_buf & 0xFF)
		bit_buf >>= 8
		bit_count -= 8

	if indices.is_empty():
		indices = PackedByteArray([0])
	var prefix: int = indices[0]
	for i in range(1, indices.size()):
		var k: int = indices[i]
		var key: int = (prefix << 8) | k
		if table.has(key):
			prefix = table[key]
			continue
		bit_buf |= prefix << bit_count
		bit_count += code_size
		while bit_count >= 8:
			out.append(bit_buf & 0xFF)
			bit_buf >>= 8
			bit_count -= 8
		if next_code == 4096:
			bit_buf |= clear_code << bit_count
			bit_count += code_size
			while bit_count >= 8:
				out.append(bit_buf & 0xFF)
				bit_buf >>= 8
				bit_count -= 8
			table.clear()
			next_code = eoi_code + 1
			code_size = min_code_size + 1
		else:
			if next_code >= (1 << code_size):
				code_size += 1
			table[key] = next_code
			next_code += 1
		prefix = k

	bit_buf |= prefix << bit_count
	bit_count += code_size
	while bit_count >= 8:
		out.append(bit_buf & 0xFF)
		bit_buf >>= 8
		bit_count -= 8
	bit_buf |= eoi_code << bit_count
	bit_count += code_size
	while bit_count > 0:
		out.append(bit_buf & 0xFF)
		bit_buf >>= 8
		bit_count -= 8
	return out

# ---------------------------------------------------------------------------
# Hover tooltips
#
# Any button whose Tooltip Text is empty in the Inspector gets one made from its
# name ("AddFrameButton" -> "Add Frame") plus its shortcut key, e.g. "Draw (B)".
# Text typed into Tooltip Text in the Inspector is always kept as-is.
# ---------------------------------------------------------------------------

func _setup_auto_tooltips() -> void:
	var shortcuts: Dictionary = {
		draw_button: _key_name(shortcut_draw),
		eraser_button: _key_name(shortcut_eraser),
		eyedropper_button: _key_name(shortcut_eyedropper),
		line_button: _key_name(shortcut_line),
		rectangle_button: _key_name(shortcut_rectangle),
		circle_button: _key_name(shortcut_circle),
		drag_button: _key_name(shortcut_drag),
		paint_button: _key_name(shortcut_fill),
		grid_toggle: _key_name(shortcut_toggle_grid),
		undo_button: "Ctrl+" + _key_name(shortcut_undo),
		redo_button: "Ctrl+" + _key_name(shortcut_redo),
		save_project_button: "Ctrl+" + _key_name(shortcut_save_project),
		export_button: "Ctrl+" + _key_name(shortcut_export_png),
		recenter_view_button: _key_name(shortcut_reset_view),
		prev_frame_button: _key_name(shortcut_prev_frame),
		next_frame_button: _key_name(shortcut_next_frame),
		play_button: _key_name(shortcut_play),
	}
	for node in find_children("*", "BaseButton", true, false):
		var btn := node as BaseButton
		# Skip ones with Inspector text, and code-made rows (auto names like "@Button@12").
		# ...and default names like "CheckButton2", which say nothing useful.
		if btn.tooltip_text.strip_edges() != "" or String(btn.name).begins_with("@") \
				or String(btn.name).begins_with(btn.get_class()):
			continue
		var label: String = _tooltip_from_name(String(btn.name))
		if label.is_empty():
			continue
		var key_text: String = String(shortcuts.get(btn, ""))
		if key_text != "" and not key_text.ends_with("+"):
			label += " (%s)" % key_text
		btn.tooltip_text = label

func _key_name(k: Key) -> String:
	return "" if k == KEY_NONE else OS.get_keycode_string(k)

# "AddFrameButton" -> "Add Frame", "ExportGIFButton" -> "Export GIF", "Prevous Frame" -> "Prevous Frame"
func _tooltip_from_name(node_name: String) -> String:
	var base: String = node_name
	for suffix in ["Button", "CheckBox", "Toggle", "Btn"]:
		if base.ends_with(suffix) and base.length() > suffix.length():
			base = base.substr(0, base.length() - suffix.length())
			break
	var words: String = ""
	for i in range(base.length()):
		var ch: String = base[i]
		var is_upper: bool = ch != ch.to_lower()
		var prev_lower: bool = i > 0 and base[i - 1] == base[i - 1].to_lower() and base[i - 1] != " "
		var next_lower: bool = i + 1 < base.length() and base[i + 1] != base[i + 1].to_upper()
		var prev_upper: bool = i > 0 and base[i - 1] != base[i - 1].to_lower()
		if i > 0 and is_upper and (prev_lower or (prev_upper and next_lower)):
			words += " "
		words += ch
	return words.strip_edges()

# ---------------------------------------------------------------------------
# File tabs (several drawings open at once)
#
# Scene nodes (found by name, all optional):
#   FileTabs       - a TabBar. Set "Tab Close Display Policy" in the Inspector to show x buttons.
#   NewFileButton  - opens a new blank drawing in a new tab
#
# The open drawing's data is live in the normal variables (frames, layers, grid_size...).
# Other tabs are stored in `documents`; switching tabs swaps them in and out.
# Opening a .gddraw file opens it in a new tab (or reuses an empty, untouched tab).
# ---------------------------------------------------------------------------

func _bind_file_tabs() -> void:
	file_tabs = _find_named(["FileTabs", "FileTabBar"]) as TabBar
	new_file_button = _find_named(["NewFileButton"]) as BaseButton
	_connect_pressed(new_file_button, _on_new_file_pressed)
	new_file_size = grid_size
	documents = [{}]  # slot for the drawing that is open right now
	current_doc = 0
	untitled_counter = 1
	doc_title = "Untitled 1"
	doc_dirty = false
	if file_tabs:
		if not file_tabs.tab_changed.is_connected(_on_file_tab_changed):
			file_tabs.tab_changed.connect(_on_file_tab_changed)
		if not file_tabs.tab_close_pressed.is_connected(_on_file_tab_close_pressed):
			file_tabs.tab_close_pressed.connect(_on_file_tab_close_pressed)
	_rebuild_file_tabs()

func _mark_dirty() -> void:
	if suppress_dirty or doc_dirty:
		return
	doc_dirty = true
	_update_current_tab_title()

func _mark_saved(path: String) -> void:
	if path != "":
		last_project_path = path
		doc_title = path.get_file().get_basename()
	doc_dirty = false
	_update_current_tab_title()

func _tab_title(title: String, dirty: bool) -> String:
	return title + (" *" if dirty else "")

func _update_current_tab_title() -> void:
	_sync_web_unsaved_flag()
	if file_tabs and current_doc < file_tabs.tab_count:
		file_tabs.set_tab_title(current_doc, _tab_title(doc_title, doc_dirty))
		file_tabs.set_tab_tooltip(current_doc, last_project_path if last_project_path != "" else doc_title)

func _rebuild_file_tabs() -> void:
	if file_tabs == null:
		return
	updating_tabs = true
	file_tabs.clear_tabs()
	for i in range(documents.size()):
		if i == current_doc:
			file_tabs.add_tab(_tab_title(doc_title, doc_dirty))
		else:
			var d: Dictionary = documents[i]
			file_tabs.add_tab(_tab_title(String(d.get("title", "Untitled")), bool(d.get("dirty", false))))
			file_tabs.set_tab_tooltip(i, String(d.get("path", "")))
	if file_tabs.tab_count > 0:
		file_tabs.current_tab = current_doc
	_update_current_tab_title()
	updating_tabs = false

func _on_file_tab_changed(idx: int) -> void:
	if updating_tabs or idx == current_doc:
		return
	_switch_document(idx)

# Saves the live drawing into documents[current_doc].
func _store_current_document() -> void:
	_store_current_frame()
	documents[current_doc] = {
		"frames": frames,
		"current_frame": current_frame,
		"size": grid_size,
		"fps": playback_fps,
		"loop": playback_loop,
		"path": last_project_path,
		"title": doc_title,
		"dirty": doc_dirty,
		"zoom": view_zoom,
		"pan": view_pan,
	}

# Makes documents[idx] the live drawing (the current one must be stored first).
func _load_document(idx: int) -> void:
	current_doc = idx
	var d: Dictionary = documents[idx]
	grid_size = d["size"]
	playback_fps = float(d.get("fps", 12.0))
	playback_loop = bool(d.get("loop", true))
	last_project_path = String(d.get("path", ""))
	doc_title = String(d.get("title", "Untitled"))
	doc_dirty = bool(d.get("dirty", false))
	view_zoom = float(d.get("zoom", 1.0))
	view_pan = d.get("pan", Vector2.ZERO)
	_rebuild_size_buffers()
	frames = d["frames"]
	current_frame = clampi(int(d.get("current_frame", 0)), 0, frames.size() - 1)
	documents[idx] = {}  # live copy is in the normal variables now
	suppress_dirty = true
	_load_frame(current_frame)
	suppress_dirty = false
	_after_canvas_changed()
	palette_used_dirty = true

func _switch_document(idx: int) -> void:
	if idx < 0 or idx >= documents.size() or idx == current_doc:
		return
	_stop_playback()
	_reset_interactions_for_frame_change()
	_store_current_document()
	_load_document(idx)
	_rebuild_file_tabs()

# Size-dependent buffers for the live drawing (after grid_size changes).
func _rebuild_size_buffers() -> void:
	image = _create_blank_layer_image(grid_size)
	canvas_texture = ImageTexture.create_from_image(image)
	preview_image = _create_blank_layer_image(grid_size)
	preview_texture = ImageTexture.create_from_image(preview_image)
	if preview_canvas:
		preview_canvas.texture = preview_texture
		preview_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _after_canvas_changed() -> void:
	if fps_spinbox:
		fps_spinbox.set_value_no_signal(playback_fps)
	if loop_button:
		loop_button.set_pressed_no_signal(playback_loop)
	_update_canvas_aspect_ratio()
	_rebuild_checkerboard()
	_apply_auto_grid_scale()
	_sync_resize_inputs()
	_sync_resize_mode_option()
	_rebuild_frames_ui()
	if grid_overlay:
		grid_overlay.queue_redraw()
	if pixel_canvas:
		pixel_canvas.queue_redraw()

# Adds an empty slot after the live drawing's tab and makes it current. The caller fills it.
func _open_new_document_slot() -> int:
	_stop_playback()
	_reset_interactions_for_frame_change()
	_store_current_document()
	documents.append({})
	current_doc = documents.size() - 1
	return current_doc

func _on_new_file_pressed() -> void:
	_open_new_document_slot()
	_replace_current_with_blank()

# A tab that was never edited or saved can be replaced when opening a file.
func _current_document_is_blank() -> bool:
	return not doc_dirty and last_project_path == "" and frames.size() <= 1 and undo_stack.size() <= 1

func _open_project_in_tab(text: String, path: String) -> void:
	var reuse: bool = _current_document_is_blank()
	var previous: int = current_doc
	if not reuse:
		_open_new_document_slot()
	suppress_dirty = true
	var ok: bool = _load_project_from_text(text)
	suppress_dirty = false
	if not ok:
		if not reuse:
			# Nothing was changed by the failed load; go back to the previous tab.
			documents.remove_at(current_doc)
			current_doc = previous
			_load_document(previous)
			_rebuild_file_tabs()
		return
	last_project_path = path
	if path != "":
		doc_title = path.get_file().get_basename()
	else:
		untitled_counter += 1
		doc_title = "Opened %d" % untitled_counter
	doc_dirty = false
	_rebuild_file_tabs()

func _on_file_tab_close_pressed(idx: int) -> void:
	var dirty: bool = doc_dirty if idx == current_doc else bool(documents[idx].get("dirty", false))
	if dirty:
		pending_close_doc_index = idx
		var title: String = doc_title if idx == current_doc else String(documents[idx].get("title", "Untitled"))
		_show_confirm_warning("close_doc", "Close Drawing", "\"%s\" has unsaved changes. Close it anyway?" % title)
		return
	_close_document(idx)

func _close_document(idx: int) -> void:
	if idx < 0 or idx >= documents.size():
		return
	if documents.size() == 1:
		# Closing the last tab leaves one fresh blank drawing.
		_stop_playback()
		_reset_interactions_for_frame_change()
		_replace_current_with_blank()
		return
	if idx != current_doc:
		documents.remove_at(idx)
		if idx < current_doc:
			current_doc -= 1
		_rebuild_file_tabs()
		return
	_stop_playback()
	_reset_interactions_for_frame_change()
	documents.remove_at(idx)
	_load_document(mini(idx, documents.size() - 1))
	_rebuild_file_tabs()

func _replace_current_with_blank() -> void:
	untitled_counter += 1
	grid_size = new_file_size
	last_project_path = ""
	doc_title = "Untitled %d" % untitled_counter
	doc_dirty = false
	view_zoom = 1.0
	view_pan = Vector2.ZERO
	_rebuild_size_buffers()
	active_layer_index = 0
	var empty: Array[Dictionary] = []
	_restore_layers_snapshot(empty)
	undo_stack = []
	redo_stack = []
	suppress_dirty = true
	_push_undo_snapshot()
	_init_frames()
	suppress_dirty = false
	_after_canvas_changed()
	palette_used_dirty = true
	_rebuild_file_tabs()

# ---------------------------------------------------------------------------
# Options menu (Ctrl+O)
#
# Shows/hides the node named "OptionsMenu". It can be a window type
# (PopupPanel, Window, AcceptDialog...) or any Control such as a Panel.
# ---------------------------------------------------------------------------

# Called from _ready: hooks up the window's X button, Ctrl+O inside the window,
# and the "Show ..." checkboxes inside it.
func _bind_options_menu() -> void:
	options_menu = _find_named(["OptionsMenu"])
	if options_menu == null:
		push_warning("Options menu: no node named 'OptionsMenu' found.")
		return
	print("Options menu: found %s" % options_menu.name)
	# A button in the scene that opens/closes the menu, like Ctrl+O.
	settings_button = _find_named(["SettingsButton", "OptionsButton", "OptionsMenuButton"]) as BaseButton
	_connect_pressed(settings_button, _toggle_options_menu)
	if settings_button and settings_button.tooltip_text.strip_edges() == "":
		settings_button.tooltip_text = "Settings (Ctrl+%s)" % _key_name(shortcut_options_menu)
	if options_menu is Window:
		var win := options_menu as Window
		# A plain Window only *asks* to close when X is clicked; we have to hide it.
		if not win.close_requested.is_connected(win.hide):
			win.close_requested.connect(win.hide)
		# While a window is open it gets the key presses, so it listens for Ctrl+O itself.
		if not win.window_input.is_connected(_on_options_window_input):
			win.window_input.connect(_on_options_window_input)
	# Each toggle button inside the menu shows/hides the panel it names, e.g.
	# "Show Layers Menu" -> LayersMenu, "Show Tools Menu" -> Tools.
	for node in options_menu.find_children("*", "BaseButton", true, false):
		var btn := node as BaseButton
		if btn is ColorPickerButton:
			_bind_panel_color_picker(btn as ColorPickerButton)
			continue
		if not (btn is CheckBox or btn is CheckButton or btn.toggle_mode):
			continue
		var target: CanvasItem = _find_panel_for_toggle(btn)
		if target == null:
			push_warning("Options menu: '%s' doesn't match any panel name." % btn.name)
			continue
		btn.toggle_mode = true
		panel_toggle_buttons[target] = btn  # so layout mode's "Hide" can untick it
		var cb := _on_panel_visibility_toggled.bind(target)
		if not btn.toggled.is_connected(cb):
			btn.toggled.connect(cb)
		target.visible = btn.button_pressed  # start in the state the checkbox shows

# A ColorPickerButton named "<Panel>ColorPicker" (e.g. "LayersMenuColorPicker") sets the
# background colour of that panel's "panel" style. Spaces and capitals are ignored.
func _bind_panel_color_picker(picker: ColorPickerButton) -> void:
	var s: String = String(picker.name).replace(" ", "").to_lower()
	for suffix in ["colorpickerbutton", "colorpicker", "colourpicker", "picker", "color", "colour"]:
		if s.ends_with(suffix) and s.length() > suffix.length():
			s = s.substr(0, s.length() - suffix.length())
			break
	# Try the name as written, then with "Menu"/"Panel" dropped or added:
	# "LeftSideMenu" -> LeftSide, "Layers" -> LayersMenu.
	var candidates: Array[String] = [s]
	for suffix in ["menu", "panel"]:
		if s.ends_with(suffix) and s.length() > suffix.length():
			candidates.append(s.substr(0, s.length() - suffix.length()))
	candidates.append(s + "menu")
	var target: Control = null
	var all_controls: Array[Node] = find_children("*", "Control", true, false)
	for want in candidates:
		for node in all_controls:
			if node == options_menu or options_menu.is_ancestor_of(node):
				continue
			if String(node.name).replace(" ", "").to_lower() == want:
				target = node as Control
				break
		if target != null:
			break
	if target == null:
		push_warning("Options menu: colour picker '%s' doesn't match any panel name." % picker.name)
		return
	var style := target.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		picker.color = style.bg_color  # picker starts at the panel's current colour
	print("Options menu: %s -> %s (%s)" % [picker.name, target.name, target.get_class()])
	var cb := _set_panel_bg_color.bind(target)
	if not picker.color_changed.is_connected(cb):
		picker.color_changed.connect(cb)

func _set_panel_bg_color(color: Color, target: Control) -> void:
	if not is_instance_valid(target):
		return
	var style := target.get_theme_stylebox("panel") as StyleBoxFlat
	if not target.has_meta("own_panel_style"):
		# Give this panel its own copy, so panels sharing the style keep their colour.
		style = style.duplicate() as StyleBoxFlat if style != null else StyleBoxFlat.new()
		target.add_theme_stylebox_override("panel", style)
		target.set_meta("own_panel_style", true)
	style.bg_color = color

func _on_panel_visibility_toggled(shown: bool, target: CanvasItem) -> void:
	if is_instance_valid(target):
		target.visible = shown

# Works out the panel from the button's name, then its text:
# "ShowLayersMenuCheck" / "Show Layers Menu" -> tries "layersmenu", then "layers".
# Spaces and capitals are ignored. Nodes inside the options menu are never matched.
func _find_panel_for_toggle(btn: BaseButton) -> CanvasItem:
	var candidates: Array[String] = []
	var sources: Array[String] = [String(btn.name)]
	if btn is Button:
		sources.append((btn as Button).text)
	for src in sources:
		var s: String = src.replace(" ", "").to_lower()
		for suffix in ["checkbox", "checkbutton", "check", "toggle", "button"]:
			if s.ends_with(suffix) and s.length() > suffix.length():
				s = s.substr(0, s.length() - suffix.length())
				break
		if s.begins_with("show") and s.length() > 4:
			s = s.substr(4)
		if s != "" and not candidates.has(s):
			candidates.append(s)
		for suffix in ["menu", "panel"]:
			if s.ends_with(suffix) and s.length() > suffix.length():
				var shorter: String = s.substr(0, s.length() - suffix.length())
				if not candidates.has(shorter):
					candidates.append(shorter)
	var all_nodes: Array[Node] = find_children("*", "CanvasItem", true, false)
	for want in candidates:
		for node in all_nodes:
			if node == options_menu or options_menu.is_ancestor_of(node):
				continue
			if String(node.name).replace(" ", "").to_lower() == want:
				return node as CanvasItem
	return null

func _toggle_options_menu() -> void:
	if options_menu == null or not is_instance_valid(options_menu):
		_bind_options_menu()
		if options_menu == null:
			push_warning("Ctrl+O: no node named 'OptionsMenu' found.")
			return
	if options_menu is Window:
		var win := options_menu as Window
		if win.visible:
			win.hide()
		else:
			win.popup_centered()
	elif options_menu is CanvasItem:
		var ci := options_menu as CanvasItem
		ci.visible = not ci.visible

func _on_options_window_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.ctrl_pressed and not k.shift_pressed and not k.alt_pressed and k.keycode == shortcut_options_menu:
		(options_menu as Window).hide()
		(options_menu as Window).set_input_as_handled()

# ---------------------------------------------------------------------------
# Colour palette panel
#   Scene nodes (found by name):
#     PaletteMenu          the panel (Options "Show Palette Menu" / colour picker work with it)
#     PaletteTabs          TabBar
#     ImportPaletteButton  Button
#     PaletteGrid          GridContainer, ideally inside a ScrollContainer
#     NewPaletteButton     Button: adds an empty custom palette tab
#     PaletteEditRow       HBoxContainer, shown only on custom tabs, holding:
#       PaletteColorPicker   ColorPickerButton (its popup is made compact)
#       AddColorButton       Button: adds the picker's colour to the palette
#       RemoveColorButton    Button: removes the selected swatch
#   Tabs: Basic, In Drawing (every colour used in this file, most used first),
#   then imported (.gpl, .hex, .pal, .txt, .png) and custom palettes. Those are
#   remembered between launches and can be closed with the tab's X.
#   Left-click a swatch: drawing colour (and selects it).  Right-click: fill colour.
# ---------------------------------------------------------------------------

const PALETTE_SAVE_PATH := "user://palettes.cfg"
const PALETTE_TAB_BASIC := 0
const PALETTE_TAB_USED := 1
const PALETTE_FIXED_TABS := 2
const PALETTE_MAX_COLORS := 256
const PALETTE_BASIC_HEX: Array[String] = [
	"000000", "222034", "45283c", "663931", "8f563b", "df7126", "d9a066", "eec39a",
	"fbf236", "99e550", "6abe30", "37946e", "4b692f", "524b24", "323c39", "3f3f74",
	"306082", "5b6ee1", "639bff", "5fcde4", "cbdbfc", "ffffff", "9badb7", "847e87",
	"696a6a", "595652", "76428a", "ac3232", "d95763", "d77bba", "8f974a", "8a6f30",
	"ff0000", "ff8000", "ffff00", "00ff00", "00ffff", "0000ff", "8000ff", "ff00ff",
]

@export_group("Palette")
@export var palette_swatch_size: int = 20
@export var palette_compact_picker: bool = true
@export var palette_picker_size: int = 128  # side of the compact picker's colour square, in px

var palette_new_button: BaseButton
var palette_edit_row: Control
var palette_edit_picker: ColorPickerButton
var palette_add_color_button: BaseButton
var palette_remove_color_button: BaseButton
var palette_selected_index: int = -1
var palette_dropdown: OptionButton
var palette_delete_button: BaseButton
var palette_menu: Control
var palette_tabs: TabBar
var palette_grid: GridContainer
var palette_import_button: BaseButton
var palette_import_dialog: FileDialog
var palette_imported: Array[Dictionary] = []  # {"name": String, "colors": PackedColorArray}
var palette_used_dirty: bool = true
var palette_used_timer: float = 0.0
var palette_updating_tabs: bool = false
var web_palette_callback: JavaScriptObject

func _bind_palette_menu() -> void:
	palette_menu = _find_named(["PaletteMenu", "PalettePanel", "Palette"]) as Control
	palette_tabs = _find_named(["PaletteTabs", "PaletteTabBar"]) as TabBar
	palette_dropdown = _find_named(["PaletteDropdown", "PaletteSelect", "PaletteOptionButton", "PaletteTabs"]) as OptionButton
	palette_delete_button = _find_named(["DeletePaletteButton", "RemovePaletteButton"]) as BaseButton
	palette_grid = _find_named(["PaletteGrid", "PaletteColors"]) as GridContainer
	palette_import_button = _find_named(["ImportPaletteButton", "PaletteImportButton"]) as BaseButton
	if palette_grid == null:
		if palette_menu != null:
			push_warning("Palette: add a GridContainer named PaletteGrid inside PaletteMenu.")
		return

	var scroll := palette_grid.get_parent() as ScrollContainer
	if scroll:
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		palette_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not scroll.resized.is_connected(_palette_update_columns):
			scroll.resized.connect(_palette_update_columns)
	elif not palette_grid.resized.is_connected(_palette_update_columns):
		palette_grid.resized.connect(_palette_update_columns)
	palette_grid.add_theme_constant_override("h_separation", 2)
	palette_grid.add_theme_constant_override("v_separation", 2)

	if palette_tabs:
		palette_tabs.focus_mode = Control.FOCUS_NONE
		if not palette_tabs.tab_changed.is_connected(_on_palette_tab_changed):
			palette_tabs.tab_changed.connect(_on_palette_tab_changed)
		if not palette_tabs.tab_close_pressed.is_connected(_on_palette_tab_close_pressed):
			palette_tabs.tab_close_pressed.connect(_on_palette_tab_close_pressed)
	if palette_dropdown:
		palette_dropdown.focus_mode = Control.FOCUS_NONE
		if not palette_dropdown.item_selected.is_connected(_on_palette_tab_changed):
			palette_dropdown.item_selected.connect(_on_palette_tab_changed)
	_connect_pressed(palette_delete_button, _on_delete_palette_pressed)
	_palette_set_tooltip(palette_delete_button, "Delete this palette")

	_connect_pressed(palette_import_button, _on_import_palette_pressed)
	if palette_import_button and palette_import_button.tooltip_text.strip_edges() == "":
		palette_import_button.tooltip_text = "Import palette (.gpl, .hex, .pal, .txt, .png)"

	# Custom palettes
	palette_new_button = _find_named(["NewPaletteButton", "AddPaletteButton"]) as BaseButton
	palette_edit_row = _find_named(["PaletteEditRow", "PaletteEditor"]) as Control
	palette_edit_picker = _find_named(["PaletteColorPicker", "PaletteEditColorPicker"]) as ColorPickerButton
	palette_add_color_button = _find_named(["AddColorButton", "PaletteAddColorButton"]) as BaseButton
	palette_remove_color_button = _find_named(["RemoveColorButton", "PaletteRemoveColorButton"]) as BaseButton
	_connect_pressed(palette_new_button, _on_new_palette_pressed)
	_connect_pressed(palette_add_color_button, _on_palette_add_color_pressed)
	_connect_pressed(palette_remove_color_button, _on_palette_remove_color_pressed)
	_palette_set_tooltip(palette_new_button, "New custom palette")
	_palette_set_tooltip(palette_add_color_button, "Add this colour to the palette")
	_palette_set_tooltip(palette_remove_color_button, "Remove the selected colour")
	_palette_set_tooltip(palette_edit_picker, "Colour to add")
	if palette_edit_picker:
		palette_edit_picker.focus_mode = Control.FOCUS_NONE
		palette_edit_picker.color = current_color
		if palette_edit_picker.custom_minimum_size == Vector2.ZERO:
			palette_edit_picker.custom_minimum_size = Vector2(28, 22)
		palette_edit_picker.edit_alpha = true
		if palette_compact_picker:
			# Small picker: shrunken colour square and hue bar, sliders kept for alpha.
			var cp: ColorPicker = palette_edit_picker.get_picker()
			cp.edit_alpha = true
			cp.presets_visible = false
			cp.color_modes_visible = false
			cp.sampler_visible = false
			cp.sliders_visible = true
			cp.hex_visible = true
			var sv: int = maxi(64, palette_picker_size)
			cp.add_theme_constant_override("sv_width", sv)
			cp.add_theme_constant_override("sv_height", sv)
			cp.add_theme_constant_override("h_width", maxi(10, int(sv / 10.0)))
			cp.add_theme_constant_override("margin", 4)
			# Keep only the alpha slider. Godot may re-show sliders when it refreshes,
			# so hide them again each time the popup opens or the colour changes.
			_palette_hide_rgb_sliders(cp)
			var popup: PopupPanel = palette_edit_picker.get_popup()
			popup.about_to_popup.connect(_palette_hide_rgb_sliders.bind(cp))
			cp.color_changed.connect(func(_c: Color): _palette_hide_rgb_sliders.call_deferred(cp))

	_palette_load_saved()
	_palette_rebuild_tabs(PALETTE_TAB_BASIC)

func _palette_rebuild_tabs(select_idx: int) -> void:
	if palette_tabs:
		palette_updating_tabs = true
		palette_tabs.clear_tabs()
		palette_tabs.add_tab("Basic")
		palette_tabs.add_tab("In Drawing")
		for p in palette_imported:
			palette_tabs.add_tab(String(p["name"]))
		palette_tabs.current_tab = clampi(select_idx, 0, palette_tabs.tab_count - 1)
		palette_updating_tabs = false
	if palette_dropdown:
		palette_updating_tabs = true
		palette_dropdown.clear()
		palette_dropdown.add_item("Basic")
		palette_dropdown.add_item("In Drawing")
		for p in palette_imported:
			palette_dropdown.add_item(String(p["name"]))
		palette_dropdown.select(clampi(select_idx, 0, palette_dropdown.item_count - 1))
		palette_updating_tabs = false
	_palette_show_current()

func _palette_current_tab() -> int:
	if palette_tabs:
		return palette_tabs.current_tab
	if palette_dropdown:
		return maxi(0, palette_dropdown.selected)
	return PALETTE_TAB_BASIC

func _on_delete_palette_pressed() -> void:
	_on_palette_tab_close_pressed(_palette_current_tab())

func _on_palette_tab_changed(_idx: int) -> void:
	if palette_updating_tabs:
		return
	palette_selected_index = -1
	_palette_show_current()

func _on_palette_tab_close_pressed(idx: int) -> void:
	if idx < PALETTE_FIXED_TABS:
		return
	palette_imported.remove_at(idx - PALETTE_FIXED_TABS)
	_palette_save()
	_palette_rebuild_tabs(idx - 1)

func _palette_current_colors() -> PackedColorArray:
	var tab: int = _palette_current_tab()
	if tab == PALETTE_TAB_USED:
		return _palette_collect_used()
	if tab >= PALETTE_FIXED_TABS and tab - PALETTE_FIXED_TABS < palette_imported.size():
		return palette_imported[tab - PALETTE_FIXED_TABS]["colors"]
	var basic := PackedColorArray()
	for h in PALETTE_BASIC_HEX:
		basic.append(Color.html(h))
	return basic

func _palette_show_current() -> void:
	if palette_grid == null:
		return
	var tab: int = _palette_current_tab()
	if palette_tabs:
		# Only imported palettes can be closed.
		palette_tabs.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY if tab >= PALETTE_FIXED_TABS else TabBar.CLOSE_BUTTON_SHOW_NEVER
	if palette_delete_button:
		palette_delete_button.disabled = tab < PALETTE_FIXED_TABS  # Basic / In Drawing can't be deleted
	if tab == PALETTE_TAB_USED:
		palette_used_dirty = false
	_palette_update_edit_row()

	for child in palette_grid.get_children():
		palette_grid.remove_child(child)
		child.queue_free()

	var colors: PackedColorArray = _palette_current_colors()
	if colors.is_empty():
		var empty := Label.new()
		if tab == PALETTE_TAB_USED:
			empty.text = "Nothing drawn yet"
		elif _palette_is_custom_tab():
			empty.text = "Pick a colour and press +"
		else:
			empty.text = "Empty palette"
		empty.modulate = Color(1, 1, 1, 0.6)
		palette_grid.add_child(empty)
	if palette_selected_index >= colors.size():
		palette_selected_index = -1
	for i in range(colors.size()):
		palette_grid.add_child(_palette_make_swatch(colors[i], i))
	_palette_update_columns()
	_palette_highlight_current()

func _palette_make_swatch(c: Color, idx: int) -> Button:
	var b := Button.new()
	var s: float = float(maxi(8, palette_swatch_size))
	b.custom_minimum_size = Vector2(s, s)
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("palette_color", c)
	b.set_meta("palette_index", idx)
	b.tooltip_text = "#%s\nLeft-click: drawing colour\nRight-click: fill colour" % c.to_html(c.a < 1.0)
	var hover := _palette_swatch_style(c, Color.WHITE, 2)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("normal", _palette_swatch_style(c, Color(0, 0, 0, 0.45), 1))
	b.gui_input.connect(_on_palette_swatch_input.bind(c, idx))
	return b

func _palette_swatch_style(c: Color, border: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.border_color = border
	sb.set_border_width_all(width)
	return sb

func _on_palette_swatch_input(event: InputEvent, c: Color, idx: int) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		current_color = c
		if color_picker:
			color_picker.color = c
		palette_selected_index = idx
		if palette_edit_picker and _palette_is_custom_tab():
			palette_edit_picker.color = c
		_palette_highlight_current()
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		fill_color = c
		if fill_color_picker:
			fill_color_picker.color = c

# Gives the swatch that matches the drawing colour a white border.
func _palette_highlight_current() -> void:
	if palette_grid == null:
		return
	# On a custom palette the clicked swatch is the selection (what "-" removes).
	var by_index: bool = _palette_is_custom_tab() and palette_selected_index >= 0
	for child in palette_grid.get_children():
		var b := child as Button
		if b == null or not b.has_meta("palette_color"):
			continue
		var c: Color = b.get_meta("palette_color")
		var selected: bool = int(b.get_meta("palette_index")) == palette_selected_index if by_index else c.is_equal_approx(current_color)
		b.add_theme_stylebox_override("normal", _palette_swatch_style(c, Color.WHITE if selected else Color(0, 0, 0, 0.45), 2 if selected else 1))

func _palette_update_columns() -> void:
	if palette_grid == null:
		return
	var host := palette_grid.get_parent() as Control
	var width: float = host.size.x if host is ScrollContainer else palette_grid.size.x
	if host is ScrollContainer:
		var vbar := (host as ScrollContainer).get_v_scroll_bar()
		if vbar and vbar.visible:
			width -= vbar.size.x
	var step: float = float(maxi(8, palette_swatch_size)) + 2.0
	var cols: int = maxi(1, int(floor((width + 2.0) / step)))
	if palette_grid.columns != cols:
		palette_grid.columns = cols

# Refreshes the "In Drawing" tab a moment after the drawing changes, only while it is shown.
func _palette_process(delta: float) -> void:
	if not palette_used_dirty or palette_grid == null:
		return
	if _palette_current_tab() != PALETTE_TAB_USED or not palette_grid.is_visible_in_tree():
		return
	palette_used_timer += delta
	if palette_used_timer < 0.25:
		return
	palette_used_timer = 0.0
	_palette_show_current()

# Every colour in every layer of every frame of this file, most used first.
func _palette_collect_used() -> PackedColorArray:
	var images: Array[Image] = []
	for l in layers:
		var img := l.get("image") as Image
		if img:
			images.append(img)
	for fi in range(frames.size()):
		if fi == current_frame:
			continue
		for entry in frames[fi].get("layers", []):
			var img := (entry as Dictionary).get("image") as Image
			if img:
				images.append(img)

	var counts: Dictionary = {}
	for img in images:
		var src: Image = img
		if src.get_format() != Image.FORMAT_RGBA8:
			src = img.duplicate()
			src.convert(Image.FORMAT_RGBA8)
		var data: PackedByteArray = src.get_data()
		var i: int = 0
		var n: int = data.size()
		while i < n:
			var a: int = data[i + 3]
			if a > 0:
				var key: int = (data[i] << 24) | (data[i + 1] << 16) | (data[i + 2] << 8) | a
				counts[key] = int(counts.get(key, 0)) + 1
			i += 4

	var keys: Array = counts.keys()
	keys.sort_custom(func(x, y): return counts[x] > counts[y])
	var out := PackedColorArray()
	for k in keys:
		if out.size() >= PALETTE_MAX_COLORS:
			break
		var key: int = k
		out.append(Color8((key >> 24) & 0xff, (key >> 16) & 0xff, (key >> 8) & 0xff, key & 0xff))
	return out

# --- Importing -------------------------------------------------------------

func _on_import_palette_pressed() -> void:
	if OS.has_feature("web"):
		_web_pick_file(".gpl,.hex,.pal,.txt,.png", _on_web_palette_file_loaded, true)
		return
	if palette_import_dialog == null:
		palette_import_dialog = _find_or_create_file_dialog(["ImportPaletteDialog"], "ImportPaletteDialog")
		palette_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		palette_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		# Godot adds "All Recognized" (every type below) and "All Files" by itself.
		palette_import_dialog.filters = PackedStringArray([
			"*.gpl ; GIMP Palette",
			"*.hex ; Hex list (Lospec)",
			"*.pal ; JASC / RIFF Palette",
			"*.txt ; Paint.NET Palette",
			"*.png ; Image (unique colours)",
		])
		_connect_dialog_only_to(palette_import_dialog, _on_palette_file_chosen)
	palette_import_dialog.popup_centered_ratio(0.6)

func _on_palette_file_chosen(path: String) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_show_info_message("Import Failed", "Could not read %s" % path)
		return
	_palette_import_bytes(bytes, path.get_file().get_basename())

func _on_web_palette_file_loaded(args: Array) -> void:
	if args.is_empty():
		return
	var pal_name: String = String(args[1]).get_basename() if args.size() > 1 and String(args[1]) != "" else "Palette %d" % (palette_imported.size() + 1)
	_palette_import_bytes(Marshalls.base64_to_raw(String(args[0])), pal_name)

func _palette_import_bytes(bytes: PackedByteArray, palette_name: String) -> void:
	var colors := PackedColorArray()
	var is_png: bool = bytes.size() >= 8 and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47
	var is_riff: bool = bytes.size() >= 24 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "PAL "
	if is_png:
		colors = _palette_from_png(bytes)
	elif is_riff:
		colors = _palette_from_riff(bytes)
	else:
		var parsed: Dictionary = _palette_parse_text(bytes.get_string_from_utf8())
		colors = parsed["colors"]
		if String(parsed["name"]) != "":
			palette_name = String(parsed["name"])

	if colors.is_empty():
		_show_info_message("Import Failed", "No colours were found in that file.")
		return
	if palette_name.strip_edges() == "":
		palette_name = "Palette %d" % (palette_imported.size() + 1)
	palette_imported.append({"name": palette_name, "colors": colors})
	_palette_save()
	_palette_rebuild_tabs(PALETTE_FIXED_TABS + palette_imported.size() - 1)

# Unique colours of a PNG in reading order (up to PALETTE_MAX_COLORS).
func _palette_from_png(bytes: PackedByteArray) -> PackedColorArray:
	var out := PackedColorArray()
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK:
		return out
	img.convert(Image.FORMAT_RGBA8)
	var data: PackedByteArray = img.get_data()
	var seen: Dictionary = {}
	var i: int = 0
	while i < data.size() and out.size() < PALETTE_MAX_COLORS:
		var a: int = data[i + 3]
		if a > 0:
			var key: int = (data[i] << 24) | (data[i + 1] << 16) | (data[i + 2] << 8) | a
			if not seen.has(key):
				seen[key] = true
				out.append(Color8(data[i], data[i + 1], data[i + 2], a))
		i += 4
	return out

# Microsoft RIFF palette: "RIFF" size "PAL " "data" size version(2) count(2) then r g b flags.
func _palette_from_riff(bytes: PackedByteArray) -> PackedColorArray:
	var out := PackedColorArray()
	var count: int = bytes[22] | (bytes[23] << 8)
	var p: int = 24
	for _i in range(count):
		if p + 3 >= bytes.size() or out.size() >= PALETTE_MAX_COLORS:
			break
		out.append(Color8(bytes[p], bytes[p + 1], bytes[p + 2]))
		p += 4
	return out

# Reads GIMP .gpl, JASC .pal, Lospec .hex and Paint.NET .txt palettes.
func _palette_parse_text(text: String) -> Dictionary:
	var colors := PackedColorArray()
	var palette_name: String = ""
	var lines: PackedStringArray = text.replace("\r", "").split("\n")
	var is_jasc: bool = lines.size() > 0 and lines[0].strip_edges() == "JASC-PAL"
	for li in range(lines.size()):
		if colors.size() >= PALETTE_MAX_COLORS:
			break
		var line: String = lines[li].strip_edges()
		if line == "" or line.begins_with("#") or line.begins_with(";"):
			continue
		if line.begins_with("Name:"):
			palette_name = line.substr(5).strip_edges()
			continue
		if line.begins_with("GIMP Palette") or line.begins_with("Columns:") or line == "JASC-PAL":
			continue
		if is_jasc and li <= 2:
			continue  # version and colour count lines
		var parts: PackedStringArray = line.replace("\t", " ").split(" ", false)
		if parts.size() >= 3 and parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int():
			colors.append(Color8(clampi(int(parts[0]), 0, 255), clampi(int(parts[1]), 0, 255), clampi(int(parts[2]), 0, 255)))
			continue
		var h: String = parts[0].trim_prefix("#").trim_prefix("0x").trim_prefix("0X")
		if not h.is_valid_hex_number(false):
			continue
		if h.length() == 6:
			colors.append(Color.html(h))
		elif h.length() == 8:
			colors.append(Color.html(h.substr(2) + h.substr(0, 2)))  # Paint.NET is AARRGGBB
	return {"colors": colors, "name": palette_name}

# --- Remembering imported palettes ---------------------------------------------

func _palette_save() -> void:
	var list: Array = []
	for p in palette_imported:
		var hexes: Array = []
		for c in (p["colors"] as PackedColorArray):
			hexes.append(c.to_html(true))
		list.append({"name": p["name"], "colors": hexes, "custom": bool(p.get("custom", false))})
	var cfg := ConfigFile.new()
	cfg.set_value("palettes", "list", list)
	cfg.save(PALETTE_SAVE_PATH)

func _palette_load_saved() -> void:
	palette_imported = []
	var cfg := ConfigFile.new()
	if cfg.load(PALETTE_SAVE_PATH) != OK:
		return
	for entry in cfg.get_value("palettes", "list", []):
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var colors := PackedColorArray()
		for h in d.get("colors", []):
			colors.append(Color.html(String(h)))
		var is_custom: bool = bool(d.get("custom", false))
		if is_custom or not colors.is_empty():
			palette_imported.append({"name": String(d.get("name", "Palette")), "colors": colors, "custom": is_custom})

# --- Custom palettes -----------------------------------------------------------

# Hides every slider row of a ColorPicker except alpha ("A"). The rows sit in an
# internal GridContainer as Label, HSlider, SpinBox; the Label's text names the channel.
func _palette_hide_rgb_sliders(cp: ColorPicker) -> void:
	var stack: Array[Node] = [cp]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is GridContainer:
			var cells: Array[Node] = node.get_children(true)
			for i in range(cells.size()):
				var lbl := cells[i] as Label
				if lbl == null or i + 1 >= cells.size() or not (cells[i + 1] is HSlider):
					continue
				var keep: bool = lbl.text.strip_edges().to_upper() == "A"
				for j in range(i, mini(i + 3, cells.size())):
					var cell := cells[j] as Control
					if cell and cell.visible != keep:
						cell.visible = keep
		for child in node.get_children(true):
			stack.append(child)

func _palette_set_tooltip(ctrl: Control, text: String) -> void:
	if ctrl and ctrl.tooltip_text.strip_edges() == "":
		ctrl.tooltip_text = text

func _palette_is_custom_tab() -> bool:
	var i: int = _palette_current_tab() - PALETTE_FIXED_TABS
	return i >= 0 and i < palette_imported.size() and bool(palette_imported[i].get("custom", false))

# The picker / + / - row is only shown on custom palettes.
func _palette_update_edit_row() -> void:
	var show_row: bool = _palette_is_custom_tab()
	if palette_edit_row:
		palette_edit_row.visible = show_row
	else:
		for c in [palette_edit_picker, palette_add_color_button, palette_remove_color_button]:
			if c:
				(c as Control).visible = show_row

func _on_new_palette_pressed() -> void:
	var n: int = 1
	for p in palette_imported:
		if bool(p.get("custom", false)):
			n += 1
	palette_imported.append({"name": "Custom %d" % n, "colors": PackedColorArray(), "custom": true})
	_palette_save()
	palette_selected_index = -1
	_palette_rebuild_tabs(PALETTE_FIXED_TABS + palette_imported.size() - 1)
	if palette_edit_picker:
		palette_edit_picker.color = current_color

func _on_palette_add_color_pressed() -> void:
	if not _palette_is_custom_tab():
		return
	var p: Dictionary = palette_imported[_palette_current_tab() - PALETTE_FIXED_TABS]
	var colors: PackedColorArray = p["colors"]
	var c: Color = palette_edit_picker.color if palette_edit_picker else current_color
	for existing in colors:
		if existing.is_equal_approx(c):
			return  # already in this palette
	if colors.size() >= PALETTE_MAX_COLORS:
		return
	colors.append(c)
	p["colors"] = colors  # PackedColorArray is copied on assignment, so store it back
	palette_selected_index = colors.size() - 1
	_palette_save()
	_palette_show_current()

func _on_palette_remove_color_pressed() -> void:
	if not _palette_is_custom_tab():
		return
	var p: Dictionary = palette_imported[_palette_current_tab() - PALETTE_FIXED_TABS]
	var colors: PackedColorArray = p["colors"]
	var idx: int = palette_selected_index
	if idx < 0 or idx >= colors.size():
		# Nothing clicked yet: remove the swatch matching the drawing colour, if any.
		idx = -1
		for i in range(colors.size()):
			if colors[i].is_equal_approx(current_color):
				idx = i
				break
	if idx < 0:
		return
	colors.remove_at(idx)
	p["colors"] = colors
	palette_selected_index = mini(idx, colors.size() - 1)
	_palette_save()
	_palette_show_current()

# Name shown for the current palette (used for exported files).
func _palette_current_name() -> String:
	var tab: int = _palette_current_tab()
	if tab == PALETTE_TAB_USED:
		return "In Drawing"
	if tab >= PALETTE_FIXED_TABS and tab - PALETTE_FIXED_TABS < palette_imported.size():
		return String(palette_imported[tab - PALETTE_FIXED_TABS]["name"])
	return "Basic"

# [ and ]: step through the current palette's colours.
func _palette_step(delta: int) -> void:
	var colors: PackedColorArray = _palette_current_colors()
	if colors.is_empty():
		return
	var i: int = palette_selected_index
	if i < 0 or i >= colors.size() or not colors[i].is_equal_approx(current_color):
		i = -1
		for k in range(colors.size()):
			if colors[k].is_equal_approx(current_color):
				i = k
				break
	var next_i: int
	if i < 0:
		next_i = 0 if delta > 0 else colors.size() - 1
	else:
		next_i = posmod(i + delta, colors.size())
	var c: Color = colors[next_i]
	current_color = c
	if color_picker:
		color_picker.color = c
	palette_selected_index = next_i
	if palette_edit_picker and _palette_is_custom_tab():
		palette_edit_picker.color = c
	_palette_highlight_current()
	var sc: ScrollContainer = null
	if palette_grid:
		sc = palette_grid.get_parent() as ScrollContainer
	if sc and next_i < palette_grid.get_child_count():
		sc.ensure_control_visible(palette_grid.get_child(next_i) as Control)

# ===========================================================================
# Extras: mirror drawing, tile preview, palette export, replace colour,
# spritesheet export, unsaved-changes prompt on quit, layout mode.
#   Scene nodes (all optional, found by name):
#     MirrorXButton / MirrorYButton   toggle buttons (M / Shift+M)
#     TilePreviewButton               toggle button (T)
#     ExportPaletteButton             button
#     ReplaceColorButton              button (opens ReplaceColorWindow, built if missing)
#     ExportSpritesheetButton         button, plus optional SpritesheetColumnsSpinBox
#     LayoutModeButton                toggle button (Ctrl+L)
#     QuitButton                      button (asks about unsaved changes)
# ===========================================================================

@export_group("Mirror & Tile Preview")
@export var mirror_axis_color: Color = Color(0.2, 0.8, 1.0, 0.85)
## Tint of the 8 copies drawn around the canvas in tile preview.
@export var tile_preview_tint: Color = Color(1, 1, 1, 0.7)

@export_group("Spritesheet")
## Frames per row. 0 = all frames in one row.
@export var spritesheet_columns: int = 0
## Empty pixels between frames.
@export var spritesheet_padding: int = 0

@export_group("Layout Mode")
## Panels that can be dragged around in layout mode (node names).
@export var draggable_panel_names: PackedStringArray = PackedStringArray(["Frames", "Tools", "LayersMenu", "PaletteMenu"])
@export var layout_outline_color: Color = Color(0.3, 0.7, 1.0, 0.9)

const LAYOUT_SAVE_PATH := "user://layout.cfg"

var mirror_x_enabled: bool = false
var mirror_y_enabled: bool = false
var mirror_x_button: BaseButton
var mirror_y_button: BaseButton
var mirror_overlay: Control
var tile_preview_enabled: bool = false
var tile_preview_button: BaseButton
var tile_preview_overlay: Control
var tile_preview_texture: ImageTexture
var palette_export_button: BaseButton
var palette_export_dialog: FileDialog
var replace_color_button: BaseButton
var replace_window: Window
var replace_from_picker: ColorPickerButton
var replace_to_picker: ColorPickerButton
var replace_scope_option: OptionButton
var spritesheet_button: BaseButton
var spritesheet_columns_spinbox: SpinBox
var spritesheet_dialog: FileDialog
var quit_button: BaseButton
var panel_toggle_buttons: Dictionary = {}  # panel -> its Show checkbox in the options menu
var layout_edit_mode: bool = false
var layout_mode_button: BaseButton
var layout_panels: Array[Control] = []
var layout_layer: Control
var layout_overlay: Control
var layout_home: Dictionary = {}  # panel -> {"parent": Node, "index": int}
var layout_drag_panel: Control
var layout_drag_offset: Vector2 = Vector2.ZERO
var layout_menu: PopupMenu
var layout_menu_panel: Control
var layout_menu_button: Control
var layout_hidden_buttons: Array[Control] = []
var layout_moved_buttons: Array[Control] = []
var layout_drag_button: Control
var layout_drag_button_start: Vector2 = Vector2.ZERO
var layout_drag_button_moved: bool = false
var layout_drag_mouse: Vector2 = Vector2.ZERO
var layout_drop_container: Container
var layout_drop_index: int = -1

# True for nodes inside lists the script fills itself (they get rebuilt, so moving
# or hiding things there wouldn't stick).
func _layout_is_generated(n: Node) -> bool:
	for c in [palette_grid, frames_list_container, layers_list_container]:
		if c != null and is_instance_valid(c) and (c == n or (c as Node).is_ancestor_of(n)):
			return true
	return false

# --- Moving buttons between menus ---

# A container under `pos` that buttons can be dropped into (the innermost one wins).
func _layout_update_drop_target(pos: Vector2) -> void:
	layout_drop_container = null
	layout_drop_index = -1
	var btn: Control = layout_drag_button
	var best: Container = null
	for node in find_children("*", "Container", true, false):
		var c := node as Container
		if c == null or not (c is BoxContainer or c is GridContainer or c is FlowContainer):
			continue
		if not c.is_visible_in_tree() or not c.get_global_rect().has_point(pos):
			continue
		if c == btn or btn.is_ancestor_of(c) or _layout_is_generated(c):
			continue
		if options_menu and options_menu.is_ancestor_of(c):
			continue
		if best == null or c.size.x * c.size.y < best.size.x * best.size.y:
			best = c
	if best == null:
		return
	layout_drop_container = best
	layout_drop_index = best.get_child_count()
	var vertical: bool = (best is BoxContainer) and (best as BoxContainer).vertical
	for child in best.get_children():
		var cc := child as Control
		if cc == null or cc == btn or not cc.visible:
			continue
		var r: Rect2 = cc.get_global_rect()
		var before: bool
		if vertical:
			before = pos.y < r.get_center().y
		elif best is HBoxContainer or best is BoxContainer:
			before = pos.x < r.get_center().x
		else:
			# Grid / flow: reading order, row by row.
			before = pos.y < r.position.y or (pos.y < r.end.y and pos.x < r.get_center().x)
		if before:
			layout_drop_index = cc.get_index()
			break

# A thin bar showing where the dragged button will be inserted (overlay coordinates).
func _layout_drop_marker_rect() -> Rect2:
	var c: Container = layout_drop_container
	var origin: Vector2 = layout_overlay.global_position
	var vertical: bool = (c is BoxContainer) and (c as BoxContainer).vertical
	var ref: Control = null
	var after: bool = false
	if layout_drop_index >= 0 and layout_drop_index < c.get_child_count():
		ref = c.get_child(layout_drop_index) as Control
	if ref == null or ref == layout_drag_button:
		# Dropping at the end: after the last visible child.
		for i in range(c.get_child_count() - 1, -1, -1):
			var cc := c.get_child(i) as Control
			if cc and cc.visible and cc != layout_drag_button:
				ref = cc
				after = true
				break
	if ref == null:
		var cr: Rect2 = c.get_global_rect()
		return Rect2(cr.position - origin, Vector2(3, cr.size.y)) if not vertical else Rect2(cr.position - origin, Vector2(cr.size.x, 3))
	var r: Rect2 = ref.get_global_rect()
	r.position -= origin
	if vertical:
		return Rect2(Vector2(r.position.x, (r.end.y if after else r.position.y) - 1.5), Vector2(r.size.x, 3))
	return Rect2(Vector2((r.end.x if after else r.position.x) - 1.5, r.position.y), Vector2(3, r.size.y))

func _layout_end_button_drag(drop: bool) -> void:
	var btn: Control = layout_drag_button
	layout_drag_button = null
	if drop and layout_drag_button_moved and btn and is_instance_valid(btn) and layout_drop_container:
		_layout_move_button(btn, layout_drop_container, layout_drop_index)
		_layout_save()
	layout_drop_container = null
	layout_drop_index = -1
	layout_drag_button_moved = false
	if layout_overlay:
		layout_overlay.queue_redraw()

# `index` is where the mouse dropped it among the current children; with
# `final_index` it is the index the button should end up at (used when loading).
func _layout_move_button(btn: Control, target: Node, index: int, final_index: bool = false) -> void:
	var old_parent: Node = btn.get_parent()
	if not btn.has_meta("layout_orig_path"):
		# Remember where it started, for "Put all buttons back" and for saving.
		btn.set_meta("layout_orig_path", _layout_stable_path(btn))
		btn.set_meta("layout_home_parent", old_parent)
		btn.set_meta("layout_home_index", btn.get_index())
	if not final_index and old_parent == target and btn.get_index() < index:
		index -= 1  # removing it first shifts the later children up
	old_parent.remove_child(btn)
	target.add_child(btn)
	target.move_child(btn, clampi(index, 0, target.get_child_count() - 1))
	if not layout_moved_buttons.has(btn):
		layout_moved_buttons.append(btn)

func _layout_put_buttons_back() -> void:
	# Put back in reverse so earlier positions are restored correctly.
	for i in range(layout_moved_buttons.size() - 1, -1, -1):
		var btn: Control = layout_moved_buttons[i]
		if not is_instance_valid(btn) or not btn.has_meta("layout_home_parent"):
			continue
		var home := btn.get_meta("layout_home_parent") as Node
		if home == null or not is_instance_valid(home):
			continue
		btn.get_parent().remove_child(btn)
		home.add_child(btn)
		home.move_child(btn, clampi(int(btn.get_meta("layout_home_index")), 0, home.get_child_count() - 1))
		btn.remove_meta("layout_orig_path")
		btn.remove_meta("layout_home_parent")
		btn.remove_meta("layout_home_index")
	layout_moved_buttons = []

# A path from this node that stays the same whether panels are floating or not
# (a floating panel is written as if it were still in its original place).
func _layout_stable_path(n: Node) -> String:
	var parts: PackedStringArray = []
	var cur: Node = n
	while cur != null and cur != self:
		parts.insert(0, String(cur.name))
		var parent: Node = cur.get_parent()
		if parent == layout_layer and layout_home.has(cur):
			parent = layout_home[cur]["parent"]
		cur = parent
	return "/".join(parts)

func _layout_resolve(path: String) -> Node:
	var n: Node = get_node_or_null(NodePath(path))
	if n != null:
		return n
	for c in layout_layer.get_children():
		if not layout_home.has(c):
			continue
		var prefix: String = _layout_stable_path(c)
		if path == prefix or path.begins_with(prefix + "/"):
			return get_node_or_null(NodePath(String(get_path_to(c)) + path.substr(prefix.length())))
	return null

# The smallest visible button under `pos` (not the layout-mode button itself,
# so layout mode can always be turned off again).
func _layout_button_at(pos: Vector2) -> Control:
	var best: Control = null
	for node in find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if b == null or b == layout_mode_button or not b.is_visible_in_tree():
			continue
		if options_menu and options_menu.is_ancestor_of(b):
			continue
		if _layout_is_generated(b):
			continue  # palette swatches, frame thumbnails and layer rows are rebuilt by code
		if not b.get_global_rect().has_point(pos):
			continue
		if best == null or b.size.x * b.size.y < best.size.x * best.size.y:
			best = b
	return best

func _layout_button_label(b: Control) -> String:
	var btn := b as Button
	if btn and btn.text.strip_edges() != "":
		return btn.text.strip_edges()
	return String(b.name)

func _layout_prune_hidden_buttons() -> void:
	var kept: Array[Control] = []
	for b in layout_hidden_buttons:
		if is_instance_valid(b) and not b.visible:
			kept.append(b)
	layout_hidden_buttons = kept

func _bind_extras() -> void:
	# Mirror drawing
	mirror_x_button = _find_named(["MirrorXButton", "MirrorButton", "MirrorHorizontalButton"]) as BaseButton
	mirror_y_button = _find_named(["MirrorYButton", "MirrorVerticalButton"]) as BaseButton
	if mirror_x_button:
		_extras_make_toggle(mirror_x_button)
		mirror_x_button.toggled.connect(func(on: bool): _set_mirror(on, mirror_y_enabled))
		_palette_set_tooltip(mirror_x_button, "Mirror left/right (%s)" % _key_name(shortcut_mirror))
	if mirror_y_button:
		_extras_make_toggle(mirror_y_button)
		mirror_y_button.toggled.connect(func(on: bool): _set_mirror(mirror_x_enabled, on))
		_palette_set_tooltip(mirror_y_button, "Mirror top/bottom (Shift+%s)" % _key_name(shortcut_mirror))

	# Tile preview
	tile_preview_button = _find_named(["TilePreviewButton", "TileButton"]) as BaseButton
	if tile_preview_button:
		_extras_make_toggle(tile_preview_button)
		tile_preview_button.toggled.connect(_set_tile_preview)
		_palette_set_tooltip(tile_preview_button, "Tile preview (%s)" % _key_name(shortcut_tile_preview))

	if canvas_layers_root:
		mirror_overlay = Control.new()
		mirror_overlay.name = "MirrorAxisOverlay"
		mirror_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mirror_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mirror_overlay.visible = false
		mirror_overlay.draw.connect(_on_mirror_overlay_draw)
		canvas_layers_root.add_child(mirror_overlay)

		tile_preview_overlay = Control.new()
		tile_preview_overlay.name = "TilePreviewOverlay"
		tile_preview_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tile_preview_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile_preview_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tile_preview_overlay.visible = false
		tile_preview_overlay.draw.connect(_on_tile_preview_draw)
		canvas_layers_root.add_child(tile_preview_overlay)
		_sync_layer_visual_order()

	# Palette export
	palette_export_button = _find_named(["ExportPaletteButton", "PaletteExportButton"]) as BaseButton
	_connect_pressed(palette_export_button, _on_export_palette_pressed)
	_palette_set_tooltip(palette_export_button, "Export this palette (.gpl, .hex, .txt, .png)")

	# Replace colour
	replace_color_button = _find_named(["ReplaceColorButton", "ReplaceColourButton"]) as BaseButton
	_connect_pressed(replace_color_button, _on_replace_color_pressed)
	_palette_set_tooltip(replace_color_button, "Replace a colour everywhere")

	# Spritesheet
	spritesheet_button = _find_named(["ExportSpritesheetButton", "SpritesheetButton", "ExportSpriteSheetButton"]) as BaseButton
	spritesheet_columns_spinbox = _find_named(["SpritesheetColumnsSpinBox", "SpriteSheetColumnsSpinBox"]) as SpinBox
	_connect_pressed(spritesheet_button, _on_export_spritesheet_pressed)
	_palette_set_tooltip(spritesheet_button, "Export all frames as one PNG")
	if spritesheet_columns_spinbox:
		spritesheet_columns_spinbox.min_value = 0
		_palette_set_tooltip(spritesheet_columns_spinbox, "Frames per row (0 = one row)")

	# Unsaved changes on quit
	quit_button = _find_named(["QuitButton", "ExitButton"]) as BaseButton
	_connect_pressed(quit_button, _request_quit)
	if OS.has_feature("web"):
		# Browsers only allow their own "Leave site?" box, shown when this flag is true.
		JavaScriptBridge.eval("""
			window.gddrawHasUnsaved = false;
			window.addEventListener('beforeunload', function (e) {
				if (window.gddrawHasUnsaved) { e.preventDefault(); e.returnValue = ''; }
			});
		""", true)
		_sync_web_unsaved_flag()
	else:
		get_tree().auto_accept_quit = false

	_bind_layout_mode()

func _extras_make_toggle(btn: BaseButton) -> void:
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE

# --- Mirror drawing ------------------------------------------------------------

func _set_mirror(x_on: bool, y_on: bool) -> void:
	mirror_x_enabled = x_on
	mirror_y_enabled = y_on
	if mirror_x_button:
		mirror_x_button.set_pressed_no_signal(x_on)
	if mirror_y_button:
		mirror_y_button.set_pressed_no_signal(y_on)
	if mirror_overlay:
		mirror_overlay.visible = x_on or y_on
		mirror_overlay.queue_redraw()

# The original position plus each mirror (x = 1: flipped left/right, y = 1: flipped top/bottom).
func _mirror_variants() -> Array[Vector2i]:
	var out: Array[Vector2i] = [Vector2i.ZERO]
	if mirror_x_enabled:
		out.append(Vector2i(1, 0))
	if mirror_y_enabled:
		out.append(Vector2i(0, 1))
	if mirror_x_enabled and mirror_y_enabled:
		out.append(Vector2i(1, 1))
	return out

func _mirror_point(p: Vector2i, v: Vector2i) -> Vector2i:
	return Vector2i(grid_size.x - 1 - p.x if v.x == 1 else p.x, grid_size.y - 1 - p.y if v.y == 1 else p.y)

func _on_mirror_overlay_draw() -> void:
	var s: Vector2 = mirror_overlay.size
	if mirror_x_enabled:
		mirror_overlay.draw_dashed_line(Vector2(s.x * 0.5, 0.0), Vector2(s.x * 0.5, s.y), mirror_axis_color, -1.0, 6.0)
	if mirror_y_enabled:
		mirror_overlay.draw_dashed_line(Vector2(0.0, s.y * 0.5), Vector2(s.x, s.y * 0.5), mirror_axis_color, -1.0, 6.0)

# --- Tile preview ----------------------------------------------------------------

func _set_tile_preview(on: bool) -> void:
	tile_preview_enabled = on
	if tile_preview_button:
		tile_preview_button.set_pressed_no_signal(on)
	if tile_preview_overlay:
		tile_preview_overlay.visible = on
	_tile_preview_refresh()

# Called after every composite; copies the flattened drawing into the preview texture.
func _tile_preview_refresh() -> void:
	if not tile_preview_enabled or tile_preview_overlay == null or image == null:
		return
	if tile_preview_texture == null or tile_preview_texture.get_size() != Vector2(image.get_size()):
		tile_preview_texture = ImageTexture.create_from_image(image)
	else:
		tile_preview_texture.update(image)
	tile_preview_overlay.queue_redraw()

# Draws the drawing 8 more times around the canvas, like a 3x3 tiled floor.
func _on_tile_preview_draw() -> void:
	if tile_preview_texture == null:
		return
	var s: Vector2 = tile_preview_overlay.size
	for ty in range(-1, 2):
		for tx in range(-1, 2):
			if tx == 0 and ty == 0:
				continue
			var r := Rect2(Vector2(float(tx) * s.x, float(ty) * s.y), s)
			if checkerboard_texture:
				tile_preview_overlay.draw_texture_rect(checkerboard_texture, r, false, tile_preview_tint)
			tile_preview_overlay.draw_texture_rect(tile_preview_texture, r, false, tile_preview_tint)

# --- Palette export --------------------------------------------------------------

func _on_export_palette_pressed() -> void:
	var colors: PackedColorArray = _palette_current_colors()
	if colors.is_empty():
		_show_info_message("Export Palette", "This palette has no colours to export.")
		return
	var file_base: String = _palette_current_name().validate_filename().replace(" ", "_")
	if file_base == "":
		file_base = "palette"
	if OS.has_feature("web"):
		_download_bytes_web(_palette_export_bytes(colors, _palette_current_name(), "gpl"), file_base + ".gpl", "text/plain")
		return
	if palette_export_dialog == null:
		palette_export_dialog = _find_or_create_file_dialog(["ExportPaletteDialog", "SavePaletteDialog"], "ExportPaletteDialog")
		palette_export_dialog.title = "Export Palette"
		palette_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		palette_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
		palette_export_dialog.filters = PackedStringArray([
			"*.gpl ; GIMP Palette",
			"*.hex ; Hex list (Lospec)",
			"*.txt ; Paint.NET Palette",
			"*.png ; Image (1 pixel per colour)",
		])
		_connect_dialog_only_to(palette_export_dialog, _save_palette_to_path)
	palette_export_dialog.current_file = file_base + ".gpl"
	palette_export_dialog.popup_centered_ratio(0.6)

func _save_palette_to_path(path: String) -> void:
	var ext: String = path.get_extension().to_lower()
	if not (ext in ["gpl", "hex", "txt", "png"]):
		path = _ensure_extension(path, "gpl")
		ext = "gpl"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_show_info_message("Export Failed", "Could not write %s" % path)
		return
	f.store_buffer(_palette_export_bytes(_palette_current_colors(), _palette_current_name(), ext))
	f.close()

func _palette_export_bytes(colors: PackedColorArray, palette_name: String, ext: String) -> PackedByteArray:
	match ext:
		"png":
			var img := Image.create(maxi(1, colors.size()), 1, false, Image.FORMAT_RGBA8)
			for i in range(colors.size()):
				img.set_pixel(i, 0, colors[i])
			return img.save_png_to_buffer()
		"hex":
			var lines: PackedStringArray = []
			for c in colors:
				lines.append(c.to_html(false))
			return ("\n".join(lines) + "\n").to_utf8_buffer()
		"txt":
			var txt: String = "; paint.net Palette File\n; %s\n; Colors: %d\n" % [palette_name, colors.size()]
			for c in colors:
				txt += "%02X%02X%02X%02X\n" % [c.a8, c.r8, c.g8, c.b8]
			return txt.to_utf8_buffer()
	# GIMP .gpl (no alpha in this format)
	var gpl: String = "GIMP Palette\nName: %s\nColumns: 8\n#\n" % palette_name
	for c in colors:
		gpl += "%3d %3d %3d\t#%s\n" % [c.r8, c.g8, c.b8, c.to_html(false)]
	return gpl.to_utf8_buffer()

# --- Replace colour ----------------------------------------------------------------

func _on_replace_color_pressed() -> void:
	_ensure_replace_window()
	if replace_from_picker:
		replace_from_picker.color = current_color
	replace_window.popup_centered()

# Uses a Window named ReplaceColorWindow from the scene if there is one (with children
# ReplaceFromColorPicker, ReplaceToColorPicker, ReplaceScopeOption, ReplaceApplyButton),
# otherwise builds a small dialog.
func _ensure_replace_window() -> void:
	if replace_window != null:
		return
	replace_window = _find_named(["ReplaceColorWindow", "ReplaceColorDialog", "ReplaceColorMenu"]) as Window
	if replace_window != null:
		replace_from_picker = replace_window.find_child("ReplaceFromColorPicker", true, false) as ColorPickerButton
		replace_to_picker = replace_window.find_child("ReplaceToColorPicker", true, false) as ColorPickerButton
		replace_scope_option = replace_window.find_child("ReplaceScopeOption", true, false) as OptionButton
		var apply_btn := replace_window.find_child("ReplaceApplyButton", true, false) as BaseButton
		_connect_pressed(apply_btn, _apply_replace_color)
		if not replace_window.close_requested.is_connected(replace_window.hide):
			replace_window.close_requested.connect(replace_window.hide)
	else:
		var dlg := AcceptDialog.new()
		dlg.name = "ReplaceColorWindow"
		dlg.title = "Replace Colour"
		dlg.ok_button_text = "Replace"
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 6)
		dlg.add_child(grid)
		replace_from_picker = _replace_add_picker_row(grid, "From")
		replace_to_picker = _replace_add_picker_row(grid, "To")
		var scope_label := Label.new()
		scope_label.text = "In"
		grid.add_child(scope_label)
		replace_scope_option = OptionButton.new()
		grid.add_child(replace_scope_option)
		dlg.confirmed.connect(_apply_replace_color)
		add_child(dlg)
		replace_window = dlg
		replace_to_picker.color = Color.WHITE
	if replace_scope_option and replace_scope_option.item_count == 0:
		replace_scope_option.add_item("Active layer")
		replace_scope_option.add_item("All layers (this frame)")
		replace_scope_option.add_item("All frames")
		replace_scope_option.select(1)
	for p in [replace_from_picker, replace_to_picker]:
		if p:
			(p as ColorPickerButton).edit_alpha = true

func _replace_add_picker_row(grid: GridContainer, text: String) -> ColorPickerButton:
	var lbl := Label.new()
	lbl.text = text
	grid.add_child(lbl)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(120, 28)
	grid.add_child(picker)
	return picker

func _apply_replace_color() -> void:
	if replace_from_picker == null or replace_to_picker == null:
		return
	var from_c: Color = replace_from_picker.color
	var to_c: Color = replace_to_picker.color
	var scope: int = replace_scope_option.selected if replace_scope_option else 1
	if from_c.is_equal_approx(to_c):
		return
	_reset_interactions_for_frame_change()
	var total: int = 0

	# Current frame (live layers): one undo step.
	var live_targets: Array[Image] = []
	if scope == 0:
		var active_img: Image = _get_active_layer_image()
		if active_img:
			live_targets.append(active_img)
	else:
		for l in layers:
			var img := l.get("image") as Image
			if img:
				live_targets.append(img)
	var live_count: int = 0
	for img in live_targets:
		live_count += _replace_in_image(img, from_c, to_c)
	if live_count > 0:
		_composite_layers_to_image()
		_push_undo_snapshot()
	total += live_count

	# Other frames: each gets its own undo step, so undo works when you go to that frame.
	if scope == 2:
		for fi in range(frames.size()):
			if fi == current_frame:
				continue
			var f: Dictionary = frames[fi]
			var new_snap: Array[Dictionary] = []
			var n: int = 0
			for entry in f.get("layers", []):
				var d: Dictionary = (entry as Dictionary).duplicate()
				var src := d.get("image") as Image
				if src:
					var img: Image = src.duplicate()
					n += _replace_in_image(img, from_c, to_c)
					d["image"] = img
				new_snap.append(d)
			if n == 0:
				continue
			total += n
			f["layers"] = new_snap
			var u: Array[Array] = f["undo"]
			u.append(_duplicate_snapshot(new_snap))
			var empty_redo: Array[Array] = []
			f["redo"] = empty_redo
			f["thumb"] = ImageTexture.create_from_image(_composite_snapshot(new_snap))
		_rebuild_frames_ui()
		_mark_dirty()

	palette_used_dirty = true
	if total == 0:
		_show_info_message("Replace Colour", "No pixels of that colour were found.")

# Swaps every pixel of `from_c` for `to_c` (exact match; a fully transparent "from"
# matches every transparent pixel). Returns how many pixels changed.
func _replace_in_image(img: Image, from_c: Color, to_c: Color) -> int:
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var data: PackedByteArray = img.get_data()
	var fr: int = from_c.r8
	var fg: int = from_c.g8
	var fb: int = from_c.b8
	var fa: int = from_c.a8
	var any_clear: bool = fa == 0
	var count: int = 0
	var i: int = 0
	var n: int = data.size()
	while i < n:
		var hit: bool
		if any_clear:
			hit = data[i + 3] == 0
		else:
			hit = data[i] == fr and data[i + 1] == fg and data[i + 2] == fb and data[i + 3] == fa
		if hit:
			data[i] = to_c.r8
			data[i + 1] = to_c.g8
			data[i + 2] = to_c.b8
			data[i + 3] = to_c.a8
			count += 1
		i += 4
	if count > 0:
		img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	return count

func _duplicate_snapshot(snap: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in snap:
		var d: Dictionary = (entry as Dictionary).duplicate()
		var img := d.get("image") as Image
		if img:
			d["image"] = img.duplicate()
		out.append(d)
	return out

# --- Spritesheet export --------------------------------------------------------------

func _on_export_spritesheet_pressed() -> void:
	if is_playing:
		_stop_playback()
	if is_drawing_line:
		_cancel_shape_drag()
	if OS.has_feature("web"):
		_export_image_web(_build_spritesheet(), "spritesheet.png")
		return
	if spritesheet_dialog == null:
		spritesheet_dialog = _find_or_create_file_dialog(["SaveSpritesheetDialog", "ExportSpritesheetDialog"], "SaveSpritesheetDialog")
		spritesheet_dialog.title = "Export Spritesheet"
		spritesheet_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		spritesheet_dialog.access = FileDialog.ACCESS_FILESYSTEM
		spritesheet_dialog.filters = PackedStringArray(["*.png ; PNG Image"])
		spritesheet_dialog.current_file = "spritesheet.png"
		_connect_dialog_only_to(spritesheet_dialog, _save_spritesheet_to_path)
	spritesheet_dialog.popup_centered_ratio(0.6)

func _save_spritesheet_to_path(path: String) -> void:
	path = _ensure_extension(path, "png")
	if _build_spritesheet().save_png(path) != OK:
		_show_info_message("Export Failed", "Could not write %s" % path)

# All frames side by side (or in rows of N), left to right, top to bottom.
func _build_spritesheet() -> Image:
	_composite_layers_to_image()
	var count: int = maxi(1, frames.size())
	var cols: int = int(spritesheet_columns_spinbox.value) if spritesheet_columns_spinbox else spritesheet_columns
	if cols <= 0 or cols > count:
		cols = count
	var rows: int = int(ceil(float(count) / float(cols)))
	var pad: int = maxi(0, spritesheet_padding)
	var w: int = grid_size.x
	var h: int = grid_size.y
	var sheet := Image.create(cols * w + (cols - 1) * pad, rows * h + (rows - 1) * pad, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for i in range(count):
		var frame_img: Image = _frame_composite(i) if not frames.is_empty() else image.duplicate()
		if frame_img.get_format() != Image.FORMAT_RGBA8:
			frame_img.convert(Image.FORMAT_RGBA8)
		var row: int = int(float(i) / float(cols))
		var cell := Vector2i((i % cols) * (w + pad), row * (h + pad))
		sheet.blit_rect(frame_img, Rect2i(Vector2i.ZERO, Vector2i(w, h)), cell)
	return sheet

# --- Unsaved changes on quit -------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()

func _unsaved_document_titles() -> Array[String]:
	var out: Array[String] = []
	if documents.is_empty():
		if doc_dirty:
			out.append(doc_title)
		return out
	for i in range(documents.size()):
		if i == current_doc:
			if doc_dirty:
				out.append(doc_title)
		elif bool(documents[i].get("dirty", false)):
			out.append(String(documents[i].get("title", "Untitled")))
	return out

func _request_quit() -> void:
	var unsaved: Array[String] = _unsaved_document_titles()
	if unsaved.is_empty():
		get_tree().quit()
		return
	_show_confirm_warning("quit", "Unsaved Changes",
		"These drawings have unsaved changes:\n  • %s\n\nQuit anyway?" % "\n  • ".join(unsaved))

func _sync_web_unsaved_flag() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("window.gddrawHasUnsaved = %s;" % ("true" if not _unsaved_document_titles().is_empty() else "false"), true)

# --- Layout mode: drag panels around, right-click to hide -----------------------------

func _bind_layout_mode() -> void:
	layout_mode_button = _find_named(["LayoutModeButton", "EditLayoutButton"]) as BaseButton
	if layout_mode_button:
		_extras_make_toggle(layout_mode_button)
		layout_mode_button.toggled.connect(_set_layout_edit_mode)
		_palette_set_tooltip(layout_mode_button, "Layout mode: drag panels, right-click to hide (Ctrl+%s)" % _key_name(shortcut_layout_mode))
	layout_panels = []
	for panel_name in draggable_panel_names:
		var c := _find_named([String(panel_name)]) as Control
		if c != null and c != self:
			layout_panels.append(c)

	# Floating panels live on this full-screen layer, above the normal layout.
	layout_layer = Control.new()
	layout_layer.name = "FloatingPanels"
	layout_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout_layer)
	layout_overlay = Control.new()
	layout_overlay.name = "LayoutModeOverlay"
	layout_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout_overlay.visible = false
	layout_overlay.draw.connect(_on_layout_overlay_draw)
	add_child(layout_overlay)
	layout_menu = PopupMenu.new()
	layout_menu.name = "LayoutModeMenu"
	layout_menu.id_pressed.connect(_on_layout_menu_id_pressed)
	add_child(layout_menu)
	_layout_load.call_deferred()

func _set_layout_edit_mode(on: bool) -> void:
	layout_edit_mode = on
	layout_drag_panel = null
	layout_drag_button = null
	layout_drop_container = null
	if layout_mode_button:
		layout_mode_button.set_pressed_no_signal(on)
	if layout_overlay:
		layout_overlay.visible = on
		layout_overlay.queue_redraw()
	if not on:
		_layout_save()

func _input(event: InputEvent) -> void:
	if not layout_edit_mode:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		if layout_drag_button:
			_layout_end_button_drag(false)  # Esc mid-drag just cancels the button move
		else:
			_set_layout_edit_mode(false)
		get_viewport().set_input_as_handled()
		return
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				# Drag a button to move it to another menu; drag a panel's background
				# (or Shift+drag anywhere on it) to move the whole panel.
				var btn: Control = null if mb.shift_pressed else _layout_button_at(mb.position)
				var p: Control = _layout_panel_at(mb.position)
				if btn:
					layout_drag_button = btn
					layout_drag_button_start = mb.position
					layout_drag_button_moved = false
					layout_drag_offset = mb.position - btn.global_position
					get_viewport().set_input_as_handled()
				elif p:
					_layout_float(p)
					layout_drag_panel = p
					layout_drag_offset = mb.position - p.global_position
					layout_layer.move_child(p, layout_layer.get_child_count() - 1)
					get_viewport().set_input_as_handled()
			elif layout_drag_button:
				_layout_end_button_drag(true)
				get_viewport().set_input_as_handled()
			elif layout_drag_panel:
				layout_drag_panel = null
				_layout_save()
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			layout_menu_panel = _layout_panel_at(mb.position)
			layout_menu_button = _layout_button_at(mb.position)
			_layout_show_menu(mb.position)
			get_viewport().set_input_as_handled()
		elif _layout_panel_at(mb.position):
			get_viewport().set_input_as_handled()  # no scrolling/clicking panels in layout mode
		return
	var mm := event as InputEventMouseMotion
	if mm and layout_drag_button:
		layout_drag_mouse = mm.position
		if mm.position.distance_to(layout_drag_button_start) > 6.0:
			layout_drag_button_moved = true
		if layout_drag_button_moved:
			_layout_update_drop_target(mm.position)
		layout_overlay.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	if mm and layout_drag_panel:
		var vp: Vector2 = get_viewport_rect().size
		var pos: Vector2 = mm.position - layout_drag_offset
		var sz: Vector2 = layout_drag_panel.size
		pos.x = clampf(pos.x, 40.0 - sz.x, vp.x - 40.0)
		pos.y = clampf(pos.y, 0.0, vp.y - 24.0)
		layout_drag_panel.global_position = pos
		layout_overlay.queue_redraw()
		get_viewport().set_input_as_handled()

# The draggable panel under `pos`: floating ones on top first, otherwise the smallest hit.
func _layout_panel_at(pos: Vector2) -> Control:
	for i in range(layout_layer.get_child_count() - 1, -1, -1):
		var c := layout_layer.get_child(i) as Control
		if c and layout_panels.has(c) and c.is_visible_in_tree() and c.get_global_rect().has_point(pos):
			return c
	var best: Control = null
	for c in layout_panels:
		if not is_instance_valid(c) or not c.is_visible_in_tree() or not c.get_global_rect().has_point(pos):
			continue
		if best == null or c.size.x * c.size.y < best.size.x * best.size.y:
			best = c
	return best

# Takes a panel out of its container so it can sit anywhere.
func _layout_float(p: Control) -> void:
	if p.get_parent() == layout_layer:
		return
	if not layout_home.has(p):
		layout_home[p] = {"parent": p.get_parent(), "index": p.get_index()}
	var gp: Vector2 = p.global_position
	var sz: Vector2 = p.size
	p.get_parent().remove_child(p)
	layout_layer.add_child(p)
	p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.global_position = gp
	p.size = sz

# Puts a floating panel back where it was in the scene.
func _layout_dock(p: Control) -> void:
	if p.get_parent() != layout_layer or not layout_home.has(p):
		return
	var home: Dictionary = layout_home[p]
	var parent := home["parent"] as Node
	if parent == null or not is_instance_valid(parent):
		return
	layout_layer.remove_child(p)
	parent.add_child(p)
	parent.move_child(p, mini(int(home["index"]), parent.get_child_count() - 1))

func _layout_hide(p: Control) -> void:
	p.visible = false
	if panel_toggle_buttons.has(p):
		(panel_toggle_buttons[p] as BaseButton).set_pressed_no_signal(false)

func _layout_show_menu(pos: Vector2) -> void:
	layout_menu.clear()
	if layout_menu_button:
		layout_menu.add_item("Hide button \"%s\"" % _layout_button_label(layout_menu_button), 5)
	if layout_menu_panel:
		layout_menu.add_item("Hide %s" % layout_menu_panel.name, 0)
		if layout_menu_panel.get_parent() == layout_layer:
			layout_menu.add_item("Put %s back" % layout_menu_panel.name, 1)
		layout_menu.add_separator()
	elif layout_menu_button:
		layout_menu.add_separator()
	layout_menu.add_item("Show all panels", 2)
	_layout_prune_hidden_buttons()
	if layout_hidden_buttons.is_empty():
		layout_menu.add_item("Show all buttons", 6)
	else:
		layout_menu.add_item("Show all buttons (%d hidden)" % layout_hidden_buttons.size(), 6)
	if not layout_moved_buttons.is_empty():
		layout_menu.add_item("Put all buttons back (%d moved)" % layout_moved_buttons.size(), 7)
	layout_menu.add_item("Reset all panels", 3)
	layout_menu.add_item("Done (exit layout mode)", 4)
	layout_menu.reset_size()
	layout_menu.popup_on_parent(Rect2i(Vector2i(pos), Vector2i.ZERO))

func _on_layout_menu_id_pressed(id: int) -> void:
	var p: Control = layout_menu_panel
	match id:
		0:
			if p:
				_layout_hide(p)
		1:
			if p:
				_layout_dock(p)
		2:
			for c in layout_panels:
				if is_instance_valid(c):
					c.visible = true
					if panel_toggle_buttons.has(c):
						(panel_toggle_buttons[c] as BaseButton).set_pressed_no_signal(true)
		3:
			for c in layout_panels:
				if is_instance_valid(c):
					_layout_dock(c)
		4:
			_set_layout_edit_mode(false)
		5:
			var b: Control = layout_menu_button
			if b and is_instance_valid(b):
				b.visible = false
				if not layout_hidden_buttons.has(b):
					layout_hidden_buttons.append(b)
		6:
			for b in layout_hidden_buttons:
				if is_instance_valid(b):
					b.visible = true
			layout_hidden_buttons = []
		7:
			_layout_put_buttons_back()
	_layout_save()
	if layout_overlay:
		layout_overlay.queue_redraw()

func _on_layout_overlay_draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var origin: Vector2 = layout_overlay.global_position
	for c in layout_panels:
		if not is_instance_valid(c) or not c.is_visible_in_tree():
			continue
		var r: Rect2 = c.get_global_rect()
		r.position -= origin
		layout_overlay.draw_rect(r, Color(layout_outline_color, 0.12), true)
		layout_overlay.draw_rect(r, layout_outline_color, false, 2.0)
		layout_overlay.draw_string(font, r.position + Vector2(6, 18), String(c.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, layout_outline_color)
	# Button being dragged: where it will land, plus a ghost under the mouse.
	if layout_drag_button and layout_drag_button_moved and is_instance_valid(layout_drag_button):
		if layout_drop_container and is_instance_valid(layout_drop_container):
			var cr: Rect2 = layout_drop_container.get_global_rect()
			cr.position -= origin
			layout_overlay.draw_rect(cr, Color(1, 1, 1, 0.6), false, 1.0)
			layout_overlay.draw_rect(_layout_drop_marker_rect(), Color.WHITE, true)
		var ghost := Rect2(layout_drag_mouse - layout_drag_offset - origin, layout_drag_button.size)
		layout_overlay.draw_rect(ghost, Color(layout_outline_color, 0.35), true)
		layout_overlay.draw_rect(ghost, layout_outline_color, false, 2.0)
		layout_overlay.draw_string(font, ghost.position + Vector2(4, minf(ghost.size.y - 4.0, 16.0)), _layout_button_label(layout_drag_button), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	var hint: String = "Layout mode: drag a button to another menu, drag a panel's background (or Shift+drag) to move the panel, right-click to hide, Esc when done"
	layout_overlay.draw_string(font, Vector2(12, layout_overlay.size.y - 12), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, layout_outline_color)

func _layout_save() -> void:
	if layout_layer == null:
		return
	var cfg := ConfigFile.new()
	for c in layout_layer.get_children():
		var p := c as Control
		if p and layout_panels.has(p):
			cfg.set_value("floating", String(p.name), {"pos": p.global_position, "size": p.size})
	# Moved buttons: where each started and which container it is in now.
	var moved: Array = []
	for b in layout_moved_buttons:
		if is_instance_valid(b) and b.has_meta("layout_orig_path"):
			moved.append({"orig": String(b.get_meta("layout_orig_path")), "parent": _layout_stable_path(b.get_parent()), "index": b.get_index()})
	cfg.set_value("buttons", "moved", moved)
	_layout_prune_hidden_buttons()
	var hidden_paths: Array = []
	for b in layout_hidden_buttons:
		hidden_paths.append(_layout_stable_path(b))
	cfg.set_value("buttons", "hidden", hidden_paths)
	cfg.save(LAYOUT_SAVE_PATH)

func _layout_load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(LAYOUT_SAVE_PATH) != OK:
		return
	# Order matters: panels first, then moved buttons, then hidden buttons.
	if cfg.has_section("floating"):
		_layout_load_floating(cfg)
	var moved: Array = cfg.get_value("buttons", "moved", [])
	moved.sort_custom(func(a, b): return int(a.get("index", 0)) < int(b.get("index", 0)))
	for entry in moved:
		if not (entry is Dictionary):
			continue
		var btn := _layout_resolve(String(entry.get("orig", ""))) as Control
		var target := _layout_resolve(String(entry.get("parent", ""))) as Container
		if btn == null or target == null or btn == target or btn.is_ancestor_of(target):
			continue
		_layout_move_button(btn, target, int(entry.get("index", 0)), true)
		btn.set_meta("layout_orig_path", String(entry.get("orig", "")))
	layout_hidden_buttons = []
	for path_text in cfg.get_value("buttons", "hidden", []):
		var b := _layout_resolve(String(path_text)) as Control
		if b and b != layout_mode_button:
			b.visible = false
			layout_hidden_buttons.append(b)

func _layout_load_floating(cfg: ConfigFile) -> void:
	var vp: Vector2 = get_viewport_rect().size
	for key in cfg.get_section_keys("floating"):
		var d = cfg.get_value("floating", key, {})
		if not (d is Dictionary):
			continue
		for p in layout_panels:
			if is_instance_valid(p) and String(p.name) == key:
				_layout_float(p)
				var sz: Vector2 = d.get("size", p.size)
				var pos: Vector2 = d.get("pos", p.global_position)
				p.size = sz
				p.global_position = Vector2(clampf(pos.x, 40.0 - sz.x, vp.x - 40.0), clampf(pos.y, 0.0, vp.y - 24.0))
				break

# ===========================================================================
# Dropdown menus (MenuButtons)
#   FileMenuButton  - if its item list is empty, the script fills in every file action.
#   EditMenuButton, ViewMenuButton, ExportMenuButton, ImportMenuButton, ToolsMenuButton,
#   PaletteMenuButton - optional; add items in the Inspector using the names below.
#   Items are matched by their text (spaces, capitals and "..." ignored), so you can
#   reorder them, add separators or icons, and leave out what you don't want.
#
#   File:    New, Open, Save, Save As, Close Tab, Import PNG, Export PNG,
#            Export Layer, Export GIF, Export Spritesheet, Import Palette,
#            Export Palette, Quit
#   Edit:    Undo, Redo, Select All, Clear Canvas, Replace Colour
#   View:    Toggle Grid, Mirror Left/Right, Mirror Top/Bottom, Tile Preview,
#            Reset View, Layout Mode, Settings
# ===========================================================================

const DROPDOWN_MENU_NAMES: Array[String] = [
	"FileMenuButton", "FileMenu", "EditMenuButton", "ViewMenuButton",
	"ExportMenuButton", "ImportMenuButton", "ToolsMenuButton", "PaletteMenuButton",
]
const FILE_MENU_DEFAULT: Array[String] = [
	"New", "Open...", "Save", "Save As...", "Close Tab", "-",
	"Import PNG...", "-",
	"Export PNG...", "Export Layer...", "Export GIF...", "Export Spritesheet...", "-",
	"Import Palette...", "Export Palette...", "-",
	"Quit",
]

@export_group("Dropdown Menus")
## Icon for each dropdown item, keyed by the item's text, e.g. "Save" -> save.png.
## Spaces, capitals and "..." don't matter ("Save As..." = "save as").
@export var dropdown_icons: Dictionary[String, Texture2D] = {}
## Largest width an item icon is drawn at, in pixels (0 = the image's own size).
@export var dropdown_icon_size: int = 16

func _dropdown_icon_for(item_text: String) -> Texture2D:
	var key: String = _dropdown_action_key(item_text)
	for k in dropdown_icons:
		if _dropdown_action_key(String(k)) == key:
			return dropdown_icons[k]
	return null

func _bind_dropdown_menus() -> void:
	print("Dropdown: %d icon(s) in Dropdown Icons: %s" % [dropdown_icons.size(), ", ".join(PackedStringArray(dropdown_icons.keys()))])
	var found_any: bool = false
	for menu_name in DROPDOWN_MENU_NAMES:
		var node: Node = _find_named([menu_name])
		if node != null and not (node is MenuButton):
			push_warning("Dropdown: '%s' is a %s, not a MenuButton, so it was skipped." % [menu_name, node.get_class()])
		var mb := node as MenuButton
		if mb == null or mb.has_meta("dropdown_bound"):
			continue
		found_any = true
		print("Dropdown: found %s with %d item(s)" % [menu_name, mb.get_popup().item_count])
		mb.set_meta("dropdown_bound", true)
		mb.focus_mode = Control.FOCUS_NONE
		var popup: PopupMenu = mb.get_popup()
		if popup.item_count == 0 and menu_name.begins_with("File"):
			for item_text in FILE_MENU_DEFAULT:
				if item_text == "-":
					popup.add_separator()
				elif item_text == "Quit" and OS.has_feature("web"):
					continue  # a web page can't quit itself
				else:
					popup.add_item(item_text)
		# Show each item's keyboard shortcut as a tooltip, and warn about unknown items.
		for i in range(popup.item_count):
			if popup.is_item_separator(i):
				continue
			# Icons set on an item in the Inspector win; otherwise use Dropdown Icons.
			if popup.get_item_icon(i) == null:
				var tex: Texture2D = _dropdown_icon_for(popup.get_item_text(i))
				if tex:
					popup.set_item_icon(i, tex)
					print("Dropdown: icon set on %s > \"%s\"" % [menu_name, popup.get_item_text(i)])
			if dropdown_icon_size > 0:
				popup.set_item_icon_max_width(i, dropdown_icon_size)
			var action: String = _dropdown_action_key(popup.get_item_text(i))
			if not _dropdown_has_action(action):
				push_warning("%s: no action for item \"%s\"." % [menu_name, popup.get_item_text(i)])
				continue
			var hint: String = _dropdown_shortcut_text(action)
			if hint != "" and popup.get_item_tooltip(i) == "":
				popup.set_item_tooltip(i, hint)
		if not popup.index_pressed.is_connected(_on_dropdown_index_pressed.bind(popup)):
			popup.index_pressed.connect(_on_dropdown_index_pressed.bind(popup))
	if not found_any:
		push_warning("Dropdown: no MenuButton named FileMenuButton (or EditMenuButton, ViewMenuButton, ...) was found.")

# "Save As..." -> "saveas", "Replace Colour" -> "replacecolor"
func _dropdown_action_key(text: String) -> String:
	var s: String = text.to_lower().replace("colour", "color")
	var out: String = ""
	for ch in s:
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out

func _dropdown_actions() -> Dictionary:
	return {
		"new": _on_new_file_pressed, "newfile": _on_new_file_pressed,
		"open": _on_open_project_pressed, "openfile": _on_open_project_pressed, "openproject": _on_open_project_pressed,
		"save": _quick_save_project, "saveproject": _quick_save_project,
		"saveas": _on_save_project_pressed, "saveprojectas": _on_save_project_pressed,
		"closetab": _dropdown_close_tab, "close": _dropdown_close_tab, "closefile": _dropdown_close_tab,
		"importpng": _on_import_png_pressed, "importimage": _on_import_png_pressed, "import": _on_import_png_pressed,
		"exportpng": _on_export_pressed, "exportimage": _on_export_pressed, "export": _on_export_pressed,
		"exportlayer": _on_export_layer_pressed, "exportlayerpng": _on_export_layer_pressed,
		"exportgif": _on_export_gif_pressed,
		"exportspritesheet": _on_export_spritesheet_pressed, "spritesheet": _on_export_spritesheet_pressed,
		"importpalette": _on_import_palette_pressed, "exportpalette": _on_export_palette_pressed,
		"newpalette": _on_new_palette_pressed,
		"quit": _request_quit, "exit": _request_quit,
		"undo": undo, "redo": redo,
		"selectall": _execute_command.bind("select_all"),
		"clear": clear_canvas, "clearcanvas": clear_canvas,
		"replacecolor": _on_replace_color_pressed,
		"grid": _execute_command.bind("toggle_grid"), "togglegrid": _execute_command.bind("toggle_grid"), "showgrid": _execute_command.bind("toggle_grid"),
		"mirror": _execute_command.bind("toggle_mirror_x"), "mirrorleftright": _execute_command.bind("toggle_mirror_x"), "mirrorx": _execute_command.bind("toggle_mirror_x"),
		"mirrortopbottom": _execute_command.bind("toggle_mirror_y"), "mirrory": _execute_command.bind("toggle_mirror_y"),
		"tilepreview": _execute_command.bind("toggle_tile_preview"),
		"resetview": _reset_view,
		"layoutmode": _execute_command.bind("toggle_layout_mode"),
		"settings": _toggle_options_menu, "options": _toggle_options_menu,
	}

func _dropdown_has_action(key: String) -> bool:
	return _dropdown_actions().has(key)

func _dropdown_shortcut_text(key: String) -> String:
	match key:
		"save", "saveproject":
			return "Ctrl+%s" % _key_name(shortcut_save_project)
		"saveas", "saveprojectas":
			return "Ctrl+Shift+%s" % _key_name(shortcut_save_project)
		"exportpng", "exportimage", "export":
			return "Ctrl+%s" % _key_name(shortcut_export_png)
		"undo":
			return "Ctrl+%s" % _key_name(shortcut_undo)
		"redo":
			return "Ctrl+%s" % _key_name(shortcut_redo)
		"selectall":
			return "Ctrl+A"
		"grid", "togglegrid", "showgrid":
			return _key_name(shortcut_toggle_grid)
		"mirror", "mirrorleftright", "mirrorx":
			return _key_name(shortcut_mirror)
		"mirrortopbottom", "mirrory":
			return "Shift+%s" % _key_name(shortcut_mirror)
		"tilepreview":
			return _key_name(shortcut_tile_preview)
		"layoutmode":
			return "Ctrl+%s" % _key_name(shortcut_layout_mode)
		"settings", "options":
			return "Ctrl+%s" % _key_name(shortcut_options_menu)
	return ""

func _on_dropdown_index_pressed(index: int, popup: PopupMenu) -> void:
	var actions: Dictionary = _dropdown_actions()
	var key: String = _dropdown_action_key(popup.get_item_text(index))
	if actions.has(key):
		(actions[key] as Callable).call()

func _dropdown_close_tab() -> void:
	_on_file_tab_close_pressed(current_doc)

# ===========================================================================
# Ribbon (Fusion 360 style): a TabContainer named "Ribbon". Each child of it is
# one tab (its node name is the tab title) holding that tab's tools. Buttons
# keep working wherever they are, because the script finds them by name.
# The script remembers the last open tab and gives tabs icons from Dropdown Icons.
# ===========================================================================

const RIBBON_SAVE_PATH := "user://ribbon.cfg"

var ribbon: TabContainer

func _bind_ribbon() -> void:
	ribbon = _find_named(["Ribbon", "RibbonTabs", "RibbonContainer"]) as TabContainer
	if ribbon == null:
		return
	ribbon.focus_mode = Control.FOCUS_NONE
	ribbon.get_tab_bar().focus_mode = Control.FOCUS_NONE
	for i in range(ribbon.get_tab_count()):
		if ribbon.get_tab_icon(i) == null:
			var tex: Texture2D = _dropdown_icon_for(ribbon.get_tab_title(i))
			if tex:
				ribbon.set_tab_icon(i, tex)
				if dropdown_icon_size > 0:
					ribbon.get_tab_bar().set_tab_icon_max_width(i, dropdown_icon_size)
	var cfg := ConfigFile.new()
	if cfg.load(RIBBON_SAVE_PATH) == OK:
		var saved: String = String(cfg.get_value("ribbon", "tab", ""))
		for i in range(ribbon.get_tab_count()):
			if ribbon.get_tab_title(i) == saved:
				ribbon.current_tab = i
				break
	if not ribbon.tab_changed.is_connected(_on_ribbon_tab_changed):
		ribbon.tab_changed.connect(_on_ribbon_tab_changed)

func _on_ribbon_tab_changed(idx: int) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ribbon", "tab", ribbon.get_tab_title(idx))
	cfg.save(RIBBON_SAVE_PATH)

# ===========================================================================
# Button copies: the same button in several places (e.g. a PencilButton in both
# the Ribbon and the Tools panel). The script hooks up one of them (the "main"
# one); every other button with the same name, or the same name plus a number
# ("DrawButton2", what Ctrl+D makes), acts as a copy of it:
#   - clicking a copy does exactly what clicking the main one does
#   - copies show the same pressed / disabled state (e.g. the active tool)
#   - if the main button's icon changes (Play <-> Pause), copies follow
#   - a MenuButton copy gets the main one's items if it has none of its own
# ===========================================================================

var button_copies: Array[Dictionary] = []  # {"copy": BaseButton, "main": BaseButton, "icon": Texture2D}
var copy_button_groups: Dictionary = {}  # main ButtonGroup -> the copies' ButtonGroup

func _bind_button_copies() -> void:
	button_copies = []
	var all_buttons: Array[BaseButton] = []
	for node in find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if b == null or String(b.name).begins_with("@") or b is ColorPickerButton or b is OptionButton:
			continue
		if options_menu and options_menu.is_ancestor_of(b):
			continue
		if _layout_is_generated(b):
			continue
		all_buttons.append(b)

	# Main buttons: the ones the script connected to.
	var mains: Dictionary = {}  # name -> BaseButton
	for b in all_buttons:
		if _button_is_hooked_up(b) and not mains.has(String(b.name)):
			mains[String(b.name)] = b

	for b in all_buttons:
		var main_btn: BaseButton = null
		var n: String = String(b.name)
		if mains.has(n):
			main_btn = mains[n]
		else:
			var base_name: String = n.rstrip("0123456789")
			if base_name != n and mains.has(base_name):
				main_btn = mains[base_name]
		if main_btn == null or main_btn == b or b.has_meta("button_copy_of"):
			continue
		_link_button_copy(b, main_btn)

func _button_is_hooked_up(b: BaseButton) -> bool:
	for sig in ["pressed", "toggled", "button_down", "button_up"]:
		for conn in b.get_signal_connection_list(sig):
			var cb: Callable = conn["callable"]
			if cb.get_object() == self:
				return true
	var mb := b as MenuButton
	if mb:
		for sig in ["id_pressed", "index_pressed"]:
			for conn in mb.get_popup().get_signal_connection_list(sig):
				var cb2: Callable = conn["callable"]
				if cb2.get_object() == self:
					return true
	return false

func _link_button_copy(copy: BaseButton, main_btn: BaseButton) -> void:
	copy.set_meta("button_copy_of", main_btn)
	copy.focus_mode = Control.FOCUS_NONE
	if copy.tooltip_text.strip_edges() == "":
		copy.tooltip_text = main_btn.tooltip_text
	if main_btn.toggle_mode:
		copy.toggle_mode = true
	# A copy made with Ctrl+D shares the main button's ButtonGroup, so pressing it would
	# un-press the main one. Copies get their own matching group instead.
	if copy.button_group != null and copy.button_group == main_btn.button_group:
		if not copy_button_groups.has(main_btn.button_group):
			var g := ButtonGroup.new()
			g.allow_unpress = main_btn.button_group.allow_unpress
			copy_button_groups[main_btn.button_group] = g
		copy.button_group = copy_button_groups[main_btn.button_group]
	var main_menu := main_btn as MenuButton
	var copy_menu := copy as MenuButton
	if main_menu and copy_menu:
		# Same items (if it has none of its own); choosing one acts on the main menu.
		var src: PopupMenu = main_menu.get_popup()
		var dst: PopupMenu = copy_menu.get_popup()
		if dst.item_count == 0:
			for i in range(src.item_count):
				if src.is_item_separator(i):
					dst.add_separator(src.get_item_text(i))
					continue
				dst.add_item(src.get_item_text(i), src.get_item_id(i))
				var j: int = dst.item_count - 1
				dst.set_item_icon(j, src.get_item_icon(i))
				dst.set_item_as_checkable(j, src.is_item_checkable(i))
				dst.set_item_as_radio_checkable(j, src.is_item_radio_checkable(i))
				dst.set_item_tooltip(j, src.get_item_tooltip(i))
		dst.id_pressed.connect(func(id: int): src.id_pressed.emit(id))
		dst.index_pressed.connect(func(idx: int): src.index_pressed.emit(idx))
		copy_menu.about_to_popup.connect(func():
			main_menu.about_to_popup.emit()  # lets the script update ticks first
			for i in range(mini(src.item_count, dst.item_count)):
				dst.set_item_checked(i, src.is_item_checked(i))
			if main_btn == drag_button:
				# The Drag menu opens to the side; do the same for its copy.
				var sp: Vector2 = copy_menu.get_screen_position()
				var w: float = copy_menu.size.x * copy_menu.get_global_transform_with_canvas().get_scale().x
				dst.position = Vector2i(int(sp.x + w), int(sp.y))
		)
	else:
		copy.pressed.connect(_on_button_copy_pressed.bind(copy, main_btn))
	button_copies.append({"copy": copy, "main": main_btn, "icon": main_btn.get("icon")})

func _on_button_copy_pressed(copy: BaseButton, main_btn: BaseButton) -> void:
	if not is_instance_valid(main_btn) or main_btn.disabled:
		return
	if main_btn.toggle_mode:
		var want: bool = copy.button_pressed if copy.toggle_mode else not main_btn.button_pressed
		var had_pressed_hook: bool = false
		for conn in main_btn.get_signal_connection_list("pressed"):
			if (conn["callable"] as Callable).get_object() == self:
				had_pressed_hook = true
		if main_btn.button_pressed != want:
			main_btn.button_pressed = want  # fires "toggled" like a real click
		if had_pressed_hook:
			main_btn.pressed.emit()
	else:
		main_btn.pressed.emit()
	_sync_button_copies()

# Every frame: copies show what the main button shows.
func _sync_button_copies() -> void:
	for link in button_copies:
		var copy := link["copy"] as BaseButton
		var main_btn := link["main"] as BaseButton
		if not is_instance_valid(copy) or not is_instance_valid(main_btn):
			continue
		if main_btn.toggle_mode and copy.button_pressed != main_btn.button_pressed:
			copy.set_pressed_no_signal(main_btn.button_pressed)
		if copy.disabled != main_btn.disabled:
			copy.disabled = main_btn.disabled
		var main_icon = main_btn.get("icon")
		if main_icon != link["icon"]:
			link["icon"] = main_icon
			if copy is Button:
				(copy as Button).icon = main_icon
			copy.tooltip_text = main_btn.tooltip_text
