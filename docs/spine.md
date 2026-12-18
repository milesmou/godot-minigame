## Official spine-godot and Spine templates

The Godot 4.7.2 mini-game template compiles Spine 4.2 or 4.3 directly into the engine with `dlink_enabled=no`. The plugin does not bundle the Spine runtime or engine; maintainers can run the `Build Spine Godot Minigame` workflow to build both variants.

1. Remove the legacy `spine-godot-minigame` plugin if present. Copy the [official spine-godot GDExtension](https://esotericsoftware.com/spine-godot) `bin/` folder to the project root, keeping `res://bin/spine_godot_extension.gdextension`. The editor and native exports use the official extension directly.
2. Install and enable only the `godot-minigame` plugin.
3. Select `external` and set `custom_template/release` to the desired ZIP. For automatic import, put one matching ZIP such as `godot_minigame_template_4.7.2-stable_spine-4.2_release.zip` in `godot-minigame/` at the project root and reopen the project. If both variants are present or an external template is already available, select the ZIP explicitly.
4. The exporter reads `// spine-godot-minigame 4.2` or `// spine-godot-minigame 4.3` from `godot.js`. Use the same Spine version for your editor extension and animations. The mini-game PCK excludes the official extension and includes the matching license. Unmarked templates follow the regular export path. Browser and native exports keep the official extension.

Read the [Spine Runtimes License](https://esotericsoftware.com/spine-runtimes-license) before using or distributing the runtime.
