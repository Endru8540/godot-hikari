# Hikari: план разработки и рабочие заметки

Живой документ: что сделано, что дальше и как всё собирать и проверять. Обновлять после каждого этапа.
Последнее обновление: 2026-12-10, коммит `e05c479`.

## 1. Цель

Рендер для аниме-игры на Godot 4 в духе Genshin Impact, Arknights: Endfield, Wuthering Waves.

- Возможности уровня Forward+.
- Производительность не хуже Mobile, а лучше.
- Очень аккуратная работа с памятью (VRAM, RAM) и нагрузкой CPU и GPU, на телефонах и на ПК.
- Дополнительные возможности для аниме-стиля.
- Чистый, качественный код без хаков.

Тестовое железо пользователя:

- его ПК;
- Nothing Phone 3a (Snapdragon 7s Gen 3, Adreno 710).

Мерить: мс кадра и максимальный FPS без ограничений.

Сравнение: тот же проект на обычном Godot 4.8 (Mobile и Forward+) и на форке (`hikari`).

## 2. Репозиторий и окружение

- Форк: https://github.com/Endru8540/godot-hikari (публичный).
  - Ветка: `hikari/dev`, remote `hikari`.
  - Пушить только туда.
- База: Godot 4.8 RC, `master` @ `300b860b` (2026-12-09).
- Пути в рабочем окружении:
  - `/home/claude/godot` — основной клон; симлинк `/home/claude/godot-hikari`.
  - `/home/claude/godot-android` — git worktree той же ветки для Android-сборки.
  - `/home/claude/hikari_bench` — проект бенчмарка (stock-совместимый, rendering_method=mobile).
  - `/home/claude/bench_apk` — копия бенчмарка для APK (rendering_method=hikari, export_presets.cfg).
  - `/home/claude/keys/` — тестовый ключ подписи APK (данные доступа — в локальном `/home/claude/NOTES_LOCAL.md`, не в репозитории).
  - `/home/claude/out` — отправленные пользователю файлы.
  - `/home/claude/logs` — логи сборок.
- Коммиты:
  - короткий заголовок `Hikari: ...` и тело с причиной;
  - трейлеры `Co-Authored-By` и `Claude-Session` (см. system-reminder);
  - перед коммитом прогонять `clang-format` (C++) и стиль GLSL `misc/utility/clang_format_glsl.yml`.

### Сборка

```sh
# Редактор Linux (инкрементально ~1 мин, если менялся один файл)
cd /home/claude/godot && scons platform=linuxbsd target=editor linker=lld -j2

# Android-шаблон arm64 (полная ~45 мин, инкрементально быстрее)
cd /home/claude/godot-android && git pull/checkout hikari/dev
ANDROID_HOME=/opt/android-sdk scons platform=android target=template_release arch=arm64 -j2
cd platform/android/java && ./gradlew generateGodotTemplates   # -> bin/android_release.apk

# Экспорт APK бенчмарка
cd /home/claude/bench_apk && godot --headless --path . --export-release "Android" /home/claude/out/hikari_bench_hikari.apk
```

- Android SDK лежит в `/opt/android-sdk`:
  - build-tools 36.0.0, platforms;android-36;
  - NDK 29.0.14206865, cmake 3.22.1.
- JDK 21.
- В `~/.config/godot/editor_settings-4.8.tres`:
  - `export/android/android_sdk_path = "/opt/android-sdk"`;
  - путь к java.
- Шаблон в пресете подключается через `custom_template/release`.
- Фоновые процессы убиваются через несколько минут после конца ответа, поэтому длинные сборки ждать в этом же ходу. SCons инкрементален, .o сохраняются.

### Тестирование без GPU (lavapipe)

```sh
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json
HIKARI_DEBUG_NO_FP16=1 xvfb-run -a -s "-screen 0 1280x720x24" godot --path <proj> --rendering-method hikari ...
```

