<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-v2.png" />
    <img src="assets/banner-light.png" width="720" alt="A Godot project exported through Godot Mini Game to WeChat, Douyin, and TikTok Mini Games" />
  </picture>
</p>

<h1 align="center">Godot Mini Game</h1>

<p align="center">
  <strong>Ship one Godot project to WeChat, Douyin, and TikTok Mini Games without assembling a Web toolchain.</strong>
</p>

<p align="center">
  <a href="https://github.com/milesmou/godot-minigame/releases/tag/templates"><img alt="Engine templates r7" src="https://img.shields.io/badge/engine%20templates-r7%20static-2f81f7?style=flat-square" /></a>
  <a href="https://github.com/milesmou/godot-minigame/actions/workflows/smoke-test-export.yml"><img alt="Export tests" src="https://img.shields.io/github/actions/workflow/status/milesmou/godot-minigame/smoke-test-export.yml?branch=main&label=export%20tests&style=flat-square" /></a>
  <img alt="Godot 4.6.1, 4.6.3, and 4.7.2" src="https://img.shields.io/badge/Godot-4.6.1%20%7C%204.6.3%20%7C%204.7.2-478CBF?logo=godot-engine&logoColor=white&style=flat-square" />
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/github/license/milesmou/godot-minigame?style=flat-square" /></a>
</p>

<p align="center">
  <strong><a href="https://github.com/milesmou/godot-minigame">Install from source</a></strong> ·
  <a href="#quick-start">Quick start</a> · <a href="https://github.com/milesmou/godot-minigame/releases/tag/templates">Engine templates</a> · <a href="docs/USAGE.md">Usage guide</a> · <a href="https://anrans.github.io/godot_for_minigame/api/">API reference</a> · <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1">Intro video</a> · <a href="#support">Sponsor</a> · <a href="README_zh.md">简体中文</a>
</p>

> [!IMPORTANT]
> **GitHub Releases are for engine templates only.** The `v0.3.6` plugin source
> is distributed from this repository and is not attached to any Release. The
> plugin contains the exporter, runtime adapters, and a certified-template
> manifest, but no engine binaries. The editor downloads the revision 7 static
> templates for Godot `4.6.1`, `4.6.3`, and `4.7.2` and verifies their hashes.
> `dlink` is disabled: every certified full template contains only
> `template.json`, `godot.js`, and `godot.wasm.br`.

## Why Godot Mini Game

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Export where you build</h3>
      <p>Choose a host in the <strong>Mini Game Export</strong> dock and export from Godot. You do not need to install Node.js, Emscripten, Brotli, or the standard Godot Web export templates.</p>
    </td>
    <td width="50%" valign="top">
      <h3>An engine matched to your editor</h3>
      <p>Every certified template is locked to one Godot version, source commit, profile, and toolchain. A mismatch stops at preflight instead of becoming a runtime failure.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>One runtime, three hosts</h3>
      <p><code>MiniGameSDK</code> provides 230 methods and 86 signals across <code>wx</code>, <code>tt</code>, and <code>TTMinis.game</code>, with capability checks and safe editor-side calls.</p>
    </td>
    <td width="50%" valign="top">
      <h3>Safe day-to-day re-exports</h3>
      <p>The exporter builds into staging, validates the selected target, and backs up the previous output before publishing. Failed or cancelled runs attempt to restore that backup.</p>
    </td>
  </tr>
</table>

## See it in action

<p align="center">
  <img src="website/public/screenshots/godot-editor-dock.webp" width="560" alt="The Mini Game Export dock in the Godot editor with WeChat selected" />
  <img src="website/public/screenshots/wechat-simulator.webp" width="176" alt="The exported Godot demo running in the WeChat DevTools simulator" />
</p>
<p align="center"><sub>Build and export from Godot, then open the result in the platform DevTools.</sub></p>

<p align="center">
  <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1"><img src="assets/promo-cover-en.jpg" width="560" alt="Watch the 71-second Godot Mini Game introduction video" /></a>
</p>

## Quick start

