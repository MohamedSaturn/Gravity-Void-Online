class_name FFAUIStyle
extends RefCounted
## Shared look for the pause menu and the results dialog.
## Colors follow the game's navy panels (PowerControleBox) and GameTheme.

const ACCENT := Color(0.42, 0.5, 0.96)
const GOLD := Color(1.0, 0.84, 0.35)
const TEXT_DIM := Color(0.72, 0.76, 0.9, 0.85)

const COL_PRIMARY := Color(0.36, 0.46, 0.92)
const COL_SECONDARY := Color(0.17, 0.21, 0.38)
const COL_DANGER := Color(0.55, 0.2, 0.23)

static func card_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0738, 0.11628, 0.18, 0.98)
	sb.border_color = Color(0.3, 0.36, 0.62, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(16)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 28
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 28
	sb.content_margin_bottom = 30
	return sb

static func _button_box(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	return sb

## kind: "primary" | "secondary" | "danger"
static func make_button(text: String, kind: String = "secondary", min_size: Vector2 = Vector2(0, 58)) -> Button:
	var base := COL_SECONDARY
	match kind:
		"primary": base = COL_PRIMARY
		"danger": base = COL_DANGER
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE   # Space / Enter (dash key) must not click a button
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_stylebox_override("normal", _button_box(base))
	b.add_theme_stylebox_override("hover", _button_box(base.lightened(0.14)))
	b.add_theme_stylebox_override("pressed", _button_box(base.darkened(0.2)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

static func make_label(text: String, size: int, color: Color = Color(0.94, 0.94, 0.94)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Shared dark field styling for all menu and lobby text inputs.
static func style_line_edit(edit: LineEdit, min_height: int = 54, font_size: int = 22) -> LineEdit:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.035, 0.05, 0.105, 0.96)
	normal.border_color = Color(0.28, 0.34, 0.55, 0.9)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(9)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 9
	normal.content_margin_bottom = 9
	var focused := normal.duplicate() as StyleBoxFlat
	focused.border_color = ACCENT
	focused.bg_color = Color(0.045, 0.065, 0.14, 1.0)
	edit.custom_minimum_size = Vector2(edit.custom_minimum_size.x, min_height)
	edit.add_theme_font_size_override("font_size", font_size)
	edit.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0))
	edit.add_theme_color_override("font_placeholder_color", TEXT_DIM)
	edit.add_theme_color_override("caret_color", Color(0.95, 0.96, 1.0))
	edit.add_theme_color_override("selection_color", Color(0.35, 0.46, 0.9, 0.6))
	edit.add_theme_stylebox_override("normal", normal)
	edit.add_theme_stylebox_override("focus", focused)
	edit.add_theme_stylebox_override("read_only", normal)
	return edit

## Small colored bar under titles.
static func make_accent_line(color: Color = ACCENT) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(90, 5)
	r.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func make_backdrop() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.02, 0.03, 0.08, 0.66)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func make_center() -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
