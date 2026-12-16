class_name HikariWorldSource
extends Resource
## Where HikariWorld gets the world from. Extend it: a procedural generator, or a loader of chunk scenes baked in
## the editor.
##
## The world is a quadtree of square nodes. Level 0 is a chunk with full detail (chunk_size metres: terrain,
## objects, collision); every level above covers four nodes of the level below with one simplified mesh (terrain
## and merged objects in a single draw). HikariWorld shows coarse nodes far away and splits them into finer ones as
## the camera comes closer.
##
## build_node() runs on worker threads: build the subtree there (meshes, MultiMeshes) without adding it to the scene
## tree, and do not touch nodes that are in the tree. Collision is made on the main thread from the heights you put
## in the "hikari_collision" meta of a chunk (see HikariWorld._attach).


## Builds node (p_level, p_index): its content in local coordinates (0..p_size on x and z; y absolute height), as a
## Node3D that is not in the tree. Level 0 is a full-detail chunk. Return null when there is nothing there.
func build_node(_level: int, _index: Vector2i, _size: float) -> Node3D:
	return null


## Ground height at an absolute position (metres), for placing the camera, characters and the like. Must be safe to
## call from any thread.
func height_at(_x: float, _z: float) -> float:
	return 0.0
