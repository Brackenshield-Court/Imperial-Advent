class_name GameTheme
extends RefCounted
## Dark sci-fi theme built entirely in code. No fonts or assets are loaded.

const BACKGROUND: Color = Color(0.05, 0.06, 0.09)
const PANEL: Color = Color(0.09, 0.11, 0.16)
const PANEL_BORDER: Color = Color(0.18, 0.22, 0.32)
const TEXT: Color = Color(0.86, 0.89, 0.94)
const TEXT_DIM: Color = Color(0.55, 0.60, 0.70)
const ACCENT: Color = Color(0.30, 0.72, 0.95)
const BUTTON: Color = Color(0.13, 0.16, 0.23)
const BUTTON_HOVER: Color = Color(0.18, 0.23, 0.33)
const BUTTON_PRESSED: Color = Color(0.16, 0.36, 0.50)
const GOOD: Color = Color(0.30, 0.78, 0.45)
const WARN: Color = Color(0.95, 0.70, 0.25)
const BAD: Color = Color(0.90, 0.32, 0.30)
const RADIUS: int = 4


static func box(color: Color, border: Color = PANEL_BORDER, margin: int = 6) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(RADIUS)
	style.set_content_margin_all(margin)
	return style


static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 14

	theme.set_stylebox("panel", "PanelContainer", box(PANEL))
	theme.set_stylebox("panel", "Panel", box(PANEL))
	theme.set_color("font_color", "Label", TEXT)

	for type: String in ["Button", "MenuButton", "OptionButton"]:
		theme.set_stylebox("normal", type, box(BUTTON))
		theme.set_stylebox("hover", type, box(BUTTON_HOVER, ACCENT))
		theme.set_stylebox("pressed", type, box(BUTTON_PRESSED, ACCENT))
		theme.set_stylebox("hover_pressed", type, box(BUTTON_PRESSED, ACCENT))
		theme.set_stylebox("disabled", type, box(PANEL))
		theme.set_stylebox("focus", type, box(Color(0, 0, 0, 0), ACCENT))
		theme.set_color("font_color", type, TEXT)
		theme.set_color("font_hover_color", type, Color.WHITE)
		theme.set_color("font_pressed_color", type, ACCENT)
		theme.set_color("font_disabled_color", type, TEXT_DIM)
		theme.set_font_size("font_size", type, 14)

	theme.set_stylebox("panel", "PopupMenu", box(PANEL))
	theme.set_stylebox("hover", "PopupMenu", box(BUTTON_HOVER, ACCENT, 4))
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_color("font_hover_color", "PopupMenu", Color.WHITE)

	theme.set_stylebox("panel", "ItemList", box(PANEL, PANEL_BORDER, 4))
	theme.set_color("font_color", "ItemList", TEXT)

	theme.set_stylebox("background", "ProgressBar", box(BUTTON, PANEL_BORDER, 0))
	theme.set_stylebox("fill", "ProgressBar", box(ACCENT, ACCENT, 0))

	theme.set_color("font_color", "CheckButton", TEXT)
	return theme
