// Hikari outline for cut-out surfaces (hair cards, lace).
shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled, fog_disabled;

#define HIKARI_ALPHA_SCISSOR
#include "hikari_outline.gdshaderinc"
