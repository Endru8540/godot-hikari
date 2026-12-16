class_name HikariGIData
extends Resource
## Probes baked by HikariGI (save it as a .res file to keep a bake).

## Corner of the box (world) and its size (meters).
@export var origin := Vector3.ZERO
@export var size := Vector3.ONE
## Probes per axis.
@export var grid := Vector3i(2, 2, 2)
## Times of day (hours) the sun bounce was baked for, in order.
@export var times := PackedFloat32Array()
## Sky visibility per probe: (a, b.x, b.y, b.z), V(n) = a + b . n.
@export var sky := PackedFloat32Array()
## Sun bounce per baked time and probe (time slabs one after another): (r, g, b, d.x) and (d.y, d.z, 0, 0).
@export var bounce_a := PackedFloat32Array()
@export var bounce_b := PackedFloat32Array()
