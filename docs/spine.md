## Official spine-godot and Spine templates

The Spine mini-game template compiles Spine 4.2 or 4.3 directly into the engine with `dlink_enabled=no`. The plugin does not bundle the Spine runtime or engine; maintainers can run the `Build Spine Godot Minigame` workflow to build both variants. Select a Godot version from `scripts/minigame_templates.json` such as `4.8.stable`. Each combination needs runtime verification.

For a local Godot 4.8 build, activate Emscripten 6.0.12 and check out the Spine 4.3 revision pinned in `scripts/spine_plugin.py`. Run:

```sh
python scripts/build_minigame_release.py build --version 4.8.stable --emsdk /path/to/emsdk --spine /path/to/spine-runtimes --output dist/templates
```

The ZIP tag is `4.8-stable`. Its `template.json` declares engine version `4.8.0`, status `stable`, and Spine `4.3`.

1. Remove the legacy `spine-godot-minigame` plugin if present. Copy the [official spine-godot GDExtension](https://esotericsoftware.com/spine-godot) `bin/` folder to the project root, keeping `res://bin/spine_godot_extension.gdextension`. The editor and native exports use the official extension directly.
2. Install and enable only the `godot-minigame` plugin.
3. Select `external` and set `custom_template/release` to the desired ZIP. For automatic import, put one matching ZIP such as `godot_minigame_template_4.7.2-stable_spine-4.2_release.zip` in `godot-minigame/` at the project root and reopen the project. If both variants are present or an external template is already available, select the ZIP explicitly.
4. The exporter reads `third_party_modules.spine.version` from the required `template.json` (string `"4.2"` or `"4.3"`). Use the same Spine version for your editor extension and animations. The mini-game PCK excludes the official extension and includes the matching license. Templates with an empty `third_party_modules` object follow the regular export path. Browser and native exports keep the official extension.

Read the [Spine Runtimes License](https://esotericsoftware.com/spine-runtimes-license) before using or distributing the runtime.