- **ВАЖНО:** lavapipe неправильно компилирует часть FP16-шейдеров Mobile и Hikari, из-за чего пропадает прямой свет. Симптомы:
  - чёрные или тёмные объекты;
  - недетерминированность между запусками.
  
  Поэтому всегда запускать с `HIKARI_DEBUG_NO_FP16=1` (переключатель в `scene_shader_forward_mobile.cpp`). Forward+ не затронут.
- В логах проверять: `grep -c "Error compiling"`, `SCRIPT ERROR`, `SHADER ERROR`.
- Время GPU-таймстемпов и FPS на lavapipe бессмысленны: для оценки производительности нужны только замеры пользователя.
- `ERR_CANT_OPEN` в логе — это ALSA (звук), игнорировать.
- Сравнение картинок: `hikari/tests/lights/compare.py`. Сетки скриншотов собирать через OpenCV.

## 3. Этапы

Статусы: ✅ готово · 🟡 частично · ⏳ следующий · ⬜ не начат.

### Этап 0. Аудит движка ✅

Документ «Аудит Godot 4.8 и план аниме-рендера» (приватный, ссылка — в `/home/claude/NOTES_LOCAL.md`).

Ключевые слабые места, найденные в аудите:

- В Mobile лимит 8 omni + 8 spot + 8 area на объект (`MAX_RDL_CULL`), и на каждое количество света — свой вариант пайплайна (специализация).
- В Mobile нет авто-инстансинга (repeat).
- Кластерный буфер Forward+ занимает около 20 МиБ при 1080p, глубина делится на 32 линейных среза до z_far.
- Рендер-поток по умолчанию совпадает с главным (отдельный — экспериментальный).
- В WorkerThreadPool один общий мьютекс.
- GDScript работает на VM с Variant-регистрами (computed goto); GDCC — сторонний AOT в бете.
- MSAA-буферы не transient (был TODO в коде).
- Blend shapes хранятся плотно.
- Стриминг текстур перечитывает с диска всю цепочку мипов.

### Этап 1. Память ✅

- `e88135c` — настройки `rendering/hikari/memory/*`:
  - `transient_msaa`;
  - `sparse_blend_shapes`;
  - `gpu_texture_streaming`.
- `79c1b06` — transient MSAA:
  - `render_scene_buffers_rd.cpp`, `_use_transient_msaa()`;
  - только для mobile и hikari, только без storage;
  - для глубины нужен `SUPPORTS_FRAMEBUFFER_DEPTH_RESOLVE`.
- `dbef722` — sparse blend shapes (`mesh_storage`, `skeleton.glsl`):
  - CSR: canonical[V*K], offsets[V+1], entries (shape, K uint);
  - в буфере весов лишний float с суммой весов по порогу 0.0001;
  - канон выбирается по большинству (Boyer–Moore), разреженный формат берётся, только если он меньше 75% плотного;
  - точный readback через `_blend_shapes_make_dense`;
  - на 2D не применяется.
- `f5787fa` — шаги стриминга текстур на GPU:
  - `RD::texture_update_mipmaps`, `RS::texture_2d_create_streaming_step`;
  - `StreamedTexture::_create_streaming_step`;
  - резидентные мипы копируются через `texture_copy`, с диска читаются только новые уровни.

### Этап 2–3. Метод рендера `hikari` + z-binned свет ✅ (`afad0ba`, `3e1069f`)

- Метод `hikari` построен на forward_mobile. "hikari" принимается везде, где проверялось "mobile":
  - main, compositor, viewport, environment, camera_attributes;
  - в препроцессоре шейдеров `CURRENT_RENDERER 1`.
- `HikariLightBinner` (`forward_mobile/hikari_light_binner.*`):
  - 1024 z-бина, линейные до максимальной глубины света, а не до z_far;
  - тайлы 32 px с битовыми масками;
  - заголовок: 16 uint;
  - буфер только растёт.
- Шейдер:
  - binding 26, константа специализации `use_hikari_light_bins` (packed_2, бит 2);
  - обход скаляризован через subgroupMin/Max/Or/BroadcastFirst под `HIKARI_SUBGROUPS`;
  - ветка else — оригинальный цикл Mobile байт в байт.
