// Hikari toon: cut-out surfaces (lace, hair clips, ragged cloth), double-sided.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#define HIKARI_ALPHA_SCISSOR
#include "hikari_toon_surface.gdshaderinc"
