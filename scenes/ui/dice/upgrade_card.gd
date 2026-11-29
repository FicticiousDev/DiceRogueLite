class_name UpgradeCard
extends PanelContainer

## A face upgrade on a card, for the shop (UpgradeOffer): "+1" over its name and what it does, with a button.
## Same button API as DieCard and EquipmentCard.

signal button_pressed

const ACCENT: Color = Color(1.0, 0.82, 0.35)

var button: Button


static func create(width: float, button_text: String) -> UpgradeCard:
	var card := UpgradeCard.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14)
	style.border_color = ACCENT
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	box.add_child(_label(tr_static("UPGRADE_CARD_SIGN"), 72, ACCENT))
	box.add_child(_label(tr_static("UPGRADE_CARD_NAME"), 28, Color.WHITE))
	var description := _label(tr_static("UPGRADE_CARD_DESC"), 20, Color(0.7, 0.7, 0.75))
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size.x = width
	box.add_child(description)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(spacer)
	card.button = Button.new()
	card.button.text = button_text
	card.button.custom_minimum_size = Vector2(0, 38)
	card.button.add_theme_font_size_override("font_size", 22)
	card.button.pressed.connect(card.button_pressed.emit)
	box.add_child(card.button)
	return card


static func tr_static(key: String) -> String:
	return TranslationServer.translate(key)


static func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
