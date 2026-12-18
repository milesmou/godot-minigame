# Architecture and versioning / 架构与多版本策略

Godot Mini Game 0.3 treats an export as a validated transaction and an engine
template as an immutable bundle. This document describes the contracts that
must stay aligned when the plugin, Godot, or a mini-game host evolves.

Godot Mini Game 0.3 把一次导出视为“经过验证的事务”，把引擎模板视为“不可拆分的
版本包”。本文说明插件、Godot 与小游戏宿主升级时必须保持一致的契约。

## Components / 组件边界

```text
Godot Dock / headless test
           │
           ▼
       exporter.gd
           │
    ┌──────┼──────────────┐
    ▼      ▼              ▼
preflight  TemplateBundle  platform templates
OutputGuard  engine pack   PlatformRuntime + GodotSDK bridge
    │            │              │
    └────────────┴──────────────┘
                 │
              staging
                 │ validate hashes + ownership + lock
                 ▼
          transactional publish
```

- `editor/exporter.gd` is the orchestration boundary. It owns one export operation,
  logs, staging, validation, locking, publish, and rollback.
- `editor/template_bundle.gd` accepts only one complete engine source. JavaScript
  and WASM can no longer be selected from different directories.
- `editor/output_guard.gd` canonicalizes paths and checks that the destination is
  empty or exporter-owned. Project subdirectories use a `.gdignore` marker.
- The exporter copies `editor/templates/<platform>/platform_runtime.js` to
  `js/platform_runtime.js`. Each target binds its own API, WASM namespace,
  payment method and storage backend. The shared `js/platform_provider.js`
  checks host capabilities without probing other platforms.
- 导出器按目标平台复制唯一的适配脚本。运行时只检查该平台的 API 能力，不探测其他平台，也不读取 `__platform`。
- `editor/templates/common/js/libs/sdk.js` and `runtime/MiniGameSDK.gd` own the versioned
  JavaScript/GDScript Bridge ABI handshake. Lifecycle binding starts only after
  brand, global name, ABI, and required methods match.
- Platform directories contain configuration and entry points, not copies of
  business APIs. Shared host behavior belongs in the runtime or SDK bridge.

## Export transaction / 导出事务

Preflight runs before the seven numbered stages: PCK build, engine-bundle copy,
common runtime copy, platform assembly, required placeholder creation, output
manifest validation, and transactional publish. All generated files are
written to a sibling staging directory first. The
manifest records the platform, template identity, and the size and SHA-256 of
every owned artifact. Immediately before publish, the exporter acquires a
sibling lock and rechecks that the destination state is unchanged.

预检通过后才进入七个编号阶段：PCK 构建、引擎包复制、公共运行时复制、平台
装配、必需占位文件、输出 manifest 验证、事务发布。所有文件先写入输出目录旁边
的 staging；manifest 记录
平台、模板身份，以及每个受管产物的大小和 SHA-256。发布前再获取同级锁并复核
目标目录状态没有变化。

All entries in the selected output folder are moved to a sibling backup under
a lock before publishing the staged export. The manifest verifies the newly
generated artifacts. After publish succeeds, the exporter removes the backup.
That swap plus in-process rollback is transactional, but it is not a
filesystem-wide crash-atomic primitive. A process or power failure can leave a
lock, staging directory, or backup beside the output; their paths are reported
and publishing stops so an operator can archive and compare them safely.

插件在发布锁内将输出目录的全部内容移入同级 backup，再发布已经通过校验的新产物。
发布成功后会删除 backup。目录替换支持进程内回滚。这并不是跨文件系统
的 crash-atomic 原语。进程或系统突然中断时，输出目录旁可能保留 lock、staging 或
backup；插件会报告路径并停止发布，由操作者先归档、比对，再决定清理。

## Engine bundle identity / 引擎模板身份

A template bundle is a self-contained directory with a fixed file set:

- `godot.js` — Emscripten glue;
- `godot.wasm.br` — Brotli-compressed main WebAssembly module;
- `godot.side.wasm.br` — optional side WebAssembly module for dynamic linking
  (`dlink_enabled=yes`);
- `template.json` — required schema 1 manifest.

The bundle SHA-256 is the lowercase digest of the concatenated bytes of
`godot.js`, `godot.wasm.br`, and `godot.side.wasm.br` (when present), in that
order. The manifest also contains each file's SHA-256. The exporter requires
`build.dlink_enabled` to match the side file and rejects dynamic Spine builds.
Legacy archives without this manifest are rejected. The manifest stays in the
template store and is excluded from game output.

The bundle pins an exact four-part Godot version such as `4.6.1.stable` and a
full 40-character Godot source commit. Missing files, shortened versions,
mismatched commits, hash mismatches, and the standard Godot Web template fail
closed. The exporter never generates a bundle from untrusted files.

Official release binaries are not always built from the public tag commit:
`4.6.3-stable` is tagged `35e80b3a`, while its official editors report
`7d41c59c`. An editor is accepted when its commit equals the source commit or
is listed in that certified template's `editorCommits`
(`addons/godot-minigame/editor/certified_templates.json`, generated from
`support-matrix.json`). Certification fills that list by downloading the
official editor of the tag, verifying it against the release `SHA512-SUMS.txt`,
and reading `Engine.get_version_info().hash` (`scripts/official_editor_commit.sh`);
it is never typed by hand.