1. **Install the plugin source.** Clone this repository or download the `main` source archive, then copy `addons/godot-minigame/` into your project. Keep the directory name unchanged so Godot discovers it.
2. **Enable it.** Open **Project > Project Settings > Plugins** and enable **godot-minigame**. A missing certified template is downloaded and verified automatically. To retry, keep **Template → Source** on `default` and use the download action beside it.
3. **Add a Web preset.** Open **Project > Export**, add a **Web** preset, and give it any name. Standard Godot Web export templates are not required.
4. **Export.** In **Mini Game Export**, choose a platform, enter its App ID (TikTok uses a Client Key), select the Web preset and a dedicated output folder such as `res://build/wechat`, then click **Export**.
5. **Run the result.** Open the output folder in WeChat or Douyin DevTools. For TikTok, run `ttmg setup` and `ttmg login` once, then `ttmg init` in the export folder with the same Client Key and start with `ttmg dev`. Skipping `ttmg init` fails with `Missing clientKey`.

**[Open the step-by-step guide with screenshots →](https://anrans.github.io/godot_for_minigame/quick-start/)**

Set the persistent cache budget under **Cache → Max MB** in the mini-game export
preset. The default is 64 MiB; eviction applies only to cache directories, never
ordinary saves.

<details>
<summary>Install from source for development</summary>

```bash
git clone https://github.com/milesmou/godot-minigame.git
mkdir -p your_project/addons
cp -R godot-minigame/addons/godot-minigame your_project/addons/godot-minigame
```

</details>

## Supported Godot versions

Each engine template matches exactly one Godot editor. If the editor version,
source commit, or toolchain differs, export stops at preflight.

| Godot editor | Source commit | Revision 7 static template |
|---|---|---|
| **`4.7.2.stable`** (latest) | `ed1daf0bf001` | One-click download in the dock ([release](https://github.com/milesmou/godot-minigame/releases/tag/templates)) |
| `4.6.3.stable` (official editor) | `35e80b3a8822` | One-click download in the dock ([release](https://github.com/milesmou/godot-minigame/releases/tag/templates)) |
| `4.6.1.stable` | `14d19694e0c8` | [Separate download](https://github.com/milesmou/godot-minigame/releases/tag/templates) |

CI exports every certified version to all three platforms. Plugin `v0.3.6` ·
Emscripten `4.0.11` · build `full` · `release` · revision `7` · static
`dlink_enabled=no` · Bridge ABI `1` · template schema `1` · output schema `1`.
[`support-matrix.json`](support-matrix.json) is the source of truth for releases,
CI, and the website.

> [!TIP]
> **Other Godot versions.** Build a template for that exact version with the
> [custom template guide](docs/USAGE.md#12-building-a-custom-engine-template).
>
> **Spine 4.2 or 4.3.** Keep the official `spine-godot` GDExtension for editor
> and native use, then select the matching static Spine template for mini-game
> export. See [Spine templates](docs/spine.md).

## Platforms

| Platform | Runtime API | `game.json` subpackage field | Status |
|---|---|---|---|
| WeChat Mini Game | `wx` | `subpackages` | ✅ Supported |
| Douyin Mini Game | `tt` | `subPackages` | ✅ Supported |
| TikTok Mini Game Native | `TTMinis.game` | `subpackages` | 🧪 Beta — TikTok 43.4.0+ |

> [!WARNING]
> Automated exports do not replace testing in each platform's DevTools and on
> real devices. TikTok Native remains Beta and requires a `ttmg` compile and
> device validation for every release.

## SDK in 60 seconds

`MiniGameSDK` is registered as an Autoload. Async calls return through signals,
and every call remains safe while developing outside a mini-game host.

```gdscript
MiniGameSDK.login_completed.connect(func(code: String, error: String) -> void:
    if error.is_empty():
        print("login code: ", code)
)
MiniGameSDK.login()

MiniGameSDK.storage_set("level", "5")
var level := MiniGameSDK.storage_get("level", "1")
MiniGameSDK.show_toast("Level %s" % level, "success")
```

**[Browse all 230 methods and 86 signals →](https://anrans.github.io/godot_for_minigame/api/)**
The reference exposes the complete bridge surface; it does not promise that
every method works on every host. Shared names are capability-checked, while
payments and other host-specific features use explicit platform mappings.

## Documentation

| Goal | Start here |
|---|---|
| Export the first game | [Quick start](https://anrans.github.io/godot_for_minigame/quick-start/) |
| Check host compatibility | [Integration guide](https://anrans.github.io/godot_for_minigame/guide/) |
| Configure every export option | [Usage guide](docs/USAGE.md) |
| Find an SDK method or signal | [API reference](https://anrans.github.io/godot_for_minigame/api/) |
| Build or import an engine template | [Custom templates](docs/USAGE.md#12-building-a-custom-engine-template) |
| Use Spine 4.2 or 4.3 | [Spine templates](docs/spine.md) |
| Review transactions and version gates | [Architecture](docs/ARCHITECTURE.md) |
| Publish a plugin version | [Release process](docs/RELEASING.md) |
| Report a bug or request a feature | [GitHub Issues](https://github.com/milesmou/godot-minigame/issues) |

## How it works

<p align="center">
  <a href="assets/export-architecture-v3.png">
    <picture>
      <source media="(max-width: 600px)" srcset="assets/export-architecture-mobile-v3.png" />
      <img src="assets/export-architecture-v3.png" width="720" alt="Architecture: one selected wx, tt, or TTMinis.game target passes through the exact template gate, sibling staging, manifest, hash, lock, and managed-path publish; the exported game then uses one PlatformRuntime provider, the GodotSDK to MiniGameSDK Bridge ABI, and an exact-identity release gate" />
    </picture>
  </a>
</p>

<details>
<summary>Export and runtime guarantees</summary>

- **Export** — each transaction selects WeChat, Douyin, or TikTok Native, resolves one complete engine bundle, assembles outside the destination, validates every managed artifact, and publishes under a lock.
- **Runtime** — The exporter copies the selected platform adapter. It checks API availability at runtime. The loader starts the patched engine and PCK, while `GodotSDK` and `MiniGameSDK` negotiate the Bridge ABI.

Publishing rolls back in-process failures and records recovery evidence, but it
is not a filesystem-wide crash-atomic primitive. See
[Architecture and versioning](docs/ARCHITECTURE.md).

</details>

## Known limitations

- The engine is single-threaded: no `Thread`, GDExtension, C#, or WebRTC.
- Mini-game hosts have no system fonts. Set and subset a [CJK font](docs/USAGE.md#cjk-fonts) when the game displays Chinese, Japanese, or Korean text.
- The core exporter produces one main pack. Use [godot-resource-packs](https://github.com/milesmou/godot-resource-packs) for local or CDN subpacks.
- TikTok Beta persists `user://` through IDBFS as one key-value snapshot subject to host quotas. Storage enumeration, battery reads, and the public file-system bridge remain disabled.
- TikTok Beta keeps Godot's audio mixer off. `AudioStreamGenerator`, Stream-mode playback, and bus effects are silent there; use `MiniGameSDK`'s InnerAudio API for sound.

## Contributing and releases

Issues and pull requests are welcome. Keep platform-specific behavior behind
the shared runtime and bridge contracts, and run `./scripts/test.sh` (Node.js
22+ and the matching Godot editor; set `GODOT_BIN` when needed) before opening
a pull request. Maintainers follow the immutable [release process](docs/RELEASING.md).

## Support

If Godot Mini Game saves you the work of building an engine and adapting it for
mini-game hosts, a GitHub star helps the project a lot. You can also support
ongoing maintenance with WeChat Pay:

<p align="center">
  <img src="assets/sponsor-wechat.jpg" width="220" alt="WeChat appreciation QR code for Anran" />
</p>
<p align="center"><sub>Scan with WeChat to support ongoing maintenance</sub></p>

## License

[MIT](LICENSE). The separately distributed Godot engine keeps its upstream
notices; see [`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt)
and [`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md).

<p align="center">
  <a href="https://www.star-history.com/#AnranS/godot_for_minigame&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date&theme=dark" />
      <img src="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date" width="640" alt="Star history of the Godot Mini Game project" />
    </picture>
  </a>
</p>