- В режиме hikari:
  - пары объект–свет на CPU не строятся;
  - `get_max_lights_per_mesh() == 0`.
- Проверено: 96 источников на одном полу, Hikari против Forward+ — max 9, mean 0.47.
- Не проверено: путь без subgroups (fallback); замеры на устройствах.

### Этап 4. Аниме-шейдинг 🟡 (`e05c479`)

Готово (`hikari/toon/`, работает и на stock 4.5+):

- `hikari_toon.gdshaderinc`:
  - рампа с оттенком тени или текстура рампы;
  - мягкость края тени от отбрасываемых теней;
  - спекулярная полоса;
  - контурный свет от ключевого источника;
  - локальные источники дают мягкий wrap-свет;
  - `hikari_flat_ambient` выравнивает фоновый свет через `BENT_NORMAL_MAP`.
- Шейдеры поверхности:
  - `hikari_toon` (cull back);
  - `_double_sided`;
  - `_cutout` (`#define HIKARI_ALPHA_SCISSOR` — discard только там, где нужен, ради early-Z на TBDR).
- `hikari_toon_face`:
  - сферические нормали вокруг центра головы (instance uniforms `head_center/forward/right`);
  - опционально SDF-карта тени лица.
- `hikari_toon_hair`:
  - два сдвинутых лепестка Kajiya-Kay;
  - всегда cutout;
  - пишет stencil 2.
- Обводка `hikari_outline` (+ `_cutout`): inverted hull, толщина в пикселях, утончение с расстоянием, depth offset.
- `hikari_see_through`: глаза и брови поверх волос, stencil read equal 2, 50% прозрачности, render_priority 10.
- `HikariToonRig` (GDScript):
  - классифицирует материалы VRoid по имени (`_HAIR`, `Face_00_SKIN`, `FaceMouth`, `EyeIris`/`FaceBrow`/`Eyeline`/`Eyelash`, `_EYE`/`_FACE`, `_SKIN`/`_CLOTH`);
  - кэширует материалы статически, общие для всех копий;
  - каждый кадр обновляет параметры головы.

Осталось:

1. **Тень персонажа.** Отдельная shadow map высокого разрешения только для персонажей: узкий ортопроекционный фрустум вокруг персонажа (как в Genshin). Это настоящая энжин-работа: отдельный проход теней в forward_mobile и семплинг в toon light(). Цель — чёткая самотень на лице и одежде без повышения разрешения каскадов.
2. **Сглаженные нормали для обводки.** Запечь усреднённые нормали в CUSTOM0 или COLOR при импорте (EditorScenePostImport или опция импорта), чтобы обводка не рвалась на острых краях. Блендшейпы и скин должны сохраниться.
3. **Обводка в движке (вариант).** Вместо второго прохода inverted hull — отдельный проход по списку только для персонажей, без дублирования вызовов отрисовки на материал. Сначала замерить стоимость next_pass на телефоне.
4. **Глаза поверх волос: проверить.** Стенсил в Mobile и Hikari работает, но как выглядит сквозь чёлку, визуально не проверено.
5. **Пресеты VRM/MToon.** При наличии аддона VRM брать параметры MToon (shade color, rim, outline width) вместо значений по умолчанию.
6. **Эффекты экрана.** Мягкий bloom по маске эмиссии; цветокоррекция под аниме-тонмаппинг (свой tonemap curve, ближе к AgX/кастомной кривой, без выцветания).

### Этап 5. Кэш теней ⏳ (следующий)

Задача: снизить стоимость третьей стадии бенчмарка (солнце с 4 каскадами + 8 омни с тенями).

