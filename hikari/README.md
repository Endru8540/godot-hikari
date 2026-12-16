# Hikari

Hikari is a rendering method for this Godot fork, built on top of the Mobile renderer. It targets anime-style
open-world games on phones and PCs: many positional lights without per-object limits, and lower video memory use
on tile-based GPUs.

Select it with `--rendering-method hikari`, or in `project.godot`:

```ini
[rendering]
renderer/rendering_method="hikari"
renderer/rendering_method.mobile="hikari"
```

Base: Godot 4.8 RC (`master` at `300b860b`, 2026-12-09).

## What changed

| Change | Applies to | Effect |
| --- | --- | --- |
| Z-binned light culling (`HikariLightBinner`) | Hikari | Omni, spot and area lights are culled per pixel from 1024 depth bins and 32x32 px tile bit masks (Drobot, SIGGRAPH 2017). No limit of 8 lights per object, no per-object light pairing on the CPU, no pipeline variants per light count. With subgroup support the walk is scalarized like Forward+. |
| Transient MSAA buffers | Mobile, Hikari | Multisampled color and depth are created as transient attachments, so tile-based GPUs keep them in tile memory. |
| Sparse blend shapes | Forward+, Mobile, Hikari | Per vertex, only the shapes that change it are stored. Readback rebuilds the exact dense data. |
| Instanced batches (`HIKARI_INSTANCING`) | Hikari | Equal surfaces of different objects (same pipeline, material, geometry, cull mode) are drawn as instances of one draw call. 600 props: 598 draws become 35, identical image. |
| Character shadow map | Hikari | Geometry on `rendering/hikari/shadows/character_shadow_layer` (HikariToonRig puts characters there) near the camera casts the sun's shadow into its own map (2048 px by default) fitted around the characters, instead of the cascades: sharp self-shadowing and ground shadows. |
| Hikari tonemapper | All RD + GLES3 | `Environment.TONE_MAPPER_HIKARI`: hue-preserving, untouched below 60% of the output range (cel colors stay as painted), smooth shoulder to white, gentle whitening of the brightest highlights. |
| Positional shadow budget (opt-in) | Hikari | `rendering/hikari/shadows/positional_shadow_updates_per_frame`: at most N lights get their shadow rendered again per frame, longest waiting first. |
| Uncapped presentation on Android | All | V-Sync Disabled uses mailbox when immediate is missing; Swappy frame pacing only with V-Sync. |
| GPU streaming steps | Forward+, Mobile, Hikari | Streamed textures copy resident mipmaps on the GPU. Dropping detail reads nothing from disk; adding detail reads only the new levels. |

## World effects (FX, `hikari/PLAN_FX.md`)

| Effect | Where | Phone cost (Adreno 810) |
| --- | --- | --- |
| Effect buffers (frame split, depth, normals, Hi-Z, velocity) | Hikari | only when an effect needs them |
| Mobile TAA, FSR 1 fused with the tonemapper (single pass + sharpening) | Hikari | TAA instead of MSAA 4x: about -9 ms |
| Water `HikariWater` (FFT flipbook, mirror SSR, glitter, caustics, foam) | kit + engine | 3.2-3.5 ms |
| Physical sky, `HikariAtmosphere` (time of day, haze), sun rays | kit + engine | rays about 0.6 ms |
| `HikariGrade` LUT, vignette, grain, chromatic aberration, motion blur | kit + engine | grade +0.4 ms, motion blur about 2 ms |
| Probe GI `HikariGI` (sky occlusion + time-of-day sun bounce) | kit + engine | 0.6 ms per vertex (mobile default), about 3 ms per pixel |
| Motion vector pass without lighting; outlines cast no shadows | Hikari | free; pixel-identical / near-identical |

How to use all of it: **`hikari/HIKARI_GUIDE.md`**. Next: **`hikari/PLAN_WORLD.md`** (open world).

## Settings

| Setting | Default | Notes |
| --- | --- | --- |
| `rendering/hikari/memory/transient_msaa` | `true` | Requires depth resolve support for the depth buffer. Compositor effects cannot read the MSAA buffers. |
| `rendering/hikari/memory/sparse_blend_shapes` | `true` | Used only when the sparse layout is under 75% of the dense one. |
| `rendering/hikari/memory/gpu_texture_streaming` | `true` | Textures that need a format conversion keep the full reload. |

## Verification (lavapipe, software Vulkan)

All images were rendered by this build with `hikari/tests`. Pixel values are 8-bit sRGB.

| Test | Result |
| --- | --- |
| 1, 5 lights on one floor; 1, 60 lights on small objects (<= 8 per object) | Hikari identical to Mobile (max difference 0-7 on 2 pixels) |
| 96 lights on one floor | Hikari vs Forward+: max difference 9, mean 0.47. Mobile shows only 8 lights. |
| Blend shapes, 60 shapes x 4096 vertices | 150 KiB instead of 4800 KiB; exact readback; render identical to dense (max 2) |
| Streaming 512 px texture: mip 3 -> 4 -> 0 | GPU path identical to the full reload at every step; both steps done on the GPU |

![Mobile, Hikari, Forward+ with 96 lights](lights_96_mobile_hikari_forwardplus.png)

Device measurements: see the tables in `HIKARI_GUIDE.md` (Nothing Phone 3a, Adreno 810). PC (RTX 5060 Laptop) run of the FX build: pending.
lavapipe has no lazily allocated memory, so transient MSAA is exercised for correctness only.

## Running the tests

```sh
cd hikari/tests/lights
godot --path . --rendering-method hikari --script lights_test.gd -- out.png 96 spread
godot --path . --rendering-method hikari --script blend_test.gd -- out.png 1 normalized
python3 compare.py a.png b.png

cd ../streaming
godot --headless --path . --import
godot --path . --rendering-method hikari --verbose --script stream_test.gd -- /tmp/stream 1
```

## Hikari Toon (`hikari/toon/`)

Anime shaders and the `HikariToonRig` node for VRoid/VRM characters. They run on stock Godot 4.5+ as well.

- Cel ramp with a shadow tint, with ambient light flattened through `BENT_NORMAL_MAP`.
- Face shaded with sphere normals, plus an optional Genshin-style SDF shadow map.
- Kajiya-Kay hair highlights.
- Rim light.
- Outlines with a constant pixel width, as an inverted hull. `HikariOutlineNormals` bakes smoothed normals into CUSTOM0 so the hull does not break at hard edges; enable the kit as a plugin (copy `hikari/toon` to `addons/hikari_toon`) to get the "hikari/smooth_outline_normals" scene import option.
- Eyes and brows drawn through the hair, using the stencil buffer.

Alpha cut-out is a compile-time variant (`hikari_toon_cutout`), so opaque surfaces keep early-Z on tile-based GPUs.

Testing note: lavapipe miscompiles some FP16 shaders in the Mobile and Hikari renderers, which shows up as missing direct light. Run tests with `HIKARI_DEBUG_NO_FP16=1`.
