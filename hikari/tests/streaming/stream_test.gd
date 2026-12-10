extends SceneTree
# Steps a streamed texture to mip 4 and back to full resolution, saving a screenshot after each step.
# Usage: godot --path . --script stream_test.gd -- <out_prefix> <gpu_streaming:0|1>

var step := 0
var frames := 0
var tex: Texture2D
var prefix := "/tmp/stream"

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		prefix = args[0]
	ProjectSettings.set_setting("rendering/hikari/memory/gpu_texture_streaming", args.size() < 2 or args[1] == "1")
	TextureStreaming.min_lod_override = 0
	TextureStreaming.max_lod_override = 0
	tex = load("res://tex.png")
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.centered = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(sprite)
	process_frame.connect(_on_frame)

func _shot(name: String) -> void:
	root.get_texture().get_image().save_png("%s_%s.png" % [prefix, name])

func _on_frame() -> void:
	frames += 1
	if frames < 10:
		return
	frames = 0
	match step:
		0:
			TextureStreaming.flush_texture_streaming()
		1:
			_shot("full")
			TextureStreaming.min_lod_override = 4
			TextureStreaming.max_lod_override = 4
			TextureStreaming.flush_texture_streaming()
		2:
			_shot("mip4")
			TextureStreaming.min_lod_override = 0
			TextureStreaming.max_lod_override = 0
			TextureStreaming.flush_texture_streaming()
		3:
			_shot("back")
			print("HIKARI_TEST stream done")
			quit()
	step += 1
