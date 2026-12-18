## Official spine-godot and Spine templates

The Godot 4.7.2 mini-game template compiles Spine 4.3 directly into the engine with `dlink_enabled=no`. The plugin does not bundle the Spine runtime or engine; maintainers can run the `Build Spine Godot Minigame` workflow to get the Spine mini-game engine template.

1. Remove the legacy `spine-godot-minigame` plugin if present. Copy the [official spine-godot GDExtension](https://esotericsoftware.com/spine-godot) `bin/` folder to the project root, keeping `res://bin/spine_godot_extension.gdextension`. The editor and native exports use the official extension directly.
2. Install and enable only the `godot-minigame` plugin.
3. For offline use, place `godot_minigame_template_4.7.2-stable_spine-4.3_release.zip` in `godot-minigame/` at the project root and reopen the project; select `external`. The plugin imports it automatically if no external template is available. Alternatively select `external` and point `custom_template/release` at the ZIP.
4. On mini-game export, `godot-minigame` decides from the selected template whether Spine is enabled: a Spine template excludes the project's official extension from the mini-game PCK and bundles the Spine license; regular templates keep the regular export path. Browser and native exports keep the official extension.

Read the [Spine Runtimes License](https://esotericsoftware.com/spine-runtimes-license) before using or distributing the runtime.
