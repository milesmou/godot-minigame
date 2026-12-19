# Engine template release process

GitHub Releases are the distribution channel for Godot Mini Game **engine
templates only**. Do not attach plugin archives or checksum files for the
plugin to a Release. The plugin is installed from the repository source; its
version fields identify a compatible source revision but do not create a
GitHub Release.

## Release channels

- **`templates`** is the canonical aggregate release used by the editor's
  certified-template catalog. It contains every configured full template and
  the `templates.json` manifest. It must be the latest GitHub Release so
  `releases/latest` and download fallbacks resolve to validated engine assets.
- **Revision releases** can be produced by **Build Mini-Game WASM Template**.
  Each release contains one immutable template ZIP and its `.sha256`, with a
  versioned tag that includes the Godot version, Emscripten version, ABI, and
  template revision.
- **Build Spine Godot Minigame** currently uploads workflow artifacts. Add a
  stable release channel only after its revision and license contract is
  explicitly versioned in the certified catalog.

The plugin source itself is obtained by cloning the repository or downloading
the `main` source archive. `scripts/package_plugin.sh` may create a local
installation ZIP for manual testing or another distribution channel, but that
archive is never uploaded by this repository's release workflows.

The plugin tree and any locally packaged ZIP may contain the exporter, platform
adapters, build helpers, and `certified_templates.json` metadata. They must not
contain an extracted or archived engine bundle: no `godot.js`, `godot.wasm*`,
`godot_minigame_template_*.zip`, or engine `template.json`. The
`editor/templates/` directory holds runtime adapter assets and is not an engine
template.

## 1. Update the template contract

Template builds follow the static Minigame configuration migrated into
`website/` from `godot-compile-config`:

- `optimize=size_extra`
- `lto=full`
- `wasm_simd=no`
- `threads=no`
- `javascript_eval=yes`
- `dlink_enabled=no`

The build patches `platform/web/detect.py` to Emscripten longjmp mode and does
not enable Closure. A certified static ZIP contains exactly:

- `godot.js`
- `godot.wasm.br`
- `template.json`

`template.json` uses schema 1 and records the exact engine identity, build
flags, third-party modules, artifact hashes, and a bundle SHA-256 over the
concatenated `godot.js` and `godot.wasm.br` bytes. Official static builds must
not ship `godot.side.wasm.br`.

After a template changes:

1. Pin the new ZIP filename and SHA-256 in `support-matrix.json`.
2. Run `node scripts/sync_certified_templates.mjs`.
3. Run `test/certified_templates.test.mjs` and
   `test/release_contract.test.mjs`.
4. Confirm the new revision is recorded in `template.json`, the shipped
   catalog, README compatibility data, and generated website data.

Do not point a certified row at a bundle with a different format or a stale
catalog entry. `support-matrix.json` is authoritative for the Godot version,
source commit, editor commits, Emscripten version, revision, ABI, and schema
tuple.

## 2. Validate the template bundle

Validate the original artifact produced locally or by **Build Mini-Game WASM
Template**:

```bash
./scripts/verify_wasm_template.sh /absolute/path/to/template-bundle.zip
```

For static bundles the verifier requires the exact three-file set, rejects a
`dylink.0` section and linkable side module, checks the JavaScriptBridge and
Engine wrappers, and verifies the compressed bundle hash. The importer and
verifier remain able to read legacy four-file dlink bundles for external
templates, but official GitHub templates are static.

Run the repository tests before publishing:

```bash
./scripts/test.sh
```

The runner requires Node.js 22+ and the exact Godot editor listed in
`support-matrix.json`. Set `NODE_BIN` or `GODOT_BIN` when needed. For
JavaScript-only validation:

```bash
node --test test/*.test.mjs
```

Certified matrix rows marked `automated` are exercised by **Smoke Test Export**
for WeChat, Douyin, and TikTok Native. TikTok remains Beta. Before treating a
TikTok template revision as production-ready, complete `ttmg setup`/`ttmg
login`, run `ttmg init` with the real Client Key, compile with the pinned
`ttmg dev`, pass the package precheck, and verify the exported game on a
TikTok 43.4.0+ device.

## 3. Publish the aggregate templates release

Commit the complete template and catalog source, push `main`, and wait for
**Smoke Test Export** to succeed.

Then run **Release Minigame Templates** with `force_rebuild` enabled. The
workflow:

1. resolves every configured template in `scripts/minigame_templates.json`;
2. compiles and validates the full matrix on GitHub runners;
3. publishes only after every build succeeds;
4. preserves assets that did not need rebuilding;
5. regenerates `templates.json`; and
6. uploads engine-template assets to the `templates` Release and marks it as
   latest.

The release must contain only template ZIPs, their `.sha256` files, and
`templates.json`. Never upload `godot_mini_game_v*.zip` to this or any other
GitHub Release.

Revision-specific publishing through **Build Mini-Game WASM Template** follows
the same model: the Release contains only the validated template ZIP and
checksum, uses a new immutable template tag, and never publishes plugin code.

## 4. Verify the published templates

Confirm that:

- `templates` is neither a draft nor a prerelease;
- no plugin ZIP is attached to any Release;
- the Release contains the expected Godot versions and `templates.json`;
- each bundled `template.json` reports schema 1, the intended revision, and
  `build.dlink_enabled=false` for official static templates;
- each ZIP digest matches its certified SHA-256; and
- `releases/latest` resolves to an engine-template Release rather than plugin
  source or a plugin archive.

If a template workflow fails, fix the template source on `main` and publish a
new revision. Never replace a validated asset under an existing revision tag.

## Plugin source version

`pluginVersion` remains release-facing metadata for source compatibility,
tests, and website data. When the plugin source changes:

- update `addons/godot-minigame/plugin.cfg` and `support-matrix.json`;
- update the website package version and generated site data;
- update the compatibility rows in `README.md`; and
- keep plugin source installation separate from the template Release channel.

Do not create a plugin Release, upload a plugin archive, or make a plugin ZIP
the target of `releases/latest`.
