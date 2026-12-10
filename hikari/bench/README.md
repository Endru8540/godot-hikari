# Hikari Bench

A rendering benchmark that runs the same scene on stock Godot 4.8 and on the Hikari fork.

## What it measures

There are five cumulative stages. Each one warms up for 3 s and is then measured for 10 s, with V-Sync off and no FPS cap:

1. 8 VRoid characters (CC0 model AvatarSample_D) with anime shading (Hikari Toon: cel shading, hair highlights, rim light, outlines, eyes drawn over hair), animated face blend shapes and bones.
2. Adds 192 omni and spot lights.
3. Adds shadows: the sun with 4 cascades, plus 8 omni lights.
4. Adds 4000 objects.
5. Adds MSAA 4x.
6. Renders 3D at 0.67 resolution with the FSR upscaler, as mobile games do.

For each stage the benchmark records:

- average FPS and 1% low;
- draw calls of shadow passes separately;
- average and 99th-percentile frame time;
- render CPU and GPU time (`viewport_get_measured_render_time_*`);
- script time;
- draw calls, objects and primitives per frame;
- VRAM (total, textures, buffers).

**Score** = 10 × the geometric mean, over the stages, of 1000 / frame cost. The frame cost is the busier of the GPU time and the CPU time (rendering + scripts). It shows what the hardware can do, so V-Sync and the display's refresh rate cannot hide differences. The second score uses the FPS actually shown. Higher is better for both.

V-Sync is off. On Android, the benchmark asks for mailbox presentation and turns off frame pacing (Swappy), so it is not held to 60/30/20 FPS.

When the run ends, the table appears on screen, with buttons to look around the scene (the state of the last stage), to switch the 3D render scale between 67% and 100%, and to run again. Free camera: drag to rotate, wheel or pinch to zoom, right/middle drag or two fingers to pan, WASD/QE to move, +/- to zoom. The JSON is saved to `user://hikari_bench_<method>_<date>.json` and printed to the console as a `HIKARI_BENCH_RESULT {...}` line. On a PC, a copy is also written next to the executable.

## PC

The same project runs on both builds; only the rendering method changes:

```
# stock Godot 4.8 (Mobile, then Forward+)
godot --path hikari_bench --rendering-method mobile -- --exit
godot --path hikari_bench --rendering-method forward_plus -- --exit
# Hikari fork
godot-hikari --path hikari_bench --rendering-method hikari -- --exit
```

On first launch, open the project in the editor once, or run `--import`.

Flags after `--`:

- `--exit` quits when the run finishes.
- `--quick` is a short run (1+2 s per stage), for checking only.
- `--res=1920x1080` sets the window size; `--fullscreen` uses the whole screen at its own resolution.
- `--stage=N` sets up stages 1 to N at once and measures only stage N.
- `--objects=N` changes the number of objects of stage 4 (for CPU tests).

Engine flags before `--` that the benchmark uses:

- `--gpu-profile` turns on the engine's GPU timestamps. The benchmark then also records the GPU time of each render pass (`gpu_passes` in the JSON, top passes on the result screen). On Android, put it in the export preset's command line arguments.

You can also set the `HIKARI_BENCH_SHOTS=<folder>` environment variable to save a screenshot of each stage.

## Phone

`hikari_bench_hikari.apk` is built with the Hikari fork. For a comparison on stock Godot, export the project to Android from the stock 4.8 editor with the rendering method set to Mobile.

The results stay in the app's user:// folder. They are easiest to read with `adb logcat -s godot | grep HIKARI_BENCH`.

## Hikari Toon

The `hikari_toon/` folder is the Hikari toon kit from `hikari/toon` (a symbolic link in the repository; copy the folder if your system does not follow links). It holds anime shaders that work on stock Godot 4.5+ too:

- a cel ramp with a shadow tint, and flat ambient light;
- a face shaded with sphere normals (an SDF face shadow map is optional);
- Kajiya-Kay hair highlights;
- rim light;
- outlines with a constant pixel width;
- eyes and brows drawn through the hair, using the stencil buffer.

To use it, add a `HikariToonRig` node as a child of a VRoid/VRM character. It replaces the materials and shares them between copies of the character.

To compare with the original unlit materials, set `TOON_SHADING := false` in bench.gd.
