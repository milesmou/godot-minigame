# Release process

Godot Mini Game releases are built from immutable Git tags. The tag workflow
runs the complete JavaScript, GDScript, WeChat, Douyin, and TikTok export matrix before
it is allowed to publish GitHub Release assets.

## 1. Choose and apply the version

Use a new semantic version. Never move or reuse an existing tag, including a
tag whose workflow failed.

Update the version in all release-facing sources:

- `addons/godot-minigame/plugin.cfg`
- `support-matrix.json`
- `website/package.json`
- the root package version entries in `website/package-lock.json`
- the compatibility rows in `README.md` and `README_zh.md`

Then regenerate derived website data:

```bash
cd website
npm run generate:data
cd ..
```

When a certified row uses a release template, pin the ZIP's SHA-256 in
`template.sha256` (each template release publishes it as `<asset>.sha256`) and
regenerate the catalog the dock downloads from:

```bash
node scripts/sync_certified_templates.mjs
```

`test/certified_templates.test.mjs` fails while the shipped catalog is stale,
and CI checks every pinned hash when it installs a release template.

`support-matrix.json` is authoritative for the project-validated Godot version,
source commit, editor commits, Emscripten version, template revision, ABI, and
schema tuple. Do not publish a version while a certified row still pins a
template from a different bundle format or its `certified_templates.json` entry
is stale.

Per-platform validation lives under `platformContracts`. A certified row's
`platforms.* = automated` value means the exporter smoke job is generated; it
does **not** mean the package has passed platform DevTools or a real device.

## 2. Validate the exact release source

Run the project contracts and website checks:

```bash
./scripts/test.sh

NEXT_PUBLIC_BASE_PATH=/godot_for_minigame npm --prefix website test
./scripts/package_plugin.sh
```

The test runner requires Node.js 22+ and the exact Godot editor listed in
`support-matrix.json`. Set `NODE_BIN` or `GODOT_BIN` when they are not on PATH.
It runs GDScript tests in a temporary project with the committed Web preset,
without replacing a developer's `export_presets.cfg`. It prints the editor and
bundled template versions first and warns when they differ, then runs every
suite and lists all failures at the end instead of stopping at the first one.
JavaScript-only checks can also run directly with `node --test test/*.test.mjs`
on a fresh checkout.

TikTok Native is a beta target with an additional release gate. Export a fresh
TikTok package from the release candidate, then:

1. complete `ttmg setup`/`ttmg login`, run `ttmg init` inside the fresh export
   with its Client Key, then compile/debug it through `ttmg dev` using the
   pinned version declared in `support-matrix.json` (currently
   `0.4.1-beta.wasm1`), and require CI's
   offline package precheck through `ttmg-pack.checkPkgs` to pass; Native
   `ttmg build` is currently a placeholder and is not a release gate;
2. run it on a TikTok client 43.4.0 or newer;
3. verify boot, `TTWebAssembly`, both generated subpackages, input, audio,
   networking, persistence, and login;
4. record the DevTool and device evidence with the release notes.

The TikTok HTML runtime is outside the v0.3 release scope. Do not substitute an
HTML preview for the Native DevTool and real-device gate.

Build engine templates with `javascript_eval=yes` to include the
JavaScriptBridge object interface required by MiniGameSDK. TikTok's exporter
stubs `_godot_js_eval` during export and preserves the object interface. The
Godot 4.6.3 r1 and 4.7.2 r1 release templates used `javascript_eval=no` and
lack that interface. Publish the repaired templates under new r2 tags, then
update their pins and regenerate the catalog.

Full-module release templates are built with `dlink_enabled=yes`. The template
ZIP therefore contains four files:

- `godot.js` (with the `/* godot-minigame-dlink-meta ... */` block appended by
  `scripts/package_minigame.cjs`);
- `godot.wasm.br`;
- `godot.side.wasm.br`;
- `template.json` (schema 1, including engine, build, third-party modules, artifact and bundle hashes).

Dlink builds also enable `use_closure_compiler=yes`. Godot's unminified dlink
JavaScript payload exceeds the 4 MB native main-package limits, so publishing is
gated on the compressed, production-sized Closure output.

The bundle SHA-256 covers the concatenated `godot.js`, `godot.wasm.br`, and
`godot.side.wasm.br` bytes in that order. Local and CI template builds default
to revision 6; `scripts/build_minigame_release.py` computes the same hash and
records `bundleFormat: template_json_v1` in its build manifest. Three-file
static bundles remain supported by the importer, but new GitHub full templates
are dlink-enabled. Godot 4.8 enables Wasm exceptions in its dlink build, so
those modules keep exception handling enabled; older builds continue to disable
Wasm exceptions and use Emscripten longjmp.

To rebuild every configured full template on GitHub, manually dispatch
**Release Minigame Templates** with `force_rebuild` enabled. The workflow
compiles all versions in `scripts/minigame_templates.json`, publishes only
after every build succeeds, and replaces the assets in the `templates`
release.

When the engine template changes, also validate the original artifact produced
locally or by **Build Mini-Game WASM Template**:

```bash
./scripts/verify_wasm_template.sh /absolute/path/to/template-bundle.zip
```

The verifier accepts a ZIP or directory containing exactly `godot.js`,
`godot.wasm.br`, `godot.side.wasm.br`, and `template.json`. It decompresses both
WASM modules, requires `GodotJSWrapper` in `godot.js`, and checks the bridge
interface and callback function imports across the main and side modules.

Commit the complete release source, push `main`, and wait for **Smoke Test
Export** and **Deploy Website to GitHub Pages** to succeed.

## 3. Create the immutable tag

With a clean working tree on the tested `main` commit, run:

```bash
./scripts/release_plugin.sh X.Y.Z
```

The script verifies version agreement, rebuilds the reproducible install ZIP,
refuses existing local or remote tags, and pushes `vX.Y.Z`. It does not upload
assets itself.

The tag-triggered **Release Plugin** workflow reruns the full export matrix,
verifies the ZIP and checksum, refuses an existing Release, and publishes:

- `godot_mini_game_vX.Y.Z.zip`
- `godot_mini_game_vX.Y.Z.zip.sha256`

## 4. Verify the published result

Confirm that the Release is neither a draft nor prerelease, both assets exist,
and the uploaded ZIP digest matches the local reproducible package. Check that
`releases/latest` resolves to the new plugin release: the README and the
website use it as the plugin download link. Engine template releases are
published with `--latest=false` so they never take it over. Finally,
open the public homepage and API reference to verify that they point to the new
release.

If a tag workflow fails before creating a Release, fix the cause on `main` and
publish a new patch version. Do not delete or retarget the failed tag.
