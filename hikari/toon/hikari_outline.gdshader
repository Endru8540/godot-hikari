// Hikari outline: inverted hull with a constant width in pixels that thins out with distance.
// Use it as next_pass of a character material.
shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled, fog_disabled;

#include "hikari_outline.gdshaderinc"