- **Разделение статика/динамика** для позиционных теней: статические объекты рендерятся в кэш атласа один раз; каждый кадр копируется кэш и дорисовываются только динамические объекты (скин, движущиеся).
- **Атлас позиционных теней с LRU.** Квадранты выделяются по размеру на экране, вытесняются давно невидимые. Обновление отложено, если свет и тени в нём не менялись (проверка через версию инстансов в октанте или кубе).
- **Каскады солнца:**
  - дальние каскады обновлять реже, по очереди (каскад 3 — раз в 4 кадра, 2 — раз в 2), со стабилизацией по текселям;
  - проверить, есть ли уже в 4.8 `directional_shadow` caching, и не дублировать.
- **Бюджет обновлений теней** на кадр (N кубов или сторон) с приоритетом по экранному размеру.
- **Память:** атлас в D16 на мобилках; transient там, где можно; проверить `shadow_atlas` resolution в настройках проекта бенчмарка.
- Сначала прочитать текущую реализацию: `light_storage` (shadow atlas), `render_forward_mobile` `_render_shadow_*`, `RendererSceneCull` (shadow_atlas update, `light_instance` version).

### Этап 6. Батчинг и инстансинг в Mobile/Hikari ⬜

- Авто-инстансинг одинаковых мешей (repeat/instance batching, как в Forward+) для Hikari: в четвёртой стадии бенчмарка 4000 объектов дают около 2400 вызовов отрисовки.
- Сортировка по пайплайну и материалу, меньше переключений uniform set.
- Возможно: indirect draw / GPU culling для статики (multi-draw indirect там, где поддерживается).

### Этап 7. Рендер-поток и пул потоков ⬜

- Довести отдельный рендер-поток до стабильного режима для hikari (сейчас он экспериментальный). Проверить гонки в RenderingServer command queue и в стриминге текстур.
- WorkerThreadPool: work stealing / локальные очереди вместо одного мьютекса; замерить на 8 ядрах телефона (big.LITTLE).
- Параллельная сборка render list и culling по чанкам (часть уже есть, найти узкие места профайлером).

### Этап 8. GDScript ⬜

- Оценить GDCC (AOT в C++), совместимость с 4.8 и выигрыш на типовом коде (бенчмарк-скрипт как тест).
- Варианты в самом движке:
  - типизированные быстрые пути в VM (уже частично есть: validated calls / typed instructions);
  - inline-кэши для вызовов методов;
  - меньше Variant-копий.
- Цель — приблизиться к C# в горячих циклах. Честно мерить, не обещать.

### Этап 9. Замеры на устройствах и тюнинг 🟡

Первый замер (2026-12-10): Nothing Phone 3a, Adreno 810, 2392x1080 (нативное разрешение, без scaling), Hikari, балл 128.

| Стадия | FPS | 1% low | кадр мс | CPU рендер мс | GPU мс | вызовов | VRAM МиБ |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 персонажи | 47.3 | 36.1 | 21.15 | 3.84 | 18.30 | 27 | 195 |
| 2 +192 света | 10.3 | 8.2 | 96.98 | 10.16 | 92.12 | 27 | 195 |
| 3 +тени | 10.7 | 7.2 | 93.62 | 16.35 | 88.54 | 34 | 252 |
| 4 +4000 объектов | 8.5 | 7.4 | 117.79 | 26.28 | 115.21 | 2427 | 254 |
| 5 +MSAA 4x | 7.7 | 7.0 | 130.06 | 29.91 | 133.38 | 2630 | 338 |

Выводы и задачи:
- **Главное:** 192 источника дают +74 мс GPU. По оценке ALU (около 6–10 источников на пиксель) должно быть единицы мс, значит, где-то патология. Ждём Mobile и Forward+ на том же телефоне (APK `hikari_bench_mobile/forward_plus`: сборка форка с выключенными hikari/memory, то есть фактически stock). Гипотезы, по порядку:
  1. Источники, чья сфера пересекает плоскость камеры, через консервативный AABB помечают весь экран.
  2. Динамические циклы в ubershader-структуре на компиляторе Adreno: давление на регистры, низкая занятость.
  3. Расходимость в волне при объединении масок (subgroupOr).
  4. Стоимость PBR `light_compute` в Mobile на источник.
  
  План: счётчик источников на пиксель (debug view), обрезка AABB по near plane, тайл 16 px, вариант без subgroups, замер стоимости одного источника.