模板束是固定文件集：`godot.js`、`godot.wasm.br`、可选的
`godot.side.wasm.br`（`dlink_enabled=yes` 时生成）以及 `template.json`。
`template.json` 使用 `schema_version: 1`。`engine` 保存 Godot 名称、三段版本号、状态和 40 位源码提交。
`build` 保存平台、目标、小游戏标志、线程、动态链接和 Emscripten 版本。
`third_party_modules` 只列出已编入引擎的模块，例如 `{"spine":{"version":"4.3"}}`，未启用时写 `{}`。
`artifacts` 按文件名保存各自的 `sha256`。`bundle_sha256` 为
`godot.js + godot.wasm.br + godot.side.wasm.br`（存在时）按顺序拼接后的 SHA-256。
三文件静态模板与四文件 dlink 模板共用同一格式；缺少文件、缩写版本、提交不匹配、
哈希不匹配和官方标准 Web 模板都会直接失败，导出器不会替来源不明的文件生成模板。

官方发行的编辑器不一定从公开 tag 的提交构建：`4.6.3-stable` 的 tag 提交是
`35e80b3a`，官方编辑器报告的却是 `7d41c59c`。编辑器提交等于源码提交，或列在可选的
`editorCommits`（`support-matrix.json` 生成到认证模板清单）中时才会被接受。认证时由 `scripts/official_editor_commit.sh`
下载该 tag 的官方编辑器、按发行版 `SHA512-SUMS.txt` 校验后读取它报告的提交，不手工
填写。

## Dynamic linking / 动态链接

A four-file bundle contains `godot.side.wasm.br` and `godot.js` carries a
`/* godot-minigame-dlink-meta ... */` block with the `dylink.0` headers of the
main and side modules. At export time the exporter:

- copies `engine/godot.wasm.br` and `engine/godot.side.wasm.br`;
- synthesizes `engine/godot.dlink.callbacks.wasm`, a small WebAssembly module
  with typed import/export trampolines for Emscripten's
  `convertJsFunctionToWasm` callback slots;
- patches `godot.js` to use that callback table and to keep Emscripten's
  function-table allocation consistent when the host table implementation
  returns a non-numeric `grow()` result;
- records `"dynamic_linking": true` and the side module hash in the output
  manifest.

At runtime, `fetch.js` answers requests for `engine/godot.wasm` and
`engine/godot.side.wasm` with the registered `dylink.0` header bytes, and
`adapter.js` routes `WebAssembly.instantiate` calls to the matching compressed
file and returns that header as `result.module` so Emscripten can read the
dynamic-link metadata without downloading the full module. Static three-file
templates keep the legacy path and produce none of these dlink artifacts.

四文件模板开启 `dlink_enabled` 后，导出器会额外复制 `engine/godot.side.wasm.br`，
生成 `engine/godot.dlink.callbacks.wasm` 作为 Emscripten JS 回调的函数表转接，
并给 `godot.js` 注入函数表与动态库路由补丁。运行时 `fetch.js` 为 `.wasm` 请求返回
模板构建时登记的 `dylink.0` 头字节，`adapter.js` 再按头或路径把
`WebAssembly.instantiate` 路由到对应的 `.br` 文件。输出清单记录
`dynamic_linking: true` 与 side 模块哈希。三文件静态模板不生成这些额外文件。

## Multi-version store / 多版本模板库

Imported bundles use a schema-versioned path:

```text
{Godot config}/godot-minigame/templates/
└── v1/
    └── 4.6.1.stable/
        └── 14d19694e0c88a3f9e82d899a0400f27a24c176e/
            ├── template.json
            ├── godot.js
            ├── godot.wasm.br
            └── godot.side.wasm.br   # dlink bundles only
```

Resolution order is:

1. a complete project/add-on override;
2. an imported exact-version, exact-commit bundle under `v1/<version>/<commit>/`;
3. old exact-version or major/minor store locations, read-only and only when a
   complete bundle still proves exact compatibility.

This lets multiple Godot versions and source rebuilds coexist without
overwriting one another. A future bundle-format change gets a new store schema
(`v2`) instead of silently reinterpreting `v1` data.

该目录按“精确 Godot 版本 + 源码提交”区分模板，因此多个版本与重新构建的模板可以并存。
旧版布局只读兼容，前提是完整模板束仍能证明精确匹配。dlink 模板在目录中多出
`godot.side.wasm.br`，哈希保存在 `template.json` 的 `artifacts` 中。未来模板束格式变化时新增
`v2` 目录，不会静默重解释已有的 `v1` 数据。

## Platform contracts / 平台契约

The export identity and the runtime namespace are separate contracts. TikTok
is not normalized into Douyin: both are ByteDance hosts, but they have distinct
entry points, configuration, validation, and release requirements.

