class_name UITheme
extends RefCounted

## The shared UI theme. Every top-most Control (one whose parent isn't a Control) gets it explicitly, so a change to the theme
## reaches the whole UI from one place; theme overrides on individual nodes still win. Scenes assign it in the editor, UI built
## in code uses [method watch] or [method apply].

const BASE: Theme = preload("res://themes/base_theme.tres")


## Gives [param root]'s Control children [constant BASE] now and as they are added. Call it first in a CanvasLayer's _ready().
static func watch(root: Node) -> void:
	for child in root.get_children():
		apply(child)
	root.child_entered_tree.connect(UITheme.apply)


## Assigns [constant BASE] to [param node] if it is a Control without a theme.
static func apply(node: Node) -> void:
	if node is Control and node.theme == null:
		node.theme = BASE


## Makes single-line [param label] shrink its font from [param max_size] down to [param min_size] to fit its width, instead of
## growing (longer translations). Clipped below that. The width must come from the layout (a fixed-width card or minimum size).
static func fit_label(label: Label, max_size: int, min_size: int = 14) -> void:
	label.clip_text = true
	label.resize_font_to_fit = true
	label.maximum_font_size = max_size
	label.minimum_font_size = min_size