- CPU рендера с 192 источниками +6 мс — слишком много для биннинга, профилировать: light_storage update, сортировка, upload.
- 4000 объектов: около 2400 вызовов отрисовки и CPU 26 мс, нужен этап 6 (инстансинг).
- Тени персонажей пикселизованы (каскады): нужна тень персонажа из этапа 4.
- Масштаб 3D: телефонные игры рендерят примерно в 0.6–0.75 от нативного с апскейлом. Добавить в бенчмарк режим со scale 0.67 + FSR1 как реалистичный.

- Получить JSON пользователя: ПК и Nothing Phone 3a × stock Mobile, stock Forward+, Hikari.
- Найти узкие места по стадиям: CPU render ms, GPU ms, вызовы отрисовки, VRAM. Под них оптимизировать.
- Проверить transient MSAA на Adreno: VRAM в стадии 5 должна вырасти меньше, чем в stock Mobile.

## 4. Бенчмарк (`hikari_bench`)

- `bench.gd`, 5 стадий, накопительно:
  1. 8 VRoid + toon;
  2. 192 источника;
  3. тени: солнце 4 каскада + 8 омни;
  4. 4000 объектов;
  5. MSAA 4x.
- Каждая стадия: прогрев 3 с, замер 10 с. Флаги:
  - `--quick` — 1+2 с;
  - `--exit` — выход по завершении;
  - `HIKARI_BENCH_SHOTS=<dir>` — скриншоты стадий.
- Балл = 10 × среднее геометрическое среднего FPS по стадиям.
- Результаты: JSON в `user://hikari_bench_<method>_<date>.json` и строка `HIKARI_BENCH_RESULT {...}` в консоли.
- Модель: CC0 VRoid AvatarSample_D (opengameart, `avatarsample_d_0.zip`), `models/avatar_d.glb`:
  - Face.baked: 10 примитивов, 41 morph target;
  - Body.baked: 9 примитивов;
  - Hair001.baked: 46 примитивов;
  - все материалы KHR_materials_unlit, тангентов в glTF нет (Godot генерирует).
- Только стандартные API (stock-совместим). Toon включается константой `TOON_SHADING`.
- Тесты в `tests/`:
  - `toon_angles` — персонаж с 4 сторон;
  - `toon_iso`;
  - `light_variants` — сферы с разными light() для изоляции багов, `LV_FRAMES`.
- Отправлено пользователю: `hikari_bench.zip` и `hikari_bench_hikari.apk` (arm64, подписан тестовым ключом).

## 5. Известные проблемы и долги

- Путь Hikari без subgroups не проверен (lavapipe поддерживает subgroups).
- Раньше считалось, что тусклый свет в Hikari на lavapipe вызван неоднородным индексом. Вероятнее всего, это тот же баг FP16 в lavapipe. Скаляризация всё равно полезна (как в Forward+), оставить.
- Sprite2D странно рисует низкие мипы стримингового текстура — так же и в upstream.
- Transient MSAA проверен только на корректность: в lavapipe нет lazily allocated памяти.
- В `mobile` stock счётчик вызовов отрисовки для персонажей низкий (27). Проверить, что именно считает монитор (возможно, не учитываются skinned-поверхности).
- В шаблоне Android нет изменений после `3e1069f` (тема редактора и FP16-переключатель на рантайм не влияют). При изменениях движка APK пересобирать.

## 6. Правила работы

- Читать код перед изменением; держать изменения минимальными и в стиле Godot.
- Каждое изменение проверять рендером или тестом на lavapipe (с `HIKARI_DEBUG_NO_FP16=1`); сравнивать с Mobile и Forward+.
- Не выдавать цифры lavapipe за производительность.
- После этапа: README (таблица изменений и проверка), этот PLAN.md, коммит, push в `hikari/dev`, краткий отчёт пользователю на русском.
