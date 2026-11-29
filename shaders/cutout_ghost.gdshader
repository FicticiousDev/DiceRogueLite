shader_type spatial;
render_mode cull_disabled;

// See-through cut-out for previews of where a piece will be (Cutout.opacity < 1).
#define GHOST
#include "res://shaders/cutout.gdshaderinc"