| Export target | Runtime namespace | `game.json` subpackage field | Validation state |
|---|---|---|---|
| `wechat` | `wx` | `subpackages` | automated export smoke; DevTools/device remain manual |
| `douyin` | `tt` | `subPackages` | automated export smoke; DevTools/device remain manual |
| `tiktok` | `TTMinis.game` | `subpackages` | Native **beta**; automated export smoke, then required `ttmg` compile and real-device release gate |

TikTok Native requires client 43.4.0 or newer for `TTWebAssembly`. The HTML
runtime has a different boot and configuration contract and is intentionally
outside the v0.3 exporter. A method present in the 225-method SDK surface is not
automatically supported by all three hosts: same-name APIs pass through
capability gating, while payments and other host-specific behavior require an
explicit provider mapping.

导出平台身份与运行时命名空间是两份独立契约。TikTok 不会被归一化成抖音；两者虽然
同属字节系宿主，但入口、配置、校验与发布门禁不同。TikTok Native 要求客户端
43.4.0+ 才能使用 `TTWebAssembly`，v0.3 不包含 HTML runtime。SDK 中出现某个方法
也不代表三个宿主均支持：同名能力先过 capability gating，支付等平台特有能力必须
显式映射到对应 Provider。

## Version policy / 版本策略

The project has four independent version numbers:

| Axis | Changes when | Compatibility rule |
|---|---|---|
| Plugin SemVer | editor UX or exporter behavior changes | while pre-1.0, breaking behavior increments minor; after 1.0 it increments major |
| Template bundle format | `template.json` or bundle file-set meaning changes | unsupported format fails closed |
| Bridge ABI | JS/GDScript contract changes | handshake must match exactly |
| Output manifest schema | ownership or artifact metadata changes | only a recognized manifest owns a directory |

Godot compatibility is data in `support-matrix.json`, not a broad `4.x` claim.
Each certified row records an exact tag, source commit, Emscripten version,
profile, ABI, revision, and per-platform automation status. Adding Godot 4.7, for example, means building
and verifying a new bundle, importing it beside 4.6.1, extending the matrix,
and running the WeChat, Douyin, and TikTok smoke exports. It does not require replacing
the 4.6.1 bundle.

Every row uses a pinned
template Release tag and asset. CI expands every `automated` platform entry into
an exact Godot-version export job and installs that row's release bundle before
testing, so adding a row also adds the corresponding test jobs.

插件 SemVer、模板 schema、Bridge ABI、输出 manifest schema 是四条独立版本轴。
Godot 支持范围只由 `support-matrix.json` 的精确记录定义；新增 4.7 时，应新增并验证
一份并存模板、扩展矩阵并跑微信、抖音与 TikTok 三个平台冒烟，而不是覆盖 4.6.1。
所有版本均引用固定的模板 Release tag 与
asset。CI 会把每个 `automated` 平台项展开为对应 Godot 精确版本的导出任务。
`automated` 只描述仓库导出冒烟，不等于 DevTool 编译或真机认证；展示层与发布流程
还必须读取 `platformContracts.*.validation`。

## Platform boundary introduced in 0.3 / 0.3 平台边界

- TikTok Native is a third first-class export target with the `TTMinis.game`
  provider; it is not an alias for Douyin `tt`.
- TikTok remains beta; every release candidate must pass the pinned `ttmg`
  DevTool and a client 43.4.0+ real-device run.
- Douyin keeps the case-sensitive `subPackages` manifest field. WeChat and
  TikTok use lower-case `subpackages`.
- TikTok HTML packaging is not part of this release.

- TikTok Native 是第三个一级导出目标，使用 `TTMinis.game` Provider，不是抖音
  `tt` 的别名。
- TikTok 保持 beta；每个 Release 候选产物都必须通过固定版本的 `ttmg` 和
  TikTok 43.4.0+ 真机发布门禁。
- 抖音继续使用大小写敏感的 `subPackages`；微信与 TikTok 使用 `subpackages`。
- 本版本不包含 TikTok HTML 打包。

## Breaking changes in 0.2 / 0.2 破坏性变更

- Legacy ZIPs without `template.json` can no longer be imported.
- `4.6` or `4.6.1` is not considered equal to `4.6.1.stable`.
- The standard Web export template is no longer a fallback.
- Existing non-empty output folders without a valid ownership manifest are not
  adopted automatically. Export to a new empty folder once, then keep using
  that managed folder.
- Exporter-owned top-level directories are closed sets. Move custom files out
  of `audio/`, `engine/`, `images/`, `js/`, and `subpacks/`; otherwise preflight
  rejects the next export.
- Export presets are read, not rewritten; the user's export filter remains in
  effect.

- 不再接受缺少 `template.json` 的旧 ZIP。
- `4.6`、`4.6.1` 不等于 `4.6.1.stable`。
- 官方标准 Web 模板不再作为回退。
- 不再自动接管没有有效所有权 manifest 的非空输出目录。首次请导出到新空目录，
  后续持续使用该受管目录。
- `audio/`、`engine/`、`images/`、`js/`、`subpacks/` 是封闭的受管目录；自定义文件
  必须移到其它顶层名称，否则下一次导出会在预检阶段拒绝。
- 插件只读取导出预设，不再改写用户的资源过滤配置。
